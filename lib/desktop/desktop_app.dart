import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;

import '../library_store.dart';
import '../models.dart';
import '../widgets.dart' show ArtworkView;
import 'desktop_actions.dart';
import 'phone_sync.dart';
import 'sd_transfer_dialog.dart';
import 'desktop_library.dart';
import 'desktop_player.dart';
import 'desktop_views.dart';
import 'palette.dart';
import 'song_table.dart';

/// Windows 版の起動
Future<void> runDesktop() async {
  MediaKit.ensureInitialized();
  await UserData.instance.init();
  await DesktopPlayer.instance.init();
  runApp(const DesktopApp());
  unawaited(LibraryStore.instance.load());
}

ThemeData _theme(Brightness b) {
  final p = b == Brightness.dark ? Palette.darkPalette : Palette.light;
  return ThemeData(
    useMaterial3: true,
    brightness: b,
    fontFamily: deskFont,
    fontFamilyFallback: deskFontFallback,
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF3A6FC8),
      brightness: b,
    ),
    scaffoldBackgroundColor: p.tableBg,
    visualDensity: VisualDensity.compact,
    splashFactory: NoSplash.splashFactory,
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.all(8),
      radius: const Radius.circular(4),
    ),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 600)),
    popupMenuTheme: PopupMenuThemeData(
      textStyle: TextStyle(fontSize: 13, color: p.tableText, fontFamily: deskFont),
    ),
  );
}

class DesktopApp extends StatelessWidget {
  const DesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: UserData.instance,
      builder: (context, _) => MaterialApp(
        title: 'barefoot',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: switch (UserData.instance.desktopTheme) {
          1 => ThemeMode.light,
          2 => ThemeMode.dark,
          _ => ThemeMode.system,
        },
        home: const DesktopShell(),
      ),
    );
  }
}

/// 左のサイドバーで選ぶ画面
class DeskView {
  final String kind;
  final String? arg;
  const DeskView(this.kind, [this.arg]);

  @override
  bool operator ==(Object other) =>
      other is DeskView && other.kind == kind && other.arg == arg;

  @override
  int get hashCode => Object.hash(kind, arg);
}

enum RightPane { none, lyrics, queue }

class DesktopShell extends StatefulWidget {
  const DesktopShell({super.key});

