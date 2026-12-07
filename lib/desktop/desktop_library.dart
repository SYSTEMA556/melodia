import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../library_store.dart';
import '../title_clean.dart';
import 'text_fix.dart';

/// 文字列から毎回同じ数字を作る（ファイルのパス → 曲ID など）。FNV-1a 方式。
int stableId(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h ^= c;
    h = h * 0x100000001b3; // 64ビットで桁あふれさせる（それで正しい）
  }
  return h & 0x1FFFFFFFFFFFFF; // 正の数に収める
}

/// 索引の形式。タグの読み方を直した時に上げると、全曲を読み直す
const _indexVersion = 2;

const _audioExtensions = {
  '.mp3', '.flac', '.m4a', '.mp4', '.aac', '.ogg', '.opus', '.wav',
  '.wma', '.aif', '.aiff', '.ape', '.webm', '.mka',
};

/// Windows 版の音楽ライブラリ。
/// ・指定フォルダの中の曲ファイルを探し、タグ（曲名など）を読む
/// ・読んだ結果は索引ファイルに保存し、次からは「増えた・変わった」ファイルだけ読む
/// ・タグ読みは裏の処理（isolate）を4つ並べて行うので、画面は固まらない
class DesktopLibrary {
  /// 読み込みの進み具合（読んだ数, 全体）。読み込み中でなければ null
  static final ValueNotifier<(int, int)?> progress = ValueNotifier(null);

