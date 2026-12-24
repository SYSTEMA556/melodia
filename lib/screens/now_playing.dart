import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../beat.dart';
import '../design.dart';
import '../library_store.dart';
import '../lyrics.dart';
import '../models.dart';
import '../player.dart';
import '../widgets.dart';
import 'equalizer.dart';

/// 再生画面を下からせり上げて開く
void openNowPlaying(BuildContext context) {
  Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    opaque: false,
    transitionDuration: const Duration(milliseconds: 380),
    reverseTransitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (_, __, ___) => const NowPlayingScreen(),
    transitionsBuilder: (_, anim, __, child) => SlideTransition(
      position: Tween(begin: const Offset(0, 1), end: Offset.zero)
          .chain(CurveTween(curve: Curves.easeOutCubic))
          .animate(anim),
      child: child,
    ),
  ));
}

enum _Panel { artwork, lyrics, queue }

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  _Panel panel = _Panel.artwork;
  double _drag = 0;

  void _toggle(_Panel p) =>
      setState(() => panel = panel == p ? _Panel.artwork : p);

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return ListenableBuilder(
      listenable: pc,
      builder: (context, _) {
        final song = pc.current;
        if (song == null) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('閉じる'),
              ),
            ),
          );
        }
        final compact = MediaQuery.sizeOf(context).height < 550 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.4;
        return GestureDetector(
          onVerticalDragUpdate: compact || panel != _Panel.artwork
              ? null
              : (d) => setState(
                  () => _drag = (_drag + d.delta.dy).clamp(0.0, 600.0)),
          onVerticalDragCancel: () => setState(() => _drag = 0),
          onVerticalDragEnd: compact || panel != _Panel.artwork
              ? null
              : (d) {
                  if (_drag > 140 || (d.primaryVelocity ?? 0) > 700) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _drag = 0);
                  }
                },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Transform.translate(
            offset: Offset(0, _drag),
            child: Transform.scale(
            // 下へ引くと、少し小さくなりながら離れていく（カードを下ろす感じ）
            scale: 1 - (_drag / 2400).clamp(0.0, 0.08),
            alignment: Alignment.topCenter,
            child: ClipRRect(
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(_drag > 0 ? 28 : 0)),
              child: Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  children: [
                    Positioned.fill(child: _PaletteBackdrop(song: song)),
                    Positioned.fill(child: _AmbientBackground(song: song)),
                    SafeArea(
                      child: LayoutBuilder(builder: (context, box) {
                        final controls = Column(
                        children: [
                          _grabber(),
                          if (panel != _Panel.artwork) _compactHeader(song),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 280),
                              child: switch (panel) {
                                _Panel.artwork => _BigArtwork(song: song),
                                _Panel.lyrics => LyricsPanel(
                                    key: ValueKey('ly${song.id}'), song: song),
                                _Panel.queue => const QueuePanel(),
                              },
                            ),
                          ),
                          if (panel == _Panel.artwork) _titleRow(song),
                          const _ProgressBar(),
                          const _Controls(),
                          _bottomRow(),
                          const SizedBox(height: 8),
                        ],
                        );
                        if (!compact) return controls;
                        return SingleChildScrollView(
                          child: SizedBox(
                            height: math.max(box.maxHeight, 560.0 * MediaQuery.textScalerOf(context).scale(1)),
                            child: controls,
                          ),
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ),
            ),
            ),
          ),
        );
      },
    );
  }

  Widget _grabber() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        IconButton(
          tooltip: '再生画面を閉じる',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
        ),
        const Expanded(
          child: Text('再生中', textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
        ),
        const SizedBox(width: 48),
      ],
    ),
  );

  Widget _compactHeader(Song song) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 12, 8),
        child: Row(
          children: [
            ArtworkView(song: song, size: 60, radius: 6, resolution: 160),
            const SizedBox(width: 14),
            Expanded(child: _titleTexts(song, 17, 15)),
            _favButton(song),
            _moreButton(song),
          ],
        ),
      );

  Widget _titleRow(Song song) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 8, 14, 0),
        child: Row(
          children: [
            Expanded(child: _titleTexts(song, 24, 16)),
            _favButton(song),
            _moreButton(song),
          ],
        ),
      );

  // 長い曲名は横に流す（Apple Music と同じ）
  Widget _titleTexts(Song song, double t, double a) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Marquee(song.title,
              style: TextStyle(
                  color: Colors.white,
                  fontSize: t,
                  letterSpacing: -0.3,
                  fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Marquee(song.artist,
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: a,
                  fontWeight: FontWeight.w500)),
        ],
      );

  Widget _favButton(Song song) => ListenableBuilder(
        listenable: UserData.instance,
        builder: (context, _) {
          final fav = UserData.instance.isFavorite(song.id);
          return IconButton(
            tooltip: fav ? 'お気に入りから削除' : 'お気に入りに追加',
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Icon(
                fav ? Icons.star_rounded : Icons.star_outline_rounded,
                key: ValueKey(fav),
                color: Colors.white,
                size: 28,
              ),
            ),
            onPressed: () => UserData.instance.toggleFavorite(song.id),
          );
        },
      );

  Widget _moreButton(Song song) => IconButton(
        tooltip: '曲のメニュー',
        icon: Container(
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(
              color: Colors.white24, shape: BoxShape.circle),
          child: const Icon(Icons.more_horiz, color: Colors.white, size: 22),
        ),
        onPressed: () => showSongMenu(context, song, fromNowPlaying: true),
      );

  Widget _bottomRow() {
    Widget btn(IconData icon, String label, bool active, VoidCallback onTap) =>
      Expanded(
        child: Semantics(
          selected: active,
          child: TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: active ? Colors.white24 : Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 23),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ),
      );
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 6, 20, 4),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          btn(Icons.lyrics_outlined, '歌詞', panel == _Panel.lyrics,
              () => _toggle(_Panel.lyrics)),
          btn(Icons.equalizer_rounded, '音質調整', false, () {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const EqualizerScreen()));
          }),
          btn(Icons.queue_music_rounded, 'キュー', panel == _Panel.queue,
              () => _toggle(_Panel.queue)),
        ],
      ),
    );
  }
}

