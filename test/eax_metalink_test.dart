import 'package:asterlink/core/json.dart';
import 'package:asterlink/data/eax_metalink.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps mirror order, filename, size and SHA-256 in the download', () {
    final hash = 'a' * 64;
    final file = parseMetalink('''
<metalink xmlns="urn:ietf:params:xml:ns:metalink">
  <file name="report.pdf">
    <size>48</size><hash type="sha-256">$hash</hash>
    <url priority="9">https://mirror.example/report.pdf</url>
    <url priority="2">payload.dat</url>
    <url priority="1">ftp://mirror.example/report.pdf</url>
  </file>
</metalink>
''', Uri.parse('https://first.example/releases/list.meta4')).single;
    expect(file.links.map((uri) => uri.toString()), [
      'https://first.example/releases/payload.dat',
      'https://mirror.example/report.pdf',
    ]);
    final spec = file.download(file.links.first);
    expect(spec.fileName, 'report.pdf');
    expect(spec.expectedSize, 48);
    expect(spec.checksumType, 'sha256');
    expect(spec.checksumValue, hash);
  });

  test('rejects external entities and path-like names', () {
    for (final input in [
      '<!DOCTYPE metalink><metalink/>',
      '<metalink><file name="../x"><url>https://example.com/x</url></file></metalink>',
    ]) {
      expect(() => parseMetalink(input, Uri()), throwsA(isA<AppException>()));
    }
  });
}
