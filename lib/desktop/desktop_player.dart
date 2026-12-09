import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:smtc_windows/smtc_windows.dart';

import '../library_store.dart';
import '../models.dart' show Song;

enum DeskRepeat { off, all, one }

/// イコライザーの10バンド（iTunes と同じ周波数）
const eqFrequencies = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

/// イコライザーのプリセット（dB）
const Map<String, List<double>> deskEqPresets = {
  'フラット': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  // 安いイヤホン（100均の Bluetooth など）向け：低音のスカスカを補い、3〜8kHz の刺さりを抑える
  '格安イヤホン補正': [2.5, 3.5, 3, 1, 0, 0, -0.5, -2.5, -1.5, 0.5],
  'アコースティック': [5, 5, 4, 1, 2, 2, 3.5, 4, 3.5, 2],
  'クラシック': [4.8, 3.8, 3, 2.5, -1.5, -1.5, 0, 2.2, 3.2, 3.8],
  'ダンス': [4, 6.5, 5, 0, 2, 3.5, 5, 4.5, 3.5, 0],
  'エレクトロニック': [4.3, 3.8, 1.2, 0, -2, 2.2, 0.9, 1.2, 4.3, 4.8],
  'ヒップホップ': [5, 4.3, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3],
  'ジャズ': [4, 3, 1.5, 2.2, -1.5, -1.5, 0, 1.5, 3, 3.8],
  'ポップ': [-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5],
  'ロック': [5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5],
  'ボーカル': [-1.5, -2.5, -2.5, 1.5, 3.5, 3.5, 3, 1.5, 0, -1.5],
  '低音強調': [5.5, 4.3, 3.4, 2.4, 1.2, 0, 0, 0, 0, 0],
  '高音強調': [0, 0, 0, 0, 0, 1.2, 2.4, 3.4, 4.3, 5.5],
  'ラウドネス': [6, 4, 0, 0, -2, 0, -1, -5, 5, 1],
  '小音量向け': [4.5, 3.5, 2.5, 1.5, 0.5, 0, 0, 1, 2.5, 3.5],
};

/// プリセットごとのプリアンプ（音割れ防止）。書いていないものは 0dB
const Map<String, double> deskEqPresetPreamp = {
  '格安イヤホン補正': -4,
};

/// Windows 版の再生係（中身は mpv。ギャップレス再生に強い）。
///
/// 数万曲のリストでも軽いように、プレーヤーには「今の曲の前後」だけを渡し、
/// 残りが少なくなったら続きを足していく。
class DesktopPlayer extends ChangeNotifier {
  DesktopPlayer._();
  static final DesktopPlayer instance = DesktopPlayer._();

  late final Player _mpv;
  SMTCWindows? _smtc;

  /// 再生を始めた時のリスト（シャッフルを外した時に戻す順番）
  List<Song> _source = [];

  /// 再生順（シャッフル中ならシャッフル後）
  List<Song> _order = [];

  /// 次にプレーヤーへ渡す _order の位置
  int _nextFeed = 0;

  /// プレーヤーに渡し済みの曲（プレーヤーの再生リストと同じ並び）
  List<Song> _loaded = [];
  int _index = -1;

