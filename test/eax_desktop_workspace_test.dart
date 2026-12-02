import 'package:asterlink/ui/desktop_sections.dart';
import 'package:asterlink/ui/eax_desktop_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final compact in [false, true]) {
    testWidgets('section changes preserve typed input, compact=$compact', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: compact ? 430 : 790,
              child: const DesktopSections([
                (title: '下载', icon: Icons.download, content: TextField()),
                (title: '外观', icon: Icons.palette, content: Text('选择主题颜色')),
              ]),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'EAX');
      await tester.tap(
        find.widgetWithText(compact ? ChoiceChip : ListTile, '外观'),
      );
      await tester.pumpAndSettle();
      expect(find.text('选择主题颜色'), findsOneWidget);
      await tester.tap(
        find.widgetWithText(compact ? ChoiceChip : ListTile, '下载'),
      );
      await tester.pumpAndSettle();
      expect(find.text('EAX'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('reduced motion switches the active page immediately', (
    tester,
  ) async {
    Widget page(int index) => MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: DesktopPageMotion(index: index, child: const SizedBox()),
    );
    await tester.pumpWidget(page(0));
    await tester.pumpWidget(page(1));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