  static Map<String, Map<String, dynamic>> _index = {};
  static bool _indexLoaded = false;

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}desktop');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _indexFile() async =>
      File('${(await _dir()).path}${Platform.pathSeparator}library_index.json');

  /// 前回の索引だけをすぐ読む（起動直後に一覧を出すため）
  static Future<List<Map<String, dynamic>>> loadIndex() async {
    if (!_indexLoaded) {
      _indexLoaded = true;
      try {
        final f = await _indexFile();
        if (await f.exists()) {
          final text = await f.readAsString();
          final decoded = await _decodeInBackground(text);
          _index = {
            for (final e in decoded.entries)
              e.key as String: Map<String, dynamic>.from(e.value as Map)
          };
        }
      } catch (e) {
        debugPrint('索引を読めませんでした: $e');
        _index = {};
      }
    }
    return _toRaw();
  }

  static Future<void> _saveIndex() async {
    try {
      final f = await _indexFile();
      final snapshot = Map<String, Map<String, dynamic>>.from(_index);
      final text = await _encodeInBackground(snapshot);
      await f.writeAsString(text);
    } catch (e) {
      debugPrint('索引を保存できませんでした: $e');
    }
  }

  /// フォルダを調べ直して、増えた・変わった曲だけタグを読む
  static Future<List<Map<String, dynamic>>> scan(List<String> folders) async {
    await loadIndex();
    progress.value = (0, 0);
    try {
      // 1) ファイルを探す（裏で）
      final files = await _listInBackground(folders);
      final found = <String, List<int>>{
        for (final f in files) f.$1: [f.$2, f.$3]
      };

      // 2) 消えたファイルを索引から外す
      _index.removeWhere((path, _) => !found.containsKey(path));

      // 3) 新しい・変わったファイルだけ読む
      final todo = <String>[
        for (final e in found.entries)
          if (_index[e.key] == null ||
              _index[e.key]!['v'] != _indexVersion ||
              _index[e.key]!['m'] != e.value[0] ||
              _index[e.key]!['s'] != e.value[1])
            e.key
      ];
      var done = 0;
      progress.value = (0, todo.length);
      const batchSize = 150;
      var next = 0;
      Future<void> worker() async {
        while (next < todo.length) {
          final start = next;
          next = (next + batchSize).clamp(0, todo.length);
          final batch = todo.sublist(start, next);
          final parsed = await _parseInBackground(batch);
          for (final m in parsed) {
            final path = m['p'] as String;
            final stat = found[path]!;
            final old = _index[path];
            m['v'] = _indexVersion;
            m['m'] = stat[0];
            m['s'] = stat[1];
            // 「追加日」は最初に見つけた時（初回はファイルの更新日時）
            m['fa'] = old?['fa'] ?? stat[0] ~/ 1000;
            _index[path] = m;
          }
          done += batch.length;
          progress.value = (done, todo.length);
        }
      }

      await Future.wait([for (var i = 0; i < 4; i++) worker()]);
      await _saveIndex();
    } finally {
      progress.value = null;
    }
    return _toRaw();
  }

  /// 削除した曲を索引から外す
  static Future<void> forget(Iterable<String> paths) async {
    for (final p in paths) {
      _index.remove(p);
    }
    await _saveIndex();
  }

  /// 索引 → LibraryStore に渡す形（曲名の整え方を変えた時にも使う）
  static List<Map<String, dynamic>> rawFromIndex() => _toRaw();

  static List<Map<String, dynamic>> _toRaw() {
    final result = <Map<String, dynamic>>[];
    final data = UserData.instance;
    final pattern = data.titlePattern.isEmpty ? defaultTitlePattern : data.titlePattern;
    for (final e in _index.values) {
      final path = e['p'] as String;
      // 曲名：タグに無ければファイル名。頭の番号を取り除く
      final tagTitle = (e['t'] as String?) ?? '';
      var title = tagTitle;
      if (title.isEmpty) {
        final name = path.split(Platform.pathSeparator).last;
        final dot = name.lastIndexOf('.');
        title = dot > 0 ? name.substring(0, dot) : name;
      }
      if (data.titleClean) {
        title = cleanTitle(title,
            track: (e['tr'] as int?) ?? 0,
            fromFileName: tagTitle.isEmpty,
            pattern: pattern);
      }
      final album = (e['al'] as String?) ?? '';
      final artist = (e['a'] as String?) ?? '';
      final albumArtist = (e['aa'] as String?) ?? '';
      final folder = path.substring(0, path.lastIndexOf(Platform.pathSeparator).clamp(0, path.length));
      // 同じアルバム名でも別物を混ぜないよう、アルバムアーティスト（無ければフォルダ）で分ける
      final albumKey =
          '${album.toLowerCase()}\u0001${albumArtist.isNotEmpty ? albumArtist.toLowerCase() : folder.toLowerCase()}';
      result.add({
        'id': stableId(path.toLowerCase()),
        'title': title,
        'artist': artist,
        'album': album,
        'albumArtist': albumArtist,
        'albumId': stableId(albumKey),
        'duration': e['du'] ?? 0,
        'track': ((e['d'] as int?) ?? 0) * 1000 + ((e['tr'] as int?) ?? 0),
        'year': e['y'] ?? 0,
        'path': path,
        'dateAdded': e['fa'] ?? 0,
        'genre': e['g'] ?? '',
        'size': e['s'] ?? 0,
        'bitrate': 0, // サイズ ÷ 長さで計算させる（VBR でも平均が出る）
      });
    }
    return result;
  }

  // ---------- ジャケット ----------

  static final Map<int, Future<String?>> _art = {};
  static int _artRunning = 0;
  static final List<Completer<void>> _artWaiting = [];

  /// アルバムのジャケット画像ファイルを用意してパスを返す（無ければ null）
  static Future<String?> artwork({required int songId, required int albumId}) {
    final key = albumId != 0 ? albumId : songId;
    return _art.putIfAbsent(key, () => _loadArt(songId, albumId));
  }

  static Future<String?> _loadArt(int songId, int albumId) async {
    final store = LibraryStore.instance;
    final song = store.songById(songId) ?? store.albumById(albumId)?.firstSong;
    if (song == null) return null;
    final dir = Directory('${(await _dir()).path}${Platform.pathSeparator}art');
    if (!await dir.exists()) await dir.create(recursive: true);
    final key = albumId != 0 ? 'a$albumId' : 's$songId';
    for (final ext in const ['.jpg', '.png']) {
      final f = File('${dir.path}${Platform.pathSeparator}$key$ext');
      if (await f.exists()) return f.path;
    }
    // 同時に読むのは4つまで（表をスクロールした時に詰まらないように）
    while (_artRunning >= 4) {
      final c = Completer<void>();
      _artWaiting.add(c);
      await c.future;
    }
    _artRunning++;
    try {
      final found = await _artInBackground(song.path);
      if (found == null) return null;
      final ext = found.$2 == 'png' ? '.png' : '.jpg';
      final f = File('${dir.path}${Platform.pathSeparator}$key$ext');
      await f.writeAsBytes(found.$1);
      return f.path;
    } catch (_) {
      return null;
    } finally {
      _artRunning--;
      if (_artWaiting.isNotEmpty) _artWaiting.removeAt(0).complete();
    }
  }

  static Future<void> clearArtwork() async {
    _art.clear();
    try {
      final dir = Directory('${(await _dir()).path}${Platform.pathSeparator}art');
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (_) {}
  }

  // ---------- 歌詞（タグの中） ----------

  static Future<String?> embeddedLyrics(String path) async {
    try {
      return await _lyricsInBackground(path);
    } catch (_) {
      return null;
    }
  }

  // ---------- 削除（ごみ箱へ） ----------

  /// ファイルを Windows のごみ箱へ移す。すべて移せたら true
  static Future<bool> recycle(List<String> paths) async {
    if (paths.isEmpty) return false;
    final list = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}melodia_delete_${DateTime.now().millisecondsSinceEpoch}.txt');
    await list.writeAsString(paths.join('\r\n'), encoding: utf8);
    final listPath = list.path.replaceAll("'", "''");
    final script = "\$ErrorActionPreference='Continue'; "
        "Add-Type -AssemblyName Microsoft.VisualBasic; "
        "Get-Content -LiteralPath '$listPath' -Encoding UTF8 | ForEach-Object { "
        "if (\$_ -ne '') { try { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile(\$_, 'OnlyErrorDialogs', 'SendToRecycleBin') } catch {} } }";
    try {
      await Process.run('powershell.exe',
          ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script]);
    } finally {
      try {
        await list.delete();
      } catch (_) {}
    }
    final gone = paths.where((p) => !File(p).existsSync()).toList();
    await forget(gone);
    return gone.length == paths.length;
  }

  /// エクスプローラーでファイルの場所を開く
  static Future<void> showInExplorer(String path) async {
    await Process.run('explorer.exe', ['/select,', path]);
  }
}