/// 大きなジャケット
/// ・一時停止中はわずかに縮む
/// ・左右にスワイプで曲送り
/// ・影はジャケットの色
class _BigArtwork extends StatefulWidget {
  final Song song;
  const _BigArtwork({required this.song});

  @override
  State<_BigArtwork> createState() => _BigArtworkState();
}

class _BigArtworkState extends State<_BigArtwork> {
  double _dx = 0;

  void _end(DragEndDetails d) {
    final pc = PlayerController.instance;
    final v = d.primaryVelocity ?? 0;
    if (_dx < -80 || v < -700) {
      Haptics.light();
      pc.next();
    } else if (_dx > 80 || v > 700) {
      Haptics.light();
      pc.previous();
    }
    setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    return LayoutBuilder(builder: (context, box) {
      final size = math.max(0.0, math.min(box.maxWidth - 48, box.maxHeight - 20));
      if (size < 24) return const SizedBox.shrink();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
        onHorizontalDragEnd: _end,
        onHorizontalDragCancel: () => setState(() => _dx = 0),
        child: Center(
          child: StreamBuilder<bool>(
            stream: PlayerController.instance.player.playingStream,
            initialData: PlayerController.instance.player.playing,
            builder: (context, snap) {
              final playing = snap.data ?? false;
              return FutureBuilder<ArtworkPalette>(
                future: _paletteOf(song),
                initialData: ArtworkPalette.fallback,
                builder: (context, pal) {
                  final glow = (pal.data ?? ArtworkPalette.fallback).vivid;
                  return AnimatedContainer(
                    duration: Duration(milliseconds: _dx == 0 ? 320 : 0),
                    curve: Curves.easeOutBack,
                    transform: Matrix4.identity()
                      ..translateByDouble(_dx * 0.8, 0, 0, 1)
                      ..rotateZ(_dx / 4000),
                    transformAlignment: Alignment.bottomCenter,
                    child: AnimatedScale(
                      scale: playing ? 1.0 : 0.94,
                      duration: const Duration(milliseconds: 500),
                      curve: playing ? Curves.easeOutBack : Curves.easeOutCubic,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 600),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: glow.withValues(alpha: playing ? 0.30 : 0.16),
                              blurRadius: playing ? 28 : 16,
                              spreadRadius: -6,
                              offset: Offset(0, playing ? 26 : 12),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Hero(
                          tag: 'now-art',
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 350),
                            switchInCurve: Curves.easeOut,
                            transitionBuilder: (c, a) => FadeTransition(
                              opacity: a,
                              child: ScaleTransition(
                                  scale: Tween(begin: 0.94, end: 1.0).animate(a), child: c),
                            ),
                            child: ArtworkView(
                              key: ValueKey(song.id),
                              song: song,
                              size: size.toDouble(),
                              radius: 14,
                              resolution: 1000,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      );
    });
  }
}

Future<ArtworkPalette> _paletteOf(Song song) async {
  final custom = UserData.instance.customCoverForSong(song);
  final path = custom ?? await ArtworkCache.forSong(song, size: 300);
  return ArtworkPalette.fromFile(path);
}

/// 一番奥の背景：ジャケットから取り出した色のグラデーション（曲が変わるとゆっくり変わる）
class _PaletteBackdrop extends StatelessWidget {
  final Song song;
  const _PaletteBackdrop({required this.song});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ArtworkPalette>(
      future: _paletteOf(song),
      builder: (context, snap) {
        final p = snap.data ?? ArtworkPalette.fallback;
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: p.base),
          duration: const Duration(milliseconds: 900),
          builder: (context, base, _) => TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: p.vivid),
            duration: const Duration(milliseconds: 900),
            builder: (context, vivid, _) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(base, vivid, 0.16)!,
                    Color.lerp(base, Colors.black, 0.25)!,
                    const Color(0xFF14131A),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProgressBar extends StatefulWidget {
  const _ProgressBar();

  @override
  State<_ProgressBar> createState() => _ProgressBarState();
}

class _ProgressBarState extends State<_ProgressBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return StreamBuilder<Duration>(
      stream: pc.player.positionStream,
      builder: (context, snap) {
        final duration = pc.player.duration ?? pc.current?.duration ?? Duration.zero;
        final pos = snap.data ?? Duration.zero;
        final maxMs = duration.inMilliseconds.toDouble();
        final value = (_dragValue ?? pos.inMilliseconds.toDouble())
            .clamp(0.0, maxMs <= 0 ? 1.0 : maxMs);
        final shown = Duration(milliseconds: value.toInt());
        final remaining = duration - shown;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.white,
                  inactiveTrackColor: Colors.white24,
                  thumbColor: Colors.white,
                  trackHeight: _dragValue != null ? 7 : 4,
                  thumbShape: RoundSliderThumbShape(
                      enabledThumbRadius: _dragValue != null ? 9 : 6),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: value,
                  min: 0,
                  max: maxMs <= 0 ? 1.0 : maxMs,
                  semanticFormatterCallback: (v) => formatDuration(Duration(milliseconds: v.toInt())),
                  onChangeStart: maxMs <= 0 ? null : (v) => setState(() => _dragValue = v),
                  onChanged: maxMs <= 0 ? null : (v) => setState(() => _dragValue = v),
                  onChangeEnd: maxMs <= 0 ? null : (v) {
                    pc.player.seek(Duration(milliseconds: v.toInt()));
                    setState(() => _dragValue = null);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Text(formatDuration(shown),
                        style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabularFigures)),
                    const Spacer(),
                    const _CenterInfo(),
                    const Spacer(),
                    Text('-${formatDuration(remaining.isNegative ? Duration.zero : remaining)}',
                        style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabularFigures)),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _Toggle(
            icon: Icons.shuffle_rounded,
            active: pc.player.shuffleModeEnabled,
            tooltip: 'シャッフル',
            onTap: pc.toggleShuffle,
          ),
          _SkipButton(forward: false),
          const _PlayPauseButton(),
          _SkipButton(forward: true),
          _Toggle(
            icon: pc.player.loopMode == LoopMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            active: pc.player.loopMode != LoopMode.off,
            tooltip: 'リピート',
            onTap: pc.cycleRepeat,
          ),
        ],
      ),
    );
  }
}

/// シャッフル・リピート：オンの時は白く、下に小さな点
class _Toggle extends StatelessWidget {
  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;
  const _Toggle({required this.icon, required this.active, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Pressable(
        scale: 0.85,
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 56,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Icon(icon,
                    key: ValueKey('$icon$active'),
                    size: 26,
                    color: active ? Colors.white : Colors.white.withValues(alpha: 0.45)),
              ),
              const SizedBox(height: 4),
              AnimatedOpacity(
                opacity: active ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Container(
                    width: 4, height: 4, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 前／次：押すと進む向きにちょっと跳ねる。長押しで早送り・巻き戻し
class _SkipButton extends StatefulWidget {
  final bool forward;
  const _SkipButton({required this.forward});

  @override
  State<_SkipButton> createState() => _SkipButtonState();
}

class _SkipButtonState extends State<_SkipButton> {
  double _nudge = 0;

  void _tap() {
    final pc = PlayerController.instance;
    Haptics.light();
    setState(() => _nudge = widget.forward ? 8 : -8);
    Future.delayed(const Duration(milliseconds: 140), () {
      if (mounted) setState(() => _nudge = 0);
    });
    widget.forward ? pc.next() : pc.previous();
  }

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return Tooltip(
      message: widget.forward ? '次の曲（長押しで早送り）' : '前の曲（長押しで巻き戻し）',
      child: GestureDetector(
        onLongPressStart: (_) {
          Haptics.medium();
          pc.startScan(forward: widget.forward);
        },
        onLongPressEnd: (_) => pc.stopScan(),
        onLongPressCancel: pc.stopScan,
        child: Pressable(
          scale: 0.86,
          haptic: false,
          onTap: _tap,
          child: AnimatedSlide(
            offset: Offset(_nudge / 56, 0),
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            child: SizedBox(
              width: 64,
              height: 64,
              child: Icon(widget.forward ? Icons.skip_next_rounded : Icons.skip_previous_rounded,
                  size: 36, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

/// 再生／一時停止：形がなめらかに変わる
class _PlayPauseButton extends StatefulWidget {
  const _PlayPauseButton();

  @override
  State<_PlayPauseButton> createState() => _PlayPauseButtonState();
}

class _PlayPauseButtonState extends State<_PlayPauseButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 260));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return StreamBuilder<PlayerState>(
      stream: pc.player.playerStateStream,
      builder: (context, snap) {
        final playing = snap.data?.playing ?? false;
        playing ? _c.forward() : _c.reverse();
        return Semantics(
          button: true,
          label: playing ? '一時停止' : '再生',
          child: Pressable(
            scale: 0.88,
            haptic: false,
            onTap: () {
              Haptics.medium();
              pc.togglePlay();
            },
            child: Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: Center(
                child: AnimatedIcon(
                  icon: AnimatedIcons.play_pause,
                  progress: CurvedAnimation(parent: _c, curve: Curves.easeInOut),
                  size: 42,
                  color: const Color(0xFF211E2A),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------
// 歌詞
// ------------------------------------------------------------

class LyricsPanel extends StatefulWidget {
  final Song song;
  const LyricsPanel({super.key, required this.song});

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel>
    with WidgetsBindingObserver {
  late Future<_LyricsState> _future = _load();
  final _scroll = ScrollController();
  final List<GlobalKey> _keys = [];
  int _lastIndex = -2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 設定画面で許可して戻ってきたら読み直す
    if (state == AppLifecycleState.resumed) {
      LyricsLoader.clearCache();
      setState(() => _future = _load());
    }
  }

  Future<_LyricsState> _load() async {
    final access = await NativeLibrary.hasAllFilesAccess();
    if (!access) return const _LyricsState(LyricsResult.noAccess, null);
    final (result, lyrics) = await LyricsLoader.load(widget.song);
    return _LyricsState(result, lyrics);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_LyricsState>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(
              child: CircularProgressIndicator(color: Colors.white54));
        }
        final st = snap.data!;
        if (st.result == LyricsResult.noAccess) {
          return _message(
            '歌詞ファイル（.lrc）を読むには\n「すべてのファイルへのアクセス」の許可が必要です',
            action: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: Colors.white, foregroundColor: Colors.black),
              onPressed: NativeLibrary.requestAllFilesAccess,
              child: const Text('許可する'),
            ),
          );
        }
        final lyrics = st.lyrics;
        if (lyrics == null || lyrics.lines.isEmpty) {
          return _message('歌詞が見つかりません\n\n曲と同じフォルダに同じ名前の .lrc ファイルを置くと表示されます');
        }
        if (!lyrics.synced) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(28, 12, 28, 40),
            children: [
              for (final l in lyrics.lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(l.text,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700)),
                ),
            ],
          );
        }
        while (_keys.length < lyrics.lines.length) {
          _keys.add(GlobalKey());
        }
        return StreamBuilder<Duration>(
          stream: PlayerController.instance.player.positionStream,
          builder: (context, posSnap) {
            final pos = (posSnap.data ?? Duration.zero) +
                const Duration(milliseconds: 250);
            final current = lyrics.indexAt(pos);
            if (current != _lastIndex) {
              _lastIndex = current;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (current < 0 || current >= _keys.length) return;
                final ctx = _keys[current].currentContext;
                if (ctx != null) {
                  Scrollable.ensureVisible(ctx,
                      alignment: 0.3,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic);
                }
              });
            }
            // 上下の端をふわっと消す
            return ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.08, 0.86, 1],
              ).createShader(r),
              child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 300),
              itemCount: lyrics.lines.length,
              // 全行を作っておかないと自動スクロールで行が見つからない
              cacheExtent: 100000,
              itemBuilder: (context, i) {
                final line = lyrics.lines[i];
                final active = i == current;
                return GestureDetector(
                  key: _keys[i],
                  onTap: () => PlayerController.instance.player.seek(line.time),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 300),
                    style: TextStyle(
                      color: active ? Colors.white : Colors.white38,
                      fontSize: active ? 27 : 25,
                      fontWeight: FontWeight.w800,
                      height: 1.3,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(line.text.isEmpty ? '♪' : line.text),
                    ),
                  ),
                );
              },
            ),
            );
          },
        );
      },
    );
  }

  Widget _message(String text, {Widget? action}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lyrics_outlined, color: Colors.white54, size: 48),
              const SizedBox(height: 12),
              Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 15)),
              if (action != null) ...[const SizedBox(height: 16), action],
            ],
          ),
        ),
      );
}

