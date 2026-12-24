import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/desktop/sd_transfer.dart';
import 'package:melodia/models.dart';

void main() {
  late Directory temp;
  late Directory card;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('barefoot_sd_test');
    card = await Directory('${temp.path}/card').create();
  });
  tearDown(() async => temp.delete(recursive: true));

  Song song(String path, {String artist = 'Artist', String album = 'Album'}) =>
      Song.fromMap({'id': 1, 'title': 'Test track', 'artist': artist,
        'album': album, 'path': path});

  Future<File> source(String folder, List<int> bytes) async {
    final dir = await Directory('${temp.path}/$folder').create();
    return File('${dir.path}/track.mp3').writeAsBytes(bytes);
  }

  Future<SdTransferProgress> copy(List<Song> songs,
          {bool Function()? cancel, void Function(SdTransferProgress)? progress}) =>
      transferSongsToDirectory(songs: songs, destination: card,
          isCancelled: cancel ?? () => false, onProgress: progress);

  test('元の内容を保ち、同じファイルはスキップする', () async {
    final f = await source('a', [1, 2, 3]);
    final s = song(f.path);
    final first = await copy([s]);
    expect(first.copied, 1);
    expect(await File('${card.path}/Artist/Album/track.mp3').readAsBytes(), [1, 2, 3]);
    expect(await f.readAsBytes(), [1, 2, 3]);
    final second = await copy([s]);
    expect(second.skipped, 1);
    expect(second.copied, 0);
  });

  test('同じサイズでも異なる内容なら上書きしない。再転送で重複を作らない', () async {
    final a = await source('a', [1, 2, 3]);
    final b = await source('b', [4, 5, 6]);
    final first = await copy([song(a.path), song(b.path)]);
    expect(first.copied, 2);
    expect(await File('${card.path}/Artist/Album/track.mp3').readAsBytes(), [1, 2, 3]);
    expect(await File('${card.path}/Artist/Album/track (2).mp3').readAsBytes(), [4, 5, 6]);
    final second = await copy([song(b.path)]);
    expect(second.skipped, 1);
    expect(second.copied, 0);
  });

  test('途中の中止では未完了ファイルを残さない', () async {
    final f = await source('a', List.filled(512 * 1024, 5));
    var calls = 0;
    final result = await copy([song(f.path)], cancel: () => ++calls >= 4);
    expect(result.cancelled, isTrue);
    expect(result.copied, 0);
    expect(await File('${card.path}/Artist/Album/track.mp3').exists(), isFalse);
    expect(await f.length(), 512 * 1024);
  });

  test('転送先がなくなったときは作り直さない', () async {
    final f = await source('a', [1]);
    await card.delete();
    final result = await copy([song(f.path), song(f.path)]);
    expect(result.failed, 2);
    expect(await card.exists(), isFalse);
    expect(await f.exists(), isTrue);
  });

  test('Windowsの予約名、禁止文字、上位フォルダへの参照を無害化', () async {
    expect(safeTransferComponent('CON'), '_CON');
    expect(safeTransferComponent('A/B:C'), 'A_B_C');
    expect(safeTransferComponent('..'), '不明');
    final f = await source('a', [1]);
    final result = await copy([song(f.path, artist: '..', album: 'CON')]);
    expect(result.copied, 1);
    expect(await File('${card.path}/$unknownArtist/_CON/track.mp3').exists(), isTrue);
  });

  test('元ファイルが見つからなくても他の曲の転送を続ける', () async {
    final f = await source('a', [1]);
    final result = await copy([song('${temp.path}/missing.mp3'), song(f.path)]);
    expect(result.failed, 1);
    expect(result.copied, 1);
    expect(result.errors, hasLength(1));
  });

  test('既存のフォルダリンクを経由してカード外に書き込まない', () async {
    if (Platform.isWindows) return; // Windowsではリンク作成権限が必要な場合がある
    final outside = await Directory('${temp.path}/outside').create();
    await Link('${card.path}/Artist').create(outside.path);
    final f = await source('a', [1]);
    final result = await copy([song(f.path)]);
    expect(result.failed, 1);
    expect(await outside.list().toList(), isEmpty);
  });
}
