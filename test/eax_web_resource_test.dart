import 'package:asterlink/core/json.dart';
import 'package:asterlink/data/eax_web_resource.dart';
import 'package:asterlink/download/hls.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'recognizes signed media and explicit attachments without saving segments',
    () {
      final hls = EaxWebResource.recognize(
        'https://cdn.example/playlist?id=2&sig=a%2Bb#player',
        mimeType: 'application/vnd.apple.mpegurl; charset=utf-8',
      );
      expect(hls?.kind, EaxWebResourceKind.hls);
      expect(
        hls?.uri.toString(),
        'https://cdn.example/playlist?id=2&sig=a%2Bb',
      );
      final mp4 = EaxWebResource.recognize(
        'https://cdn.example/media/token',
        media: 'video',
        height: 720,
      );
      expect(mp4?.kind, EaxWebResourceKind.video);
      expect(mp4?.height, 720);
      final file = EaxWebResource.recognize(
        'https://example.test/download?id=1',
        attachment: true,
        suggestedName: 'example.zip',
      );
      expect(file?.kind, EaxWebResourceKind.file);
      expect(file?.name, 'example.zip');
      expect(
        EaxWebResource.recognize('https://example.test/index.html'),
        isNull,
      );
      expect(
        EaxWebResource.recognize(
          'https://example.test/one.m4s',
          mimeType: 'video/mp4',
        ),
        isNull,
      );
      expect(
        EaxWebResource.recognize('blob:https://example.test/x', media: 'video'),
        isNull,
      );
      expect(
        EaxWebResource.recognize('https://user:pass@cdn.example/media.mp4'),
        isNull,
      );
    },
  );

  test('HLS choices bind each URI to its own resolution and audio group', () {
    const master = '''
#EXTM3U
#EXT-X-STREAM-INF:BANDWIDTH=100000,RESOLUTION=426x240
#EXT-X-STREAM-INF:BANDWIDTH=1100000,RESOLUTION=640x360
video/lo.m3u8?sig=a%2Bb
#EXT-X-STREAM-INF:BANDWIDTH=2200000,AVERAGE-BANDWIDTH=2000000,RESOLUTION=1280x720,AUDIO="english"
../video/hi.m3u8
''';
    final choices = HlsPlaylist.variants(
      'https://cdn.example/live/master.m3u8',
      master,
    );
    expect(choices.map((variant) => variant.height), [360, 720]);
    expect(
      choices.first.uri.toString(),
      'https://cdn.example/live/video/lo.m3u8?sig=a%2Bb',
    );
    expect(choices.last.uri.toString(), 'https://cdn.example/video/hi.m3u8');
    expect(choices.last.bandwidth, 2000000);
    expect(choices.map((variant) => variant.separateAudio), [false, true]);
  });

  test(
    'rejects encrypted HLS and keeps a plain media playlist as one stream',
    () {
      const uri = 'https://cdn.example/media.m3u8';
      const clear = '#EXTM3U\n#EXTINF:4,\nsegment.ts\n#EXT-X-ENDLIST';
      expect(HlsPlaylist.variants(uri, clear), isEmpty);
      expect(HlsPlaylist.media(uri, clear).urls, [
        'https://cdn.example/segment.ts',
      ]);
      expect(
        () => HlsPlaylist.variants(
          uri,
          '#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=AES-128,URI="key"',
        ),
        throwsA(isA<AppException>()),
      );
    },
  );
}
