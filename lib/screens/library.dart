import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../song_sort.dart';
import '../theme.dart';
import '../design.dart';
import '../widgets.dart';
import 'missing_covers.dart';
import 'settings.dart';

// ------------------------------------------------------------
// ライブラリのトップ：全曲を好きな順に並べて表示
// ------------------------------------------------------------

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final data = UserData.instance;
  final store = LibraryStore.instance;
  late SongSortKey key = SongSortKey.fromName(data.librarySort);
  late bool desc = data.librarySortDesc;
  List<Song> sorted = [];
  List<Song>? _source;

  @override
  void initState() {
    super.initState();
    _resort();
    store.addListener(_onLibrary);
  }

  @override
  void dispose() {
    store.removeListener(_onLibrary);
    super.dispose();
  }

  void _onLibrary() {
    if (!identical(_source, store.songs)) setState(_resort);
  }

  /// 並べ直す。再生回数などは聴いている最中に変わるので、
  /// 毎回並べ直すとリストが動いてしまう → 並び順を変えた時と引っぱって更新した時だけ
  void _resort() {
    _source = store.songs;
    sorted = sortSongs(store.songs, key, desc);
  }

  void _setSort(SongSortKey k, bool d) {
    setState(() {
      key = k;
      desc = d;
      _resort();
    });
    data.saveLibrarySort(k.name, d);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _buildRows();
    return Scaffold(
      body: RefreshIndicator(
          color: accent,
          edgeOffset: MediaQuery.paddingOf(context).top + 48,
          onRefresh: () async => setState(_resort),
          child: CustomScrollView(
            slivers: [
              LargeTitleHeader(
                title: 'ライブラリ',
                actions: [
                  HeaderButton(icon: Icons.swap_vert_rounded, tooltip: '並び替え', onPressed: _openSortSheet),
                  HeaderButton(
                    icon: Icons.settings_rounded,
                    tooltip: '設定',
                    onPressed: () => AppNav.push(context, const SettingsScreen()),
                  ),
                ],
              ),
              SliverToBoxAdapter(child: _categoryChips()),
              SliverToBoxAdapter(child: _sortBar()),
              SliverToBoxAdapter(child: PlayShuffleButtons(songs: sorted)),
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => rows[i](context),
              ),
              SliverToBoxAdapter(child: SizedBox(height: bottomGap(context))),
            ],
          ),
      ),
    );
  }

  /// 曲の行と、アルバム／フォルダの見出し行を並べる
  List<Widget Function(BuildContext)> _buildRows() {
    final rows = <Widget Function(BuildContext)>[];
    String? lastGroup;
    for (var i = 0; i < sorted.length; i++) {
      final song = sorted[i];
      final index = i;
      if (key.grouped) {
        final g = groupKey(song, key);
        if (g != lastGroup) {
          lastGroup = g;
          rows.add((context) => _groupHeader(context, song));
        }
      }
      rows.add((context) => SongTile(
            song: song,
            subtitle: sortDetail(song, key),
            onTap: () =>
                PlayerController.instance.playSongs(sorted, index: index),
          ));
    }
    return rows;
  }

  Widget _groupHeader(BuildContext context, Song song) {
    if (key == SongSortKey.folder) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        child: Row(
          children: [
            const Icon(Icons.folder_rounded, color: accent, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.folderName,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(song.folder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 11, color: subtleColor(context))),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final album = store.albumOf(song);
    final added = album == null || album.latestAdded <= 0
        ? ''
        : (() {
            final d =
                DateTime.fromMillisecondsSinceEpoch(album.latestAdded * 1000);
            return '${d.year}/${d.month}/${d.day} 追加';
          })();
    return InkWell(
      onTap: album == null
          ? null
          : () => AppNav.push(context, AlbumDetailScreen(album: album)),
      onLongPress: album == null ? null : () => showAlbumMenu(context, album),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 20, 4),
        child: Row(
          children: [
            if (album != null)
              ArtworkView(album: album, size: 44, radius: 5, resolution: 160),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(song.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(
                      [
                        song.displayAlbumArtist,
                        if (key == SongSortKey.albumAdded && added.isNotEmpty)
                          added,
                      ].join(' ・ '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: subtleColor(context))),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: subtleColor(context)),
          ],
        ),
      ),
    );
  }

  Widget _categoryChips() {
    final items = <(IconData, String, Widget Function())>[
      (Icons.mic_external_on_rounded, 'アーティスト', () => const ArtistsScreen()),
      (Icons.album_rounded, 'アルバム', () => const AlbumsScreen()),
      (Icons.folder_rounded, 'フォルダ', () => const FoldersScreen()),
      (Icons.category_rounded, 'ジャンル', () => const GenresScreen()),
      (Icons.star_rounded, 'お気に入り', favoritesScreen),
    ];
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final (icon, label, page) in items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Pressable(
                onTap: () => AppNav.push(context, page()),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 17, color: accent),
                    const SizedBox(width: 6),
                    Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sortBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: _openSortSheet,
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '${sorted.length}曲 ・ ',
                      style: TextStyle(color: subtleColor(context))),
                  TextSpan(
                      text: '${key.label}（${key.directionLabel(desc)}）',
                      style: const TextStyle(
                          color: accent, fontWeight: FontWeight.w600)),
                ]),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
          IconButton(
            tooltip: '向きを反対に',
            icon: AnimatedRotation(
              turns: desc ? 0.5 : 0,
              duration: const Duration(milliseconds: 250),
              child: const Icon(Icons.arrow_upward_rounded, color: accent),
            ),
            onPressed: () => _setSort(key, !desc),
          ),
        ],
      ),
    );
  }

  void _openSortSheet() {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheet).size.height * 0.8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('並び替え',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                            value: false,
                            icon: const Icon(Icons.arrow_upward_rounded),
                            label: Text(key.directionLabel(false))),
                        ButtonSegment(
                            value: true,
                            icon: const Icon(Icons.arrow_downward_rounded),
                            label: Text(key.directionLabel(true))),
                      ],
                      selected: {desc},
                      onSelectionChanged: (v) {
                        _setSort(key, v.first);
                        setSheet(() {});
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final k in SongSortKey.values)
                        ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 20),
                          title: Text(k.label),
                          subtitle: k.grouped
                              ? const Text('アルバム・フォルダごとにまとめて表示')
                              : null,
                          trailing: k == key
                              ? const Icon(Icons.check_rounded, color: accent)
                              : null,
                          onTap: () {
                            // 違う項目を選んだら、その項目の自然な向きにする
                            _setSort(k, k == key ? desc : k.defaultDesc);
                            setSheet(() {});
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// フォルダ一覧
class FoldersScreen extends StatelessWidget {
  const FoldersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final map = <String, List<Song>>{};
    for (final s in LibraryStore.instance.songs) {
      map.putIfAbsent(s.folder, () => []).add(s);
    }
    final folders = map.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return Scaffold(
      appBar: AppBar(title: const Text('フォルダ')),
      body: ListView.separated(
        padding: EdgeInsets.only(bottom: bottomGap(context)),
        itemCount: folders.length,
        separatorBuilder: (_, __) => const Divider(indent: 60),
        itemBuilder: (context, i) {
          final f = folders[i];
          final songs = map[f]!;
          final name = songs.first.folderName;
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            leading: const Icon(Icons.folder_rounded, color: accent, size: 28),
            title: Text(name.isEmpty ? '/' : name),
            subtitle: Text('${songs.length}曲 ・ $f',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: subtleColor(context), fontSize: 12)),
            trailing:
                Icon(Icons.chevron_right_rounded, color: subtleColor(context)),
            onTap: () => AppNav.push(
                context,
                SongListScreen(
                  title: name,
                  songs: () => sortSongs(songs, SongSortKey.folder, false),
                )),
          );
        },
      ),
    );
  }
}

