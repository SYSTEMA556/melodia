import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Apple Music 風のピンクがかった赤
const accent = Color(0xFFFA2D48);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final bg = dark ? Colors.black : Colors.white;
  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
  ).copyWith(
    primary: accent,
    surface: bg,
    onSurface: dark ? Colors.white : Colors.black,
    surfaceContainerHighest:
        dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    scaffoldBackgroundColor: bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: dark ? Colors.white10 : Colors.black12,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: accent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: dark ? Colors.white : Colors.black,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: dark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
      thickness: 0.6,
      space: 0.6,
    ),
    listTileTheme: const ListTileThemeData(iconColor: accent),
    sliderTheme: const SliderThemeData(
      trackHeight: 3,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xF2121212) : const Color(0xF7F9F9F9),
      indicatorColor: Colors.transparent,
      height: 62,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: s.contains(WidgetState.selected)
                ? accent
                : (dark ? Colors.white54 : Colors.black45),
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            color: s.contains(WidgetState.selected)
                ? accent
                : (dark ? Colors.white54 : Colors.black45),
          )),
    ),
    cupertinoOverrideTheme: const CupertinoThemeData(primaryColor: accent),
  );
}

/// 薄いグレーの文字色（サブテキスト用）
Color subtleColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white54
        : const Color(0xFF8A8A8E);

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
                    fontSize: 32,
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
                    fontSize: 21, fontWeight: FontWeight.w700)),
          ),
          if (onMore != null)
            TextButton(
              onPressed: onMore,
              child: const Text('すべて表示',
                  style: TextStyle(color: accent, fontSize: 15)),
            ),
        ],
      ),
    );
  }
}
