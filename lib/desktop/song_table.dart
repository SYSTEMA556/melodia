import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../library_store.dart';
import '../models.dart';
import '../song_sort.dart';
import '../widgets.dart' show pickAlbumCover;
import 'desktop_actions.dart';
import 'phone_sync.dart';
import 'sd_transfer_dialog.dart';
import '../section_index.dart';
import 'desktop_library.dart';
import 'desktop_player.dart';
import 'palette.dart';

const double rowHeight = 22;

/// 表の列の定義
class DeskColumn {
  final String id;
  final String label;
  final double width;
  final SongSortKey? sort;
  final bool right;
  final bool hideable;
  const DeskColumn(this.id, this.label, this.width,
      {this.sort, this.right = false, this.hideable = true});
}

const deskColumns = <DeskColumn>[
  DeskColumn('playing', '', 26, hideable: false),
  DeskColumn('num', '#', 44, right: true, hideable: false),
  DeskColumn('title', '名前', 300, sort: SongSortKey.title, hideable: false),
  DeskColumn('time', '時間', 58, sort: SongSortKey.duration, right: true),
  DeskColumn('artist', 'アーティスト', 190, sort: SongSortKey.artist),
  DeskColumn('album', 'アルバム', 210, sort: SongSortKey.album),
  DeskColumn('genre', 'ジャンル', 110, sort: SongSortKey.genre),
  DeskColumn('year', '年', 52, sort: SongSortKey.year, right: true),
  DeskColumn('plays', '再生回数', 70, sort: SongSortKey.playCount, right: true),
  DeskColumn('bitrate', 'ビットレート', 86, sort: SongSortKey.bitrate, right: true),
  DeskColumn('added', '追加日', 96, sort: SongSortKey.dateAdded),
  DeskColumn('size', 'サイズ', 70, sort: SongSortKey.size, right: true),
  DeskColumn('fav', '★', 30),
];

/// 曲の表（iTunes の曲リスト）
/// ・列見出しクリックで並び替え（もう一度で逆順）、見出しの境目をドラッグで幅変更
/// ・クリック／Ctrl・Shift＋クリックで選択、ダブルクリックや Enter で再生
/// ・右クリックでメニュー、サイドバーのプレイリストへドラッグで追加
class SongTable extends StatefulWidget {
  final List<Song> songs;

  /// リストの並び順に意味がある（プレイリストなど）なら # 列を出す
  final bool numbered;

  /// プレイリストを表示しているなら、そのプレイリスト（削除はプレイリストから外す）
  final Playlist? playlist;
  final String emptyText;
  final void Function(Album album)? onOpenAlbum;
  final void Function(String artist)? onOpenArtist;

  const SongTable({
    super.key,
    required this.songs,
    this.numbered = false,
    this.playlist,
    this.emptyText = '曲がありません',
    this.onOpenAlbum,
    this.onOpenArtist,
  });

  /// 「再生中の曲を表示」の合図（Ctrl+L）
  static final ValueNotifier<int> revealCurrent = ValueNotifier(0);

  @override
  State<SongTable> createState() => _SongTableState();
}

class _SongTableState extends State<SongTable> {
  final focus = FocusNode(debugLabel: 'song-table');
  final scroll = ScrollController();
  final hscroll = ScrollController();
  SongSortKey? sortKey;
  bool desc = false;
  List<Song> view = [];
  Map<int, int> naturalIndex = {};
  final Set<int> sel = {};
  int anchor = -1;
  int cursor = -1;
  List<Song>? _builtFrom;
  List<IndexSection> sections = const [];
  bool _showJump = false;

  final player = DesktopPlayer.instance;
  final data = UserData.instance;

  @override
  void initState() {
    super.initState();
    _rebuildView();
    player.addListener(_onPlayer);
    data.coverVersion.addListener(_refresh);
    SongTable.revealCurrent.addListener(_reveal);
    focus.addListener(_refresh); // 選択色（青／灰）を切り替える
    data.addListener(_refresh); // お気に入り・再生回数の表示
    scroll.addListener(_updateJump);
  }

