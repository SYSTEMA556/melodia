import 'dart:async';
import 'package:flutter/foundation.dart';

import 'library_store.dart';
import 'models.dart';
import 'player.dart';

/// 30秒ぶんの分析結果
class BeatChunk {
  final int startMs;
  final int frameMs;
  final Float64List energy;
  final double bpm;

  /// この区間の「強い」とみなす目安（上位5%の値）
  final double loud;

  BeatChunk(this.startMs, this.frameMs, this.energy, this.bpm)
      : loud = _percentile(energy, 0.95);

  int get endMs => startMs + energy.length * frameMs;

  static double _percentile(Float64List v, double p) {
    if (v.isEmpty) return 0;
    final sorted = Float64List.fromList(v)..sort();
    return sorted[((sorted.length - 1) * p).round()];
  }

  /// その時刻の低音の強さ 0〜1
  double levelAt(int ms) {
    if (energy.isEmpty || loud <= 0) return 0;
    final i = (ms - startMs) ~/ frameMs;
    if (i < 0 || i >= energy.length) return 0;
    // 小さい音はゼロ扱いにして、強い瞬間だけが目立つようにする
    final x = ((energy[i] / loud) - 0.35) / 0.65;
    return x.clamp(0.0, 1.0);
  }
}

/// 再生中の曲を30秒ずつ先回りして分析し、BPM を出す係。
/// ・最初の30秒を分析 → 残り10秒になったら次の30秒
/// ・途中に飛んだらそこから分析し直す
/// ・結果はメモリの中だけ（曲が変わったら捨てる）。BPM の数値だけ保存
class BeatEngine extends ChangeNotifier {
  BeatEngine._();
  static final BeatEngine instance = BeatEngine._();

  static const chunkMs = 30000;
  static const prefetchMs = 10000;

  int? _songId;
  final Map<int, BeatChunk> _chunks = {}; // 区間番号 → 結果
  final Set<(int, int)> _working = {};
  int _analysisGeneration = 0;
  Timer? _timer;
  bool _started = false;

  /// 今の区間の BPM（不明なら null）
  double? currentBpm;

  void start() {
    if (_started) return;
    _started = true;
    final pc = PlayerController.instance;
    pc.addListener(_onPlayer);
    UserData.instance.addListener(_onSettings);
    _onSettings();
  }

  bool get enabled => UserData.instance.bpmAnalysis;

  void _onSettings() {
    if (enabled) {
      _timer ??= Timer.periodic(const Duration(milliseconds: 700), (_) => _tick());
      _tick();
    } else {
      _timer?.cancel();
      _timer = null;
      // Ignore in-flight native results after analysis is switched off.
      _analysisGeneration++;
      _working.clear();
    }
  }

  void _onPlayer() {
    final id = PlayerController.instance.current?.id;
    if (id != _songId) {
      _songId = id;
      _analysisGeneration++;
      _chunks.clear();
      _working.clear();
      currentBpm = null;
      notifyListeners();
      if (enabled) _tick();
    }
  }

  /// 今の再生位置に必要な区間を用意する
  void _tick() {
    final pc = PlayerController.instance;
    final song = pc.current;
    if (song == null || !enabled) return;
    final pos = pc.player.position.inMilliseconds;
    final index = pos ~/ chunkMs;
    _ensure(song, index);
    if (pos % chunkMs > chunkMs - prefetchMs) _ensure(song, index + 1);

    final chunk = _chunks[index];
    final bpm = chunk != null && chunk.bpm > 0 ? chunk.bpm : null;
    if (bpm != currentBpm) {
      currentBpm = bpm;
      notifyListeners();
    }
  }

  void _ensure(Song song, int index) {
    if (index < 0) return;
    if (index * chunkMs >= song.durationMs && song.durationMs > 0) return;
    final generation = _analysisGeneration;
    final key = (generation, index);
    if (_chunks.containsKey(index) || _working.contains(key)) return;
    _working.add(key);
    _analyze(song, index, generation);
  }

  Future<void> _analyze(Song song, int index, int generation) async {
    try {
      final raw = await NativeLibrary.analyzeBeats(
          songId: song.id, startMs: index * chunkMs);
      if (generation != _analysisGeneration ||
          _songId != song.id ||
          !enabled ||
          raw == null) return;
      final energy = raw['energy'];
      final Float64List list = energy is Float64List
          ? energy
          : Float64List.fromList([
              for (final e in (energy as List?) ?? const []) (e as num).toDouble()
            ]);
      _chunks[index] = BeatChunk(
        (raw['startMs'] as num).toInt(),
        (raw['frameMs'] as num).toInt(),
        list,
        (raw['bpm'] as num?)?.toDouble() ?? 0,
      );
      _recordBpm(song);
      notifyListeners();
    } catch (e) {
      debugPrint('ビート分析に失敗: $e');
    } finally {
      // An older song's completion must not clear a newer song's work marker.
      _working.remove((generation, index));
    }
  }

  /// 分析した区間の BPM の真ん中の値を、その曲の BPM として覚える
  void _recordBpm(Song song) {
    final values = [
      for (final c in _chunks.values)
        if (c.bpm > 0) c.bpm
    ]..sort();
    if (values.isEmpty) return;
    UserData.instance.setBpm(song.id, values[values.length ~/ 2]);
  }

  /// 再生位置での強さ 0〜1（区間がまだ無ければ 0）
  double levelAt(Duration position) {
    final ms = position.inMilliseconds;
    final chunk = _chunks[ms ~/ chunkMs];
    return chunk?.levelAt(ms) ?? 0;
  }
}
