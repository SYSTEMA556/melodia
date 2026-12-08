import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'desktop/desktop_library.dart';
import 'models.dart';

/// Kotlin 側（MainActivity）との窓口
class NativeLibrary {
  static const _ch = MethodChannel('melodia/library');

  static bool get _desktop => Platform.isWindows;

  static Future<bool> hasAudioPermission() async => _desktop
      ? true
      : await _ch.invokeMethod<bool>('hasAudioPermission') ?? false;

  static Future<bool> requestAudioPermission() async =>
      await _ch.invokeMethod<bool>('requestAudioPermission') ?? false;

  /// MediaStore から取った生データ（キャッシュ保存用にそのまま返す）
  static Future<List<Map<String, dynamic>>> querySongsRaw() async {
    final list = await _ch.invokeMethod<List<dynamic>>('querySongs') ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<String?> artwork(
          {required int songId, required int albumId, int size = 512}) =>
      _desktop
          ? DesktopLibrary.artwork(songId: songId, albumId: albumId)
          : _ch.invokeMethod<String>('artwork',
              {'songId': songId, 'albumId': albumId, 'size': size});

  static Future<bool> hasAllFilesAccess() async => _desktop
      ? true
      : await _ch.invokeMethod<bool>('hasAllFilesAccess') ?? false;

  static Future<void> requestAllFilesAccess() =>
      _ch.invokeMethod('requestAllFilesAccess');

  /// 曲の startMs から lengthMs ぶんの低音の強さと BPM を求める（端末内で計算）
  static Future<Map<dynamic, dynamic>?> analyzeBeats(
          {required int songId, required int startMs, int lengthMs = 30000}) async =>
      _desktop
          ? null // BPM の分析は Android 版だけ
          : _ch.invokeMethod<Map<dynamic, dynamic>>('analyzeBeats',
              {'songId': songId, 'startMs': startMs, 'lengthMs': lengthMs});

  /// 端末から曲を削除（Android 11 以降はシステムの確認画面が出る）
  static Future<bool> deleteSongs(List<int> ids) async {
    if (_desktop) {
      // Windows はごみ箱へ移す
      final paths = [
        for (final id in ids) LibraryStore.instance.songById(id)?.path
      ].whereType<String>().toList();
      return DesktopLibrary.recycle(paths);
    }
    return await _ch.invokeMethod<bool>('deleteSongs', {'ids': ids}) ?? false;
  }

  static Future<void> clearArtworkCache() => _desktop
      ? DesktopLibrary.clearArtwork()
      : _ch.invokeMethod('clearArtworkCache');
}

/// ジャケット画像のパスをメモしておく（同じ画像を何度も取りに行かない）
class ArtworkCache {
  static final Map<String, Future<String?>> _cache = {};

  /// 端末から読み出したジャケット（自分で設定した画像は含まない）
  static Future<String?> forSong(Song s, {int size = 512}) =>
      _get(s.id, s.albumId, size);

  static Future<String?> forAlbum(Album a, {int size = 512}) =>
      _get(a.firstSong.id, a.id, size);

  static final Map<String, String?> _resolved = {};

  static String _key(int songId, int albumId, int size) =>
      albumId > 0 ? 'a$albumId-$size' : 's$songId-$size';

  /// すでに取得済みならすぐ返す（画面のちらつき防止）
  static String? peekSong(Song s, {int size = 512}) =>
      _resolved[_key(s.id, s.albumId, size)];

  static String? peekAlbum(Album a, {int size = 512}) =>
      _resolved[_key(a.firstSong.id, a.id, size)];

  static Future<String?> _get(int songId, int albumId, int size) {
    final key = _key(songId, albumId, size);
    return _cache.putIfAbsent(key, () async {
      String? path;
      try {
        path = await NativeLibrary.artwork(
            songId: songId, albumId: albumId, size: size);
      } catch (_) {
        path = null;
      }
      _resolved[key] = path;
      return path;
    });
  }

