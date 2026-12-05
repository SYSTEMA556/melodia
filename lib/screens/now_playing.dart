import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:just_audio/just_audio.dart';

import '../beat.dart';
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
        return GestureDetector(
          onVerticalDragUpdate: panel != _Panel.artwork
              ? null
              : (d) => setState(
                  () => _drag = (_drag + d.delta.dy).clamp(0.0, 600.0)),
          onVerticalDragEnd: panel != _Panel.artwork
              ? null
              : (d) {
                  if (_drag > 140 || (d.primaryVelocity ?? 0) > 700) {
                    Navigator.of(context).pop();
                  } else {
                    setState(() => _drag = 0);
                  }
                },
          child: Transform.translate(
            offset: Offset(0, _drag),
            child: ClipRRect(
              borderRadius:
                  BorderRadius.vertical(top: Radius.circular(_drag > 0 ? 24 : 0)),
              child: Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  children: [
                    Positioned.fill(child: _BeatBackground(song: song)),
                    SafeArea(
                      child: Column(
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
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _grabber() => GestureDetector(
        onTap: () => Navigator.of(context).pop(),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 40),
          color: Colors.transparent,
          child: Container(
            width: 40,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.white38,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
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
            Expanded(child: _titleTexts(song, 21, 19)),
            _favButton(song),
            _moreButton(song),
          ],
        ),
      );

  Widget _titleTexts(Song song, double t, double a) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Colors.white,
                  fontSize: t,
                  fontWeight: FontWeight.w700)),
          Text(song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.white70, fontSize: a)),
        ],
      );

  Widget _favButton(Song song) => ListenableBuilder(
        listenable: UserData.instance,
        builder: (context, _) {
          final fav = UserData.instance.isFavorite(song.id);
          return IconButton(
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
        icon: Container(
          padding: const EdgeInsets.all(3),
          decoration: const BoxDecoration(
              color: Colors.white24, shape: BoxShape.circle),
          child: const Icon(Icons.more_horiz, color: Colors.white, size: 22),
        ),
        onPressed: () => showSongMenu(context, song, fromNowPlaying: true),
      );

  Widget _bottomRow() {
    Widget btn(IconData icon, bool active, VoidCallback onTap) => IconButton(
          onPressed: onTap,
          icon: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: active ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon,
                color: active ? Colors.black87 : Colors.white70, size: 24),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          btn(Icons.lyrics_outlined, panel == _Panel.lyrics,
              () => _toggle(_Panel.lyrics)),
          btn(Icons.equalizer_rounded, false, () {
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const EqualizerScreen()));
          }),
          btn(Icons.format_list_bulleted_rounded, panel == _Panel.queue,
              () => _toggle(_Panel.queue)),
        ],
      ),
    );
  }
}