class _LyricsState {
  final LyricsResult result;
  final Lyrics? lyrics;
  const _LyricsState(this.result, this.lyrics);
}

// ------------------------------------------------------------
// 次に再生（キュー）
// ------------------------------------------------------------

class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key});

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return StreamBuilder<SequenceState>(
      stream: pc.player.sequenceStateStream,
      builder: (context, _) {
        final items = pc.upNext();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 16, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('次に再生',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700)),
                  ),
                  Text('${items.length}曲',
                      style: const TextStyle(color: Colors.white54)),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Text('キューは空です',
                          style: TextStyle(color: Colors.white54)))
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return Dismissible(
                          key: ValueKey('q${item.index}-${item.song.id}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            color: Colors.white10,
                            child: const Icon(Icons.remove_circle_outline,
                                color: Colors.white),
                          ),
                          onDismissed: (_) => pc.removeFromQueue(item.index),
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 24),
                            leading: ArtworkView(
                                song: item.song,
                                size: 44,
                                radius: 5,
                                resolution: 160),
                            title: Text(item.song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white)),
                            subtitle: Text(item.song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white60)),
                            onTap: () => pc.jumpTo(item.index),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}


// ------------------------------------------------------------
// 背景：ジャケットのぼかしを、拍とは関係なくゆっくり動かす
// （明滅はさせない。40秒かけて一周するくらいの、ゆるい揺らぎ）
// ------------------------------------------------------------