  static void clear() {
    _cache.clear();
    _resolved.clear();
  }
}

enum LibraryStatus { idle, loading, ready, noPermission, error }

/// 端末内の曲を読み込んで、アルバム・アーティスト・ジャンルに整理する
class LibraryStore extends ChangeNotifier {
  LibraryStore._();
  static final LibraryStore instance = LibraryStore._();

  LibraryStatus status = LibraryStatus.idle;
  String? errorMessage;
  List<Song> songs = [];
  List<Album> albums = [];
  List<Artist> artists = [];
  Map<String, List<Song>> genres = {};
  final Map<int, Song> _byId = {};
  final Map<int, Album> _albumById = {};

  Song? songById(int id) => _byId[id];
  Album? albumById(int id) => _albumById[id];
  Album? albumOf(Song s) => _albumById[s.albumId];

  Artist? artistNamed(String name) {
    for (final a in artists) {
      if (a.name == name) return a;
    }
    return null;
  }

  /// アプリ画面なしで起動した時（Android Auto など）は端末への問い合わせが
  /// 使えないので、前回保存したキャッシュから読み込む。そのとき true。
  bool fromCache = false;
  Completer<void>? _loading;

  /// 読み込み済みでなければ読み込む（Android Auto から呼ばれる）
  Future<void> ensureLoaded() async {
    if (status == LibraryStatus.ready) return;
    if (_loading != null) return _loading!.future;
    await load(askPermission: false);
  }

  Future<void> load({bool askPermission = true}) async {
    if (_loading != null) return _loading!.future;
    final completer = _loading = Completer<void>();
    status = LibraryStatus.loading;
    notifyListeners();
    try {
      if (Platform.isWindows) {
        await _loadDesktop();
        _loading = null;
        completer.complete();
        notifyListeners();
        return;
      }
      var ok = await NativeLibrary.hasAudioPermission();
      if (!ok && askPermission) {
        ok = await NativeLibrary.requestAudioPermission();
      }
      if (!ok) {
        status = LibraryStatus.noPermission;
      } else {
        final raw = await NativeLibrary.querySongsRaw();
        _build(raw.map(Song.fromMap).toList());
        fromCache = false;
        status = LibraryStatus.ready;
        unawaited(_saveCache(raw));
      }
    } on MissingPluginException {
      await _loadFromCache();
    } catch (e) {
      errorMessage = e.toString();
      status = LibraryStatus.error;
    }
    _loading = null;
    completer.complete();
    notifyListeners();
  }

  /// Windows：曲名の整え方を変えた時、ファイルを読み直さずに一覧を作り直す
  void refreshDesktopTitles() {
    if (!Platform.isWindows) return;
    _build(DesktopLibrary.rawFromIndex().map(Song.fromMap).toList());
    notifyListeners();
  }

  /// Windows：前回の索引ですぐ一覧を出し、その後フォルダを調べ直す
  Future<void> _loadDesktop() async {
    final cached = await DesktopLibrary.loadIndex();
    if (cached.isNotEmpty) {
      _build(cached.map(Song.fromMap).toList());
      status = LibraryStatus.ready;
      notifyListeners();
    }
    final raw = await DesktopLibrary.scan(UserData.instance.musicFolders);
    _build(raw.map(Song.fromMap).toList());
    fromCache = false;
    status = LibraryStatus.ready;
  }

  Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/library_cache.json');
  }

  Future<void> _saveCache(List<Map<String, dynamic>> raw) async {
    try {
      await (await _cacheFile()).writeAsString(jsonEncode(raw));
    } catch (_) {}
  }

  Future<void> _loadFromCache() async {
    try {
      final file = await _cacheFile();
      if (await file.exists()) {
        final list = jsonDecode(await file.readAsString()) as List;
        _build(list.map((e) => Song.fromMap(e as Map)).toList());
        fromCache = true;
        status = LibraryStatus.ready;
        return;
      }
    } catch (_) {}
    errorMessage = 'ライブラリを読み込めませんでした。一度アプリを開いてください。';
    status = LibraryStatus.error;
  }

  /// 画面のスクリーンショット確認用：見本の曲を入れる
  @visibleForTesting
  void debugSetSongs(List<Song> list) {
    _build(list);
    status = LibraryStatus.ready;
    notifyListeners();
  }

