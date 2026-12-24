/// Melodia の見た目と手ざわりの部品。
///
/// ・Pressable … 押すと少し縮み、指を離すと戻る（手ざわり）
/// ・Glass … すりガラス（後ろをぼかして透かす）
/// ・LargeTitleHeader … 大見出しがスクロールで小さくなって上に収まる
/// ・ArtworkPalette … ジャケットから色を取り出す
/// ・Marquee … 長い曲名を横に流す
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

// ------------------------------------------------------------
// 触覚（軽い振動）
// ------------------------------------------------------------

class Haptics {
  static void tap() => HapticFeedback.selectionClick();
  static void light() => HapticFeedback.lightImpact();
  static void medium() => HapticFeedback.mediumImpact();
}

/// 下に重なっている部分（タブバー・ミニプレーヤー）の高さ＋余白
double bottomGap(BuildContext context, [double extra = 24]) =>
    MediaQuery.paddingOf(context).bottom + extra;

/// 時間表示用：数字の幅をそろえる（再生中に文字がガタガタ動かない）
const tabularFigures = [ui.FontFeature.tabularFigures()];

// ------------------------------------------------------------
// 押すと縮む
// ------------------------------------------------------------

class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final bool haptic;

  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.96,
    this.haptic = true,
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapCancel: () => _set(false),
      onTapUp: (_) => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.haptic) Haptics.tap();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              Haptics.medium();
              widget.onLongPress!();
            },
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Duration(milliseconds: _down ? 90 : 220),
        curve: _down ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}

// ------------------------------------------------------------
// すりガラス
// ------------------------------------------------------------

class Glass extends StatelessWidget {
  final Widget child;
  final BorderRadius? radius;
  final double blur;
  final double opacity;
  final Border? border;

  const Glass({
    super.key,
    required this.child,
    this.radius,
    this.blur = 24,
    this.opacity = 0.72,
    this.border,
  });

  @override
  Widget build(BuildContext context) {
    final fill = Theme.of(context).colorScheme.surfaceContainerHigh.withValues(alpha: opacity);
    final content = BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: radius, border: border),
        child: child,
      ),
    );
    return radius == null
        ? ClipRect(child: content)
        : ClipRRect(borderRadius: radius!, child: content);
  }
}

/// 細い区切り線（髪の毛くらいの細さ）
Color hairline(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? Colors.white.withValues(alpha: 0.12)
    : Colors.black.withValues(alpha: 0.10);

// ------------------------------------------------------------
// 大見出し → スクロールで小見出し（iOS の Large Title）
// ------------------------------------------------------------

class LargeTitleHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final Widget? bottom;
  final double bottomHeight;

  const LargeTitleHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.bottom,
    this.bottomHeight = 0,
  });

  @override
  Widget build(BuildContext context) {
    return SliverPersistentHeader(
      pinned: true,
      delegate: _LargeTitleDelegate(
        title: title,
        actions: actions,
        top: MediaQuery.paddingOf(context).top,
        bottom: bottom,
        bottomHeight: bottomHeight,
      ),
    );
  }
}

class _LargeTitleDelegate extends SliverPersistentHeaderDelegate {
  final String title;
  final List<Widget> actions;
  final double top;
  final Widget? bottom;
  final double bottomHeight;

  _LargeTitleDelegate({
    required this.title,
    required this.actions,
    required this.top,
    required this.bottom,
    required this.bottomHeight,
  });

  static const bar = 56.0;
  static const large = 24.0;

  @override
  double get minExtent => top + bar;

  @override
  double get maxExtent => top + bar + large + bottomHeight;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0).toDouble();
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          Positioned(
            top: top,
            left: 20,
            right: 12,
            height: bar + large * (1 - t),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 30.0 - 10.0 * t,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          if (bottom != null && t < 0.7)
            Positioned(left: 0, right: 0, bottom: 0, height: bottomHeight,
              child: Opacity(opacity: (1 - t / 0.7).clamp(0.0, 1.0), child: bottom)),
          if (overlapsContent)
            Positioned(left: 0, right: 0, bottom: 0,
              child: Divider(height: 1, color: theme.colorScheme.outlineVariant)),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _LargeTitleDelegate old) =>
      old.title != title || old.top != top || old.actions != actions || old.bottom != bottom || old.bottomHeight != bottomHeight;
}

/// 大見出しの右上に置く丸いボタン
class HeaderButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final String? tooltip;
  const HeaderButton({super.key, required this.icon, required this.onPressed, this.tooltip});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: () {
        Haptics.tap();
        onPressed();
      },
      style: IconButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
        foregroundColor: actionColor(context),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

