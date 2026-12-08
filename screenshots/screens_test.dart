// 画面のスクリーンショットを作る（デザイン確認用）。
//   flutter test screenshots/screens_test.dart --update-goldens
// で screenshots/shots/*.png ができる。アプリ本体の動作確認ではない。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/library_store.dart';
import 'package:melodia/main.dart';
import 'package:melodia/models.dart';
import 'package:melodia/player.dart';
import 'package:melodia/screens/library.dart';
import 'package:melodia/screens/now_playing.dart';
import 'package:melodia/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final loader = FontLoader(family);
  var any = false;
  for (final f in files) {
    final file = File(f);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
    any = true;
  }
  if (any) await loader.load();
}

const _albums = [
  ('Midnight Bloom', 'Aoi Shimizu', 'J-Pop'),
  ('Glass Harbor', 'The Northern Lights', 'Indie'),
  ('夕凪のレコード', '鮎川麻弥', 'アニメ'),
  ('Green Room Sessions', 'Kiyoshi Trio', 'Jazz'),
  ('Ultraviolet Dreams', 'NOVA//', 'Electronic'),
  ('Monochrome', '黒崎ゆう', 'Rock'),
  ('Neon Rain', 'Pulse Theory', 'Electronic'),
  ('桜色のワルツ', '月島楓', 'クラシック'),
  ('Desert Lines', 'The Wanderers', 'Folk'),
  ('Summer Static', 'Citrus Club', 'Pop'),
];

const _titles = [
  ['Blue Hour', 'Paper Moon', '真夜中のパレード', 'Afterglow', 'Starlight Express'],
  ['Lighthouse', 'Northern Wind', 'Harbor Lights', 'Ghost Ship'],
  ['夕凪', 'ルー=ガルーガール', '風の通り道', 'セピアの約束', '1 Second'],
  ['Autumn Leaves', 'Blue in Green', 'So What', 'Round Midnight'],
  ['Ultraviolet', 'Signal Lost', 'Prism', 'Neon Heart', 'Afterimage'],
  ['モノクローム', '黒塗り世界宛て書簡', 'ビビビビ', '透明な嘘'],
  ['Rain on Neon', 'Circuit Love', 'Tokyo 2049'],
  ['桜色のワルツ', '月の光', 'ノクターン'],
  ['Desert Rose', 'Long Road Home', 'Dust & Gold'],
  ['Lemonade', 'Summer Static', 'Pool Party', '#Selfie'],
];

