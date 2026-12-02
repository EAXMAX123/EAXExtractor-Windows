import 'dart:io';
import 'package:asterlink/app_services.dart';
import 'package:asterlink/data/state_store.dart';
import 'package:asterlink/main.dart';
import 'package:asterlink/ui/eax_desktop_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support.dart';

void main() {
  testWidgets(
    'Windows shortcuts, navigation, and resize retain the input',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 760);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final root = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('eax-win-shell-'),
      ))!;
      final services = (await tester.runAsync(
        () async => AppServices(
          store: StateStore.memory(),
          dataDirectory: root,
          cacheDirectory: Directory('${root.path}/cache'),
          transport: FakeNative(),
          files: FakeFiles(root),
          http: FakeHttp(),
          controlEnabled: false,
          platformFeatures: false,
        ),
      ))!;
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        var closed = false;
        services.close().then((_) => closed = true);
        for (var n = 0; n < 50 && !closed; n++) {
          await tester.pump(const Duration(milliseconds: 25));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(closed, isTrue);
        await tester.runAsync(() => root.delete(recursive: true));
      });
      await tester.pumpWidget(AsterLinkApp(services));
      await tester.pumpAndSettle();
      final input = find.byKey(const Key('parse-input'));
      await tester.enterText(input, 'https://example.com/report.pdf');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      EaxDesktopRail rail() => tester.widget(find.byType(EaxDesktopRail));
      expect(rail().selected, 3);
      for (final index in [4, 5, 0]) {
        await tester.tap(find.byKey(ValueKey('navigation-$index')));
        await tester.pumpAndSettle();
        expect(rail().selected, index);
      }
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is AssetImage &&
              (widget.image as AssetImage).assetName == 'assets/icons/app.png',
        ),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('navigation-4')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('外观与主题'));
      await tester.pumpAndSettle();
      for (final entry in [
        ('纯黑', Colors.black, Colors.white),
        ('纯白', Colors.white, Colors.black),
      ]) {
        await tester.tap(find.widgetWithText(ChoiceChip, entry.$1));
        for (var attempt = 0; attempt < 30; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (services.settings.theme == (entry.$1 == '纯黑' ? 'Dark' : 'Light'))
            break;
        }
        expect(services.settings.theme, entry.$1 == '纯黑' ? 'Dark' : 'Light');
        await tester.pumpAndSettle();
        final colors = Theme.of(
          tester.element(find.byType(EaxDesktopRail)),
        ).colorScheme;
        expect(colors.surface, entry.$2);
        expect(colors.primary, entry.$3);
      }
      await tester.tap(find.byKey(const ValueKey('navigation-0')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(740, 590);
      await tester.pumpAndSettle();
      expect(rail().compact, isTrue);
      expect(
        tester.widget<TextField>(input).controller!.text,
        'https://example.com/report.pdf',
      );
      expect(tester.takeException(), isNull);
    },
    skip: !Platform.isWindows,
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
