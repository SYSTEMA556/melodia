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
                _ShuffleAllCard(count: store.songs.length, albums: store.recentlyAdded),
                if (store.songs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                    child: Column(children: [
                      Icon(Icons.library_music_outlined, size: 48, color: subtleColor(context)),
                      const SizedBox(height: 12),
                      const Text('曲がまだありません', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text('端末に音楽ファイルを追加すると、ここに表示されます。',
                          textAlign: TextAlign.center, style: TextStyle(color: subtleColor(context))),
                      TextButton(onPressed: () => store.load(), child: const Text('再読み込み')),
                    ]),
                  ),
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
                if (store.recentlyAdded.isNotEmpty) ...[
                SectionTitle('最近追加した項目',
                    onMore: () => AppNav.push(
                        context, const AlbumsScreen(sortByAdded: true))),
                _AlbumRow(albums: store.recentlyAdded),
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
  final List<Album> albums;
  const _ShuffleAllCard({required this.count, required this.albums});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('コレクション', style: TextStyle(
                        color: subtleColor(context), fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Text('$count 曲', style: const TextStyle(
                        fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.8)),
                      if (albums.isNotEmpty)
                        Text('端末内のライブラリ', style: TextStyle(color: subtleColor(context))),
                    ],
                  ),
                ),
                if (albums.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: ArtworkView(album: albums.first, size: 88, radius: 14, resolution: 300),
                  )
                else
                  Icon(Icons.library_music_outlined, size: 56, color: scheme.primary),
              ],
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: count == 0 ? null : () => PlayerController.instance
                  .playSongs(LibraryStore.instance.songs, shuffle: true),
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text('すべての曲をシャッフル'),
            ),
          ],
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
      height: 166 + MediaQuery.textScalerOf(context).scale(37),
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
      height: 146 + MediaQuery.textScalerOf(context).scale(37),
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
                  ArtworkView(song: s, size: 130, radius: 12, shadow: false),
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

