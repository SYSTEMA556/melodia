import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/lyrics.dart';
import 'package:melodia/models.dart';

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
    expect(s.uri.toString(), 'content://media/external/audio/media/10');
  });
}
