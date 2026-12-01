import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../theme.dart';
import '../widgets.dart';
import 'library.dart';
import 'playlists.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final q = query.trim().toLowerCase();
    final artists = q.isEmpty
        ? <Artist>[]
        : store.artists
            .where((a) => a.name.toLowerCase().contains(q))
            .take(10)
            .toList();
    final albums = q.isEmpty
        ? <Album>[]
        : store.albums
            .where((a) =>
                a.title.toLowerCase().contains(q) ||
                a.artist.toLowerCase().contains(q))
            .take(20)
            .toList();
    final songs = store.search(query).take(60).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            const SliverToBoxAdapter(child: LargeTitle('検索')),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child:
                    SearchBarField(onChanged: (v) => setState(() => query = v)),
              ),
            ),
            if (q.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_rounded,
                          size: 64, color: subtleColor(context)),
                      const SizedBox(height: 8),
                      Text('ライブラリ内を検索',
                          style: TextStyle(
                              color: subtleColor(context), fontSize: 16)),
                    ],
                  ),
                ),
              ),
            if (artists.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionTitle('アーティスト')),
              SliverList.builder(
                itemCount: artists.length,
                itemBuilder: (context, i) {
                  final a = artists[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                    leading: a.albums.isNotEmpty
                        ? ArtworkView(
                            album: a.albums.first,
                            size: 44,
                            radius: 22,
                            resolution: 160)
                        : null,
                    title: Text(a.name),
                    onTap: () =>
                        AppNav.push(context, ArtistDetailScreen(artist: a)),
                  );
                },
              ),
            ],
            if (albums.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionTitle('アルバム')),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 200,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: albums.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, i) => AlbumCard(
                      album: albums[i],
                      width: 150,
                      onTap: () => AppNav.push(
                          context, AlbumDetailScreen(album: albums[i])),
                    ),
                  ),
                ),
              ),
            ],
            if (songs.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionTitle('曲')),
              SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (context, i) => SongTile(
                  song: songs[i],
                  onTap: () =>
                      PlayerController.instance.playSongs(songs, index: i),
                ),
              ),
            ],
            if (q.isNotEmpty && songs.isEmpty && albums.isEmpty && artists.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text('「$query」に一致する項目はありません',
                      style: TextStyle(color: subtleColor(context))),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}
