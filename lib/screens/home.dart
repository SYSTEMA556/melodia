import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../theme.dart';
import '../design.dart';
import '../widgets.dart';
import 'library.dart';
import 'settings.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final data = UserData.instance;
    return Scaffold(
      body: ListenableBuilder(
          listenable: Listenable.merge([store, data]),
          builder: (context, _) {
            final recentSongs = data.recent
                .map(store.songById)
                .whereType<Song>()
                .take(20)
                .toList();
            final most =
                data.mostPlayed.map(store.songById).whereType<Song>().toList();
            final favs = store.songs.where((s) => data.isFavorite(s.id)).toList();
            final children = <Widget>[
                _ShuffleAllCard(count: store.songs.length),
                SectionTitle('最近追加した項目',
                    onMore: () => AppNav.push(
                        context, const AlbumsScreen(sortByAdded: true))),
                _AlbumRow(albums: store.recentlyAdded),
                if (recentSongs.isNotEmpty) ...[
                  SectionTitle('最近再生した曲',
                      onMore: () => AppNav.push(
                          context,
                          SongListScreen(
                            title: '最近再生した曲',
                            songs: () => data.recent
                                .map(store.songById)
                                .whereType<Song>()
                                .toList(),
                          ))),
                  _SongCardRow(songs: recentSongs),
                ],
                if (most.isNotEmpty) ...[
                  SectionTitle('よく聴く曲',
                      onMore: () => AppNav.push(
                          context,
                          SongListScreen(
                            title: 'よく聴く曲',
                            songs: () => data.mostPlayed
                                .map(store.songById)
                                .whereType<Song>()
                                .toList(),
                            showPlayCount: true,
                          ))),
                  for (var i = 0; i < most.length && i < 5; i++)
                    SongTile(
                      song: most[i],
                      subtitle: '${most[i].artist} ・ ${data.playCount(most[i].id)}回',
                      onTap: () =>
                          PlayerController.instance.playSongs(most, index: i),
                    ),
                ],
                if (favs.isNotEmpty) ...[
                  SectionTitle('お気に入り',
                      onMore: () => AppNav.push(context, favoritesScreen())),
                  _SongCardRow(songs: favs.take(20).toList()),
                ],
            ];
            return CustomScrollView(
              slivers: [
                LargeTitleHeader(
                  title: 'ホーム',
                  actions: [
                    HeaderButton(
                      icon: Icons.settings_rounded,
                      tooltip: '設定',
                      onPressed: () => AppNav.push(context, const SettingsScreen()),
                    ),
                  ],
                ),
                SliverList.list(children: children),
                SliverToBoxAdapter(child: SizedBox(height: bottomGap(context))),
              ],
            );
          },
      ),
    );
  }
}

class _ShuffleAllCard extends StatelessWidget {
  final int count;
  const _ShuffleAllCard({required this.count});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Pressable(
        scale: 0.97,
        onTap: () => PlayerController.instance
            .playSongs(LibraryStore.instance.songs, shuffle: true),
        child: Container(
          height: 110,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFA2D48), Color(0xFFFF6B5A), Color(0xFFB5179E)],
            ),
          ),
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('すべての曲をシャッフル',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text('$count曲',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 14)),
                  ],
                ),
              ),
              Container(
                width: 54,
                height: 54,
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.shuffle_rounded,
                    color: accent, size: 28),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AlbumRow extends StatelessWidget {
  final List<Album> albums;
  const _AlbumRow({required this.albums});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 200,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: albums.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, i) => AlbumCard(
          album: albums[i],
          width: 150,
          onTap: () =>
              AppNav.push(context, AlbumDetailScreen(album: albums[i])),
        ),
      ),
    );
  }
}

class _SongCardRow extends StatelessWidget {
  final List<Song> songs;
  const _SongCardRow({required this.songs});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 180,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: songs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, i) {
          final s = songs[i];
          return Pressable(
            onTap: () => PlayerController.instance.playSongs(songs, index: i),
            onLongPress: () => showSongMenu(context, s),
            child: SizedBox(
              width: 130,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArtworkView(song: s, size: 130, radius: 10, shadow: true),
                  const SizedBox(height: 6),
                  Text(s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w500)),
                  Text(s.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 13, color: subtleColor(context))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