List<Song> _sampleSongs() {
  final list = <Song>[];
  var id = 1;
  for (var a = 0; a < _albums.length; a++) {
    final (album, artist, genre) = _albums[a];
    for (var t = 0; t < _titles[a].length; t++) {
      list.add(Song(
        id: id++,
        title: _titles[a][t],
        artist: artist,
        album: album,
        albumArtist: artist,
        genre: genre,
        path: '/storage/emulated/0/Music/$artist/$album/${_titles[a][t]}.flac',
        albumId: a + 1,
        durationMs: 150000 + (id * 37731) % 150000,
        track: t + 1,
        disc: 1,
        year: 2015 + a,
        dateAdded: 1700000000 + a * 86400 * 7,
        bitrate: [320000, 256000, 900000, 1411000][id % 4],
        size: 8000000 + id * 13371,
      ));
    }
  }
  return list;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final root = Directory.current.path;
    // 日本語フォント（CI でダウンロードしたもの）
    await _loadFont('Roboto', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        '$root/screenshots/fonts/IBMPlexSansJP-$w.ttf',
    ]);
    final flutterRoot = Platform.environment['FLUTTER_ROOT'] ?? '';
    await _loadFont('MaterialIcons', [
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);

    SharedPreferences.setMockInitialValues({});
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // ジャケット：見本画像を返す
    messenger.setMockMethodCallHandler(const MethodChannel('melodia/library'), (call) async {
      if (call.method == 'artwork') {
        final albumId = (call.arguments['albumId'] as num).toInt();
        return '$root/test/fixtures/art_${(albumId - 1) % 10}.png';
      }
      if (call.method == 'hasAllFilesAccess') return true;
      return null;
    });
    for (final ch in [
      'com.ryanheise.audio_session',
      'com.ryanheise.android_audio_manager',
      'com.ryanheise.av_audio_session',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
    }

    await UserData.instance.init();
    final songs = _sampleSongs();
    LibraryStore.instance.debugSetSongs(songs);
    final data = UserData.instance;
    for (final s in songs.take(12)) {
      data.recordPlay(s.id);
    }
    for (var i = 0; i < 25; i++) {
      data.recordPlay(songs[(i * 7) % songs.length].id);
    }
    for (final id in [1, 3, 9, 14, 22, 30]) {
      data.toggleFavorite(id);
    }
    final p1 = data.createPlaylist('ドライブ用');
    data.addToPlaylist(p1, [1, 5, 9, 13, 17, 21, 25]);
    final p2 = data.createPlaylist('夜に聴く');
    data.addToPlaylist(p2, [14, 15, 16, 30, 31]);
    data.createPlaylist('作業用 BGM');

    AlbumPageLink.build = (album) => AlbumDetailScreen(album: album);
    ArtistPageLink.build = (artist) => ArtistDetailScreen(artist: artist);
    NowPlayingLink.open = openNowPlaying;
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 500));
    }
  }

  Future<void> shot(WidgetTester t, String name) async {
    await settle(t);
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('shots/$name.png'));
  }

  Future<void> phone(WidgetTester t, {bool dark = false}) async {
    t.view.physicalSize = const Size(1179, 2556);
    t.view.devicePixelRatio = 3;
    t.view.padding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
    t.view.viewPadding = const FakeViewPadding(top: 59 * 3, bottom: 34 * 3);
    t.platformDispatcher.platformBrightnessTestValue =
        dark ? Brightness.dark : Brightness.light;
  }

  for (final dark in [false, true]) {
    final suffix = dark ? '_dark' : '';
    testWidgets('screens$suffix', (t) async {
      // テストでは影が描かれない設定になっているので、実機と同じに戻す
      debugDisableShadows = false;
      // 小さなはみ出しなどで止めずに、最後まで画像を作る（内容はログに残す）
      final original = FlutterError.onError;
      FlutterError.onError = (d) => debugPrint('⚠ ${d.exceptionAsString()}');
      addTearDown(() {
        FlutterError.onError = original;
        debugDisableShadows = true;
      });
      await phone(t, dark: dark);
      final pc = PlayerController.instance;
      pc.debugSetCurrent(null);
      AppNav.currentTab.value = 0;
      await t.pumpWidget(const MelodiaApp());
      // 見本のジャケットを先に読み込んでおく（画像が間に合わないのを防ぐ）
      final ctx = t.element(find.byType(HomeShell));
      await t.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          final f = File('${Directory.current.path}/test/fixtures/art_$i.png');
          await precacheImage(FileImage(f), ctx);
          await precacheImage(ResizeImage(FileImage(f), width: 300), ctx);
        }
      });
      await shot(t, '01_home$suffix');

      AppNav.currentTab.value = 1;
      await shot(t, '02_library$suffix');
      AppNav.currentTab.value = 2;
      await shot(t, '03_playlists$suffix');
      AppNav.currentTab.value = 3;
      await shot(t, '04_search$suffix');
      AppNav.currentTab.value = 0;

      final store = LibraryStore.instance;
      AppNav.pushInCurrentTab(AlbumDetailScreen(album: store.albums.firstWhere((a) => a.id == 3)));
      await shot(t, '05_album$suffix');
      AppNav.tabKeys[0].currentState!.pop();
      await settle(t);

      pc.debugSetCurrent(store.songs.firstWhere((s) => s.albumId == 1));
      await shot(t, '06_home_mini$suffix');

      openNowPlaying(t.element(find.byType(HomeShell)));
      await shot(t, '07_now_playing$suffix');
      // キュー
      await t.tap(find.byIcon(Icons.format_list_bulleted_rounded).last);
      await shot(t, '08_queue$suffix');
      Navigator.of(t.element(find.byType(NowPlayingScreen))).pop();
      await settle(t);

      // 後片付け（次のテストのため）
      pc.debugSetCurrent(null);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      FlutterError.onError = original;
      debugDisableShadows = true;
    });
  }
}