Widget _albumGrid(BuildContext context, List<Album> albums) {
  final width = (MediaQuery.of(context).size.width - 20 * 2 - 16) / 2;
  return SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    sliver: SliverGrid(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 18,
        crossAxisSpacing: 16,
        childAspectRatio: width / (width + 46),
      ),
      delegate: SliverChildBuilderDelegate(
        (context, i) => AlbumCard(
          album: albums[i],
          width: width,
          onTap: () =>
              AppNav.push(context, AlbumDetailScreen(album: albums[i])),
        ),
        childCount: albums.length,
      ),
    ),
  );
}

// ------------------------------------------------------------
// アルバム
// ------------------------------------------------------------

enum AlbumSort { title, artist, year, added }

class AlbumsScreen extends StatefulWidget {
  final bool sortByAdded;
  const AlbumsScreen({super.key, this.sortByAdded = false});

  @override
  State<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends State<AlbumsScreen> {
  late AlbumSort sort =
      widget.sortByAdded ? AlbumSort.added : AlbumSort.title;

  @override
  Widget build(BuildContext context) {
    final albums = [...LibraryStore.instance.albums];
    switch (sort) {
      case AlbumSort.title:
        break;
      case AlbumSort.artist:
        albums.sort((a, b) =>
            a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
      case AlbumSort.year:
        albums.sort((a, b) => b.year.compareTo(a.year));
      case AlbumSort.added:
        albums.sort((a, b) => b.latestAdded.compareTo(a.latestAdded));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('アルバム'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_photo_alternate_rounded),
            tooltip: '画像のないアルバム',
            onPressed: () =>
                AppNav.push(context, const MissingCoversScreen()),
          ),
          PopupMenuButton<AlbumSort>(
            icon: const Icon(Icons.sort_rounded),
            initialValue: sort,
            onSelected: (v) => setState(() => sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: AlbumSort.title, child: Text('タイトル順')),
              PopupMenuItem(value: AlbumSort.artist, child: Text('アーティスト順')),
              PopupMenuItem(value: AlbumSort.year, child: Text('リリース年順')),
              PopupMenuItem(value: AlbumSort.added, child: Text('追加日順')),
            ],
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          _albumGrid(context, albums),
          SliverToBoxAdapter(child: SizedBox(height: bottomGap(context))),
        ],
      ),
    );
  }
}

