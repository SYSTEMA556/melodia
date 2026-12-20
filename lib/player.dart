import 'dart:async';
import 'dart:ui' show Color;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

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

  /// 通知・ロック画面・Bluetooth・Android Auto との窓口
  late final MelodiaAudioHandler handler;

  Song? current;
  int? _lastRecordedId;
  bool _eqApplied = false;

  Future<void> init({required Color notificationColor}) async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
    } catch (_) {}

    handler = await AudioService.init(
      builder: () => MelodiaAudioHandler(this),
      config: AudioServiceConfig(
        androidNotificationChannelId: 'com.systema556.melodia.channel.audio',
        androidNotificationChannelName: '音楽の再生',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        notificationColor: notificationColor,
        androidBrowsableRootExtras: const {
          // Android Auto でフォルダは一覧表示・曲も一覧表示
          'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT': 1,
          'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT': 1,
          'android.media.browse.SEARCH_SUPPORTED': true,
        },
      ),
    );

    player.sequenceStateStream.listen((state) {
      final src = state.currentSource;
      final song = src == null ? null : songOf(src);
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
    player.currentIndexStream.listen((_) => _refillIfNeeded());
    player.shuffleModeEnabledStream.listen((_) => notifyListeners());
    player.loopModeStream.listen((_) => notifyListeners());
    player.playbackEventStream.listen((_) {}, onError: (Object e, StackTrace st) {
      debugPrint('再生エラー: $e');
    });
  }

  /// 画面のスクリーンショット確認用：再生中の曲を決める
  @visibleForTesting
  void debugSetCurrent(Song? song) {
    current = song;
    notifyListeners();
  }

  /// 曲が変わって再生が始まったら、再生回数と「最近再生した」を記録
  void _maybeRecord() {
    final s = current;
    if (s == null || !player.playing) return;
    if (_lastRecordedId == s.id) return;
    _lastRecordedId = s.id;
    UserData.instance.recordPlay(s.id);
  }

  AudioSource _source(Song s) => AudioSource.uri(s.uri, tag: mediaItemOf(s));

  Song? songOf(IndexedAudioSource src) {
    final tag = src.tag;
    if (tag is MediaItem) {
      return LibraryStore.instance.songById(int.tryParse(tag.id) ?? -1);
    }
    return null;
  }

  /// 一度にプレーヤーへ渡す曲数。27000曲を一度に渡すと重くなるので、
  /// これより多いリストは少しずつ足していく
  static const _window = 300;
  static const _refillAt = 30;
  static const _refillCount = 200;

  /// まだプレーヤーに渡していない続きの曲
  List<Song> _pending = [];

  /// Queue mutations must be serialized: just_audio queue operations are async,
  /// and overlapping set/add/remove calls can otherwise target different queues.
  Future<void> _queueMutation = Future<void>.value();

  Future<T> _serializeQueueMutation<T>(Future<T> Function() action) {
    final previous = _queueMutation;
    final release = Completer<void>();
    _queueMutation = release.future;
    return () async {
      await previous;
      try {
        return await action();
      } finally {
        release.complete();
      }
    }();
  }


  /// 曲のリストを再生（index の曲から。shuffle なら順番をシャッフル）
  Future<void> playSongs(List<Song> songs,
      {int index = 0, bool shuffle = false}) =>
      _serializeQueueMutation(() async {
    if (songs.isEmpty) return;
    _lastRecordedId = null;
    try {
      await player.setShuffleModeEnabled(false);
      if (songs.length <= _window) {
        _pending = [];
        final start = shuffle
            ? (DateTime.now().microsecondsSinceEpoch % songs.length)
            : index;
        await player.setAudioSources(songs.map(_source).toList(),
            initialIndex: start, initialPosition: Duration.zero);
        if (shuffle) {
          await player.shuffle();
          await player.setShuffleModeEnabled(true);
        }
      } else {
        // 大きなリスト：シャッフルはここで並べ替えてしまい、先頭から少しずつ渡す
        final order = shuffle ? ([...songs]..shuffle()) : songs;
        final start = shuffle ? 0 : index.clamp(0, songs.length - 1);
        final before = order.sublist(
            (start - 20).clamp(0, order.length), start); // 「前の曲」用に少しだけ
        final end = (start + _window).clamp(0, order.length);
        final first = order.sublist(start, end);
        _pending = order.sublist(end);
        await player.setAudioSources(
            [...before, ...first].map(_source).toList(),
            initialIndex: before.length,
            initialPosition: Duration.zero);
      }
      unawaited(player.play());
      unawaited(_applySavedEq());
    } catch (e) {
      debugPrint('再生できませんでした: $e');
    }
  });

  /// 残りが少なくなったら続きを足す
  Future<void> _refillIfNeeded() => _serializeQueueMutation(() async {
    if (_pending.isEmpty) return;
    final cur = player.currentIndex ?? 0;
    if (player.sequence.length - cur > _refillAt) return;
    final take = _pending.take(_refillCount).toList();
    try {
      await player.addAudioSources(take.map(_source).toList());
      _pending = _pending.sublist(take.length);
    } catch (e) {
      // Keep the unsubmitted songs so a later refill can retry them.
      debugPrint('キューの補充に失敗しました: $e');
    }
  });

  /// 削除した曲をキューから外す（再生中の曲なら次へ）
  Future<void> removeDeleted(Set<int> ids) =>
      _serializeQueueMutation(() async {
    _pending = _pending.where((s) => !ids.contains(s.id)).toList();
    final seq = player.sequence;
    for (var i = seq.length - 1; i >= 0; i--) {
      final s = songOf(seq[i]);
      if (s != null && ids.contains(s.id)) {
        try {
          await player.removeAudioSourceAt(i);
        } catch (_) {}
      }
    }
    if (player.sequence.isEmpty) {
      await player.stop();
      current = null;
    }
    notifyListeners();
  });

  // ---------- 長押しの早送り・巻き戻し ----------

  Timer? _scanTimer;
  DateTime? _scanStart;
  bool _scanWasPlaying = false;

  /// 今の早送りの倍率（表示用。0 なら早送りしていない、マイナスは巻き戻し）
  final ValueNotifier<int> scanSpeed = ValueNotifier(0);

  /// 押している時間で速くなる：0〜2秒 約8倍 / 2〜5秒 約20倍 / 5秒〜 約60倍
  void startScan({required bool forward}) {
    stopScan();
    _scanStart = DateTime.now();
    _scanWasPlaying = player.playing;
    _scanTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final held = DateTime.now().difference(_scanStart!).inMilliseconds;
      final stepSec = held < 2000 ? 2 : (held < 5000 ? 5 : 15);
      scanSpeed.value = forward ? stepSec * 4 : -stepSec * 4;
      final dur = player.duration ?? current?.duration ?? Duration.zero;
      var next = player.position + Duration(seconds: forward ? stepSec : -stepSec);
      if (next < Duration.zero) next = Duration.zero;
      if (dur > Duration.zero && next >= dur) {
        next = dur - const Duration(milliseconds: 500);
      }
      player.seek(next);
    });
  }

  void stopScan() {
    _scanTimer?.cancel();
    _scanTimer = null;
    if (scanSpeed.value != 0) {
      scanSpeed.value = 0;
      if (_scanWasPlaying && !player.playing) unawaited(player.play());
    }
  }

  Future<void> togglePlay() async {
    if (player.playing) {
      await player.pause();
    } else {
      await resume();
    }
  }

  /// 再生を再開。キューが空なら「最近再生した曲」か全曲シャッフルから始める
  Future<void> resume() async {
    if (player.sequence.isEmpty) {
      await LibraryStore.instance.ensureLoaded();
      final store = LibraryStore.instance;
      final recent = UserData.instance.recent
          .map(store.songById)
          .whereType<Song>()
          .toList();
      if (recent.isNotEmpty) {
        await playSongs(recent);
      } else {
        await playSongs(store.songs, shuffle: true);
      }
      return;
    }
    if (player.processingState == ProcessingState.completed) {
      await player.seek(Duration.zero, index: player.effectiveIndices.first);
    }
    unawaited(player.play());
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

  Future<void> toggleShuffle() => setShuffle(!player.shuffleModeEnabled);

  Future<void> setShuffle(bool enable) async {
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
      final s = songOf(seq[order[i]]);
      if (s != null) result.add((index: order[i], song: s));
    }
    return result;
  }

  /// 次に再生
  Future<void> playNext(List<Song> songs) =>
      _serializeQueueMutation(() async {
    if (player.sequence.isEmpty) {
      _lastRecordedId = null;
      _pending = [];
      await player.setAudioSources(songs.map(_source).toList(),
          initialPosition: Duration.zero);
      unawaited(player.play());
      unawaited(_applySavedEq());
      return;
    }
    final at = (player.currentIndex ?? -1) + 1;
    await player.insertAudioSources(at, songs.map(_source).toList());
    notifyListeners();
  });

  /// 後で再生（キューの最後へ）
  Future<void> addToQueue(List<Song> songs) =>
      _serializeQueueMutation(() async {
    if (player.sequence.isEmpty) {
      _lastRecordedId = null;
      _pending = [];
      await player.setAudioSources(songs.map(_source).toList(),
          initialPosition: Duration.zero);
      unawaited(player.play());
      unawaited(_applySavedEq());
      return;
    }
    if (_pending.isNotEmpty) {
      // The deferred tail is logically already at the end of the queue.
      _pending = [..._pending, ...songs];
      notifyListeners();
      return;
    }
    await player.addAudioSources(songs.map(_source).toList());
    notifyListeners();
  });

  Future<void> removeFromQueue(int sequenceIndex) =>
      _serializeQueueMutation(() async {
    await player.removeAudioSourceAt(sequenceIndex);
    notifyListeners();
  });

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

