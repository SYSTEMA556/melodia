import 'dart:convert';
import 'dart:io';

import 'desktop/desktop_library.dart';
import 'models.dart';

class LyricLine {
  final Duration time;
  final String text;
  const LyricLine(this.time, this.text);
}

class Lyrics {
  final List<LyricLine> lines;
  final bool synced;
  const Lyrics(this.lines, this.synced);

  /// 再生位置に対応する行番号（時刻付き歌詞のみ）
  int indexAt(Duration position) {
    if (!synced) return -1;
    var idx = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].time <= position) {
        idx = i;
      } else {
        break;
      }
    }
    return idx;
  }
}

enum LyricsResult { found, notFound, noAccess }

/// 曲と同じフォルダ・同じ名前の .lrc（なければ .txt）を探して読む
class LyricsLoader {
  static final Map<int, Lyrics?> _cache = {};

  static Future<(LyricsResult, Lyrics?)> load(Song song) async {
    if (_cache.containsKey(song.id)) {
      final c = _cache[song.id];
      return (c == null ? LyricsResult.notFound : LyricsResult.found, c);
    }
    if (song.path.isEmpty) return (LyricsResult.notFound, null);
    final dot = song.path.lastIndexOf('.');
    final base = dot > 0 ? song.path.substring(0, dot) : song.path;

    for (final ext in ['.lrc', '.LRC', '.txt']) {
      final file = File('$base$ext');
      try {
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        var text = utf8.decode(bytes, allowMalformed: true);
        if (text.startsWith('﻿')) text = text.substring(1);
        final lyrics = parse(text);
        _cache[song.id] = lyrics;
        return (LyricsResult.found, lyrics);
      } on FileSystemException {
        return (LyricsResult.noAccess, null);
      }
    }
    // Windows 版は、曲のタグに埋め込まれた歌詞も読む
    if (Platform.isWindows) {
      final text = await DesktopLibrary.embeddedLyrics(song.path);
      if (text != null) {
        final lyrics = parse(text);
        _cache[song.id] = lyrics;
        return (LyricsResult.found, lyrics);
      }
    }
    _cache[song.id] = null;
    return (LyricsResult.notFound, null);
  }

  static void clearCache() => _cache.clear();

  static final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

  static Lyrics parse(String text) {
    final timed = <LyricLine>[];
    final plain = <String>[];
    for (final raw in const LineSplitter().convert(text)) {
      final matches = _timeTag.allMatches(raw).toList();
      if (matches.isEmpty) {
        // [ar:...] などのメタ情報は飛ばす
        if (RegExp(r'^\[[a-zA-Z]+:.*\]$').hasMatch(raw.trim())) continue;
        plain.add(raw);
        continue;
      }
      final body = raw.substring(matches.last.end).trim();
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        final frac = m.group(3);
        var ms = 0;
        if (frac != null) {
          ms = int.parse(frac.padRight(3, '0').substring(0, 3));
        }
        timed.add(LyricLine(
            Duration(minutes: min, seconds: sec, milliseconds: ms), body));
      }
    }
    if (timed.isNotEmpty) {
      timed.sort((a, b) => a.time.compareTo(b.time));
      return Lyrics(timed, true);
    }
    return Lyrics(
        plain.map((t) => LyricLine(Duration.zero, t)).toList(), false);
  }
}
