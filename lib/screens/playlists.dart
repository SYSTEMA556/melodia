import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../theme.dart';
import '../design.dart';
import '../widgets.dart';
import 'library.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  Future<void> _create(BuildContext context) async {
    final name =
        await askText(context, title: '新規プレイリスト', hint: 'プレイリスト名');
    if (name == null || name.trim().isEmpty) return;
    final p = UserData.instance.createPlaylist(name.trim());
    if (context.mounted) {
      AppNav.push(context, PlaylistDetailScreen(playlist: p));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = UserData.instance;
    final store = LibraryStore.instance;
    List<Song> ids(Iterable<int> list) =>
        list.map(store.songById).whereType<Song>().toList();

    // 自動でできるプレイリスト
    final smart = <(IconData, Color, String, List<Song> Function(), bool)>[
      (
        Icons.star_rounded,
        const Color(0xFFB58A4A),
        'お気に入り',
        () => store.songs.where((s) => data.isFavorite(s.id)).toList(),
        false
      ),
      (
        Icons.trending_up_rounded,
        accent,
        'よく聴く曲',
        () => ids(data.mostPlayed),
        true
      ),
      (
        Icons.history_rounded,
        const Color(0xFF6D78A5),
        '最近再生した曲',
        () => ids(data.recent),
        false
      ),
      (
        Icons.new_releases_rounded,
        const Color(0xFF4F8277),
        '最近追加した曲',
        () => ([...store.songs]
              ..sort((a, b) => b.dateAdded.compareTo(a.dateAdded)))
            .take(100)
            .toList(),
        false
      ),
    ];

    return Scaffold(
      body: ListenableBuilder(
          listenable: data,
          builder: (context, _) => CustomScrollView(
            slivers: [
              LargeTitleHeader(
                title: 'プレイリスト',
                actions: [
                  HeaderButton(
                      icon: Icons.add_rounded,
                      tooltip: '新規プレイリスト',
                      onPressed: () => _create(context)),
                ],
              ),
              SliverList.list(children: [
              const SectionTitle('自動プレイリスト'),
              for (final (icon, color, title, songs, count) in smart)
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                  leading: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: Color.alphaBlend(color.withValues(alpha: 0.19), Theme.of(context).colorScheme.surfaceContainerHigh),
                    ),
                    child: Icon(icon, color: actionColor(context), size: 26),
                  ),
                  title: Text(title, style: const TextStyle(fontSize: 17)),
                  subtitle: Text('${songs().length}曲',
                      style: TextStyle(color: subtleColor(context))),
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: subtleColor(context)),
                  onTap: () => AppNav.push(
                      context,
                      SongListScreen(
                          title: title, songs: songs, showPlayCount: count)),
                ),
              const SectionTitle('マイプレイリスト'),
              ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                leading: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.add_rounded, color: actionColor(context), size: 28),
                ),
                title: Text('新規プレイリスト…',
                    style: TextStyle(color: actionColor(context), fontSize: 17, fontWeight: FontWeight.w600)),
                onTap: () => _create(context),
              ),
              for (final p in data.playlists)
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                  leading: PlaylistArtwork(songs: ids(p.songIds), size: 56),
                  title: Text(p.name, style: const TextStyle(fontSize: 17)),
                  subtitle: Text('${p.songIds.length}曲',
                      style: TextStyle(color: subtleColor(context))),
                  trailing: Icon(Icons.chevron_right_rounded,
                      color: subtleColor(context)),
                  onTap: () =>
                      AppNav.push(context, PlaylistDetailScreen(playlist: p)),
                ),
              ]),
              SliverToBoxAdapter(child: SizedBox(height: bottomGap(context))),
            ],
          ),
      ),
    );
  }
}

/// プレイリストのジャケット（4曲以上なら4分割モザイク）
class PlaylistArtwork extends StatelessWidget {
  final List<Song> songs;
  final double size;
  const PlaylistArtwork({super.key, required this.songs, required this.size});

  @override
  Widget build(BuildContext context) {
    // 違うアルバムの曲を優先して4つ選ぶ
    final picked = <Song>[];
    final seen = <int>{};
    for (final s in songs) {
      if (seen.add(s.albumId)) picked.add(s);
      if (picked.length == 4) break;
    }
    if (picked.length < 4) {
      return ArtworkView(
          song: picked.isEmpty ? null : picked.first,
          size: size,
          radius: 6,
          resolution: size > 100 ? 600 : 200);
    }
    final half = size / 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size > 100 ? 10 : 6),
      child: SizedBox(
        width: size,
        height: size,
        child: Wrap(
          children: [
            for (final s in picked)
              ArtworkView(
                  song: s,
                  size: half,
                  radius: 0,
                  resolution: size > 100 ? 300 : 120),
          ],
        ),
      ),
    );
  }
}

class PlaylistDetailScreen extends StatelessWidget {
  final Playlist playlist;
  const PlaylistDetailScreen({super.key, required this.playlist});

