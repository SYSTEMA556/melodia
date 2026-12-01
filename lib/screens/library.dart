import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../theme.dart';
import '../widgets.dart';
import 'playlists.dart';
import 'settings.dart';

// ------------------------------------------------------------
// ライブラリのトップ
// ------------------------------------------------------------

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final data = UserData.instance;
    final items = <(IconData, String, Widget Function())>[
      (Icons.queue_music_rounded, 'プレイリスト', () => const PlaylistsScreen()),
      (Icons.mic_external_on_rounded, 'アーティスト', () => const ArtistsScreen()),
      (Icons.album_rounded, 'アルバム', () => const AlbumsScreen()),
      (Icons.music_note_rounded, '曲', () => const SongsScreen()),
      (Icons.category_rounded, 'ジャンル', () => const GenresScreen()),
      (Icons.star_rounded, 'お気に入り', favoritesScreen),
      (
        Icons.trending_up_rounded,
        'よく聴く曲',
        () => SongListScreen(
              title: 'よく聴く曲',
              songs: () => data.mostPlayed
                  .map(store.songById)
                  .whereType<Song>()
                  .toList(),
              showPlayCount: true,
            )
      ),
      (
        Icons.history_rounded,
        '最近再生した曲',
        () => SongListScreen(
              title: '最近再生した曲',
              songs: () =>
                  data.recent.map(store.songById).whereType<Song>().toList(),
            )
      ),
    ];
    final recent = store.recentlyAdded;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: LargeTitle('ライブラリ',
                  trailing: IconButton(
                    icon: const Icon(Icons.settings_rounded, color: accent),
                    onPressed: () =>
                        AppNav.push(context, const SettingsScreen()),
                  )),
            ),
            SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const Divider(indent: 60, endIndent: 0),
              itemBuilder: (context, i) {
                final (icon, label, page) = items[i];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Icon(icon, color: accent, size: 26),
                  title: Text(label, style: const TextStyle(fontSize: 19)),
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: subtleColor(context)),
                  onTap: () => AppNav.push(context, page()),
                );
              },
            ),
            const SliverToBoxAdapter(child: SectionTitle('最近追加した項目')),
            _albumGrid(context, recent),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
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
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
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
    final songs = album.songs;
    final multiDisc = songs.map((s) => s.disc).toSet().length > 1;
    final info = [
      if (album.genre.isNotEmpty) album.genre,
      if (album.year > 0) '${album.year}',
    ].join(' ・ ');
    final children = <Widget>[
      const SizedBox(height: 8),
      Center(
        child: ArtworkView(
            album: album, size: 250, radius: 10, shadow: true, resolution: 800),
      ),
      const SizedBox(height: 18),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(album.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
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
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Text('${songs.length}曲、${formatTotal(album.totalDuration)}',
          style: TextStyle(color: subtleColor(context))),
    ));
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.more_horiz_rounded),
            onPressed: () => showAlbumMenu(context, album),
          ),
        ],
      ),
      body: ListView(children: children),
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
        padding: const EdgeInsets.only(bottom: 32),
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

enum SongSort { title, artist, added }

class SongsScreen extends StatefulWidget {
  const SongsScreen({super.key});

  @override
  State<SongsScreen> createState() => _SongsScreenState();
}

class _SongsScreenState extends State<SongsScreen> {
  SongSort sort = SongSort.title;

  @override
  Widget build(BuildContext context) {
    final songs = [...LibraryStore.instance.songs];
    switch (sort) {
      case SongSort.title:
        break;
      case SongSort.artist:
        songs.sort((a, b) =>
            a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
      case SongSort.added:
        songs.sort((a, b) => b.dateAdded.compareTo(a.dateAdded));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('曲'),
        actions: [
          PopupMenuButton<SongSort>(
            icon: const Icon(Icons.sort_rounded),
            initialValue: sort,
            onSelected: (v) => setState(() => sort = v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: SongSort.title, child: Text('タイトル順')),
              PopupMenuItem(value: SongSort.artist, child: Text('アーティスト順')),
              PopupMenuItem(value: SongSort.added, child: Text('追加日順')),
            ],
          ),
        ],
      ),
      body: _SongList(songs: songs),
    );
  }
}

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
      padding: const EdgeInsets.only(bottom: 24),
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
