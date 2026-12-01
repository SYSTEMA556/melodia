import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'library_store.dart';
import 'player.dart';
import 'screens/coverflow.dart';
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/now_playing.dart';
import 'screens/search.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.systema556.melodia.channel.audio',
    androidNotificationChannelName: '音楽の再生',
    androidNotificationOngoing: true,
    notificationColor: accent,
  );
  await UserData.instance.init();
  await PlayerController.instance.init();

  // 画面同士のつながりを登録
  AlbumPageLink.build = (album) => AlbumDetailScreen(album: album);
  ArtistPageLink.build = (artist) => ArtistDetailScreen(artist: artist);
  NowPlayingLink.open = openNowPlaying;

  runApp(const MelodiaApp());
  LibraryStore.instance.load();
}

class MelodiaApp extends StatelessWidget {
  const MelodiaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Melodia',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _roots = <Widget>[
    HomeScreen(),
    CoverFlowScreen(),
    LibraryScreen(),
    SearchScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: AppNav.currentTab,
      builder: (context, tab, _) {
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final nav = AppNav.tabKeys[tab].currentState;
            if (nav != null && nav.canPop()) {
              nav.pop();
            } else if (tab != 0) {
              AppNav.currentTab.value = 0;
            } else {
              SystemNavigator.pop();
            }
          },
          child: Scaffold(
            body: ListenableBuilder(
              listenable: LibraryStore.instance,
              builder: (context, _) {
                final store = LibraryStore.instance;
                if (store.status != LibraryStatus.ready) {
                  return _LibraryGate(store: store);
                }
                return IndexedStack(
                  index: tab,
                  children: [
                    for (var i = 0; i < _roots.length; i++)
                      Navigator(
                        key: AppNav.tabKeys[i],
                        onGenerateRoute: (_) =>
                            MaterialPageRoute(builder: (_) => _roots[i]),
                      ),
                  ],
                );
              },
            ),
            bottomNavigationBar: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MiniPlayer(),
                NavigationBar(
                  selectedIndex: tab,
                  onDestinationSelected: (i) {
                    if (i == tab) {
                      AppNav.tabKeys[i].currentState
                          ?.popUntil((r) => r.isFirst);
                    } else {
                      AppNav.currentTab.value = i;
                    }
                  },
                  destinations: const [
                    NavigationDestination(
                        icon: Icon(Icons.home_rounded), label: 'ホーム'),
                    NavigationDestination(
                        icon: Icon(Icons.view_carousel_rounded),
                        label: 'カバーフロー'),
                    NavigationDestination(
                        icon: Icon(Icons.library_music_rounded),
                        label: 'ライブラリ'),
                    NavigationDestination(
                        icon: Icon(Icons.search_rounded), label: '検索'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// 読み込み中・権限なし・エラーの表示
class _LibraryGate extends StatelessWidget {
  final LibraryStore store;
  const _LibraryGate({required this.store});

  @override
  Widget build(BuildContext context) {
    Widget body;
    switch (store.status) {
      case LibraryStatus.noPermission:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.library_music_rounded, size: 72, color: accent),
            const SizedBox(height: 16),
            const Text('音楽ライブラリへのアクセス',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('端末に保存されている曲を表示するには、\n音楽ファイルへのアクセスを許可してください。',
                textAlign: TextAlign.center,
                style: TextStyle(color: subtleColor(context))),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => store.load(),
              child: const Text('許可する'),
            ),
          ],
        );
      case LibraryStatus.error:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 64, color: accent),
            const SizedBox(height: 12),
            Text('読み込みに失敗しました\n${store.errorMessage ?? ''}',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: () => store.load(), child: const Text('再試行')),
          ],
        );
      default:
        body = const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: accent),
            SizedBox(height: 16),
            Text('ライブラリを読み込んでいます…'),
          ],
        );
    }
    return SafeArea(
        child: Center(
            child: Padding(padding: const EdgeInsets.all(32), child: body)));
  }
}