class AlbumDetailScreen extends StatelessWidget {
  final Album album;
  const AlbumDetailScreen({super.key, required this.album});

  @override
  Widget build(BuildContext context) {
    // 曲を削除するとアルバムの中身が変わるので、最新のものを使う
    return ListenableBuilder(
      listenable: LibraryStore.instance,
      builder: (context, _) {
        final current = LibraryStore.instance.albumById(album.id);
        if (current == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: Text('このアルバムの曲はありません',
                  style: TextStyle(color: subtleColor(context))),
            ),
          );
        }
        return _build(context, current);
      },
    );
  }

  Widget _build(BuildContext context, Album album) {
    final songs = album.songs;
    final multiDisc = songs.map((s) => s.disc).toSet().length > 1;
    final info = [
      if (album.genre.isNotEmpty) album.genre,
      if (album.year > 0) '${album.year}',
    ].join(' ・ ');
    final children = <Widget>[
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(album.title,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, height: 1.25)),
      ),
      const SizedBox(height: 4),
      GestureDetector(
        onTap: () {
          final a = LibraryStore.instance.artistNamed(album.artist);
          if (a != null) AppNav.push(context, ArtistDetailScreen(artist: a));
        },
        child: Text(album.artist,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 20, color: accent)),
      ),
      if (info.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(info,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: subtleColor(context))),
        ),
      PlayShuffleButtons(songs: songs),
      const Divider(indent: 20),
    ];
    int? lastDisc;
    for (var i = 0; i < songs.length; i++) {
      final s = songs[i];
      if (multiDisc && s.disc != lastDisc) {
        lastDisc = s.disc;
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
          child: Text('ディスク ${s.disc}',
              style: TextStyle(
                  fontWeight: FontWeight.w600, color: subtleColor(context))),
        ));
      }
      children.add(SongTile(
        song: s,
        showArtwork: false,
        trackNumber: s.track,
        subtitle: s.artist != album.artist ? s.artist : null,
        onTap: () => PlayerController.instance.playSongs(songs, index: i),
      ));
      children.add(const Divider(indent: 56));
    }
    children.add(Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomGap(context)),
      child: Text('${songs.length}曲、${formatTotal(album.totalDuration)}',
          style: TextStyle(color: subtleColor(context))),
    ));
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          _AlbumHeader(album: album),
          SliverList.list(children: children),
        ],
      ),
    );
  }
}

/// アルバム画面の上：ぼかしたジャケットを敷き、大きなジャケットを浮かべる。
/// 下に引っぱると伸び、スクロールすると小さな題名だけが上に残る。
class _AlbumHeader extends StatelessWidget {
  final Album album;
  const _AlbumHeader({required this.album});

