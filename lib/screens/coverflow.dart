import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../library_store.dart';
import '../models.dart';
import '../player.dart';
import '../widgets.dart';
import 'library.dart';

/// 昔の iTunes / iPod の「カバーフロー」
/// ・PageView は「指の動き」だけを担当（見えない）
/// ・その上に、ページ位置から計算した3D配置でジャケットを描く
class CoverFlowScreen extends StatefulWidget {
  const CoverFlowScreen({super.key});

  @override
  State<CoverFlowScreen> createState() => _CoverFlowScreenState();
}

class _CoverFlowScreenState extends State<CoverFlowScreen> {
  final controller = PageController(viewportFraction: 0.22);
  late List<Album> albums;

  @override
  void initState() {
    super.initState();
    albums = [...LibraryStore.instance.albums]..sort((a, b) {
        final c = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
        return c != 0 ? c : b.year.compareTo(a.year);
      });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  double get _page {
    if (controller.hasClients && controller.position.haveDimensions) {
      return controller.page ?? 0;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    if (albums.isEmpty) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
            child: Text('アルバムがありません',
                style: TextStyle(color: Colors.white70))),
      );
    }
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(
        builder: (context, box) {
          final coverSize = math.min(box.maxWidth * 0.56, box.maxHeight * 0.42);
          return AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final page = _page;
              final centerIndex = page.round().clamp(0, albums.length - 1);
              final center = albums[centerIndex];
              return Stack(
                children: [
                  // 背景：中央のジャケットをぼかして暗く
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.55,
                      child: BlurredArtwork(song: center.firstSong),
                    ),
                  ),
                  Positioned.fill(
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black54, Colors.black87, Colors.black],
                        ),
                      ),
                    ),
                  ),
                  // ジャケット群
                  Positioned.fill(
                    child: IgnorePointer(
                      child: _Covers(
                        albums: albums,
                        page: page,
                        coverSize: coverSize,
                        height: box.maxHeight,
                      ),
                    ),
                  ),
                  // 指の動きを受け取る透明な PageView
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapUp: (d) => _onTap(d, box.maxWidth, coverSize),
                      child: PageView.builder(
                        controller: controller,
                        itemCount: albums.length,
                        itemBuilder: (_, __) => const SizedBox.expand(),
                      ),
                    ),
                  ),
                  // 上部タイトル
                  SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text('カバーフロー',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800)),
                          ),
                          Text('${centerIndex + 1} / ${albums.length}',
                              style: const TextStyle(color: Colors.white54)),
                        ],
                      ),
                    ),
                  ),
                  // 下部：アルバム名・ボタン・スクラバー
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: _BottomInfo(
                      album: center,
                      count: albums.length,
                      index: centerIndex,
                      onScrub: (i) => controller.jumpToPage(i),
                      onOpen: () => AppNav.push(
                          context, AlbumDetailScreen(album: center)),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  void _onTap(TapUpDetails d, double width, double coverSize) {
    final dx = d.localPosition.dx - width / 2;
    final current = _page.round();
    if (dx.abs() < coverSize / 2) {
      AppNav.push(context, AlbumDetailScreen(album: albums[current]));
      return;
    }
    // 横のジャケットをタップしたらそこまで流す
    final steps = dx > 0
        ? 1 + ((dx - coverSize / 2) / (coverSize * 0.3)).floor()
        : -(1 + ((-dx - coverSize / 2) / (coverSize * 0.3)).floor());
    final target = (current + steps).clamp(0, albums.length - 1);
    controller.animateToPage(target,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic);
  }
}

class _Covers extends StatelessWidget {
  final List<Album> albums;
  final double page;
  final double coverSize;
  final double height;

  const _Covers({
    required this.albums,
    required this.page,
    required this.coverSize,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final first = math.max(0, page.floor() - 6);
    final last = math.min(albums.length - 1, page.ceil() + 6);
    final indices = [for (var i = first; i <= last; i++) i]
      // 遠いものから描いて、中央を一番手前に
      ..sort((a, b) => (b - page).abs().compareTo((a - page).abs()));
    final top = height * 0.40 - coverSize / 2;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final i in indices)
          _buildCover(context, i, top),
      ],
    );
  }

  Widget _buildCover(BuildContext context, int i, double top) {
    final d = i - page; // 中央からのずれ（右がプラス）
    final dc = d.clamp(-1.0, 1.0);
    final ad = d.abs();
    // 横位置：中央の隣までは大きく、それより外は詰めて並べる
    final x = ad <= 1
        ? d * coverSize * 0.72
        : d.sign * (coverSize * 0.72 + (ad - 1) * coverSize * 0.26);
    final angle = -dc * 1.15; // 外側の端が奥へ下がる向き
    final scale = 1.0 - 0.18 * dc.abs();
    final width = MediaQuery.of(context).size.width;

    return Positioned(
      left: width / 2 - coverSize / 2 + x,
      top: top,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0012)
          ..rotateY(angle)
          ..scale(scale, scale, 1.0),
        child: _CoverWithReflection(album: albums[i], size: coverSize),
      ),
    );
  }
}

class _CoverWithReflection extends StatelessWidget {
  final Album album;
  final double size;
  const _CoverWithReflection({required this.album, required this.size});

  @override
  Widget build(BuildContext context) {
    final art = ArtworkView(album: album, size: size, radius: 2, resolution: 500);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        art,
        const SizedBox(height: 2),
        // 床に映った反射
        SizedBox(
          width: size,
          height: size * 0.45,
          child: ClipRect(
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x66FFFFFF), Color(0x00FFFFFF)],
              ).createShader(rect),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                maxHeight: size,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(1, -1, 1),
                  child: art,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BottomInfo extends StatelessWidget {
  final Album album;
  final int count;
  final int index;
  final ValueChanged<int> onScrub;
  final VoidCallback onOpen;

  const _BottomInfo({
    required this.album,
    required this.count,
    required this.index,
    required this.onScrub,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return Column(
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Column(
            key: ValueKey(album.id),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 2),
              Text(
                  '${album.artist}${album.year > 0 ? ' ・ ${album.year}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 14)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RoundButton(
                icon: Icons.play_arrow_rounded,
                label: '再生',
                onTap: () => pc.playSongs(album.songs)),
            const SizedBox(width: 12),
            _RoundButton(
                icon: Icons.shuffle_rounded,
                label: 'シャッフル',
                onTap: () => pc.playSongs(album.songs, shuffle: true)),
            const SizedBox(width: 12),
            _RoundButton(
                icon: Icons.format_list_bulleted_rounded,
                label: '曲一覧',
                onTap: onOpen),
          ],
        ),
        if (count > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: Colors.white70,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: index.toDouble(),
                min: 0,
                max: (count - 1).toDouble(),
                onChanged: (v) => onScrub(v.round()),
              ),
            ),
          ),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _RoundButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(icon, color: Colors.white, size: 20),
              const SizedBox(width: 4),
              Text(label,
                  style: const TextStyle(color: Colors.white, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }
}