  Future<void> rescan() async {
    ArtworkCache.clear();
    await NativeLibrary.clearArtworkCache();
    await load();
  }

  /// 検索用に小文字にした「曲名 アーティスト アルバム」（27000曲でも速く探すため）
  List<String> _searchKeys = [];
  List<Album> _recentlyAdded = [];

  void _build(List<Song> list) {
    final keyed = [for (final s in list) (s.title.toLowerCase(), s)]
      ..sort((a, b) => a.$1.compareTo(b.$1));
    songs = [for (final k in keyed) k.$2];
    _searchKeys = [
      for (final s in songs)
        '${s.title}\u0000${s.artist}\u0000${s.album}'.toLowerCase()
    ];
    _byId
      ..clear()
      ..addEntries(songs.map((s) => MapEntry(s.id, s)));

    _albumById.clear();
    for (final s in songs) {
      _albumById
          .putIfAbsent(
              s.albumId,
              () => Album(
                  id: s.albumId, title: s.album, artist: s.displayAlbumArtist))
          .songs
          .add(s);
    }
    for (final a in _albumById.values) {
      a.songs.sort((x, y) {
        final d = x.disc.compareTo(y.disc);
        if (d != 0) return d;
        final t = x.track.compareTo(y.track);
        if (t != 0) return t;
        return _cmp(x.title, y.title);
      });
    }
    albums = _albumById.values.toList()
      ..sort((a, b) => _cmp(a.title, b.title));

    final artistMap = <String, Artist>{};
    for (final a in albums) {
      artistMap.putIfAbsent(a.artist, () => Artist(a.artist)).albums.add(a);
    }
    for (final s in songs) {
      artistMap
          .putIfAbsent(s.displayAlbumArtist, () => Artist(s.displayAlbumArtist))
          .songs
          .add(s);
    }
    artists = artistMap.values.toList()..sort((a, b) => _cmp(a.name, b.name));
    for (final ar in artists) {
      ar.albums.sort((a, b) => b.year.compareTo(a.year));
    }

    genres = {};
    for (final s in songs) {
      if (s.genre.isEmpty) continue;
      genres.putIfAbsent(s.genre, () => []).add(s);
    }

    _recentlyAdded = ([...albums]
          ..sort((a, b) => b.latestAdded.compareTo(a.latestAdded)))
        .take(20)
        .toList();

    // 端末から消えた曲の分析記録（BPM）を掃除
    UserData.instance.purgeAnalysis(_byId.keys.toSet());
  }

  /// 最近追加したアルバム
  List<Album> get recentlyAdded => _recentlyAdded;

  List<Song> search(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    final result = <Song>[];
    for (var i = 0; i < songs.length; i++) {
      if (_searchKeys[i].contains(query)) result.add(songs[i]);
    }
    return result;
  }

  /// 端末から曲を削除し、その曲の記録（BPM・再生回数・お気に入り・
  /// プレイリスト内の項目など）も一緒に消す。消せたら true。
  Future<bool> deleteSongs(List<Song> targets) async {
    if (targets.isEmpty) return false;
    final ids = targets.map((s) => s.id).toList();
    final ok = await NativeLibrary.deleteSongs(ids);
    if (!ok) return false;
    final gone = ids.toSet();
    final albumsBefore = {for (final s in targets) s.albumId: albumOf(s)};
    _build(songs.where((s) => !gone.contains(s.id)).toList());
    // 曲が1曲も残らなかったアルバムは、設定した画像も消す
    for (final entry in albumsBefore.entries) {
      final album = entry.value;
      if (album != null && !_albumById.containsKey(entry.key)) {
        await UserData.instance.removeCustomCover(album);
      }
    }
    UserData.instance.forgetSongs(gone);
    if (!Platform.isWindows) unawaited(_saveCache(_rawOf(songs)));
    notifyListeners();
    return true;
  }