// ============================================================
// 以下は裏の処理（isolate）で動く関数
// ※ Isolate.run に渡す関数は、余計なもの（画面の部品など）を抱え込まないよう
//   いちばん外側に置いた関数から呼ぶ
// ============================================================

Future<Map> _decodeInBackground(String text) =>
    Isolate.run(() => jsonDecode(text) as Map);

Future<String> _encodeInBackground(Map<String, Map<String, dynamic>> data) =>
    Isolate.run(() => jsonEncode(data));

Future<List<(String, int, int)>> _listInBackground(List<String> folders) =>
    Isolate.run(() => _listAudioFiles(folders));

Future<List<Map<String, dynamic>>> _parseInBackground(List<String> batch) =>
    Isolate.run(() => _parseBatch(batch));

Future<(Uint8List, String)?> _artInBackground(String path) =>
    Isolate.run(() => _findArtwork(path));

Future<String?> _lyricsInBackground(String path) => Isolate.run(() {
      final m = readMetadata(File(path), getImage: false);
      final l = m.lyrics;
      return (l == null || l.trim().isEmpty) ? null : fixTagText(l);
    });

/// フォルダの中の曲ファイルを (パス, 更新日時ms, サイズ) で返す
List<(String, int, int)> _listAudioFiles(List<String> folders) {
  final result = <(String, int, int)>[];
  final seen = <String>{};
  void walk(Directory dir, int depth) {
    if (depth > 40) return;
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      return; // 開けないフォルダは飛ばす
    }
    for (final e in entries) {
      if (e is Directory) {
        final name = e.path.split(Platform.pathSeparator).last;
        if (name.startsWith('.') || name.startsWith(r'$')) continue;
        walk(e, depth + 1);
      } else if (e is File) {
        final lower = e.path.toLowerCase();
        final dot = lower.lastIndexOf('.');
        if (dot < 0 || !_audioExtensions.contains(lower.substring(dot))) continue;
        if (!seen.add(lower)) continue;
        try {
          final st = e.statSync();
          result.add((e.path, st.modified.millisecondsSinceEpoch, st.size));
        } catch (_) {}
      }
    }
  }

  for (final f in folders) {
    final d = Directory(f);
    if (d.existsSync()) walk(d, 0);
  }
  return result;
}

/// タグを読む（失敗したファイルも、ファイル名だけで登録する）
List<Map<String, dynamic>> _parseBatch(List<String> paths) {
  final out = <Map<String, dynamic>>[];
  for (final p in paths) {
    final m = <String, dynamic>{'p': p};
    try {
      final md = readMetadata(File(p), getImage: false);
      // 文字化け（逆向き UTF-16・Shift_JIS）を直しながら読む
      m['t'] = fixTagText(md.title ?? '');
      m['a'] = fixTagText(md.artist ?? '');
      m['al'] = fixTagText(md.album ?? '');
      m['aa'] = fixTagText(md.albumArtist ?? '');
      try {
        m['g'] = md.genres.isNotEmpty ? fixTagText(md.genres.first) : '';
      } catch (_) {
        m['g'] = '';
      }
      m['y'] = md.year?.year ?? 0;
      m['tr'] = md.trackNumber ?? 0;
      m['d'] = md.discNumber ?? 0;
      m['du'] = md.duration?.inMilliseconds ?? 0;
    } catch (_) {
      // 読めないタグは空のまま（曲名はファイル名になる）
    }
    out.add(m);
  }
  return out;
}

/// 曲に埋め込まれた画像、無ければ同じフォルダの cover.jpg などを探す
(Uint8List, String)? _findArtwork(String songPath) {
  try {
    final md = readMetadata(File(songPath), getImage: true);
    List<Picture> pics;
    try {
      pics = md.pictures;
    } catch (_) {
      pics = const [];
    }
    if (pics.isNotEmpty) {
      final front = pics.firstWhere(
          (p) => p.pictureType == PictureType.coverFront,
          orElse: () => pics.first);
      final type = front.mimetype.contains('png') ? 'png' : 'jpg';
      return (front.bytes, type);
    }
  } catch (_) {}
  try {
    final sep = Platform.pathSeparator;
    final folder = Directory(songPath.substring(0, songPath.lastIndexOf(sep)));
    final files = folder.listSync(followLinks: false).whereType<File>().toList();
    const names = ['cover', 'folder', 'front', 'album', 'albumart', 'jacket'];
    for (final name in names) {
      for (final f in files) {
        final base = f.path.split(sep).last.toLowerCase();
        for (final ext in const ['.jpg', '.jpeg', '.png']) {
          if (base == '$name$ext') {
            return (f.readAsBytesSync(), ext == '.png' ? 'png' : 'jpg');
          }
        }
      }
    }
  } catch (_) {}
  return null;
}
