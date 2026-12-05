import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Kotlin 側（MainActivity）との窓口
class NativeLibrary {
  static const _ch = MethodChannel('melodia/library');

  static Future<bool> hasAudioPermission() async =>
      await _ch.invokeMethod<bool>('hasAudioPermission') ?? false;

  static Future<bool> requestAudioPermission() async =>
      await _ch.invokeMethod<bool>('requestAudioPermission') ?? false;

  /// MediaStore から取った生データ（キャッシュ保存用にそのまま返す）
  static Future<List<Map<String, dynamic>>> querySongsRaw() async {
    final list = await _ch.invokeMethod<List<dynamic>>('querySongs') ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<String?> artwork(
          {required int songId, required int albumId, int size = 512}) =>
      _ch.invokeMethod<String>(
          'artwork', {'songId': songId, 'albumId': albumId, 'size': size});

  static Future<bool> hasAllFilesAccess() async =>
      await _ch.invokeMethod<bool>('hasAllFilesAccess') ?? false;

  static Future<void> requestAllFilesAccess() =>
      _ch.invokeMethod('requestAllFilesAccess');

  static Future<void> clearArtworkCache() =>
      _ch.invokeMethod('clearArtworkCache');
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

  Future<void> rescan() async {
    ArtworkCache.clear();
    await NativeLibrary.clearArtworkCache();
    await load();
  }

  void _build(List<Song> list) {
    songs = list..sort((a, b) => _cmp(a.title, b.title));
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
  }

  /// 最近追加したアルバム
  List<Album> get recentlyAdded {
    final list = [...albums]
      ..sort((a, b) => b.latestAdded.compareTo(a.latestAdded));
    return list.take(20).toList();
  }

  List<Song> search(String q) {
    final query = q.trim().toLowerCase();
    if (query.isEmpty) return [];
    return songs
        .where((s) =>
            s.title.toLowerCase().contains(query) ||
            s.artist.toLowerCase().contains(query) ||
            s.album.toLowerCase().contains(query))
        .toList();
  }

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