  static const _expanded = 330.0;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return SliverAppBar(
      pinned: true,
      stretch: true,
      expandedHeight: _expanded,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      automaticallyImplyLeading: false,
      flexibleSpace: LayoutBuilder(builder: (context, box) {
        final minH = top + kToolbarHeight;
        final maxH = top + _expanded;
        final t = ((maxH - box.maxHeight) / (maxH - minH)).clamp(0.0, 1.0);
        final stretch = (box.maxHeight - maxH).clamp(0.0, 400.0);
        final collapsed = t > 0.9;
        Widget circleButton(IconData icon, VoidCallback onTap, String tip) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Pressable(
                onTap: onTap,
                child: Tooltip(
                  message: tip,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: collapsed ? Colors.transparent : Colors.black.withValues(alpha: 0.28),
                    ),
                    child: Icon(icon, size: 22, color: collapsed ? accent : Colors.white),
                  ),
                ),
              ),
            );
        // ぼかした画像は拡大して描くので、ヘッダーの外にはみ出さないよう切り取る
        return ClipRect(
          child: Stack(
          fit: StackFit.expand,
          children: [
            // 背景：ぼかしたジャケット → 下は画面の色へ溶ける
            Opacity(
              opacity: (1 - t).clamp(0.0, 1.0),
              child: Stack(fit: StackFit.expand, children: [
                BlurredArtwork(song: album.firstSong),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [bg.withValues(alpha: 0.0), bg.withValues(alpha: 0.15), bg],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                ),
              ]),
            ),
            // 縮んだら、すりガラスの帯
            AnimatedOpacity(
              opacity: collapsed ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Glass(
                opacity: 0.8,
                border: Border(bottom: BorderSide(color: hairline(context), width: 0.5)),
                child: const SizedBox.expand(),
              ),
            ),
            // 大きなジャケット（引っぱると少し大きく）
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Opacity(
                opacity: (1 - t * 1.6).clamp(0.0, 1.0),
                child: Center(
                  child: Transform.scale(
                    scale: (1 - t * 0.35) * (1 + stretch / 900),
                    alignment: Alignment.bottomCenter,
                    child: Hero(
                      tag: 'album-${album.id}',
                      child: EditableAlbumArt(album: album, size: 232),
                    ),
                  ),
                ),
              ),
            ),
            // 上の帯：戻る・題名・メニュー
            Positioned(
              top: top,
              left: 0,
              right: 0,
              height: kToolbarHeight,
              child: Row(children: [
                circleButton(Icons.arrow_back_ios_new_rounded, () => Navigator.of(context).maybePop(), '戻る'),
                Expanded(
                  child: AnimatedOpacity(
                    opacity: collapsed ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: Text(album.title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                circleButton(Icons.more_horiz_rounded, () => showAlbumMenu(context, album), 'メニュー'),
              ]),
            ),
          ],
          ),
        );
      }),
    );
  }
}

// ------------------------------------------------------------
// アーティスト
// ------------------------------------------------------------

class ArtistsScreen extends StatelessWidget {
  const ArtistsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final artists = LibraryStore.instance.artists;
    return Scaffold(
      appBar: AppBar(title: const Text('アーティスト')),
      body: ListView.separated(
        padding: EdgeInsets.only(bottom: bottomGap(context)),
        itemCount: artists.length,
        separatorBuilder: (_, __) => const Divider(indent: 84),
        itemBuilder: (context, i) {
          final a = artists[i];
          return ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
            leading: a.albums.isNotEmpty
                ? ArtworkView(
                    album: a.albums.first, size: 50, radius: 25, resolution: 160)
                : const CircleAvatar(radius: 25, child: Icon(Icons.person)),
            title: Text(a.name, style: const TextStyle(fontSize: 17)),
            subtitle: Text('${a.albums.length}枚のアルバム ・ ${a.songs.length}曲',
                style: TextStyle(color: subtleColor(context))),
            trailing: Icon(Icons.chevron_right_rounded,
                color: subtleColor(context)),
            onTap: () => AppNav.push(context, ArtistDetailScreen(artist: a)),
          );
        },
      ),
    );
  }
}

class ArtistDetailScreen extends StatelessWidget {
  final Artist artist;
  const ArtistDetailScreen({super.key, required this.artist});