  /// 再生中の曲が表の中にあって、画面の外にある時だけ「再生中の曲へ」を出す
  void _updateJump() {
    var show = false;
    final cur = player.current;
    if (cur != null && scroll.hasClients) {
      final i = _indexOfCurrent(cur.id);
      if (i >= 0) {
        final top = i * rowHeight;
        final off = scroll.offset;
        show = top + rowHeight < off || top > off + scroll.position.viewportDimension;
      }
    }
    if (show != _showJump && mounted) setState(() => _showJump = show);
  }

  int? _idxFor;
  List<Song>? _idxList;
  int _idx = -1;
  int _indexOfCurrent(int id) {
    if (_idxFor != id || !identical(_idxList, view)) {
      _idxFor = id;
      _idxList = view;
      _idx = view.indexWhere((s) => s.id == id);
    }
    return _idx;
  }

  @override
  void didUpdateWidget(covariant SongTable old) {
    super.didUpdateWidget(old);
    if (!identical(old.songs, widget.songs) || old.numbered != widget.numbered) {
      if (old.playlist?.id != widget.playlist?.id) {
        sel.clear();
        cursor = -1;
        sortKey = null;
        scroll.jumpTo(0);
      }
      _rebuildView();
    }
  }

  @override
  void dispose() {
    player.removeListener(_onPlayer);
    data.coverVersion.removeListener(_refresh);
    data.removeListener(_refresh);
    SongTable.revealCurrent.removeListener(_reveal);
    focus.dispose();
    scroll.dispose();
    hscroll.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});
  void _onPlayer() {
    setState(() {});
    _updateJump();
  }

  void _rebuildView() {
    _builtFrom = widget.songs;
    naturalIndex = {};
    for (var i = 0; i < widget.songs.length; i++) {
      naturalIndex.putIfAbsent(widget.songs[i].id, () => i);
    }
    view = sortKey == null ? widget.songs : sortSongs(widget.songs, sortKey!, desc);
    sections = buildIndex(view, sortKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateJump());
    final ids = {for (final s in widget.songs) s.id};
    sel.removeWhere((id) => !ids.contains(id));
  }

  void _sortBy(DeskColumn c) {
    setState(() {
      if (c.id == 'num') {
        sortKey = null;
        desc = false;
      } else if (c.sort == null) {
        return;
      } else if (sortKey == c.sort) {
        desc = !desc;
      } else {
        sortKey = c.sort;
        desc = c.sort!.defaultDesc; // 数字の列は大きい順、文字の列は A→Z から
      }
      _rebuildView();
    });
    // 並び替えても、再生中の曲（無ければ選んでいる曲）を画面の真ん中に出す
    WidgetsBinding.instance.addPostFrameCallback((_) => _centerOnFocusSong());
  }

  void _centerOnFocusSong() {
    if (!scroll.hasClients) return;
    final cur = player.current;
    var i = cur == null ? -1 : view.indexWhere((s) => s.id == cur.id);
    if (i < 0 && sel.isNotEmpty) i = view.indexWhere((s) => sel.contains(s.id));
    if (i < 0) return;
    if (sel.isNotEmpty) cursor = view.indexWhere((s) => sel.contains(s.id));
    final vp = scroll.position.viewportDimension;
    scroll.jumpTo(max(0.0, min(i * rowHeight - (vp - rowHeight) / 2,
        scroll.position.maxScrollExtent)));
  }

  void _reveal() {
    final cur = player.current;
    if (cur == null || !scroll.hasClients) return;
    final i = view.indexWhere((s) => s.id == cur.id);
    if (i < 0) return;
    setState(() {
      sel
        ..clear()
        ..add(cur.id);
      cursor = i;
      anchor = i;
    });
    final viewport = scroll.position.viewportDimension;
    scroll.animateTo(
        max(0, min(i * rowHeight - viewport / 2, scroll.position.maxScrollExtent)),
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut);
  }

  List<Song> get selectedSongs => [for (final s in view) if (sel.contains(s.id)) s];

  // ---------- 選択 ----------

  void _tap(int i) {
    focus.requestFocus();
    final kb = HardwareKeyboard.instance;
    setState(() {
      final id = view[i].id;
      if (kb.isShiftPressed && anchor >= 0) {
        if (!kb.isControlPressed) sel.clear();
        final a = min(anchor, i), b = max(anchor, i);
        for (var k = a; k <= b; k++) {
          sel.add(view[k].id);
        }
      } else if (kb.isControlPressed) {
        if (!sel.remove(id)) sel.add(id);
        anchor = i;
      } else {
        sel
          ..clear()
          ..add(id);
        anchor = i;
      }
      cursor = i;
    });
  }

  void _play(int i) {
    player.playSongs(view, index: i);
  }

  void _moveCursor(int to, {bool extend = false}) {
    if (view.isEmpty) return;
    to = to.clamp(0, view.length - 1);
    setState(() {
      if (extend && anchor >= 0) {
        sel.clear();
        final a = min(anchor, to), b = max(anchor, to);
        for (var k = a; k <= b; k++) {
          sel.add(view[k].id);
        }
      } else {
        sel
          ..clear()
          ..add(view[to].id);
        anchor = to;
      }
      cursor = to;
    });
    if (!scroll.hasClients) return;
    final top = to * rowHeight;
    final vp = scroll.position.viewportDimension;
    if (top < scroll.offset) {
      scroll.jumpTo(top);
    } else if (top + rowHeight > scroll.offset + vp) {
      scroll.jumpTo(top + rowHeight - vp);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    final page = scroll.hasClients
        ? (scroll.position.viewportDimension / rowHeight).floor()
        : 20;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown) {
      _moveCursor(cursor + 1, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _moveCursor(cursor - 1, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.pageDown) {
      _moveCursor(cursor + page, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.pageUp) {
      _moveCursor(cursor - page, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.home) {
      _moveCursor(0, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.end) {
      _moveCursor(view.length - 1, extend: kb.isShiftPressed);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (cursor >= 0) _play(cursor);
    } else if (k == LogicalKeyboardKey.delete) {
      _deleteSelected();
    } else if (k == LogicalKeyboardKey.keyA && kb.isControlPressed) {
      setState(() => sel.addAll(view.map((s) => s.id)));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _deleteSelected() {
    final songs = selectedSongs;
    if (songs.isEmpty) return;
    final p = widget.playlist;
    if (p != null) {
      final ids = songs.map((s) => s.id).toSet();
      for (var i = p.songIds.length - 1; i >= 0; i--) {
        if (ids.contains(p.songIds[i])) data.removeFromPlaylist(p, i);
      }
      sel.clear();
    } else {
      deskConfirmDelete(context, songs);
    }
  }

  // ---------- 右クリック ----------

  Future<void> _contextMenu(int i, Offset at) async {
    if (!sel.contains(view[i].id)) _tap(i);
    final songs = selectedSongs;
    if (songs.isEmpty) return;
    final first = songs.first;
    final store = LibraryStore.instance;
    final album = store.albumOf(first);
    final allFav = songs.every((s) => data.isFavorite(s.id));
    final pos = RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy);
    PopupMenuItem<String> item(String v, IconData icon, String label,
            {bool danger = false}) =>
        PopupMenuItem<String>(
          value: v,
          height: 34,
          child: Row(children: [
            Icon(icon, size: 17, color: danger ? Colors.redAccent : null),
            const SizedBox(width: 10),
            Text(label, style: TextStyle(color: danger ? Colors.redAccent : null)),
          ]),
        );
    final choice = await showMenu<String>(
      context: context,
      position: pos,
      items: [
        item('play', Icons.play_arrow_rounded, '再生'),
        item('next', Icons.queue_play_next_rounded, '次に再生'),
        item('later', Icons.playlist_play_rounded, '後で再生'),
        const PopupMenuDivider(),
        item('fav', allFav ? Icons.star_outline_rounded : Icons.star_rounded,
            allFav ? 'お気に入りから外す' : 'お気に入りに追加'),
        item('playlist', Icons.playlist_add_rounded, 'プレイリストに追加…'),
        if (widget.playlist != null)
          item('unlist', Icons.playlist_remove_rounded, 'プレイリストから削除'),
        const PopupMenuDivider(),
        if (album != null && widget.onOpenAlbum != null)
          item('album', Icons.album_rounded, 'アルバムを表示'),
        if (widget.onOpenArtist != null)
          item('artist', Icons.person_rounded, 'アーティストを表示'),
        if (album != null) item('cover', Icons.image_rounded, 'アルバムの画像を設定…'),
        item('explorer', Icons.folder_open_rounded, 'エクスプローラーで表示'),
        item('phone', Icons.send_to_mobile_rounded,
            songs.length == 1 ? 'スマホに送る…' : '${songs.length}曲をスマホに送る…'),
        item('sd', Icons.sd_card_rounded, 'SDカードに転送…'),
        const PopupMenuDivider(),
        item('trash', Icons.delete_outline_rounded, 'ごみ箱へ移動…', danger: true),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'play':
        _play(view.indexOf(first));
      case 'next':
        player.playNext(songs);
      case 'later':
        player.addToQueue(songs);
      case 'fav':
        for (final s in songs) {
          if (data.isFavorite(s.id) == allFav) data.toggleFavorite(s.id);
        }
      case 'playlist':
        final target = await showMenu<String>(
          context: context,
          position: pos,
          items: [
            const PopupMenuItem(value: '__new', height: 34, child: Text('新規プレイリスト…')),
            if (data.playlists.isNotEmpty) const PopupMenuDivider(),
            for (final p in data.playlists)
              PopupMenuItem(value: p.id, height: 34, child: Text(p.name)),
          ],
        );
        if (target == null || !mounted) return;
        final p = target == '__new'
            ? null
            : data.playlists.firstWhere((p) => p.id == target);
        await deskAddToPlaylist(context, p, songs);
      case 'unlist':
        _deleteSelected();
      case 'album':
        if (album != null) widget.onOpenAlbum?.call(album);
      case 'artist':
        widget.onOpenArtist?.call(first.displayAlbumArtist);
      case 'cover':
        if (album != null) await pickAlbumCover(context, album);
      case 'explorer':
        await DesktopLibrary.showInExplorer(first.path);
      case 'phone':
        await deskSendToPhone(context, songs);
      case 'sd':
        await deskSendToSdCard(context, songs);
      case 'trash':
        await deskConfirmDelete(context, songs);
    }
  }

  Future<void> _headerMenu(Offset at) async {
    final hidden = data.hiddenColumns;
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: [
        for (final c in deskColumns)
          if (c.hideable)
            CheckedPopupMenuItem(
                value: c.id, checked: !hidden.contains(c.id), height: 32, child: Text(c.label)),
      ],
    );
    if (choice != null) setState(() => data.toggleColumn(choice));
  }

  // ---------- 描画 ----------

  List<DeskColumn> get _columns => [
        for (final c in deskColumns)
          if (c.id == 'num' ? widget.numbered : !data.hiddenColumns.contains(c.id)) c
      ];

  double _width(DeskColumn c) => data.columnWidths[c.id] ?? c.width;

  @override
  Widget build(BuildContext context) {
    if (!identical(_builtFrom, widget.songs)) _rebuildView();
    final p = Palette.of(context);
    final cols = _columns;
    if (widget.songs.isEmpty) {
      return Container(
        color: p.tableBg,
        alignment: Alignment.center,
        child: Text(widget.emptyText, style: TextStyle(color: p.tableSub, fontSize: 14)),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final total = cols.fold<double>(0, (w, c) => w + _width(c));
      final width = max(total, box.maxWidth);
      return Focus(
        focusNode: focus,
        onKeyEvent: _onKey,
        child: Container(
          color: p.tableBg,
          child: Stack(children: [
          Positioned.fill(child: Scrollbar(
            controller: hscroll,
            notificationPredicate: (n) => n.depth == 0,
            child: SingleChildScrollView(
              controller: hscroll,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    _header(p, cols, width),
                    Expanded(
                      child: Scrollbar(
                        controller: scroll,
                        thumbVisibility: true,
                        child: ListView.builder(
                          controller: scroll,
                          itemExtent: rowHeight,
                          itemCount: view.length,
                          itemBuilder: (context, i) => _row(p, cols, width, i),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )),
          // 右端の索引（A〜Z・あ〜わ）
          if (sections.length >= 2 && view.length >= 40)
            Positioned(
              right: 14,
              top: 28,
              bottom: 6,
              child: IndexRail(
                sections: sections,
                width: 18,
                fontSize: 10,
                haptics: false,
                color: p.tableSub,
                bubbleColor: p.selectBottom,
                bubbleTextColor: Colors.white,
                onSelect: (sec) {
                  if (!scroll.hasClients) return;
                  scroll.jumpTo(min(sec.index * rowHeight, scroll.position.maxScrollExtent));
                },
              ),
            ),
          // 再生中の曲へ戻るボタン
          Positioned(
            right: sections.length >= 2 && view.length >= 40 ? 40 : 22,
            bottom: 14,
            child: AnimatedOpacity(
              opacity: _showJump ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: IgnorePointer(
                ignoring: !_showJump,
                child: Tooltip(
                  message: 'Ctrl+L',
                  child: JumpToCurrentButton(
                    compact: true,
                    background: p.selectBottom,
                    foreground: Colors.white,
                    onPressed: _reveal,
                  ),
                ),
              ),
            ),
          ),
          ]),
        ),
      );
    });
  }

  Widget _header(Palette p, List<DeskColumn> cols, double width) {
    return GestureDetector(
      onSecondaryTapDown: (d) => _headerMenu(d.globalPosition),
      child: Container(
        height: 24,
        width: width,
        decoration: BoxDecoration(
          gradient: p.vertical(p.headerTop, p.headerBottom),
          border: Border(bottom: BorderSide(color: p.tableLine)),
        ),
        child: Row(
          children: [
            for (final c in cols) _headerCell(p, c),
            const Expanded(child: SizedBox()),
          ],
        ),
      ),
    );
  }

  Widget _headerCell(Palette p, DeskColumn c) {
    final active = (c.id == 'num' && sortKey == null && widget.numbered) ||
        (c.sort != null && c.sort == sortKey);
    final w = _width(c);
    return SizedBox(
      width: w,
      child: Stack(
        children: [
          Positioned.fill(
            child: InkWell(
              onTap: () => _sortBy(c),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  gradient: active
                      ? p.vertical(p.selectTop.withValues(alpha: 0.35),
                          p.selectBottom.withValues(alpha: 0.35))
                      : null,
                  border: Border(right: BorderSide(color: p.tableLine)),
                ),
                alignment: c.right ? Alignment.centerRight : Alignment.centerLeft,
                child: Row(
                  mainAxisAlignment:
                      c.right ? MainAxisAlignment.end : MainAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Text(c.label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                              fontSize: 11.5,
                              color: p.headerText,
                              fontWeight: active ? FontWeight.w700 : FontWeight.w400)),
                    ),
                    if (active && c.id != 'num')
                      Icon(desc ? Icons.arrow_drop_down : Icons.arrow_drop_up,
                          size: 16, color: p.headerText),
                  ],
                ),
              ),
            ),
          ),
          // 幅を変えるつまみ
          if (c.hideable || c.id == 'title')
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 6,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) => setState(() {
                    data.columnWidths[c.id] = max(30.0, _width(c) + d.delta.dx);
                  }),
                  onHorizontalDragEnd: (_) => data.setColumnWidth(c.id, _width(c)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(Palette p, List<DeskColumn> cols, double width, int i) {
    final s = view[i];
    final selected = sel.contains(s.id);
    final isCurrent = player.current?.id == s.id;
    final hasFocus = focus.hasFocus;
    final Color fg = selected && hasFocus ? p.selectText : p.tableText;
    final Color sub = selected && hasFocus ? p.selectText.withValues(alpha: 0.85) : p.tableSub;
    BoxDecoration deco;
    if (selected) {
      deco = BoxDecoration(
        gradient: hasFocus
            ? p.vertical(p.selectTop, p.selectBottom)
            : p.vertical(
                p.dark ? const Color(0xFF4A4C52) : const Color(0xFFCAD2DC),
                p.dark ? const Color(0xFF3E4045) : const Color(0xFFB9C3CF)),
      );
    } else {
      deco = BoxDecoration(color: i.isOdd ? p.tableAlt : p.tableBg);
    }

    Widget cell(DeskColumn c) {
      final w = _width(c);
      Widget child;
      switch (c.id) {
        case 'playing':
          child = isCurrent
              ? Icon(player.playing ? Icons.volume_up_rounded : Icons.volume_mute_rounded,
                  size: 14, color: selected && hasFocus ? fg : p.accent)
              : const SizedBox();
        case 'fav':
          final fav = data.isFavorite(s.id);
          child = GestureDetector(
            onTap: () => setState(() => data.toggleFavorite(s.id)),
            child: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded,
                size: 14, color: fav ? (selected && hasFocus ? fg : p.accent) : sub.withValues(alpha: 0.4)),
          );
        default:
          final text = switch (c.id) {
            'num' => '${(naturalIndex[s.id] ?? i) + 1}',
            'title' => s.title,
            'time' => formatDuration(s.duration),
            'artist' => s.artist,
            'album' => s.album,
            'genre' => s.genre,
            'year' => s.year > 0 ? '${s.year}' : '',
            'plays' => data.playCount(s.id) > 0 ? '${data.playCount(s.id)}' : '',
            'bitrate' => s.bitrateLabel,
            'added' => s.addedLabel,
            'size' => s.sizeLabel,
            _ => '',
          };
          child = Text(text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: c.id == 'num' || c.id == 'time' || c.id == 'plays' ? sub : fg,
                fontWeight: isCurrent && c.id == 'title' ? FontWeight.w700 : FontWeight.w400,
              ));
      }
      return SizedBox(
        width: w,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Align(
            alignment: c.id == 'playing' || c.id == 'fav'
                ? Alignment.center
                : (c.right ? Alignment.centerRight : Alignment.centerLeft),
            child: child,
          ),
        ),
      );
    }

    final dragSongs = selected ? selectedSongs : [s];
    return Draggable<DragSongs>(
      data: DragSongs(dragSongs),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: p.selectBottom,
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8)],
          ),
          child: Text(
              dragSongs.length == 1 ? dragSongs.first.title : '${dragSongs.length}曲',
              style: const TextStyle(color: Colors.white, fontSize: 12.5, fontFamily: deskFont)),
        ),
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _tap(i),
        onDoubleTap: () => _play(i),
        onSecondaryTapDown: (d) => _contextMenu(i, d.globalPosition),
        child: Container(
          height: rowHeight,
          decoration: deco,
          child: Row(children: [for (final c in cols) cell(c), const Expanded(child: SizedBox())]),
        ),
      ),
    );
  }
}

