import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:melodia/design.dart';
import 'package:melodia/theme.dart';
import 'package:melodia/widgets.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) /
      (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    final theme = buildTheme(brightness);
    test('主要なテキスト色のコントラスト: $brightness', () {
      final c = theme.colorScheme;
      expect(contrast(c.onSurface, c.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.onSurfaceVariant, c.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.primary, c.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
    });

    testWidgets('狭い画面でヘッダーと空の再生操作: $brightness', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var tapped = false;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              LargeTitleHeader(title: 'ライブラリ', actions: [
                HeaderButton(icon: Icons.sort, tooltip: '並び替え',
                    onPressed: () => tapped = true),
                HeaderButton(icon: Icons.settings, tooltip: '設定',
                    onPressed: () {}),
              ]),
              const SliverToBoxAdapter(child: PlayShuffleButtons(songs: [])),
              const SliverToBoxAdapter(child: SizedBox(height: 1000)),
            ],
          ),
        ),
      ));
      await tester.tap(find.byTooltip('並び替え'));
      expect(tapped, isTrue);
      expect(tester.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton)).onPressed, isNull);
      expect(tester.widget<OutlinedButton>(find.byWidgetPredicate((w) => w is OutlinedButton)).onPressed, isNull);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.byTooltip('設定'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