  /// キャッシュ保存用に曲を元の形に戻す
  static List<Map<String, dynamic>> _rawOf(List<Song> list) => [
        for (final s in list)
          {
            'id': s.id,
            'title': s.title,
            'artist': s.artist,
            'album': s.album,
            'albumId': s.albumId,
            'duration': s.durationMs,
            'track': s.disc * 1000 + s.track,
            'year': s.year,
            'path': s.path,
            'dateAdded': s.dateAdded,
            'albumArtist': s.albumArtist,
            'genre': s.genre,
            'size': s.size,
            'bitrate': s.bitrate,
          }
      ];

  static int _cmp(String a, String b) =>
      a.toLowerCase().compareTo(b.toLowerCase());
}

/// お気に入り・再生回数・最近再生・プレイリスト・イコライザー設定を保存する
class UserData extends ChangeNotifier {
  UserData._();
  static final UserData instance = UserData._();

  late SharedPreferences _prefs;
  final Set<int> favorites = {};
  final Map<int, int> playCounts = {};
  final List<int> recent = [];
  final List<Playlist> playlists = [];

  /// ライブラリの並び順
  String librarySort = 'title';
  bool librarySortDesc = false;

  /// 自分で設定したアルバム画像（アルバムキー → 画像ファイル）
  final Map<String, String> customCovers = {};

  /// 画像を設定・解除するたびに増える（画像の表示を更新する合図）
  final ValueNotifier<int> coverVersion = ValueNotifier(0);

  /// 曲ごとの BPM（分析した曲だけ）
  final Map<int, double> bpms = {};
  Timer? _bpmSaveTimer;

  // ----- Windows 版の設定 -----
  /// 曲を探すフォルダ
  List<String> musicFolders = [];

  /// 音量 0〜100
  double desktopVolume = 70;

  /// 表の列の幅・表示する列
  Map<String, double> columnWidths = {};
  Set<String> hiddenColumns = {};

  /// 10バンドのイコライザー（dB）とプリアンプ
  bool deskEqEnabled = false;
  String deskEqPreset = 'フラット';
  List<double> deskEqGains = List.filled(10, 0);
  double deskEqPreamp = 0;

  /// クロスフィード（ヘッドホン・イヤホン向け） 0=オフ 1=控えめ 2=標準 3=強め
  int deskCrossfeed = 0;

  /// 曲名の頭の番号を取り除く（正規表現）
  bool titleClean = true;
  String titlePattern = '';

  /// 0=システムに合わせる 1=ライト 2=ダーク
  int desktopTheme = 0;

  /// 再生画面の背景をゆっくり動かす（拍とは関係なし）
  bool ambientMotion = true;

  /// 再生中の曲の BPM を分析して表示する
  bool bpmAnalysis = false;