  Song? current;
  bool playing = false;
  bool shuffle = false;
  DeskRepeat repeat = DeskRepeat.off;
  Duration duration = Duration.zero;
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);
  double volume = 70;
  int? _recordedId;
  bool _feeding = false;

  Future<void> init() async {
    _mpv = Player(configuration: const PlayerConfiguration(title: 'barefoot'));
    final native = _mpv.platform;
    if (native is NativePlayer) {
      // 曲と曲の間を途切れさせない
      await native.setProperty('gapless-audio', 'yes');
      await native.setProperty('prefetch-playlist', 'yes');
    }
    volume = UserData.instance.desktopVolume;
    await _mpv.setVolume(volume);
    await applyEq();

    _mpv.stream.playlist.listen(_onPlaylist);
    _mpv.stream.playing.listen((p) {
      playing = p;
      _recordIfNeeded();
      _smtcStatus();
      notifyListeners();
    });
    _mpv.stream.position.listen((p) {
      position.value = p;
      _recordIfNeeded();
    });
    _mpv.stream.duration.listen((d) {
      duration = d;
      _smtcTimeline();
      notifyListeners();
    });

    // Windows のメディアキー・音量パネル（SMTC）
    try {
      await SMTCWindows.initialize();
      _smtc = SMTCWindows(
        config: const SMTCConfig(
          playEnabled: true,
          pauseEnabled: true,
          stopEnabled: true,
          nextEnabled: true,
          prevEnabled: true,
          fastForwardEnabled: false,
          rewindEnabled: false,
        ),
      );
      _smtc!.buttonPressStream.listen((b) {
        switch (b) {
          case PressedButton.play:
            play();
          case PressedButton.pause:
            pause();
          case PressedButton.next:
            next();
          case PressedButton.previous:
            previous();
          case PressedButton.stop:
            pause();
          default:
            break;
        }
      });
    } catch (e) {
      debugPrint('SMTC を使えませんでした: $e');
      _smtc = null;
    }
  }

  /// mpv には Windows のパスをそのまま渡す
  /// （file:/// の形にすると日本語が %E3%… になり、開けずに次の曲へ飛んでしまう）
  Media _media(Song s) => Media(s.path, extras: {'id': s.id});

  void _onPlaylist(Playlist p) {
    final store = LibraryStore.instance;
    _loaded = [
      for (final m in p.medias)
        store.songById((m.extras?['id'] as int?) ?? -1) ?? _placeholder,
    ];
    _index = p.index;
    final song = (_index >= 0 && _index < _loaded.length) ? _loaded[_index] : null;
    final changed = song?.id != current?.id;
    current = identical(song, _placeholder) ? null : song;
    if (changed) {
      _recordedId = null;
      _recordIfNeeded();
      _smtcMetadata();
      _watchSkips();
    }
    unawaited(_refill());
    notifyListeners();
  }

  static final Song _placeholder = Song.fromMap(const {'id': -1, 'title': ''});

  /// 再生回数は「ちゃんと聴いた」時だけ数える：
  /// 30秒、または曲の半分（短い曲）まで再生したら1回
  void _recordIfNeeded() {
    final s = current;
    if (s == null || !playing || _recordedId == s.id) return;
    final len = duration > Duration.zero ? duration : s.duration;
    var need = const Duration(seconds: 30);
    if (len > Duration.zero && len ~/ 2 < need) need = len ~/ 2;
    if (position.value < need) return;
    _recordedId = s.id;
    UserData.instance.recordPlay(s.id);
  }

  /// 残りが少なくなったら続きを渡す。古い曲が溜まりすぎたら捨てる
  Future<void> _refill({bool force = false}) async {
    if (_feeding) return;
    _feeding = true;
    try {
      final remaining = _loaded.length - _index - 1;
      if (force || remaining <= 20) {
        var added = 0;
        while (added < 100) {
          if (_nextFeed >= _order.length) {
            if (repeat == DeskRepeat.all && _order.isNotEmpty) {
              _nextFeed = 0; // 最後まで行ったら頭から
            } else {
              break;
            }
          }
          await _mpv.add(_media(_order[_nextFeed]));
          _nextFeed++;
          added++;
          if (repeat == DeskRepeat.all && _order.length <= added) break;
        }
      }
      // 再生済みが溜まりすぎたら前から捨てる
      if (_index > 300) {
        for (var i = 0; i < 200; i++) {
          await _mpv.remove(0);
        }
      }
    } catch (e) {
      debugPrint('キューの追加に失敗: $e');
    } finally {
      _feeding = false;
    }
  }

  // ---------- 再生 ----------

  /// リストを index の曲から再生
  Future<void> playSongs(List<Song> songs,
      {int index = 0, bool? shuffle}) async {
    if (songs.isEmpty) return;
    _userSkip = DateTime.now();
    if (shuffle != null) this.shuffle = shuffle;
    _source = List.of(songs);
    final start = index.clamp(0, songs.length - 1);
    int startInOrder;
    if (this.shuffle) {
      // ダブルクリックした曲を先頭に、残りをシャッフル
      final first = shuffle == true && index == 0
          ? songs[Random().nextInt(songs.length)]
          : songs[start];
      final rest = List.of(songs)..remove(first);
      rest.shuffle();
      _order = [first, ...rest];
      startInOrder = 0;
    } else {
      _order = _source;
      startInOrder = start;
    }
    // 「前の曲」で戻れるよう、少し前から渡す
    final from = max(0, startInOrder - 20);
    final to = min(_order.length, startInOrder + 100);
    _nextFeed = to;
    _recordedId = null;
    await _mpv.open(
      Playlist([for (final s in _order.sublist(from, to)) _media(s)],
          index: startInOrder - from),
      play: true,
    );
    await _mpv.setPlaylistMode(
        repeat == DeskRepeat.one ? PlaylistMode.single : PlaylistMode.none);
    notifyListeners();
  }

  Future<void> playOrPause() async {
    if (current == null) {
      final all = LibraryStore.instance.songs;
      if (all.isNotEmpty) await playSongs(all, shuffle: true);
      return;
    }
    await _mpv.playOrPause();
  }

  Future<void> play() async {
    if (current == null) return playOrPause();
    await _mpv.play();
  }

  Future<void> pause() => _mpv.pause();

  Future<void> next() async {
    _userSkip = DateTime.now();
    if (_index >= _loaded.length - 1) await _refill(force: true);
    await _mpv.next();
  }

  Future<void> previous() async {
    _userSkip = DateTime.now();
    if (position.value > const Duration(seconds: 3) || _index <= 0) {
      await seek(Duration.zero);
    } else {
      await _mpv.previous();
    }
  }

  Future<void> seek(Duration d) async {
    await _mpv.seek(d);
    _smtcTimeline();
  }

  Future<void> seekBy(Duration delta) async {
    var p = position.value + delta;
    if (p < Duration.zero) p = Duration.zero;
    if (duration > Duration.zero && p > duration) {
      p = duration - const Duration(milliseconds: 500);
    }
    await seek(p);
  }

  Future<void> setVolume(double v) async {
    volume = v.clamp(0, 100).toDouble();
    await _mpv.setVolume(volume);
    UserData.instance.setDesktopVolume(volume);
    notifyListeners();
  }

  Future<void> setShuffle(bool on) async {
    shuffle = on;
    final c = current;
    if (c != null && _source.isNotEmpty) {
      if (on) {
        final rest = List.of(_source)..remove(c);
        rest.shuffle();
        _order = [c, ...rest];
        _nextFeed = 1;
      } else {
        _order = _source;
        _nextFeed = _order.indexWhere((s) => s.id == c.id) + 1;
      }
      await _dropAfterCurrent();
      await _refill(force: true);
    }
    notifyListeners();
  }

  Future<void> cycleRepeat() async {
    repeat = DeskRepeat.values[(repeat.index + 1) % DeskRepeat.values.length];
    await _mpv.setPlaylistMode(
        repeat == DeskRepeat.one ? PlaylistMode.single : PlaylistMode.none);
    await _refill(force: repeat == DeskRepeat.all);
    notifyListeners();
  }

  /// プレーヤーに渡した「今の曲より後ろ」を取り除く
  Future<void> _dropAfterCurrent() async {
    for (var i = _loaded.length - 1; i > _index; i--) {
      await _mpv.remove(i);
    }
  }

  // ---------- キュー ----------

  /// 次に再生される曲（プレーヤーに渡し済み＋これから渡す分）
  List<Song> upNext({int limit = 200}) {
    final result = <Song>[];
    for (var i = _index + 1; i < _loaded.length && result.length < limit; i++) {
      if (!identical(_loaded[i], _placeholder)) result.add(_loaded[i]);
    }
    for (var i = _nextFeed; i < _order.length && result.length < limit; i++) {
      result.add(_order[i]);
    }
    return result;
  }

  /// キューの k 番目（upNext の並び）へ飛ぶ
  Future<void> jumpToUpNext(int k) async {
    _userSkip = DateTime.now();
    final loadedAfter = _loaded.length - _index - 1;
    if (k < loadedAfter) {
      await _mpv.jump(_index + 1 + k);
    } else {
      _nextFeed += k - loadedAfter;
      await _dropAfterCurrent();
      await _refill(force: true);
      await _mpv.jump(_index + 1);
    }
  }

  /// 次に再生
  Future<void> playNext(List<Song> songs) async {
    if (current == null) return playSongs(songs, shuffle: false);
    final base = _loaded.length;
    final at = _index + 1;
    for (var i = 0; i < songs.length; i++) {
      await _mpv.add(_media(songs[i]));
      // 末尾に足した曲を「今の曲のすぐ後ろ」へ動かす
      await _mpv.move(base + i, at + i);
    }
  }

  /// 後で再生（キューの最後へ）
  Future<void> addToQueue(List<Song> songs) async {
    if (current == null) return playSongs(songs, shuffle: false);
    final allFed = _nextFeed >= _order.length;
    _order = [..._order, ...songs];
    if (allFed) await _refill(force: true);
    notifyListeners();
  }

  Future<void> removeUpNext(int k) async {
    final loadedAfter = _loaded.length - _index - 1;
    if (k < loadedAfter) {
      await _mpv.remove(_index + 1 + k);
    } else {
      final i = _nextFeed + (k - loadedAfter);
      if (i < _order.length) _order = List.of(_order)..removeAt(i);
      notifyListeners();
    }
  }

  /// 削除した曲をキューから外す
  Future<void> removeDeleted(Set<int> ids) async {
    _source = _source.where((s) => !ids.contains(s.id)).toList();
    final before = _order.sublist(0, _nextFeed.clamp(0, _order.length));
    final after = _order.sublist(_nextFeed.clamp(0, _order.length));
    _order = [...before, ...after.where((s) => !ids.contains(s.id))];
    for (var i = _loaded.length - 1; i >= 0; i--) {
      if (ids.contains(_loaded[i].id)) {
        if (i == _index) await _mpv.stop();
        await _mpv.remove(i);
      }
    }
    notifyListeners();
  }

  // ---------- 長押しの早送り ----------
  Timer? _scanTimer;
  DateTime? _scanStart;
  final ValueNotifier<int> scanSpeed = ValueNotifier(0);

  void startScan({required bool forward}) {
    stopScan();
    _scanStart = DateTime.now();
    _scanTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final held = DateTime.now().difference(_scanStart!).inMilliseconds;
      final step = held < 2000 ? 2 : (held < 5000 ? 5 : 15);
      scanSpeed.value = forward ? step * 4 : -step * 4;
      seekBy(Duration(seconds: forward ? step : -step));
    });
  }

  void stopScan() {
    _scanTimer?.cancel();
    _scanTimer = null;
    scanSpeed.value = 0;
  }

  // ---------- イコライザー ----------

  /// 音の加工（クロスフィード＋イコライザー）を mpv に設定する。
  ///
  /// mpv は全部入りの版（shinchiro 版）に差し替えてある前提。
  /// 形式の変換は念のため mpv 自身の format フィルターで先に済ませる。
  /// プリアンプは mpv の volume-gain で行う。
  Future<void> applyEq() async {
    final native = _mpv.platform;
    if (native is! NativePlayer) return;
    final d = UserData.instance;
    try {
      final filters = <String>[
        // クロスフィード：左右の音を少し混ぜて、スピーカーで聴くような自然な広がりに
        ...switch (d.deskCrossfeed) {
          1 => ['bs2b=profile=cmoy'], // 控えめ（700Hz・6dB）
          2 => ['bs2b=profile=default'], // 標準（700Hz・4.5dB）
          3 => ['bs2b=profile=jmeier'], // 強め（650Hz・9.5dB）
          _ => <String>[],
        },
        if (d.deskEqEnabled)
          for (var i = 0; i < eqFrequencies.length; i++)
            if (d.deskEqGains[i] != 0)
              'equalizer=f=${eqFrequencies[i]}:t=o:w=1:g=${d.deskEqGains[i].toStringAsFixed(1)}',
      ];
      final af = filters.isEmpty
          ? ''
          : 'format=format=floatp,lavfi=[${filters.join(',')}]';
      await native.setProperty('af', af);
    } catch (e) {
      debugPrint('音の加工を設定できませんでした: $e');
    }
    try {
      await native.setProperty('volume-gain',
          d.deskEqEnabled ? d.deskEqPreamp.toStringAsFixed(1) : '0');
    } catch (_) {
      // 古い mpv には volume-gain が無い。その時はプリアンプなし
    }
  }

  // ---------- 開けない曲が続いた時の安全装置 ----------
  // 曲が次々に一瞬で飛ぶ（＝開けずに次へ進んでいる）時は、イコライザーを止めて
  // 飛ばし始めた曲から再生し直す。
  DateTime _lastChange = DateTime.now();
  DateTime _userSkip = DateTime.fromMillisecondsSinceEpoch(0);
  int _quickSkips = 0;
  int _firstQuickIndex = -1;

  /// イコライザーを自動で止めた時の知らせ（画面に出す）
  final ValueNotifier<String?> warning = ValueNotifier(null);

  void _watchSkips() {
    final now = DateTime.now();
    final quick = now.difference(_lastChange) < const Duration(milliseconds: 1500);
    final byUser = now.difference(_userSkip) < const Duration(milliseconds: 1500);
    _lastChange = now;
    if (!quick || byUser || !playing) {
      _quickSkips = 0;
      _firstQuickIndex = _index; // この曲から飛び始めたかもしれない
      return;
    }
    _quickSkips++;
    if (_quickSkips < 3) return;
    _quickSkips = 0;
    final back = _firstQuickIndex;
    final d = UserData.instance;
    if (d.deskEqEnabled || d.deskCrossfeed > 0) {
      d.saveDeskEq(enabled: false);
      d.setDeskCrossfeed(0);
      applyEq();
      warning.value = '曲を開けなかったため、イコライザーとクロスフィードをオフにしました';
      if (back >= 0) _mpv.jump(back);
    } else {
      _mpv.pause();
      warning.value = '曲を開けないファイルが続いたため、一時停止しました';
    }
  }

  // ---------- Windows のメディア表示（SMTC） ----------

  Future<void> _smtcMetadata() async {
    final smtc = _smtc;
    final s = current;
    if (smtc == null || s == null) return;
    try {
      String? thumb = UserData.instance.customCoverForSong(s) ??
          await ArtworkCache.forSong(s);
      await smtc.updateMetadata(MusicMetadata(
        title: s.title,
        artist: s.artist,
        album: s.album,
        albumArtist: s.displayAlbumArtist,
        thumbnail: thumb == null ? null : Uri.file(thumb).toString(),
      ));
      _smtcStatus();
      _smtcTimeline();
    } catch (e) {
      debugPrint('SMTC の更新に失敗: $e');
    }
  }

  void _smtcStatus() {
    final smtc = _smtc;
    if (smtc == null) return;
    smtc
        .setPlaybackStatus(playing ? PlaybackStatus.playing : PlaybackStatus.paused)
        .catchError((Object _) {});
  }

  void _smtcTimeline() {
    final smtc = _smtc;
    if (smtc == null || duration <= Duration.zero) return;
    smtc
        .updateTimeline(PlaybackTimeline(
          startTimeMs: 0,
          endTimeMs: duration.inMilliseconds,
          positionMs: position.value.inMilliseconds,
          minSeekTimeMs: 0,
          maxSeekTimeMs: duration.inMilliseconds,
        ))
        .catchError((Object _) {});
  }

  Future<void> disposePlayer() async {
    try {
      await _smtc?.dispose();
    } catch (_) {}
    await _mpv.dispose();
  }
}
