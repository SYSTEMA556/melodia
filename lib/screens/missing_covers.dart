import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets.dart';

/// ジャケット画像のないアルバムをまとめて表示し、画像を設定できる画面
class MissingCoversScreen extends StatefulWidget {
  const MissingCoversScreen({super.key});

  @override
  State<MissingCoversScreen> createState() => _MissingCoversScreenState();
}

class _MissingCoversScreenState extends State<MissingCoversScreen> {
  late final Future<List<Album>> _noArt = _find();

  /// 端末から画像を読み出せなかったアルバムを探す
  Future<List<Album>> _find() async {
    final albums = LibraryStore.instance.albums;
    final paths = await Future.wait(
        [for (final a in albums) ArtworkCache.forAlbum(a, size: 300)]);
    return [
      for (var i = 0; i < albums.length; i++)
        if (paths[i] == null) albums[i],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final data = UserData.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('画像のないアルバム')),
      body: FutureBuilder<List<Album>>(
        future: _noArt,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(
                child: CircularProgressIndicator(color: accent));
          }
          return ValueListenableBuilder<int>(
            valueListenable: data.coverVersion,
            builder: (context, _, __) {
              final all = snap.data!;
              final remaining =
                  all.where((a) => data.customCoverForAlbum(a) == null).length;
              if (all.isEmpty) {
                return Center(
                  child: Text('すべてのアルバムに画像があります',
                      style: TextStyle(color: subtleColor(context))),
                );
              }
              final width =
                  (MediaQuery.of(context).size.width - 20 * 2 - 16) / 2;
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: Text(
                        remaining == 0
                            ? 'すべて設定済みです'
                            : 'あと$remainingアルバム。タップして写真から画像を選べます。',
                        style: TextStyle(color: subtleColor(context)),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    sliver: SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: 16,
                        childAspectRatio: width / (width + 46),
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final a = all[i];
                          final done = data.customCoverForAlbum(a) != null;
                          return Stack(
                            children: [
                              AlbumCard(
                                album: a,
                                width: width,
                                onTap: () => pickAlbumCover(context, a),
                              ),
                              Positioned(
                                right: 8,
                                top: 8,
                                child: CircleAvatar(
                                  radius: 15,
                                  backgroundColor:
                                      done ? Colors.green : Colors.black54,
                                  child: Icon(
                                    done
                                        ? Icons.check_rounded
                                        : Icons.add_photo_alternate_rounded,
                                    size: 17,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                        childCount: all.length,
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