  bool eqEnabled = false;
  String eqPreset = 'フラット';
  List<double> eqGains = [];

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      favorites.addAll(
          (_prefs.getStringList('favorites') ?? []).map(int.parse));
      final pc = jsonDecode(_prefs.getString('playCounts') ?? '{}') as Map;
      pc.forEach((k, v) => playCounts[int.parse(k as String)] = (v as num).toInt());
      recent.addAll((_prefs.getStringList('recent') ?? []).map(int.parse));
      final pl = jsonDecode(_prefs.getString('playlists') ?? '[]') as List;
      playlists.addAll(
          pl.map((e) => Playlist.fromJson(Map<String, dynamic>.from(e as Map))));
      librarySort = _prefs.getString('librarySort') ?? 'title';
      librarySortDesc = _prefs.getBool('librarySortDesc') ?? false;
      final cc = jsonDecode(_prefs.getString('customCovers') ?? '{}') as Map;
      cc.forEach((k, v) {
        if (File(v as String).existsSync()) customCovers[k as String] = v;
      });
      final bp = jsonDecode(_prefs.getString('bpms') ?? '{}') as Map;
      bp.forEach((k, v) => bpms[int.parse(k as String)] = (v as num).toDouble());
      if (Platform.isWindows) {
        final home = Platform.environment['USERPROFILE'] ?? 'C:\\Users\\Public';
        musicFolders = _prefs.getStringList('musicFolders') ?? ['$home\\Music'];
        desktopVolume = _prefs.getDouble('desktopVolume') ?? 70;
        final cw = jsonDecode(_prefs.getString('columnWidths') ?? '{}') as Map;
        cw.forEach((k, v) => columnWidths[k as String] = (v as num).toDouble());
        hiddenColumns = (_prefs.getStringList('hiddenColumns') ??
                ['genre', 'year', 'bitrate', 'size', 'added', 'bpm'])
            .toSet();
        deskEqEnabled = _prefs.getBool('deskEqEnabled') ?? false;
        deskEqPreset = _prefs.getString('deskEqPreset') ?? 'フラット';
        final g = _prefs.getStringList('deskEqGains');
        if (g != null && g.length == 10) deskEqGains = g.map(double.parse).toList();
        deskEqPreamp = _prefs.getDouble('deskEqPreamp') ?? 0;
        deskCrossfeed = _prefs.getInt('deskCrossfeed') ?? 0;
        titleClean = _prefs.getBool('titleClean') ?? true;
        titlePattern = _prefs.getString('titlePattern') ?? '';
        desktopTheme = _prefs.getInt('desktopTheme') ?? 0;
      }
      ambientMotion = _prefs.getBool('ambientMotion') ?? true;
      bpmAnalysis = _prefs.getBool('bpmAnalysis') ?? false;
      eqEnabled = _prefs.getBool('eqEnabled') ?? false;
      eqPreset = _prefs.getString('eqPreset') ?? 'フラット';
      eqGains = (_prefs.getStringList('eqGains') ?? [])
          .map(double.parse)
          .toList();
    } catch (_) {
      // 壊れたデータは無視して初期状態で始める
    }
  }

  // ----- お気に入り -----
  bool isFavorite(int id) => favorites.contains(id);

  void toggleFavorite(int id) {
    if (!favorites.remove(id)) favorites.add(id);
    _prefs.setStringList(
        'favorites', favorites.map((e) => e.toString()).toList());
    notifyListeners();
  }

  // ----- 再生記録 -----
  void recordPlay(int id) {
    playCounts[id] = (playCounts[id] ?? 0) + 1;
    recent
      ..remove(id)
      ..insert(0, id);
    if (recent.length > 100) recent.removeRange(100, recent.length);
    _prefs.setString('playCounts',
        jsonEncode(playCounts.map((k, v) => MapEntry(k.toString(), v))));
    _prefs.setStringList('recent', recent.map((e) => e.toString()).toList());
    notifyListeners();
  }

  int playCount(int id) => playCounts[id] ?? 0;

  /// 再生回数と「最近再生した」をすべて消す
  void resetPlayStats() {
    playCounts.clear();
    recent.clear();
    _prefs.setString('playCounts', '{}');
    _prefs.setStringList('recent', []);
    notifyListeners();
  }

  List<int> get mostPlayed {
    final entries = playCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return entries.take(50).map((e) => e.key).toList();
  }

  // ----- プレイリスト -----
  Playlist createPlaylist(String name) {
    final p = Playlist(
      id: '${DateTime.now().microsecondsSinceEpoch}${Random().nextInt(999)}',
      name: name,
      songIds: [],
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    playlists.add(p);
    _savePlaylists();
    return p;
  }

  void renamePlaylist(Playlist p, String name) {
    p.name = name;
    _savePlaylists();
  }

  void deletePlaylist(Playlist p) {
    playlists.remove(p);
    _savePlaylists();
  }

  void addToPlaylist(Playlist p, List<int> ids) {
    p.songIds.addAll(ids);
    _savePlaylists();
  }

  void removeFromPlaylist(Playlist p, int index) {
    p.songIds.removeAt(index);
    _savePlaylists();
  }

  void reorderPlaylist(Playlist p, int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final id = p.songIds.removeAt(oldIndex);
    p.songIds.insert(newIndex, id);
    _savePlaylists();
  }

  void _savePlaylists() {
    _prefs.setString(
        'playlists', jsonEncode(playlists.map((p) => p.toJson()).toList()));
    notifyListeners();
  }

  // ----- ライブラリの並び順 -----
  void saveLibrarySort(String key, bool desc) {
    librarySort = key;
    librarySortDesc = desc;
    _prefs.setString('librarySort', key);
    _prefs.setBool('librarySortDesc', desc);
    notifyListeners();
  }

  // ----- BPM・背景 -----
  double? bpmOf(int id) => bpms[id];

  void setBpm(int id, double bpm) {
    if (bpm <= 0 || bpms[id] == bpm) return;
    bpms[id] = bpm;
    // 書き込みはまとめて（数秒に1回）
    _bpmSaveTimer?.cancel();
    _bpmSaveTimer = Timer(const Duration(seconds: 5), _saveBpms);
  }

  void _saveBpms() {
    _prefs.setString('bpms',
        jsonEncode(bpms.map((k, v) => MapEntry(k.toString(), v))));
  }

  /// ライブラリに無い曲の BPM 記録を消す
  void purgeAnalysis(Set<int> existing) {
    if (bpms.isEmpty) return;
    final before = bpms.length;
    bpms.removeWhere((id, _) => !existing.contains(id));
    if (bpms.length != before) _saveBpms();
  }

  // ----- Windows 版の設定の保存 -----
  void setMusicFolders(List<String> folders) {
    musicFolders = folders;
    _prefs.setStringList('musicFolders', folders);
    notifyListeners();
  }

  void setDesktopVolume(double v) {
    desktopVolume = v;
    _prefs.setDouble('desktopVolume', v);
  }

  void setColumnWidth(String id, double w) {
    columnWidths[id] = w;
    _prefs.setString('columnWidths', jsonEncode(columnWidths));
  }

  void toggleColumn(String id) {
    if (!hiddenColumns.remove(id)) hiddenColumns.add(id);
    _prefs.setStringList('hiddenColumns', hiddenColumns.toList());
    notifyListeners();
  }

  void saveDeskEq({bool? enabled, String? preset, List<double>? gains, double? preamp}) {
    if (enabled != null) deskEqEnabled = enabled;
    if (preset != null) deskEqPreset = preset;
    if (gains != null) deskEqGains = gains;
    if (preamp != null) deskEqPreamp = preamp;
    _prefs.setBool('deskEqEnabled', deskEqEnabled);
    _prefs.setString('deskEqPreset', deskEqPreset);
    _prefs.setStringList(
        'deskEqGains', deskEqGains.map((e) => e.toString()).toList());
    _prefs.setDouble('deskEqPreamp', deskEqPreamp);
    notifyListeners();
  }

  void setTitleClean({required bool enabled, required String pattern}) {
    titleClean = enabled;
    titlePattern = pattern;
    _prefs.setBool('titleClean', enabled);
    _prefs.setString('titlePattern', pattern);
    notifyListeners();
  }

  /// 重複を消す前に、消す曲の記録（再生回数・★・プレイリスト・最近再生）を残す曲へまとめる
  void mergeStats(int keepId, Iterable<int> fromIds) {
    final from = fromIds.toSet()..remove(keepId);
    if (from.isEmpty) return;
    var plays = playCounts[keepId] ?? 0;
    for (final id in from) {
      plays += playCounts.remove(id) ?? 0;
    }
    if (plays > 0) playCounts[keepId] = plays;
    if (from.any(favorites.contains)) favorites.add(keepId);
    favorites.removeAll(from);
    // 最近再生：一番新しい位置に残す曲を置く
    final firstPos = recent.indexWhere((id) => id == keepId || from.contains(id));
    recent.removeWhere((id) => id == keepId || from.contains(id));
    if (firstPos >= 0) recent.insert(firstPos.clamp(0, recent.length), keepId);
    // プレイリスト：消す曲を残す曲に置き換える（同じプレイリストに二重には入れない）
    for (final p in playlists) {
      var hasKeep = p.songIds.contains(keepId);
      for (var i = 0; i < p.songIds.length; i++) {
        if (!from.contains(p.songIds[i])) continue;
        if (hasKeep) {
          p.songIds.removeAt(i);
          i--;
        } else {
          p.songIds[i] = keepId;
          hasKeep = true;
        }
      }
    }
    _prefs.setString('playCounts',
        jsonEncode(playCounts.map((k, v) => MapEntry(k.toString(), v))));
    _prefs.setStringList(
        'favorites', favorites.map((e) => e.toString()).toList());
    _prefs.setStringList('recent', recent.map((e) => e.toString()).toList());
    _savePlaylists();
  }

  void setDeskCrossfeed(int v) {
    deskCrossfeed = v;
    _prefs.setInt('deskCrossfeed', v);
    notifyListeners();
  }

  void setDesktopTheme(int v) {
    desktopTheme = v;
    _prefs.setInt('desktopTheme', v);
    notifyListeners();
  }

  void setAmbientMotion(bool on) {
    ambientMotion = on;
    _prefs.setBool('ambientMotion', on);
    notifyListeners();
  }

  void setBpmAnalysis(bool on) {
    bpmAnalysis = on;
    _prefs.setBool('bpmAnalysis', on);
    notifyListeners();
  }

  /// 削除した曲の記録をすべて消す
  void forgetSongs(Set<int> ids) {
    bpms.removeWhere((id, _) => ids.contains(id));
    playCounts.removeWhere((id, _) => ids.contains(id));
    favorites.removeWhere(ids.contains);
    recent.removeWhere(ids.contains);
    for (final p in playlists) {
      p.songIds.removeWhere(ids.contains);
    }
    _saveBpms();
    _prefs.setString('playCounts',
        jsonEncode(playCounts.map((k, v) => MapEntry(k.toString(), v))));
    _prefs.setStringList(
        'favorites', favorites.map((e) => e.toString()).toList());
    _prefs.setStringList('recent', recent.map((e) => e.toString()).toList());
    _savePlaylists();
  }

  // ----- アルバム画像 -----
  // アルバムIDは端末の読み直しで変わることがあるので「アルバム名＋アーティスト」で覚える
  static String albumKeyOf(String album, String artist) => '$album\u0001$artist';

  String? customCoverForAlbum(Album a) =>
      customCovers[albumKeyOf(a.title, a.artist)];

  String? customCoverForSong(Song s) =>
      customCovers[albumKeyOf(s.album, s.displayAlbumArtist)];

  /// 選んだ画像をアプリ内にコピーして、アルバムの画像にする
  Future<void> setCustomCover(Album a, String sourcePath) async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/covers');
    if (!await dir.exists()) await dir.create(recursive: true);
    final dot = sourcePath.lastIndexOf('.');
    final ext = dot > 0 ? sourcePath.substring(dot).toLowerCase() : '.jpg';
    // 毎回違う名前にする（同じ名前だと古い画像が表示に残るため）
    final dest = File(
        '${dir.path}/cover_${a.id}_${DateTime.now().millisecondsSinceEpoch}$ext');
    await File(sourcePath).copy(dest.path);
    final key = albumKeyOf(a.title, a.artist);
    final old = customCovers[key];
    customCovers[key] = dest.path;
    _saveCovers();
    if (old != null) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }

  Future<void> removeCustomCover(Album a) async {
    final old = customCovers.remove(albumKeyOf(a.title, a.artist));
    _saveCovers();
    if (old != null) {
      try {
        await File(old).delete();
      } catch (_) {}
    }
  }

  void _saveCovers() {
    _prefs.setString('customCovers', jsonEncode(customCovers));
    coverVersion.value++;
    notifyListeners();
  }

  // ----- イコライザー -----
  void saveEq({bool? enabled, String? preset, List<double>? gains}) {
    if (enabled != null) eqEnabled = enabled;
    if (preset != null) eqPreset = preset;
    if (gains != null) eqGains = gains;
    _prefs.setBool('eqEnabled', eqEnabled);
    _prefs.setString('eqPreset', eqPreset);
    _prefs.setStringList(
        'eqGains', eqGains.map((e) => e.toString()).toList());
    notifyListeners();
  }
}
