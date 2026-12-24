import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../theme.dart';
import '../design.dart';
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
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
    final songs = q.isEmpty ? <Song>[] : store.search(query).take(60).toList();
    final genres = q.isEmpty ? _genres(store) : <MapEntry<String, List<Song>>>[];

    return Scaffold(
      body: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            const LargeTitleHeader(title: '検索'),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child:
                    SearchBarField(controller: _controller, onChanged: (v) => setState(() => query = v)),
              ),
            ),
            // 何も入力していない時は「ジャンルから探す」のタイル
            if (q.isEmpty && store.genres.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SectionTitle('ジャンルから探す')),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.3,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _GenreTile(entry: genres[i]),
                    childCount: genres.length,
                  ),
                ),
              ),
            ],
            if (q.isEmpty && store.genres.isEmpty)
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
                  height: 166 + MediaQuery.textScalerOf(context).scale(37),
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
            SliverToBoxAdapter(child: SizedBox(height: bottomGap(context))),
          ],
      ),
    );
  }
}


/// 曲の多いジャンルから順に
List<MapEntry<String, List<Song>>> _genres(LibraryStore store) =>
    store.genres.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));

/// ジャンルのタイル：曲数と代表曲のジャケットで案内する。
class _GenreTile extends StatelessWidget {
  final MapEntry<String, List<Song>> entry;
  const _GenreTile({required this.entry});

  @override
  Widget build(BuildContext context) {
    final name = entry.key;
    final scheme = Theme.of(context).colorScheme;
    return Pressable(
      scale: 0.96,
      onTap: () => AppNav.push(context, SongListScreen(title: name, songs: () => entry.value)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Stack(
            children: [
              if (entry.value.isNotEmpty)
                Positioned(
                  right: -8,
                  bottom: -12,
                  child: Transform.rotate(
                    angle: 0.12,
                    child: ArtworkView(song: entry.value.first, size: 56, radius: 8, resolution: 200),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: scheme.onSurface, fontSize: 16, fontWeight: FontWeight.w700, height: 1.15)),
                    const Spacer(),
                    Text('${entry.value.length}曲',
                        style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

