import 'package:asterlink/ui/eax_about_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('EAX about tabs and links work at 320 logical pixels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var checks = 0;
    final opened = <Uri>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EaxAboutPage(
            version: '0.3.0',
            onCheckUpdates: () => checks++,
            openUrl: (uri) async => opened.add(uri),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('首次发布'), findsOneWidget);
    expect(find.text('新版本公告'), findsNothing);

    await tester.tap(find.text('说明'));
    await tester.pumpAndSettle();
    expect(find.text('网盘登录与账号风控'), findsOneWidget);

    await tester.tap(find.text('关于软件'));
    await tester.pumpAndSettle();
    expect(find.text('版本 0.3.0'), findsOneWidget);
    await tester.tap(find.text('检查更新'));
    await tester.tap(find.text('软件官网'));
    expect(checks, 1);
    expect(opened.single, Uri.parse('https://eaxsite.pages.dev/'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