  @override
  Widget build(BuildContext context) {
    final data = UserData.instance;
    final store = LibraryStore.instance;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        // 削除済みの曲は表示しないが、並び替え用に元の番号を覚えておく
        final entries = <(int, Song)>[];
        for (var i = 0; i < playlist.songIds.length; i++) {
          final s = store.songById(playlist.songIds[i]);
          if (s != null) entries.add((i, s));
        }
        final songs = entries.map((e) => e.$2).toList();
        final total =
            songs.fold(Duration.zero, (Duration d, s) => d + s.duration);
        return Scaffold(
          appBar: AppBar(
            actions: [
              IconButton(
                icon: const Icon(Icons.add_rounded),
                tooltip: '曲を追加',
                onPressed: () => AppNav.push(
                    context, SongPickerScreen(playlist: playlist)),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (v) async {
                  if (v == 'rename') {
                    final name = await askText(context,
                        title: '名前を変更', initial: playlist.name);
                    if (name != null && name.trim().isNotEmpty) {
                      data.renamePlaylist(playlist, name.trim());
                    }
                  } else if (v == 'delete') {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        title: Text('「${playlist.name}」を削除しますか？'),
                        content: const Text('曲そのものは削除されません。'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.of(d).pop(false),
                              child: const Text('キャンセル')),
                          TextButton(
                              onPressed: () => Navigator.of(d).pop(true),
                              child: const Text('削除',
                                  style: TextStyle(color: accent))),
                        ],
                      ),
                    );
                    if (ok == true && context.mounted) {
                      data.deletePlaylist(playlist);
                      Navigator.of(context).pop();
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('名前を変更')),
                  PopupMenuItem(value: 'delete', child: Text('プレイリストを削除')),
                ],
              ),
            ],
          ),
          body: ReorderableListView.builder(
            padding: EdgeInsets.only(bottom: bottomGap(context)),
            header: Column(
              children: [
                const SizedBox(height: 8),
                Center(child: PlaylistArtwork(songs: songs, size: 230)),
                const SizedBox(height: 16),
                Text(playlist.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('${songs.length}曲 ・ ${formatTotal(total)}',
                    style: TextStyle(color: subtleColor(context))),
                PlayShuffleButtons(songs: songs),
                if (songs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: TextButton.icon(
                      onPressed: () => AppNav.push(
                          context, SongPickerScreen(playlist: playlist)),
                      icon: const Icon(Icons.add_rounded, color: accent),
                      label: const Text('曲を追加',
                          style: TextStyle(color: accent, fontSize: 16)),
                    ),
                  ),
              ],
            ),
            itemCount: entries.length,
            onReorder: (oldI, newI) {
              final from = entries[oldI].$1;
              final to = newI >= entries.length
                  ? playlist.songIds.length
                  : entries[newI].$1;
              data.reorderPlaylist(playlist, from, to);
            },
            itemBuilder: (context, i) {
              final (originalIndex, song) = entries[i];
              return Dismissible(
                key: ValueKey('${playlist.id}-$originalIndex-${song.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: accent,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 24),
                  child: const Icon(Icons.delete_rounded, color: Colors.white),
                ),
                onDismissed: (_) =>
                    data.removeFromPlaylist(playlist, originalIndex),
                child: SongTile(
                  song: song,
                  onTap: () =>
                      PlayerController.instance.playSongs(songs, index: i),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// プレイリストへ曲を選んで追加する画面
class SongPickerScreen extends StatefulWidget {
  final Playlist playlist;
  const SongPickerScreen({super.key, required this.playlist});

  @override
  State<SongPickerScreen> createState() => _SongPickerScreenState();
}

class _SongPickerScreenState extends State<SongPickerScreen> {
  final List<int> selected = [];
  String query = '';

  @override
  Widget build(BuildContext context) {
    final store = LibraryStore.instance;
    final songs = query.isEmpty ? store.songs : store.search(query);
    return Scaffold(
      appBar: AppBar(
        title: Text(selected.isEmpty ? '曲を追加' : '${selected.length}曲を選択中'),
        actions: [
          TextButton(
            onPressed: selected.isEmpty
                ? null
                : () {
                    UserData.instance.addToPlaylist(widget.playlist, selected);
                    Navigator.of(context).pop();
                  },
            child: const Text('追加',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SearchBarField(onChanged: (v) => setState(() => query = v)),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: songs.length,
              itemBuilder: (context, i) {
                final s = songs[i];
                final on = selected.contains(s.id);
                return ListTile(
                  leading: ArtworkView(song: s, size: 44, radius: 5),
                  title: Text(s.title,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(s.artist,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Icon(
                    on
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: on ? accent : subtleColor(context),
                  ),
                  onTap: () => setState(() {
                    if (on) {
                      selected.remove(s.id);
                    } else {
                      selected.add(s.id);
                    }
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS 風の検索欄
class SearchBarField extends StatelessWidget {
  final ValueChanged<String> onChanged;
  final String hint;
  final TextEditingController? controller;
  const SearchBarField(
      {super.key,
      required this.onChanged,
      this.hint = '曲名・アーティスト・アルバム',
      this.controller});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search_rounded),
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        suffixIcon: controller != null && controller!.text.isNotEmpty
            ? IconButton(
                tooltip: '検索をクリア',
                onPressed: () {
                  controller!.clear();
                  onChanged('');
                },
                icon: const Icon(Icons.close_rounded),
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: actionColor(context), width: 1.5),
        ),
      ),
    );
  }
}

