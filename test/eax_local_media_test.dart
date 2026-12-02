import 'dart:convert';

import 'package:asterlink/data/eax_local_media.dart';
import 'package:asterlink/domain/settings.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

Response<ResponseBody> _response(
  RequestOptions request,
  String body, {
  int status = 200,
  Map<String, List<String>> headers = const {},
}) => Response(
  requestOptions: request,
  data: ResponseBody.fromString(body, status),
  statusCode: status,
  headers: Headers.fromMap(headers),
);

EaxLocalMedia _stub(Response<ResponseBody> Function(RequestOptions) send) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) => handler.resolve(send(request)),
    ),
  );
  final media = EaxLocalMedia(dio: dio);
  addTearDown(media.close);
  return media;
}

void main() {
  test('X uses only the selected post MP4 and skips the fallback', () async {
    Map<String, Object> variant(String url, int bitrate) => {
      'content_type': 'video/mp4',
      'url': url,
      'bitrate': bitrate,
    };
    String relay(String id, List<Map<String, Object>> variants) {
      final payload = {
        'data': {
          'tweet_result_by_rest_id': {
            'rest_id': id,
            'result': {
              '__typename': 'Tweet',
              'media_entities2': [
                {
                  'type': 'video',
                  'video_info': {'variants': variants},
                },
              ],
            },
          },
        },
      };
      return '<script>hydrate({value:${jsonEncode(jsonEncode(payload))}})</script>';
    }

    final requests = <Uri>[];
    final media = _stub((request) {
      requests.add(request.uri);
      return _response(
        request,
        relay('999', [variant('https://video.twimg.com/another.mp4', 9000)]) +
            relay('123', [
              variant('https://video.twimg.com/low.mp4', 500),
              variant('https://video.twimg.com/best.mp4?tag=1', 1700),
              variant('https://video.twimg.com.example.net/fake.mp4', 9000),
            ]),
      );
    });
    final result = await media.resolve(
      Uri.parse('https://mobile.twitter.com/demo/status/123?share=private'),
      allowFxTwitter: true,
    );
    expect(requests.single, Uri.parse('https://x.com/demo/status/123'));
    expect(
      result.items.single.uri,
      Uri.parse('https://video.twimg.com/best.mp4?tag=1'),
    );
    expect(result.items.single.extension, 'mp4');
  });

  test('X sends only the post ID to FxTwitter after explicit opt-in', () async {
    final requests = <RequestOptions>[];
    final media = _stub((request) {
      requests.add(request);
      return _response(
        request,
        request.uri.host == 'x.com'
            ? '<meta property="og:description" content="Age-restricted adult content. Log in.">'
            : '''
        {"code":200,"tweet":{"id":"123","text":"sample","media":{"videos":[
          {"type":"video","variants":[
            {"content_type":"video/mp4","bitrate":700,"url":"https://video.twimg.com/a.mp4"},
            {"content_type":"video/mp4","bitrate":999,"url":"https://video.twimg.com.example.net/b.mp4"}
          ]}
        ]}}}
        ''',
      );
    });
    final source = Uri.parse('https://x.com/demo/status/123?tracking=private');
    final defaultResult = await media.resolve(source);
    expect(requests.single.uri.host, 'x.com');
    expect(defaultResult.items, isEmpty);
    expect(defaultResult.unavailableReason, contains('年龄限制'));
    requests.clear();

    final allowedResult = await media.resolve(source, allowFxTwitter: true);
    expect(requests.length, 2);
    final fallback = requests.last;
    expect(fallback.uri, Uri.parse('https://api.fxtwitter.com/status/123'));
    expect(
      fallback.headers.keys.where(
        (key) => const {'cookie', 'referer'}.contains(key.toLowerCase()),
      ),
      isEmpty,
    );
    expect(allowedResult.items.single.uri.host, 'video.twimg.com');
    expect(allowedResult.items.single.uri.path, '/a.mp4');
    expect(allowedResult.items.single.extension, 'mp4');
  });

  test(
    'X rejects responses for another post and ignores HTML as a file',
    () async {
      final media = _stub((request) {
        return _response(
          request,
          request.uri.host == 'x.com'
              ? '<meta property="og:video" content="https://video.twimg.com/x.html">'
              : '''
        {"code":200,"tweet":{"id":"999","media":{"videos":[
          {"type":"video","url":"https://video.twimg.com/wrong.mp4"}
        ]}}}
        ''',
        );
      });
      final result = await media.resolve(
        Uri.parse('https://x.com/i/status/123'),
        allowFxTwitter: true,
      );
      expect(result.items, isEmpty);
      expect(result.unavailableReason, contains('未返回'));
      expect(
        EaxLocalMedia.isXPost(
          Uri.parse('https://x.com.example.net/i/status/123'),
        ),
        isFalse,
      );
      expect(
        EaxLocalMedia.isXPost(Uri.parse('https://video.twimg.com/real.mp4')),
        isFalse,
      );
    },
  );

  test('legacy settings keep FxTwitter off and persist an explicit choice', () {
    expect(AppSettings.fromJson({}).allowFxTwitter, isFalse);
    final enabled = const AppSettings().update({'allowFxTwitter': true});
    expect(AppSettings.fromJson(enabled.toJson()).allowFxTwitter, isTrue);
    expect(enabled.update({'allowFxTwitter': false}).allowFxTwitter, isFalse);
  });

  test('B站短链保留分P并选择可接受的 HTML5 MP4 地址', () async {
    final media = _stub((request) {
      if (request.uri.host == 'b23.tv') {
        return _response(
          request,
          '',
          status: 302,
          headers: {
            'location': ['https://m.bilibili.com/video/BV1GJ411x7h7?p=2'],
          },
        );
      }
      if (request.uri.path == '/x/web-interface/view') {
        return _response(request, '''
          {"code":0,"data":{"title":"example","cid":123,
          "pages":[{"cid":123},{"cid":456}]}}
        ''');
      }
      if (request.uri.path == '/x/player/playurl') {
        expect(request.uri.queryParameters['cid'], '456');
        expect(request.uri.queryParameters['platform'], 'html5');
        expect(
          request.headers['Referer'] ?? request.headers['referer'],
          'https://www.bilibili.com/video/BV1GJ411x7h7/',
        );
        return _response(request, '''
          {"code":0,"data":{"format":"mp4","durl":[{
          "url":"https://bad.test/a.mp4",
          "backup_url":["https://upos.bilivideo.com/b"]}]}}
        ''');
      }
      return _response(request, '');
    });

    final result = await media.resolve(Uri.parse('https://b23.tv/example'));
    expect(result.source.queryParameters['p'], '2');
    expect(result.items.single.uri, Uri.parse('https://upos.bilivideo.com/b'));
    expect(result.items.single.extension, 'mp4');
    expect(
      result.headers['Referer'],
      'https://www.bilibili.com/video/BV1GJ411x7h7/',
    );
  });

  test('B站拒绝返回公开播放地址时保留标题和封面', () async {
    final media = _stub((request) {
      if (request.uri.path == '/x/web-interface/view') {
        return _response(request, '''
          {"code":0,"data":{"title":"example","cid":123,
          "pic":"https://i0.hdslb.com/bfs/cover.jpg"}}
        ''');
      }
      if (request.uri.path == '/x/player/playurl') {
        return _response(request, '{"code":-403}');
      }
      return _response(request, '');
    });
    final result = await media.resolve(
      Uri.parse('https://www.bilibili.com/video/BV1GJ411x7h7'),
    );
    expect(result.title, 'example');
    expect(result.cover, Uri.parse('https://i0.hdslb.com/bfs/cover.jpg'));
    expect(result.items, isEmpty);
  });

  test(
    'uses only plain YouTube page URLs and preserves the MP4 extension',
    () async {
      final media = _stub(
        (request) => _response(request, '''
      <script>var ytInitialPlayerResponse = {"title":"a } brace", "streamingData":{"formats":[
        {"url":"https://rr1.googlevideo.com/videoplayback?id=01", "mimeType":"video/mp4", "height":360},
        {"signatureCipher":"url=private", "mimeType":"video/mp4"}
      ]}};</script>'''),
      );
      final result = await media.resolve(
        Uri.parse('https://www.youtube.com/watch?v=test'),
      );
      expect(result.items.single.extension, 'mp4');
      expect(result.items.single.label, '视频 · 360p');
    },
  );

  test(
    'reads Pixiv public artwork pages and preserves the artwork referer',
    () async {
      final media = _stub(
        (request) => _response(
          request,
          request.uri.path.startsWith('/ajax/')
              ? '''
        {"error":false,"body":[{"urls":{"original":"https://i.pximg.net/1.jpg"}},
          {"urls":{"original":"https://i.pximg.net/2.png"}}]}
        '''
              : '<meta property="og:title" content="公开插画">',
        ),
      );
      final result = await media.resolve(
        Uri.parse('https://www.pixiv.net/en/artworks/321'),
      );
      expect(result.title, '公开插画');
      expect(result.items.map((item) => item.uri.path), ['/1.jpg', '/2.png']);
      expect(
        result.items.every((item) => item.image && !item.playable),
        isTrue,
      );
      expect(result.headers['Referer'], 'https://www.pixiv.net/artworks/321');
    },
  );

  test(
    'recognizes video sources and rejects foreign or suffix lookalikes',
    () async {
      final media = _stub(
        (request) => _response(request, '''
      <meta property="og:title" content="示例视频">
      <meta property="og:image" content="https://img.douyinpic.com/c.jpg">
      <video src="https://cdn.douyinvod.com/video.mp4"></video>
      <video src="https://cdn.douyinvod.com.example.net/other.mp4"></video>
      <video src="https://example.net/private.mp4"></video>
    '''),
      );
      final result = await media.resolve(
        Uri.parse('https://www.douyin.com/video/1'),
      );
      expect(result.title, '示例视频');
      expect(result.cover.toString(), 'https://img.douyinpic.com/c.jpg');
      expect(
        result.items.single.uri.toString(),
        'https://cdn.douyinvod.com/video.mp4',
      );
      expect(
        EaxLocalMedia.platformFor(
          Uri.parse('https://douyin.com.example.net/video/1'),
        ),
        isNull,
      );
    },
  );

  test('a preview image alone does not become a download item', () async {
    final media = _stub(
      (request) => _response(request, '''
      <meta property="og:title" content="示例笔记">
      <meta property="og:image" content="https://img.xhscdn.com/cover.jpg">
    '''),
    );
    final result = await media.resolve(
      Uri.parse('https://www.xiaohongshu.com/explore/1'),
    );
    expect(result.title, '示例笔记');
    expect(result.cover.toString(), 'https://img.xhscdn.com/cover.jpg');
    expect(result.items, isEmpty);
  });

  test(
    'a short link cannot redirect an adapter off its supported hosts',
    () async {
      final destinations = <Uri>[];
      final media = _stub((request) {
        destinations.add(request.uri);
        return _response(
          request,
          '',
          status: 302,
          headers: {
            'location': ['https://example.net/unrelated'],
          },
        );
      });
      final result = await media.resolve(
        Uri.parse('https://v.douyin.com/redirect/'),
      );
      expect(destinations.map((url) => url.host), ['v.douyin.com']);
      expect(result.source.host, 'v.douyin.com');
      expect(result.items, isEmpty);
    },
  );
}