/// 大きなジャケット：一時停止中は少し縮む（Apple Music と同じ動き）
class _BigArtwork extends StatelessWidget {
  final Song song;
  const _BigArtwork({required this.song});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final size = (box.maxWidth - 56).clamp(100.0, box.maxHeight - 24);
      return Center(
        child: StreamBuilder<bool>(
          stream: PlayerController.instance.player.playingStream,
          initialData: PlayerController.instance.player.playing,
          builder: (context, snap) {
            final playing = snap.data ?? false;
            return AnimatedScale(
              scale: playing ? 1.0 : 0.8,
              duration: const Duration(milliseconds: 450),
              curve: playing ? Curves.easeOutBack : Curves.easeOutCubic,
              child: Hero(
                tag: 'now-art',
                child: ArtworkView(
                  key: ValueKey(song.id),
                  song: song,
                  size: size.toDouble(),
                  radius: 12,
                  shadow: playing,
                  resolution: 1000,
                ),
              ),
            );
          },
        ),
      );
    });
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
                      enabledThumbRadius: _dragValue != null ? 7 : 0),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: value,
                  min: 0,
                  max: maxMs <= 0 ? 1.0 : maxMs,
                  onChangeStart: (v) => setState(() => _dragValue = v),
                  onChanged: (v) => setState(() => _dragValue = v),
                  onChangeEnd: (v) {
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
                            color: Colors.white60, fontSize: 12)),
                    const Spacer(),
                    const _CenterInfo(),
                    const Spacer(),
                    Text('-${formatDuration(remaining.isNegative ? Duration.zero : remaining)}',
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 12)),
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            iconSize: 34,
            icon: Icon(Icons.shuffle_rounded,
                color: pc.player.shuffleModeEnabled
                    ? Colors.white
                    : Colors.white38),
            onPressed: pc.toggleShuffle,
          ),
          GestureDetector(
            onLongPressStart: (_) => pc.startScan(forward: false),
            onLongPressEnd: (_) => pc.stopScan(),
            onLongPressCancel: pc.stopScan,
            child: IconButton(
              iconSize: 50,
              color: Colors.white,
              icon: const Icon(Icons.fast_rewind_rounded),
              onPressed: pc.previous,
            ),
          ),
          StreamBuilder<PlayerState>(
            stream: pc.player.playerStateStream,
            builder: (context, snap) {
              final playing = snap.data?.playing ?? false;
              return IconButton(
                iconSize: 72,
                color: Colors.white,
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (c, a) =>
                      ScaleTransition(scale: a, child: c),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    key: ValueKey(playing),
                    size: 72,
                  ),
                ),
                onPressed: pc.togglePlay,
              );
            },
          ),
          GestureDetector(
            onLongPressStart: (_) => pc.startScan(forward: true),
            onLongPressEnd: (_) => pc.stopScan(),
            onLongPressCancel: pc.stopScan,
            child: IconButton(
              iconSize: 50,
              color: Colors.white,
              icon: const Icon(Icons.fast_forward_rounded),
              onPressed: pc.next,
            ),
          ),
          IconButton(
            iconSize: 34,
            icon: Icon(
              pc.player.loopMode == LoopMode.one
                  ? Icons.repeat_one_rounded
                  : Icons.repeat_rounded,
              color: pc.player.loopMode == LoopMode.off
                  ? Colors.white38
                  : Colors.white,
            ),
            onPressed: pc.cycleRepeat,
          ),
        ],
      ),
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
            return ListView.builder(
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
// 背景：ジャケットのぼかし＋低音に合わせた明るさの変化
// ------------------------------------------------------------

class _BeatBackground extends StatefulWidget {
  final Song song;
  const _BeatBackground({required this.song});

  @override
  State<_BeatBackground> createState() => _BeatBackgroundState();
}

class _BeatBackgroundState extends State<_BeatBackground>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late Widget _background;
  double _level = 0;

  @override
  void initState() {
    super.initState();
    _background = RepaintBoundary(child: BlurredArtwork(song: widget.song));
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant _BeatBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) {
      _background = RepaintBoundary(child: BlurredArtwork(song: widget.song));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onTick(Duration _) {
    final mode = UserData.instance.visualMode;
    final player = PlayerController.instance.player;
    double target = 0;
    if (mode > 0 && player.playing) {
      target = BeatEngine.instance.levelAt(player.position);
    }
    // 強くなる時はすぐ、弱くなる時はゆっくり（点滅ではなく「呼吸」に見せる）
    final next = target > _level ? _level + (target - _level) * 0.6 : _level * 0.9;
    if ((next - _level).abs() > 0.003 || (next == 0 && _level != 0)) {
      setState(() => _level = next < 0.003 ? 0 : next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strength = UserData.instance.visualMode >= 2 ? 1.0 : 0.5;
    final l = _level * strength;
    return Stack(
      fit: StackFit.expand,
      children: [
        // ぼかし画像は作り直さない（重いので）
        _background,
        // 低音が強いほど暗幕が薄くなる＝明るくなる
        Container(
            color: Colors.black.withValues(alpha: (0.32 - 0.2 * l).clamp(0.08, 0.32))),
        // 画面の外側がふわっと光る
        if (l > 0)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  radius: 1.05,
                  colors: [
                    Colors.transparent,
                    Colors.white.withValues(alpha: 0.22 * l),
                  ],
                  stops: const [0.55, 1.0],
                ),
              ),
            ),
          ),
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
            if (UserData.instance.visualMode == 0 || bpm == null) {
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