/// 曲 → 通知や車の画面に出す情報
MediaItem mediaItemOf(Song s, {String? id}) {
  // 自分で設定したアルバム画像があればそれを使う
  final custom = UserData.instance.customCoverForSong(s);
  return MediaItem(
    id: id ?? '${s.id}',
    title: s.title,
    artist: s.artist,
    album: s.album,
    genre: s.genre.isEmpty ? null : s.genre,
    duration: s.duration,
    artUri: custom != null ? Uri.file(custom) : s.uri,
    playable: true,
    // それ以外は、ジャケットを音楽ファイルから端末に読み出してもらう
    extras: custom != null ? null : const {'loadThumbnailUri': 'true'},
  );
}

// ============================================================
// 通知・ロック画面・Bluetooth・Android Auto からの操作を受ける係
// ============================================================

class MelodiaAudioHandler extends BaseAudioHandler with SeekHandler {
  final PlayerController pc;
  AudioPlayer get _player => pc.player;

  MelodiaAudioHandler(this.pc) {
    _player.playbackEventStream.listen((_) => _broadcast(),
        onError: (Object e, StackTrace st) => _broadcast());
    _player.playingStream.listen((_) => _broadcast());
    _player.shuffleModeEnabledStream.listen((_) => _broadcast());
    _player.loopModeStream.listen((_) => _broadcast());
    _player.sequenceStateStream.listen((state) {
      queue.add([
        for (final src in state.sequence)
          if (src.tag is MediaItem) src.tag as MediaItem,
      ]);
      final tag = state.currentSource?.tag;
      if (tag is MediaItem) mediaItem.add(tag);
      _broadcast();
    });
    // アルバム画像を設定したら、再生中の曲の画像（通知・車）も差し替える
    UserData.instance.coverVersion.addListener(() {
      final s = pc.current;
      final item = mediaItem.value;
      if (s != null && item != null) {
        mediaItem.add(mediaItemOf(s, id: item.id).copyWith(duration: item.duration));
      }
    });
    // 再生時間が後から分かったら反映する
    _player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (item != null && d != null && item.duration != d) {
        mediaItem.add(item.copyWith(duration: d));
      }
    });
  }

  void _broadcast() {
    final playing = _player.playing;
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.setShuffleMode,
        MediaAction.setRepeatMode,
        MediaAction.skipToQueueItem,
        MediaAction.playFromMediaId,
        MediaAction.playFromSearch,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (_player.processingState) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _player.currentIndex,
      shuffleMode: _player.shuffleModeEnabled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
      repeatMode: switch (_player.loopMode) {
        LoopMode.off => AudioServiceRepeatMode.none,
        LoopMode.one => AudioServiceRepeatMode.one,
        LoopMode.all => AudioServiceRepeatMode.all,
      },
    ));
  }

  // ----- 基本操作 -----
  @override
  Future<void> play() => pc.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.pause();
    await _player.seek(Duration.zero);
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => pc.next();

  @override
  Future<void> skipToPrevious() => pc.previous();

  @override
  Future<void> skipToQueueItem(int index) => pc.jumpTo(index);

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      pc.setShuffle(shuffleMode != AudioServiceShuffleMode.none);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      _player.setLoopMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => LoopMode.off,
        AudioServiceRepeatMode.one => LoopMode.one,
        AudioServiceRepeatMode.all || AudioServiceRepeatMode.group =>
          LoopMode.all,
      });

  // ----- Android Auto のメニュー -----
  //
  // ID のつけ方
  //   フォルダ : "tab:library" "list:recent" "album:12" "artist:名前" "playlist:ID" など
  //   曲       : "play|<どのリストか>|<曲ID>"  （押すとそのリストを順に再生）
  //   特別     : "shuffle-all"

  static const _tabLibrary = 'tab:library';
  static const _tabPlaylists = 'tab:playlists';
  static const _tabAlbums = 'tab:albums';
  static const _tabArtists = 'tab:artists';

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId,
      [Map<String, dynamic>? options]) async {
    final store = LibraryStore.instance;
    await store.ensureLoaded();
    final data = UserData.instance;

    MediaItem folder(String id, String title, {String? subtitle}) =>
        MediaItem(id: id, title: title, artist: subtitle, playable: false);

    switch (parentMediaId) {
      case AudioService.browsableRootId:
        // ルートの子は車の画面でタブになる（4つまで）
        return [
          folder(_tabLibrary, 'ライブラリ'),
          folder(_tabPlaylists, 'プレイリスト'),
          folder(_tabAlbums, 'アルバム'),
          folder(_tabArtists, 'アーティスト'),
        ];
      case AudioService.recentRootId:
        // 車に乗った時の「続きから再生」用
        final last = data.recent.map(store.songById).whereType<Song>();
        return [
          for (final s in last.take(1)) mediaItemOf(s, id: 'play|recent|${s.id}')
        ];
      case _tabLibrary:
        return [
          MediaItem(
              id: 'shuffle-all',
              title: 'すべての曲をシャッフル',
              artist: '${store.songs.length}曲',
              playable: true),
          folder('list:recent', '最近再生した曲'),
          folder('list:favorites', 'お気に入り'),
          folder('list:most', 'よく聴く曲'),
          folder('list:songs', 'すべての曲'),
          if (store.genres.isNotEmpty) folder('list:genres', 'ジャンル'),
        ];
      case _tabPlaylists:
        return [
          for (final p in data.playlists)
            folder('playlist:${p.id}', p.name,
                subtitle: '${p.songIds.length}曲'),
        ];
      case _tabAlbums:
        return [
          for (final a in store.albums)
            folder('album:${a.id}', a.title, subtitle: a.artist),
        ];
      case _tabArtists:
        return [
          for (final a in store.artists)
            folder('artist:${a.name}', a.name,
                subtitle: '${a.songs.length}曲'),
        ];
      case 'list:genres':
        final names = store.genres.keys.toList()..sort();
        return [
          for (final g in names)
            folder('genre:$g', g, subtitle: '${store.genres[g]!.length}曲'),
        ];
    }

    final songs = _songsFor(parentMediaId);
    // 曲数が多すぎると車の画面が重くなるので上限を設ける
    return [
      for (final s in songs.take(500))
        mediaItemOf(s, id: 'play|$parentMediaId|${s.id}'),
    ];
  }

  /// フォルダID → 曲の一覧
  List<Song> _songsFor(String listId) {
    final store = LibraryStore.instance;
    final data = UserData.instance;
    List<Song> ids(Iterable<int> list) =>
        list.map(store.songById).whereType<Song>().toList();

    if (listId == 'recent' || listId == 'list:recent') return ids(data.recent);
    if (listId == 'list:favorites') {
      return store.songs.where((s) => data.isFavorite(s.id)).toList();
    }
    if (listId == 'list:most') return ids(data.mostPlayed);
    if (listId == 'list:songs') return store.songs;
    if (listId.startsWith('album:')) {
      return store.albumById(int.tryParse(listId.substring(6)) ?? -1)?.songs ??
          [];
    }
    if (listId.startsWith('artist:')) {
      return store.artistNamed(listId.substring(7))?.songs ?? [];
    }
    if (listId.startsWith('genre:')) {
      return store.genres[listId.substring(6)] ?? [];
    }
    if (listId.startsWith('playlist:')) {
      final pid = listId.substring(9);
      for (final p in data.playlists) {
        if (p.id == pid) return ids(p.songIds);
      }
    }
    return [];
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    final parts = mediaId.split('|');
    final id = int.tryParse(parts.last);
    final s = id == null ? null : LibraryStore.instance.songById(id);
    return s == null ? null : mediaItemOf(s, id: mediaId);
  }

  @override
  Future<void> playFromMediaId(String mediaId,
      [Map<String, dynamic>? extras]) async {
    final store = LibraryStore.instance;
    await store.ensureLoaded();
    if (mediaId == 'shuffle-all') {
      await pc.playSongs(store.songs, shuffle: true);
      return;
    }
    if (mediaId.startsWith('play|')) {
      // "play|<リストID>|<曲ID>"  ※リストIDの中に | は入らない
      final last = mediaId.lastIndexOf('|');
      final listId = mediaId.substring(5, last);
      final songId = int.tryParse(mediaId.substring(last + 1));
      final songs = _songsFor(listId);
      final index = songs.indexWhere((s) => s.id == songId);
      if (index >= 0) {
        await pc.playSongs(songs, index: index);
        return;
      }
      final single = songId == null ? null : store.songById(songId);
      if (single != null) await pc.playSongs([single]);
      return;
    }
    // フォルダを直接「再生」された時はその中身を頭から
    final songs = _songsFor(mediaId);
    if (songs.isNotEmpty) await pc.playSongs(songs);
  }

  // ----- 音声検索（「OK Google、Melodia で〇〇を再生」） -----

  @override
  Future<List<MediaItem>> search(String query,
      [Map<String, dynamic>? extras]) async {
    await LibraryStore.instance.ensureLoaded();
    final songs = LibraryStore.instance.search(query);
    return [
      for (final s in songs.take(100))
        mediaItemOf(s, id: 'play|search:$query|${s.id}'),
    ];
  }

  @override
  Future<void> playFromSearch(String query,
      [Map<String, dynamic>? extras]) async {
    final store = LibraryStore.instance;
    await store.ensureLoaded();
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      await pc.playSongs(store.songs, shuffle: true);
      return;
    }
    // アーティスト名 → アルバム名 → 曲名 の順で探す
    for (final a in store.artists) {
      if (a.name.toLowerCase() == q) {
        await pc.playSongs(a.songs, shuffle: true);
        return;
      }
    }
    for (final a in store.albums) {
      if (a.title.toLowerCase() == q) {
        await pc.playSongs(a.songs);
        return;
      }
    }
    for (final p in UserData.instance.playlists) {
      if (p.name.toLowerCase() == q) {
        await pc.playSongs(
            p.songIds.map(store.songById).whereType<Song>().toList());
        return;
      }
    }
    final hits = store.search(query);
    if (hits.isNotEmpty) {
      await pc.playSongs(hits);
    } else {
      await pc.playSongs(store.songs, shuffle: true);
    }
  }

  @override
  Future<void> onTaskRemoved() async {
    // アプリを履歴から消した時、一時停止中なら終了する
    if (!_player.playing) await stop();
  }
}