class _AmbientBackground extends StatefulWidget {
  final Song song;
  const _AmbientBackground({required this.song});

  @override
  State<_AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<_AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(seconds: 40));
  late Widget _background;

  @override
  void initState() {
    super.initState();
    _background = RepaintBoundary(child: BlurredArtwork(song: widget.song));
    UserData.instance.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _AmbientBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) {
      _background = RepaintBoundary(child: BlurredArtwork(song: widget.song));
    }
  }

  void _sync() {
    final on = UserData.instance.ambientMotion;
    if (on && !_c.isAnimating) _c.repeat();
    if (!on && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    UserData.instance.removeListener(_sync);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _c,
          child: _background,
          builder: (context, child) {
            if (!UserData.instance.ambientMotion) return child!;
            final t = _c.value * 2 * math.pi;
            // ゆっくり回りながら、少し漂って、少し膨らむ
            return Transform.translate(
              offset: Offset(math.sin(t) * 24, math.cos(t * 2) * 18),
              child: Transform.rotate(
                angle: math.sin(t) * 0.12,
                child: Transform.scale(
                  scale: 1.12 + 0.06 * math.sin(t * 3),
                  child: child,
                ),
              ),
            );
          },
        ),
        Container(color: Colors.black.withValues(alpha: 0.46)),
      ],
    );
  }
}

/// 時間表示の真ん中：早送り中は倍率、それ以外は BPM
class _CenterInfo extends StatelessWidget {
  const _CenterInfo();

  @override
  Widget build(BuildContext context) {
    final pc = PlayerController.instance;
    return ValueListenableBuilder<int>(
      valueListenable: pc.scanSpeed,
      builder: (context, speed, _) {
        if (speed != 0) {
          return Text(
            speed > 0 ? '▶▶ ×$speed' : '◀◀ ×${-speed}',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700),
          );
        }
        return ListenableBuilder(
          listenable: Listenable.merge([BeatEngine.instance, UserData.instance]),
          builder: (context, _) {
            final bpm = BeatEngine.instance.currentBpm;
            if (!UserData.instance.bpmAnalysis || bpm == null) {
              return const SizedBox.shrink();
            }
            return Text('${bpm.round()} BPM',
                style: const TextStyle(color: Colors.white60, fontSize: 12));
          },
        );
      },
    );
  }
}