  @override
  Widget build(BuildContext context) {
    final data = UserData.instance;
    final top = [...artist.songs]
      ..sort((a, b) => data.playCount(b.id).compareTo(data.playCount(a.id)));
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: EdgeInsets.only(bottom: bottomGap(context)),
        children: [
          LargeTitle(artist.name),
          PlayShuffleButtons(songs: artist.songs),
          if (artist.albums.isNotEmpty) ...[
            const SectionTitle('アルバム'),
            SizedBox(
              height: 200,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: artist.albums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, i) => AlbumCard(
                  album: artist.albums[i],
                  width: 150,
                  onTap: () => AppNav.push(
                      context, AlbumDetailScreen(album: artist.albums[i])),
                ),
              ),
            ),
          ],
          const SectionTitle('曲'),
          for (var i = 0; i < top.length; i++)
            SongTile(
              song: top[i],
              subtitle: top[i].album,
              onTap: () => PlayerController.instance.playSongs(top, index: i),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------
// 曲・ジャンル・汎用リスト
// ------------------------------------------------------------

class _SongList extends StatelessWidget {
  final List<Song> songs;
  final bool showPlayCount;
  const _SongList({required this.songs, this.showPlayCount = false});

  @override
  Widget build(BuildContext context) {
    if (songs.isEmpty) {
      return Center(
        child: Text('曲がありません',
            style: TextStyle(color: subtleColor(context), fontSize: 16)),
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: bottomGap(context)),
      itemCount: songs.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return PlayShuffleButtons(songs: songs);
        final s = songs[i - 1];
        return SongTile(
          song: s,
          subtitle: showPlayCount
              ? '${s.artist} ・ ${UserData.instance.playCount(s.id)}回'
              : null,
          onTap: () =>
              PlayerController.instance.playSongs(songs, index: i - 1),
        );
      },
    );
  }
}

class SongListScreen extends StatelessWidget {
  final String title;
  final List<Song> Function() songs;
  final bool showPlayCount;
  const SongListScreen({
    super.key,
    required this.title,
    required this.songs,
    this.showPlayCount = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListenableBuilder(
        listenable: UserData.instance,
        builder: (context, _) =>
            _SongList(songs: songs(), showPlayCount: showPlayCount),
      ),
    );
  }
}

Widget favoritesScreen() => SongListScreen(
      title: 'お気に入り',
      songs: () => LibraryStore.instance.songs
          .where((s) => UserData.instance.isFavorite(s.id))
          .toList(),
    );

class GenresScreen extends StatelessWidget {
  const GenresScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final genres = LibraryStore.instance.genres.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    return Scaffold(
      appBar: AppBar(title: const Text('ジャンル')),
      body: genres.isEmpty
          ? Center(
              child: Text('ジャンル情報のある曲がありません',
                  style: TextStyle(color: subtleColor(context))))
          : ListView.separated(
              padding: EdgeInsets.only(bottom: bottomGap(context)),
              itemCount: genres.length,
              separatorBuilder: (_, __) => const Divider(indent: 20),
              itemBuilder: (context, i) {
                final g = genres[i];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(g.key, style: const TextStyle(fontSize: 17)),
                  subtitle: Text('${g.value.length}曲'),
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: subtleColor(context)),
                  onTap: () => AppNav.push(
                      context, SongListScreen(title: g.key, songs: () => g.value)),
                );
              },
            ),
    );
  }
}


/// アルバムの大きなジャケット。タップで画像を設定できる。
/// 画像が無いアルバムには「画像を追加」の印を出す。
class EditableAlbumArt extends StatelessWidget {
  final Album album;
  final double size;
  const EditableAlbumArt({super.key, required this.album, required this.size});

  @override
  Widget build(BuildContext context) {
    final data = UserData.instance;
    return ValueListenableBuilder<int>(
      valueListenable: data.coverVersion,
      builder: (context, _, __) {
        final custom = data.customCoverForAlbum(album);
        return FutureBuilder<String?>(
          future: ArtworkCache.forAlbum(album, size: 800),
          initialData: ArtworkCache.peekAlbum(album, size: 800),
          builder: (context, snap) {
            final hasArt = custom != null || snap.data != null;
            return GestureDetector(
              onTap: () => _menu(context, custom != null),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  ArtworkView(
                      album: album,
                      size: size,
                      radius: 10,
                      shadow: true,
                      resolution: 800),
                  if (!hasArt &&
                      snap.connectionState == ConnectionState.done)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_photo_alternate_rounded,
                              color: Colors.white, size: 20),
                          SizedBox(width: 6),
                          Text('画像を追加',
                              style: TextStyle(color: Colors.white)),
                        ],
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _menu(BuildContext context, bool hasCustom) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(hasCustom ? '画像を変更…' : '写真から画像を選ぶ…'),
              onTap: () {
                Navigator.of(sheet).pop();
                pickAlbumCover(context, album);
              },
            ),
            if (hasCustom)
              ListTile(
                leading: const Icon(Icons.hide_image_rounded),
                title: const Text('設定した画像を外す'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  UserData.instance.removeCustomCover(album);
                },
              ),
          ],
        ),
      ),
    );
  }
}
