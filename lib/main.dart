import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'beat.dart';
import 'design.dart';
import 'desktop/desktop_app.dart';
import 'library_store.dart';
import 'player.dart';
import 'screens/home.dart';
import 'screens/library.dart';
import 'screens/now_playing.dart';
import 'screens/playlists.dart';
import 'screens/search.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows は PC 用の画面で起動
  if (Platform.isWindows) {
    await runDesktop();
    return;
  }
  // 画面の端まで使う（ステータスバー・ナビゲーションバーの後ろにも描く）
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
  ));
  await UserData.instance.init();
  // 通知・Bluetooth・Android Auto との接続もここで行う
  await PlayerController.instance.init(notificationColor: accent);
  BeatEngine.instance.start();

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
      title: 'barefoot',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  static const _roots = <Widget>[
    HomeScreen(),
    LibraryScreen(),
    PlaylistsScreen(),
    SearchScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android Auto から先に起動していた場合は、画面を開いた時に読み直す
    final store = LibraryStore.instance;
    if (state == AppLifecycleState.resumed &&
        (store.fromCache || store.status == LibraryStatus.error)) {
      store.load();
    }
  }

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
            // 一覧はタブバーの後ろまで続き、タブバーはすりガラスで透ける
            extendBody: true,
            bottomNavigationBar: _GlassBottomBar(tab: tab),
          ),
        );
      },
    );
  }
}

/// 下のすりガラス：ミニプレーヤー＋タブ
class _GlassBottomBar extends StatelessWidget {
  final int tab;
  const _GlassBottomBar({required this.tab});

  static const _items = [
    (Icons.home_rounded, Icons.home_outlined, 'ホーム'),
    (Icons.library_music_rounded, Icons.library_music_outlined, 'ライブラリ'),
    (Icons.queue_music_rounded, Icons.queue_music_outlined, 'プレイリスト'),
    (Icons.search_rounded, Icons.search_rounded, '検索'),
  ];

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final idle = dark ? Colors.white54 : const Color(0xFF8E8E93);
    return Glass(
      opacity: 0.80,
      border: Border(top: BorderSide(color: hairline(context), width: 0.5)),
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MiniPlayer(),
            SizedBox(
              height: 54,
              child: Row(
                children: [
                  for (var i = 0; i < _items.length; i++)
                    Expanded(
                      child: Pressable(
                        scale: 0.88,
                        onTap: () {
                          if (i == tab) {
                            AppNav.tabKeys[i].currentState?.popUntil((r) => r.isFirst);
                          } else {
                            AppNav.currentTab.value = i;
                          }
                        },
                        child: Semantics(
                          selected: i == tab,
                          button: true,
                          label: _items[i].$3,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                                child: Icon(
                                  i == tab ? _items[i].$1 : _items[i].$2,
                                  key: ValueKey(i == tab),
                                  size: 26,
                                  color: i == tab ? accent : idle,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(_items[i].$3,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: i == tab ? FontWeight.w700 : FontWeight.w500,
                                    color: i == tab ? accent : idle,
                                  )),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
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