  @override
  State<DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends State<DesktopShell> {
  final store = LibraryStore.instance;
  final data = UserData.instance;
  final player = DesktopPlayer.instance;
  final search = TextEditingController();
  final searchFocus = FocusNode();

  DeskView view = const DeskView('songs');
  Album? openAlbum;
  String? browseInitial;
  RightPane pane = RightPane.none;
  String query = '';
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_globalKey);
    store.addListener(_refresh);
    data.addListener(_refresh);
    player.warning.addListener(_showWarning);
  }

  void _showWarning() {
    final w = player.warning.value;
    if (w == null || !mounted) return;
    deskToast(context, w);
    player.warning.value = null;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_globalKey);
    player.warning.removeListener(_showWarning);
    store.removeListener(_refresh);
    data.removeListener(_refresh);
    search.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _go(DeskView v, {String? initial}) {
    setState(() {
      view = v;
      openAlbum = null;
      browseInitial = initial;
    });
  }

  void _openAlbum(Album a) => setState(() {
        if (view.kind != 'albums') view = const DeskView('albums');
        openAlbum = a;
      });

  void _openArtist(String name) => _go(const DeskView('artists'), initial: name);

  bool get _typing {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// アプリ全体のキー操作
  bool _globalKey(KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return false;
    if (ModalRoute.of(context)?.isCurrent == false) return false; // ダイアログ表示中
    final kb = HardwareKeyboard.instance;
    final k = e.logicalKey;
    final ctrl = kb.isControlPressed;
    if (k == LogicalKeyboardKey.space && !_typing && e is KeyDownEvent) {
      player.playOrPause();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyF) {
      searchFocus.requestFocus();
      search.selection = TextSelection(baseOffset: 0, extentOffset: search.text.length);
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.keyL) {
      SongTable.revealCurrent.value++;
      return true;
    }
    if (ctrl && kb.isShiftPressed && k == LogicalKeyboardKey.arrowRight) {
      player.seekBy(const Duration(seconds: 10));
      return true;
    }
    if (ctrl && kb.isShiftPressed && k == LogicalKeyboardKey.arrowLeft) {
      player.seekBy(const Duration(seconds: -10));
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.arrowRight && e is KeyDownEvent) {
      player.next();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.arrowLeft && e is KeyDownEvent) {
      player.previous();
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.arrowUp) {
      player.setVolume(player.volume + 5);
      return true;
    }
    if (ctrl && k == LogicalKeyboardKey.arrowDown) {
      player.setVolume(player.volume - 5);
      return true;
    }
    if (k == LogicalKeyboardKey.escape && query.isNotEmpty) {
      search.clear();
      _setQuery('');
      return true;
    }
    return false;
  }

  void _setQuery(String q) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => query = q.trim().toLowerCase());
    });
  }

  // ---------- 表示する曲 ----------

  List<Song> _ids(Iterable<int> ids) => ids.map(store.songById).whereType<Song>().toList();

  List<Song> _filter(List<Song> songs) {
    if (query.isEmpty) return songs;
    return songs
        .where((s) =>
            s.title.toLowerCase().contains(query) ||
            s.artist.toLowerCase().contains(query) ||
            s.album.toLowerCase().contains(query))
        .toList();
  }

  Widget _main(Palette p) {
    if (store.songs.isEmpty) return _emptyLibrary(p);
    switch (view.kind) {
      case 'songs':
        return SongTable(
          songs: query.isEmpty ? store.songs : store.search(query),
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'albums':
        final a = openAlbum;
        if (a != null) {
          final fresh = store.albumById(a.id);
          if (fresh != null) {
            return AlbumDetail(
              album: fresh,
              onBack: () => setState(() => openAlbum = null),
              onOpenArtist: _openArtist,
            );
          }
        }
        final albums = query.isEmpty
            ? store.albums
            : store.albums
                .where((x) =>
                    x.title.toLowerCase().contains(query) ||
                    x.artist.toLowerCase().contains(query))
                .toList();
        return AlbumGrid(albums: albums, onOpen: _openAlbum);
      case 'artists':
        return GroupBrowser(
          key: const ValueKey('artists'),
          title: 'アーティスト',
          icon: Icons.person_rounded,
          groups: groupSongs(_filter(store.songs), (s) => s.displayAlbumArtist),
          initial: browseInitial,
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'genres':
        return GroupBrowser(
          key: const ValueKey('genres'),
          title: 'ジャンル',
          icon: Icons.category_rounded,
          groups: groupSongs(_filter(store.songs), (s) => s.genre),
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'folders':
        return GroupBrowser(
          key: const ValueKey('folders'),
          title: 'フォルダ',
          icon: Icons.folder_rounded,
          groups: groupSongs(_filter(store.songs), (s) => s.folder),
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'dups':
        return const DuplicatesView();
      case 'favorites':
        return SongTable(
          songs: _filter(store.songs.where((s) => data.isFavorite(s.id)).toList()),
          emptyText: '曲の ★ をクリックするとお気に入りに入ります',
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'most':
        return SongTable(
          songs: _filter(_ids(data.mostPlayed)),
          numbered: true,
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'recent':
        return SongTable(
          songs: _filter(_ids(data.recent)),
          numbered: true,
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'added':
        final list = [...store.songs]..sort((a, b) => b.dateAdded.compareTo(a.dateAdded));
        return SongTable(
          songs: _filter(list.take(500).toList()),
          numbered: true,
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
      case 'playlist':
        final pl = data.playlists.where((x) => x.id == view.arg).firstOrNull;
        if (pl == null) return const SizedBox();
        return SongTable(
          songs: _filter(_ids(pl.songIds)),
          numbered: true,
          playlist: pl,
          emptyText: '曲をここ（左のプレイリスト名）へドラッグして追加できます',
          onOpenAlbum: _openAlbum,
          onOpenArtist: _openArtist,
        );
    }
    return const SizedBox();
  }

  List<Song> _currentSongs() {
    switch (view.kind) {
      case 'songs':
        return query.isEmpty ? store.songs : store.search(query);
      case 'albums':
        return openAlbum != null
            ? (store.albumById(openAlbum!.id)?.songs ?? const [])
            : _filter(store.songs);
      case 'favorites':
        return store.songs.where((s) => data.isFavorite(s.id)).toList();
      case 'most':
        return _ids(data.mostPlayed);
      case 'recent':
        return _ids(data.recent);
      case 'playlist':
        final pl = data.playlists.where((x) => x.id == view.arg).firstOrNull;
        return pl == null ? const [] : _ids(pl.songIds);
      default:
        return _filter(store.songs);
    }
  }

  Widget _emptyLibrary(Palette p) {
    return ValueListenableBuilder<(int, int)?>(
      valueListenable: DesktopLibrary.progress,
      builder: (context, prog, _) {
        return Container(
          color: p.tableBg,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.library_music_rounded, size: 72, color: p.tableSub),
              const SizedBox(height: 12),
              if (prog != null) ...[
                Text(
                    prog.$2 == 0
                        ? '曲のファイルを探しています…'
                        : '曲を読み込んでいます… ${prog.$1} / ${prog.$2}',
                    style: TextStyle(color: p.tableText, fontSize: 15)),
                const SizedBox(height: 10),
                SizedBox(
                  width: 320,
                  child: LinearProgressIndicator(
                      value: prog.$2 == 0 ? null : prog.$1 / prog.$2),
                ),
              ] else ...[
                Text('曲が見つかりません', style: TextStyle(color: p.tableText, fontSize: 16)),
                const SizedBox(height: 6),
                Text('設定で、音楽が入っているフォルダを追加してください',
                    style: TextStyle(color: p.tableSub)),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => showDeskSettings(context),
                  icon: const Icon(Icons.settings_rounded),
                  label: const Text('設定を開く'),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Scaffold(
      body: Column(
        children: [
          _Toolbar(
            search: search,
            searchFocus: searchFocus,
            onSearch: _setQuery,
            pane: pane,
            onPane: (v) => setState(() => pane = pane == v ? RightPane.none : v),
          ),
          Expanded(
            child: Row(
              children: [
                _Sidebar(
                  view: view,
                  onSelect: (v) => _go(v),
                  onArtwork: () => setState(
                      () => pane = pane == RightPane.lyrics ? RightPane.none : RightPane.lyrics),
                ),
                VerticalDivider(width: 1, color: p.toolbarLine),
                Expanded(child: _main(p)),
                if (pane != RightPane.none) ...[
                  VerticalDivider(width: 1, color: p.tableLine),
                  SizedBox(
                    width: 320,
                    child: pane == RightPane.lyrics ? const LyricsPane() : const QueuePane(),
                  ),
                ],
              ],
            ),
          ),
          _StatusBar(summary: summaryOf(_currentSongs())),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------
// 上のツールバー（再生ボタン・音量・液晶・検索）
// ------------------------------------------------------------

class _Toolbar extends StatelessWidget {
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearch;
  final RightPane pane;
  final ValueChanged<RightPane> onPane;

  const _Toolbar({
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.pane,
    required this.onPane,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final player = DesktopPlayer.instance;
    return Container(
      height: 74,
      decoration: BoxDecoration(
        gradient: p.vertical(p.toolbarTop, p.toolbarBottom),
        border: Border(bottom: BorderSide(color: p.toolbarLine)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          ListenableBuilder(
            listenable: player,
            builder: (context, _) => Row(children: [
              GlossButton(
                icon: Icons.fast_rewind_rounded,
                tooltip: '前の曲（長押しで巻き戻し）',
                onPressed: player.previous,
                onLongPressStart: () => player.startScan(forward: false),
                onLongPressEnd: player.stopScan,
              ),
              const SizedBox(width: 6),
              GlossButton(
                icon: player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: 44,
                tooltip: '再生／一時停止（スペース）',
                onPressed: player.playOrPause,
              ),
              const SizedBox(width: 6),
              GlossButton(
                icon: Icons.fast_forward_rounded,
                tooltip: '次の曲（長押しで早送り）',
                onPressed: player.next,
                onLongPressStart: () => player.startScan(forward: true),
                onLongPressEnd: player.stopScan,
              ),
              const SizedBox(width: 14),
              Icon(Icons.volume_mute_rounded, size: 16, color: p.buttonIcon),
              SizedBox(
                width: 110,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    overlayShape: SliderComponentShape.noOverlay,
                  ),
                  child: Slider(
                    value: player.volume,
                    min: 0,
                    max: 100,
                    onChanged: player.setVolume,
                  ),
                ),
              ),
              Icon(Icons.volume_up_rounded, size: 16, color: p.buttonIcon),
            ]),
          ),
          const SizedBox(width: 16),
          const Expanded(child: Center(child: _Lcd())),
          const SizedBox(width: 16),
          GlossButton(
            icon: Icons.lyrics_outlined,
            size: 30,
            tooltip: '歌詞・アートワーク',
            active: pane == RightPane.lyrics,
            onPressed: () => onPane(RightPane.lyrics),
          ),
          const SizedBox(width: 6),
          GlossButton(
            icon: Icons.format_list_bulleted_rounded,
            size: 30,
            tooltip: '次に再生',
            active: pane == RightPane.queue,
            onPressed: () => onPane(RightPane.queue),
          ),
          const SizedBox(width: 6),
          ListenableBuilder(
            listenable: UserData.instance,
            builder: (context, _) => GlossButton(
              icon: Icons.equalizer_rounded,
              size: 30,
              tooltip: 'イコライザー・クロスフィード',
              active: UserData.instance.deskEqEnabled || UserData.instance.deskCrossfeed > 0,
              onPressed: () => showEqualizerDialog(context),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 220,
            height: 30,
            child: TextField(
              controller: search,
              focusNode: searchFocus,
              onChanged: onSearch,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                hintText: '検索（Ctrl+F）',
                isDense: true,
                filled: true,
                fillColor: p.dark ? const Color(0xFF1E1F22) : Colors.white,
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: search,
                  builder: (context, v, _) => v.text.isEmpty
                      ? const SizedBox()
                      : InkWell(
                          onTap: () {
                            search.clear();
                            onSearch('');
                          },
                          child: const Icon(Icons.cancel_rounded, size: 16),
                        ),
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: p.buttonBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                  borderSide: BorderSide(color: p.buttonBorder),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// iTunes の「液晶」部分：曲名・アーティスト・再生位置
class _Lcd extends StatefulWidget {
  const _Lcd();

  @override
  State<_Lcd> createState() => _LcdState();
}

class _LcdState extends State<_Lcd> {
  double? dragging;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final player = DesktopPlayer.instance;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560, minWidth: 260),
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          gradient: p.vertical(p.lcdTop, p.lcdBottom),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.lcdBorder),
          boxShadow: const [
            BoxShadow(color: Color(0x22000000), blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        child: ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            final s = player.current;
            if (s == null) {
              return Center(
                child: Text('barefoot',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w300,
                        letterSpacing: 3,
                        color: p.lcdSub)),
              );
            }
            return Row(
              children: [
                Padding(
                  padding: const EdgeInsets.all(5),
                  child: ArtworkView(song: s, size: 46, radius: 3, resolution: 120),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w700, color: p.lcdText)),
                        Text('${s.artist} — ${s.album}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: p.lcdSub)),
                        _progress(p, player),
                      ],
                    ),
                  ),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _small(
                      icon: Icons.shuffle_rounded,
                      active: player.shuffle,
                      tooltip: 'シャッフル',
                      onTap: () => player.setShuffle(!player.shuffle),
                      p: p,
                    ),
                    _small(
                      icon: player.repeat == DeskRepeat.one
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                      active: player.repeat != DeskRepeat.off,
                      tooltip: 'リピート（オフ→全曲→1曲）',
                      onTap: player.cycleRepeat,
                      p: p,
                    ),
                  ],
                ),
                const SizedBox(width: 6),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _small({
    required IconData icon,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
    required Palette p,
  }) =>
      Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(icon, size: 16, color: active ? p.selectBottom : p.lcdSub.withValues(alpha: 0.6)),
          ),
        ),
      );

  Widget _progress(Palette p, DesktopPlayer player) {
    return ValueListenableBuilder<Duration>(
      valueListenable: player.position,
      builder: (context, pos, _) {
        final dur = player.duration > Duration.zero
            ? player.duration
            : (player.current?.duration ?? Duration.zero);
        final max = dur.inMilliseconds.toDouble();
        final value = (dragging ?? pos.inMilliseconds.toDouble()).clamp(0.0, max <= 0 ? 1.0 : max);
        final shown = Duration(milliseconds: value.toInt());
        final style = TextStyle(fontSize: 10.5, color: p.lcdSub, fontFeatures: const []);
        return SizedBox(
          height: 16,
          child: Row(
            children: [
              SizedBox(width: 44, child: Text(formatDuration(shown), style: style, textAlign: TextAlign.right)),
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: player.scanSpeed,
                  builder: (context, speed, _) => speed != 0
                      ? Center(
                          child: Text(speed > 0 ? '▶▶ ×$speed' : '◀◀ ×${-speed}',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.lcdText)))
                      : SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            activeTrackColor: p.lcdText.withValues(alpha: 0.7),
                            inactiveTrackColor: p.lcdSub.withValues(alpha: 0.25),
                            thumbColor: p.lcdText,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                            overlayShape: SliderComponentShape.noOverlay,
                          ),
                          child: Slider(
                            value: value,
                            min: 0,
                            max: max <= 0 ? 1.0 : max,
                            onChanged: (v) => setState(() => dragging = v),
                            onChangeEnd: (v) {
                              player.seek(Duration(milliseconds: v.toInt()));
                              setState(() => dragging = null);
                            },
                          ),
                        ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text('-${formatDuration(dur - shown < Duration.zero ? Duration.zero : dur - shown)}',
                    style: style),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------
// 左のサイドバー
// ------------------------------------------------------------

class _Sidebar extends StatelessWidget {
  final DeskView view;
  final ValueChanged<DeskView> onSelect;
  final VoidCallback onArtwork;
  const _Sidebar({required this.view, required this.onSelect, required this.onArtwork});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final data = UserData.instance;
    Widget header(String text, {Widget? trailing}) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 14, 6, 4),
          child: Row(children: [
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: p.sidebarHeader)),
            ),
            if (trailing != null) trailing,
          ]),
        );

    Widget item(DeskView v, IconData icon, String label,
        {Color? iconColor, Playlist? playlist}) {
      final active = v == view;
      final tile = GestureDetector(
        onSecondaryTapDown: playlist == null
            ? null
            : (d) => _playlistMenu(context, playlist, d.globalPosition),
        child: InkWell(
          onTap: () => onSelect(v),
          onDoubleTap: playlist == null
              ? null
              : () => DesktopPlayer.instance.playSongs(
                  playlist.songIds.map(LibraryStore.instance.songById).whereType<Song>().toList(),
                  shuffle: false),
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration:
                active ? BoxDecoration(gradient: p.vertical(p.selectTop, p.selectBottom)) : null,
            child: Row(children: [
              Icon(icon, size: 16, color: active ? Colors.white : (iconColor ?? p.sidebarHeader)),
              const SizedBox(width: 9),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12.5,
                        color: active ? Colors.white : p.sidebarText,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w400)),
              ),
            ]),
          ),
        ),
      );
      if (playlist == null) return tile;
      // 曲をドラッグしてきたらプレイリストに追加
      return DragTarget<DragSongs>(
        onAcceptWithDetails: (d) => deskAddToPlaylist(context, playlist, d.data.songs),
        builder: (context, cand, _) => Container(
          decoration: cand.isNotEmpty
              ? BoxDecoration(border: Border.all(color: p.selectBottom, width: 2))
              : null,
          child: tile,
        ),
      );
    }

    return Container(
      width: 220,
      color: p.sidebar,
      child: Column(
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: data,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  header('ライブラリ'),
                  item(const DeskView('songs'), Icons.music_note_rounded, '曲'),
                  item(const DeskView('albums'), Icons.album_rounded, 'アルバム'),
                  item(const DeskView('artists'), Icons.mic_external_on_rounded, 'アーティスト'),
                  item(const DeskView('genres'), Icons.category_rounded, 'ジャンル'),
                  item(const DeskView('folders'), Icons.folder_rounded, 'フォルダ'),
                  item(const DeskView('dups'), Icons.copy_all_rounded, '重複している曲'),
                  header('自動プレイリスト'),
                  item(const DeskView('favorites'), Icons.star_rounded, 'お気に入り',
                      iconColor: const Color(0xFFE0A100)),
                  item(const DeskView('most'), Icons.trending_up_rounded, 'よく聴く曲',
                      iconColor: p.accent),
                  item(const DeskView('recent'), Icons.history_rounded, '最近再生した曲',
                      iconColor: const Color(0xFF6E6BE6)),
                  item(const DeskView('added'), Icons.new_releases_rounded, '最近追加した曲',
                      iconColor: const Color(0xFF2EA6BD)),
                  header('プレイリスト',
                      trailing: IconButton(
                        tooltip: '新規プレイリスト',
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.add_rounded, color: p.sidebarHeader),
                        onPressed: () async {
                          final name = await deskAskText(context,
                              title: '新規プレイリスト', hint: 'プレイリスト名');
                          if (name == null || name.trim().isEmpty) return;
                          final pl = data.createPlaylist(name.trim());
                          onSelect(DeskView('playlist', pl.id));
                        },
                      )),
                  for (final pl in data.playlists)
                    item(DeskView('playlist', pl.id), Icons.queue_music_rounded, pl.name,
                        playlist: pl),
                  // ここへドラッグすると新しいプレイリスト
                  DragTarget<DragSongs>(
                    onAcceptWithDetails: (d) => deskAddToPlaylist(context, null, d.data.songs),
                    builder: (context, cand, _) => Container(
                      height: 30,
                      margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: cand.isNotEmpty ? p.selectBottom : p.sidebarHeader.withValues(alpha: 0.4),
                            width: cand.isNotEmpty ? 2 : 1),
                      ),
                      child: Text('ここへドラッグで新規プレイリスト',
                          style: TextStyle(fontSize: 11, color: p.sidebarHeader)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 左下のアートワーク（クリックで歌詞パネル）
          ListenableBuilder(
            listenable: DesktopPlayer.instance,
            builder: (context, _) {
              final s = DesktopPlayer.instance.current;
              if (s == null) return const SizedBox();
              return GestureDetector(
                onTap: onArtwork,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: p.sidebarHeader.withValues(alpha: 0.3))),
                    ),
                    child: ArtworkView(song: s, size: 200, radius: 4, shadow: true, resolution: 400),
                  ),
                ),
              );
            },
          ),
          // 下のボタン列
          Container(
            height: 30,
            decoration: BoxDecoration(
              gradient: p.vertical(p.statusTop, p.statusBottom),
              border: Border(top: BorderSide(color: p.toolbarLine.withValues(alpha: 0.5))),
            ),
            child: Row(children: [
              IconButton(
                tooltip: '設定',
                iconSize: 16,
                icon: Icon(Icons.settings_rounded, color: p.statusText),
                onPressed: () => showDeskSettings(context),
              ),
              IconButton(
                tooltip: 'ライブラリを読み直す',
                iconSize: 16,
                icon: Icon(Icons.refresh_rounded, color: p.statusText),
                onPressed: () => LibraryStore.instance.load(),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Future<void> _playlistMenu(BuildContext context, Playlist pl, Offset at) async {
    final data = UserData.instance;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: const [
        PopupMenuItem(value: 'play', height: 34, child: Text('再生')),
        PopupMenuItem(value: 'shuffle', height: 34, child: Text('シャッフル再生')),
        PopupMenuItem(value: 'phone', height: 34, child: Text('プレイリストの曲をスマホに送る…')),
        PopupMenuItem(value: 'sd', height: 34, child: Text('プレイリストの曲をSDカードに転送…')),
        PopupMenuDivider(),
        PopupMenuItem(value: 'rename', height: 34, child: Text('名前を変更…')),
        PopupMenuItem(
            value: 'delete',
            height: 34,
            child: Text('プレイリストを削除', style: TextStyle(color: Colors.redAccent))),
      ],
    );
    if (!context.mounted || choice == null) return;
    final songs = pl.songIds.map(LibraryStore.instance.songById).whereType<Song>().toList();
    switch (choice) {
      case 'play':
        DesktopPlayer.instance.playSongs(songs, shuffle: false);
      case 'shuffle':
        DesktopPlayer.instance.playSongs(songs, shuffle: true);
      case 'phone':
        await deskSendToPhone(context, songs);
      case 'sd':
        await deskSendToSdCard(context, songs);
      case 'rename':
        final name = await deskAskText(context, title: '名前を変更', initial: pl.name);
        if (name != null && name.trim().isNotEmpty) data.renamePlaylist(pl, name.trim());
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text('「${pl.name}」を削除しますか？'),
            content: const Text('曲のファイルは消えません。'),
            actions: [
              TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('キャンセル')),
              FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('削除')),
            ],
          ),
        );
        if (ok == true) {
          data.deletePlaylist(pl);
          if (view == DeskView('playlist', pl.id)) onSelect(const DeskView('songs'));
        }
    }
  }
}

// ------------------------------------------------------------
// 下のステータスバー（「27,000曲、75日、180 GB」）
// ------------------------------------------------------------

class _StatusBar extends StatelessWidget {
  final String summary;
  const _StatusBar({required this.summary});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      height: 24,
      decoration: BoxDecoration(
        gradient: p.vertical(p.statusTop, p.statusBottom),
        border: Border(top: BorderSide(color: p.toolbarLine.withValues(alpha: 0.6))),
      ),
      child: ValueListenableBuilder<(int, int)?>(
        valueListenable: DesktopLibrary.progress,
        builder: (context, prog, _) {
          final text = prog == null
              ? summary
              : prog.$2 == 0
                  ? '$summary　｜　ファイルを確認しています…'
                  : '$summary　｜　読み込み中 ${prog.$1} / ${prog.$2}';
          return Center(
            child: Text(text, style: TextStyle(fontSize: 11.5, color: p.statusText)),
          );
        },
      ),
    );
  }
}