// ------------------------------------------------------------
// ジャケットから色を取り出す
// ------------------------------------------------------------

class ArtworkPalette {
  /// 全体の雰囲気の色（暗め）と、目立つ色（鮮やか）
  final Color base;
  final Color vivid;
  final Color light;
  const ArtworkPalette(this.base, this.vivid, this.light);

  static const fallback =
      ArtworkPalette(Color(0xFF242033), Color(0xFF7462D0), Color(0xFFC5B7FF));

  static final Map<String, Future<ArtworkPalette>> _cache = {};

  static Future<ArtworkPalette> fromFile(String? path) {
    if (path == null) return Future.value(fallback);
    return _cache.putIfAbsent(path, () => _compute(path));
  }

  static Future<ArtworkPalette> _compute(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24, targetHeight: 24);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
      frame.image.dispose();
      if (data == null) return fallback;
      var r = 0.0, g = 0.0, b = 0.0, n = 0;
      HSLColor? best;
      var bestScore = -1.0;
      for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
        final c = Color.fromARGB(255, data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        r += c.r;
        g += c.g;
        b += c.b;
        n++;
        final hsl = HSLColor.fromColor(c);
        // 鮮やかで、明るすぎも暗すぎもしない色を選ぶ
        final score = hsl.saturation * (1 - (hsl.lightness - 0.55).abs() * 1.6);
        if (score > bestScore) {
          bestScore = score;
          best = hsl;
        }
      }
      final avg = Color.from(alpha: 1, red: r / n, green: g / n, blue: b / n);
      final avgHsl = HSLColor.fromColor(avg);
      final base = avgHsl
          .withLightness((avgHsl.lightness * 0.55).clamp(0.10, 0.32))
          .withSaturation((avgHsl.saturation * 1.1).clamp(0.0, 0.85))
          .toColor();
      final vividHsl = (best != null && bestScore > 0.12) ? best : avgHsl;
      final vivid = vividHsl
          .withLightness(vividHsl.lightness.clamp(0.45, 0.65))
          .withSaturation(math.max(vividHsl.saturation, 0.55))
          .toColor();
      final light = vividHsl.withLightness(0.78).withSaturation(0.6).toColor();
      return ArtworkPalette(base, vivid, light);
    } catch (_) {
      return fallback;
    }
  }
}

// ------------------------------------------------------------
// 長い文字を横に流す
// ------------------------------------------------------------

class Marquee extends StatefulWidget {
  final String text;
  final TextStyle style;
  const Marquee(this.text, {super.key, required this.style});

  @override
  State<Marquee> createState() => _MarqueeState();
}

class _MarqueeState extends State<Marquee> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);
  double _overflow = 0;
  Timer? _wait;

  @override
  void didUpdateWidget(covariant Marquee old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _wait?.cancel();
      _c.stop();
      _c.value = 0;
      _overflow = 0;
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _c.dispose();
    super.dispose();
  }

  void _start(double overflow) {
    if (_overflow == overflow) return;
    _overflow = overflow;
    _wait?.cancel();
    _c.stop();
    _c.value = 0;
    if (overflow <= 0) return;
    // 3秒待ってから、文字の長さに合わせた速さで流し、また3秒待つ
    _c.duration = Duration(milliseconds: (overflow * 28 + 1200).round());
    void loop() {
      _wait = Timer(const Duration(seconds: 3), () async {
        if (!mounted) return;
        await _c.forward(from: 0);
        if (!mounted) return;
        _wait = Timer(const Duration(milliseconds: 1500), () {
          if (!mounted) return;
          _c.value = 0;
          loop();
        });
      });
    }

    loop();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final tp = TextPainter(
        text: TextSpan(text: widget.text, style: widget.style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final overflow = tp.width - box.maxWidth;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _start(overflow > 0 ? overflow + 24 : 0);
      });
      final text = Text(widget.text, maxLines: 1, softWrap: false, style: widget.style);
      if (overflow <= 0) return text;
      return ClipRect(
        child: ShaderMask(
          // 右端をふわっと消す
          shaderCallback: (r) => const LinearGradient(
            colors: [Colors.white, Colors.white, Colors.transparent],
            stops: [0, 0.9, 1],
          ).createShader(r),
          blendMode: BlendMode.dstIn,
          child: SizedBox(
            height: tp.height,
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, child) => OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Transform.translate(
                  offset: Offset(-_overflow * Curves.easeInOut.transform(_c.value), 0),
                  child: child,
                ),
              ),
              child: text,
            ),
          ),
        ),
      );
    });
  }
}

