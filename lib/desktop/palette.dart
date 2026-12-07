import 'package:flutter/material.dart';

/// Windows 版の色。昔の iTunes（9〜10 の頃）の雰囲気を下敷きにしている
class Palette {
  final bool dark;
  final Color toolbarTop, toolbarBottom, toolbarLine;
  final Color lcdTop, lcdBottom, lcdBorder, lcdText, lcdSub;
  final Color sidebar, sidebarHeader, sidebarText;
  final Color selectTop, selectBottom, selectText;
  final Color tableBg, tableAlt, tableText, tableSub, tableLine;
  final Color headerTop, headerBottom, headerText;
  final Color statusTop, statusBottom, statusText;
  final Color panel, panelText, panelSub;
  final Color buttonTop, buttonBottom, buttonBorder, buttonIcon;
  final Color accent;

  const Palette({
    required this.dark,
    required this.toolbarTop,
    required this.toolbarBottom,
    required this.toolbarLine,
    required this.lcdTop,
    required this.lcdBottom,
    required this.lcdBorder,
    required this.lcdText,
    required this.lcdSub,
    required this.sidebar,
    required this.sidebarHeader,
    required this.sidebarText,
    required this.selectTop,
    required this.selectBottom,
    required this.selectText,
    required this.tableBg,
    required this.tableAlt,
    required this.tableText,
    required this.tableSub,
    required this.tableLine,
    required this.headerTop,
    required this.headerBottom,
    required this.headerText,
    required this.statusTop,
    required this.statusBottom,
    required this.statusText,
    required this.panel,
    required this.panelText,
    required this.panelSub,
    required this.buttonTop,
    required this.buttonBottom,
    required this.buttonBorder,
    required this.buttonIcon,
    required this.accent,
  });

  static const light = Palette(
    dark: false,
    toolbarTop: Color(0xFFEDEDED),
    toolbarBottom: Color(0xFFC8C8C8),
    toolbarLine: Color(0xFF8E8E8E),
    lcdTop: Color(0xFFF8F9F4),
    lcdBottom: Color(0xFFE4E8DC),
    lcdBorder: Color(0xFF9A9A9A),
    lcdText: Color(0xFF1E1E1E),
    lcdSub: Color(0xFF5A5E57),
    sidebar: Color(0xFFDCE3EA),
    sidebarHeader: Color(0xFF6B7684),
    sidebarText: Color(0xFF1F2328),
    selectTop: Color(0xFF6C9DE3),
    selectBottom: Color(0xFF3A6FC8),
    selectText: Colors.white,
    tableBg: Colors.white,
    tableAlt: Color(0xFFF1F5FA),
    tableText: Color(0xFF1C1C1C),
    tableSub: Color(0xFF7A7A7A),
    tableLine: Color(0xFFD9D9D9),
    headerTop: Color(0xFFFAFAFA),
    headerBottom: Color(0xFFE2E2E2),
    headerText: Color(0xFF333333),
    statusTop: Color(0xFFE4E4E4),
    statusBottom: Color(0xFFCACACA),
    statusText: Color(0xFF3A3A3A),
    panel: Color(0xFFF6F6F6),
    panelText: Color(0xFF1C1C1C),
    panelSub: Color(0xFF7A7A7A),
    buttonTop: Color(0xFFFFFFFF),
    buttonBottom: Color(0xFFD6D6D6),
    buttonBorder: Color(0xFF8A8A8A),
    buttonIcon: Color(0xFF2E2E2E),
    accent: Color(0xFFFA2D48),
  );

  static const darkPalette = Palette(
    dark: true,
    toolbarTop: Color(0xFF3C3C3F),
    toolbarBottom: Color(0xFF2A2A2D),
    toolbarLine: Color(0xFF111111),
    lcdTop: Color(0xFF2E3034),
    lcdBottom: Color(0xFF232427),
    lcdBorder: Color(0xFF0E0E0E),
    lcdText: Color(0xFFF0F0F0),
    lcdSub: Color(0xFFA6A9AE),
    sidebar: Color(0xFF1F2124),
    sidebarHeader: Color(0xFF8B929B),
    sidebarText: Color(0xFFE4E6E9),
    selectTop: Color(0xFF4C7FD0),
    selectBottom: Color(0xFF2E5CA8),
    selectText: Colors.white,
    tableBg: Color(0xFF1B1B1D),
    tableAlt: Color(0xFF222326),
    tableText: Color(0xFFE6E6E6),
    tableSub: Color(0xFF8E8E93),
    tableLine: Color(0xFF333336),
    headerTop: Color(0xFF2E2E31),
    headerBottom: Color(0xFF252528),
    headerText: Color(0xFFD0D0D0),
    statusTop: Color(0xFF2D2D30),
    statusBottom: Color(0xFF232326),
    statusText: Color(0xFFB8B8B8),
    panel: Color(0xFF1F2023),
    panelText: Color(0xFFE6E6E6),
    panelSub: Color(0xFF8E8E93),
    buttonTop: Color(0xFF55565A),
    buttonBottom: Color(0xFF38393C),
    buttonBorder: Color(0xFF151515),
    buttonIcon: Color(0xFFEDEDED),
    accent: Color(0xFFFF4F66),
  );

  static Palette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? darkPalette : light;

  LinearGradient vertical(Color top, Color bottom) => LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]);
}

/// Windows で日本語がきれいに出るフォント
const deskFont = 'Meiryo UI';
const deskFontFallback = ['Yu Gothic UI', 'Meiryo', 'Segoe UI'];
