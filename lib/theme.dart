import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// barefoot の識別色。画面内の文字・操作にはテーマの primary を使う。
const accent = Color(0xFF7462D0);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  const ink = Color(0xFF211E2A);
  final bg = dark ? const Color(0xFF14131A) : const Color(0xFFF7F6F3);
  final primary = dark ? const Color(0xFFC5B7FF) : const Color(0xFF5542A9);
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  ).copyWith(
    primary: primary,
    onPrimary: dark ? const Color(0xFF241B48) : Colors.white,
    primaryContainer: dark ? const Color(0xFF393050) : const Color(0xFFE9E3FA),
    onPrimaryContainer: dark ? const Color(0xFFE6DEFF) : const Color(0xFF382778),
    surface: bg,
    onSurface: dark ? const Color(0xFFF1EFF5) : ink,
    onSurfaceVariant: dark ? const Color(0xFFBBB6C6) : const Color(0xFF625E6C),
    surfaceContainer: dark ? const Color(0xFF201E28) : const Color(0xFFEFEDF0),
    surfaceContainerHigh: dark ? const Color(0xFF292633) : Colors.white,
    surfaceContainerHighest: dark ? const Color(0xFF312E3B) : const Color(0xFFE8E5EB),
    outlineVariant: dark ? const Color(0xFF484451) : const Color(0xFFDAD6DF),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: bg,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 0.7,
      space: 0.7,
    ),
    listTileTheme: ListTileThemeData(iconColor: primary),
    sliderTheme: const SliderThemeData(
      trackHeight: 4,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 7),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 18),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primaryContainer,
      height: 68,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
        fontSize: 11,
        fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w700 : FontWeight.w500,
        color: states.contains(WidgetState.selected)
            ? scheme.primary : scheme.onSurfaceVariant,
      )),
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
        color: states.contains(WidgetState.selected)
            ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
        size: 24,
      )),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    cupertinoOverrideTheme: CupertinoThemeData(primaryColor: primary),
  );
}

Color subtleColor(BuildContext context) => Theme.of(context).colorScheme.onSurfaceVariant;
Color actionColor(BuildContext context) => Theme.of(context).colorScheme.primary;

/// 大きな見出し（「ライブラリ」など）
class LargeTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const LargeTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// セクション見出し（「最近追加した項目」など）
class SectionTitle extends StatelessWidget {
  final String text;
  final VoidCallback? onMore;
  const SectionTitle(this.text, {super.key, this.onMore});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w700)),
          ),
          if (onMore != null)
            TextButton(
              onPressed: onMore,
              child: const Text('すべて表示', style: TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }
}

