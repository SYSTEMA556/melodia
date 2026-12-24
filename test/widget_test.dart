import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/beat.dart';
import 'package:melodia/desktop/duplicates.dart';
import 'package:melodia/desktop/text_fix.dart';
import 'package:melodia/title_clean.dart';
import 'package:melodia/library_store.dart';
import 'package:melodia/lyrics.dart';
import 'package:melodia/models.dart';
import 'package:melodia/song_sort.dart';

void main() {
  test('時間の表示', () {
    expect(formatDuration(const Duration(seconds: 65)), '1:05');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03');
    expect(formatTotal(const Duration(minutes: 75)), '1時間15分');
  });

  test('時刻付き歌詞(.lrc)の読み込み', () {
    final lyrics = LyricsLoader.parse('''
[ar:テスト]
[00:01.50]一行目
[00:03.00][00:10.00]くりかえし
[00:05.2]二行目
''');
    expect(lyrics.synced, isTrue);
    expect(lyrics.lines.map((l) => l.text).toList(),
        ['一行目', 'くりかえし', '二行目', 'くりかえし']);
    expect(lyrics.lines[2].time, const Duration(seconds: 5, milliseconds: 200));
    expect(lyrics.indexAt(const Duration(seconds: 4)), 1);
    expect(lyrics.indexAt(const Duration(milliseconds: 500)), -1);
  });

  test('時刻なし歌詞', () {
    final lyrics = LyricsLoader.parse('あいうえお\nかきくけこ');
    expect(lyrics.synced, isFalse);
    expect(lyrics.lines.length, 2);
  });

  test('曲データの変換', () {
    final s = Song.fromMap({
      'id': 10,
      'title': '',
      'artist': '<unknown>',
      'album': 'アルバム',
      'albumId': 3,
      'duration': 180000,
      'track': 2005,
      'year': 2020,
      'path': '/storage/emulated/0/Music/song name.mp3',
      'dateAdded': 1,
      'albumArtist': '',
      'genre': 'Pop',
    });
    expect(s.title, 'song name');
    expect(s.artist, unknownArtist);
    expect(s.disc, 2);
    expect(s.track, 5);
    if (Platform.isWindows) {
      expect(s.uri.scheme, 'file');
      expect(s.uri.pathSegments.last, 'song name.mp3');
    } else {
      expect(s.uri.toString(), 'content://media/external/audio/media/10');
    }
  });

  Song song(int id, String title,
          {int bitrate = 0, int added = 0, int albumId = 1, int track = 0}) =>
      Song(
        id: id,
        title: title,
        artist: 'A',
        album: 'X',
        albumArtist: '',
        genre: '',
        path: '/m/$title.mp3',
        albumId: albumId,
        durationMs: 1000,
        track: track,
        disc: 0,
        year: 0,
        dateAdded: added,
        bitrate: bitrate,
      );

  test('並び替え：ビットレート', () {
    final list = [song(1, 'b', bitrate: 128000), song(2, 'a', bitrate: 320000)];
    expect(sortSongs(list, SongSortKey.bitrate, true).map((s) => s.id),
        [2, 1]);
    expect(sortSongs(list, SongSortKey.bitrate, false).map((s) => s.id),
        [1, 2]);
  });

  test('並び替え：アルバム追加日はアルバム内の曲順を保つ', () {
    final list = [
      song(1, 'z', added: 10, albumId: 1, track: 2),
      song(2, 'y', added: 10, albumId: 1, track: 1),
      song(3, 'x', added: 50, albumId: 2, track: 1),
    ];
    // LibraryStore に読み込んでいないので、曲の追加日で代用される
    final desc = sortSongs(list, SongSortKey.albumAdded, true);
    expect(desc.map((s) => s.id), [3, 2, 1]);
    final asc = sortSongs(list, SongSortKey.albumAdded, false);
    expect(asc.map((s) => s.id), [2, 1, 3]);
  });

  test('ビットレートの推定', () {
    final s = Song.fromMap({
      'id': 1,
      'title': 't',
      'duration': 240000,
      'size': 9600000,
      'path': '/a/t.mp3',
    });
    expect(s.bitrate, 320000);
    expect(s.bitrateLabel, '320kbps');
  });

  test('ビートの強さ：区間内の位置で 0〜1 を返す', () {
    final energy = Float64List.fromList([
      for (var i = 0; i < 100; i++) i % 10 == 0 ? 1.0 : 0.1
    ]);
    final chunk = BeatChunk(30000, 10, energy, 128);
    expect(chunk.levelAt(30000), closeTo(1.0, 0.001)); // 強い瞬間
    expect(chunk.levelAt(30050), 0.0); // 弱いところは 0
    expect(chunk.levelAt(10), 0.0); // 区間の外
    expect(chunk.endMs, 31000);
  });

  test('並び替え：BPM（未分析は最後）', () {
    final data = UserData.instance;
    data.bpms
      ..clear()
      ..[1] = 128
      ..[2] = 174;
    final list = [song(3, 'c'), song(1, 'a'), song(2, 'b')];
    expect(sortSongs(list, SongSortKey.bpm, true).map((s) => s.id), [2, 1, 3]);
    expect(sortSongs(list, SongSortKey.bpm, false).map((s) => s.id), [1, 2, 3]);
    data.bpms.clear();
  });

  // UTF-16BE をリトルエンディアンとして読んでしまった文字列を作る
  String asSwapped(String x) => String.fromCharCodes([
        0xFFFE,
        for (final c in x.codeUnits) ((c & 0xFF) << 8) | (c >> 8),
      ]);

  // Shift_JIS のバイト列を Latin-1 として読んでしまった文字列
  String asLatin1(List<int> sjisBytes) => String.fromCharCodes(sjisBytes);

  test('文字化けの修正：逆向き UTF-16', () {
    expect(fixTagText(asSwapped('鮎川麻弥')), '鮎川麻弥');
    expect(fixTagText(asSwapped('東方Project')), '東方Project');
    expect(fixTagText(asSwapped('ROMANTIST')), 'ROMANTIST');
  });

  test('文字化けの修正：Shift_JIS', () {
    // 「アニメ」「序 (Help)」の Shift_JIS
    expect(fixTagText(asLatin1([0x83, 0x41, 0x83, 0x6A, 0x83, 0x81])), 'アニメ');
    expect(fixTagText(asLatin1([0x8F, 0x98, 0x20, 0x28, 0x48, 0x65, 0x6C, 0x70, 0x29])),
        '序 (Help)');
  });

  test('文字化けの修正：正しい文字列はそのまま', () {
    for (final x in ['鮎川麻弥', 'Mötley Crüe', 'Beyoncé', 'Sigur Rós', 'けいおん！', 'Rainy 2·4·6']) {
      expect(fixTagText(x), x);
    }
  });

  test('曲名の頭の番号を取り除く', () {
    String c(String t, {int track = 0, bool file = false}) =>
        cleanTitle(t, track: track, fromFileName: file);
    expect(c('002 Touch Me'), 'Touch Me');
    expect(c('002-12 ルー=ガルーガール'), 'ルー=ガルーガール');
    expect(c('002-13 Just a Joke'), 'Just a Joke');
    expect(c('003-ビビビビ'), 'ビビビビ');
    expect(c('004-黒塗り世界宛て書簡'), '黒塗り世界宛て書簡');
    expect(c("01  How'd Ja Like to Love"), "How'd Ja Like to Love");
    // 本物の曲名は残す
    expect(c('1 Second', track: 1), '1 Second');
    expect(c('39 Steps', track: 4), '39 Steps');
    expect(c("'97"), "'97");
    expect(c('#1'), '#1');
    expect(c('1999'), '1999');
    expect(c('2.5 Dimension'), '2.5 Dimension');
    expect(c('1-05 Song'), 'Song');
    // ファイル名から作った曲名なら1桁でも取り除く
    expect(c('7 Rings', file: true), 'Rings');
    // 自分で書いた正規表現
    expect(cleanTitle('[Live] Song', track: 0, fromFileName: false, pattern: r'^\[Live\]\s*'), 'Song');
  });

  test('重複の比較用の文字', () {
    expect(dupKey('Strange Brew'), dupKey('ＳＴＲＡＮＧＥ　ＢＲＥＷ'));
    expect(dupKey("How'd Ja Like to Love"), dupKey('Howd Ja Like To Love'));
    expect(dupKey('ルー=ガルーガール'), dupKey('ルー＝ガルーガール'));
  });
}
