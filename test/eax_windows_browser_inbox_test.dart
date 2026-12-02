import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:asterlink/domain/models.dart';
import 'package:asterlink/platform/browser_inbox.dart';

void main() {
  late Directory dir;
  const id = '11223344112233441122334411223344';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('eax-inbox-test-');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
  File item(String suffix) => File('${dir.path}/$id.$suffix');
  Future<void> offer(String suffix, String url) => item(
    suffix,
  ).writeAsString(jsonEncode({'url': url, 'name': r'C:\private\sample.zip'}));
  test(
    'persist before receipt and recover an interrupted claim once',
    () async {
      final jobs = <DownloadSpec>[];
      final inbox = BrowserInbox(
        dir,
        (key) => jobs.any((s) => s.source?['eaxBrowserId'] == key),
        (s) async {
          expect(await item('result').exists(), isFalse);
          jobs.add(s);
        },
      );
      await offer('offer', 'https://example.org/file');
      await inbox.drain();
      expect(jobs.single.fileName, 'sample.zip');
      expect(await item('result').readAsString(), 'ok');
      await item('result').delete();
      await offer('claimed', 'https://example.org/file');
      await inbox.drain();
      expect(jobs.length, 1);
      expect(await item('result').readAsString(), 'ok');
    },
  );
  test('invalid schemes and queue rejection return failure', () async {
    final inbox = BrowserInbox(
      dir,
      (_) => false,
      (_) async => throw StateError('full'),
    );
    for (final url in ['file:///c:/a', 'https://example.org/file']) {
      await offer('offer', url);
      await inbox.drain();
      expect(await item('result').readAsString(), 'error');
      await item('result').delete();
    }
  });
}
