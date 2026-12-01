import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'library_store.dart';
import 'models.dart';

/// 再生まわりをまとめて受け持つ（キュー・シャッフル・リピート・イコライザー）
class PlayerController extends ChangeNotifier {
  PlayerController._();
  static final PlayerController instance = PlayerController._();

  final AndroidEqualizer equalizer = AndroidEqualizer();
  late final AudioPlayer player = AudioPlayer(
    audioPipeline: AudioPipeline(androidAudioEffects: [equalizer]),
  );

  Song? current;
  int? _lastRecordedId;
  bool _eqApplied = false;

  Future<void> init() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}

    player.sequenceStateStream.listen((state) {
      final src = state.currentSource;
      Song? song;
      final tag = src?.tag;
      if (tag is MediaItem) {
        song = LibraryStore.instance.songById(int.tryParse(tag.id) ?? -1);
      }
      if (song?.id != current?.id) {
        current = song;
        notifyListeners();
        _maybeRecord();
      }
    });
    player.playingStream.listen((_) {
      _maybeRecord();
      notifyListeners();
    });
    player.shuffleModeEnabledStream.listen((_) => notifyListeners());
    player.loopModeStream.listen((_) => notifyListeners());
    player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace st) {
      debugPrint('再生エラー: $e');
    });
  }

  /// 曲が変わって再生が始まったら、再生回数と「最近再生した」を記録
  void _maybeRecord() {
    final s = current;
    if (s == null || !player.playing) return;
    if (_lastRecordedId == s.id) return;
    _lastRecordedId = s.id;
    UserData.instance.recordPlay(s.id);
  }

  AudioSource _source(Song s) => AudioSource.uri(
        s.uri,
        tag: MediaItem(
          id: '${s.id}',
          title: s.title,
          artist: s.artist,
          album: s.album,
          duration: s.duration,
          artUri: s.uri,
          extras: const {'loadThumbnailUri': 'true'},
        ),
      );

  Song? _songOf(IndexedAudioSource src) {
    final tag = src.tag;
    if (tag is MediaItem) {
      return LibraryStore.instance.songById(int.tryParse(tag.id) ?? -1);
    }
    return null;
  }

  /// 曲のリストを再生（index の曲から。shuffle なら順番をシャッフル）
  Future<void> playSongs(List<Song> songs,
      {int index = 0, bool shuffle = false}) async {
    if (songs.isEmpty) return;
    _lastRecordedId = null;
    final start =
        shuffle ? (DateTime.now().microsecondsSinceEpoch % songs.length) : index;
    try {
      await player.setShuffleModeEnabled(false);
      await player.setAudioSources(songs.map(_source).toList(),
          initialIndex: start, initialPosition: Duration.zero);
      if (shuffle) {
        await player.shuffle();
        await player.setShuffleModeEnabled(true);
      }
      unawaited(player.play());
      unawaited(_applySavedEq());
    } catch (e) {
      debugPrint('再生できませんでした: $e');
    }
  }

  Future<void> togglePlay() async {
    if (player.playing) {
      await player.pause();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero, index: player.effectiveIndices.first);
      }
      unawaited(player.play());
    }
  }

  Future<void> next() => player.seekToNext();

  /// 3秒以上再生していたら曲の頭へ、そうでなければ前の曲へ
  Future<void> previous() async {
    if (player.position > const Duration(seconds: 3) || !player.hasPrevious) {
      await player.seek(Duration.zero);
    } else {
      await player.seekToPrevious();
    }
  }

  Future<void> toggleShuffle() async {
    final enable = !player.shuffleModeEnabled;
    if (enable) await player.shuffle();
    await player.setShuffleModeEnabled(enable);
  }

  Future<void> cycleRepeat() async {
    final next = switch (player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await player.setLoopMode(next);
  }

  /// 再生順（シャッフル中ならシャッフル後の順）での現在位置以降の曲
  List<({int index, Song song})> upNext() {
    final seq = player.sequence;
    if (seq.isEmpty) return [];
    final order = player.shuffleModeEnabled
        ? player.effectiveIndices
        : List<int>.generate(seq.length, (i) => i);
    final cur = player.currentIndex ?? 0;
    final pos = order.indexOf(cur);
    final result = <({int index, Song song})>[];
    for (var i = pos + 1; i < order.length; i++) {
      final s = _songOf(seq[order[i]]);
      if (s != null) result.add((index: order[i], song: s));
    }
    return result;
  }

  /// 次に再生
  Future<void> playNext(List<Song> songs) async {
    if (player.sequence.isEmpty) {
      await playSongs(songs);
      return;
    }
    final at = (player.currentIndex ?? -1) + 1;
    await player.insertAudioSources(at, songs.map(_source).toList());
    notifyListeners();
  }

  /// 後で再生（キューの最後へ）
  Future<void> addToQueue(List<Song> songs) async {
    if (player.sequence.isEmpty) {
      await playSongs(songs);
      return;
    }
    await player.addAudioSources(songs.map(_source).toList());
    notifyListeners();
  }

  Future<void> removeFromQueue(int sequenceIndex) async {
    await player.removeAudioSourceAt(sequenceIndex);
    notifyListeners();
  }

  Future<void> jumpTo(int sequenceIndex) async {
    await player.seek(Duration.zero, index: sequenceIndex);
    if (!player.playing) unawaited(player.play());
  }

  // ---------- イコライザー ----------

  Future<AndroidEqualizerParameters?> eqParameters() async {
    try {
      return await equalizer.parameters.timeout(const Duration(seconds: 4));
    } catch (_) {
      return null;
    }
  }

  Future<void> _applySavedEq() async {
    if (_eqApplied) return;
    final data = UserData.instance;
    final params = await eqParameters();
    if (params == null) return;
    _eqApplied = true;
    try {
      await equalizer.setEnabled(data.eqEnabled);
      for (var i = 0; i < params.bands.length && i < data.eqGains.length; i++) {
        await params.bands[i].setGain(data.eqGains[i]
            .clamp(params.minDecibels, params.maxDecibels)
            .toDouble());
      }
    } catch (e) {
      debugPrint('イコライザーを適用できませんでした: $e');
    }
  }
}
