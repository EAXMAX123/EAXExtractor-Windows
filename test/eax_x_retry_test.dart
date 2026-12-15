import 'dart:convert';

import 'package:asterlink/data/eax_local_media.dart';
import 'package:asterlink/ui/eax_media_preview_page.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Response<ResponseBody> _mockResponse(RequestOptions request, String body) {
  return Response<ResponseBody>(
    requestOptions: request,
    statusCode: 200,
    data: ResponseBody.fromString(body, 200),
  );
}

Dio _stubDio({
  required List<RequestOptions> requests,
  required String Function(Uri uri) bodyFor,
}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        requests.add(request);
        handler.resolve(_mockResponse(request, bodyFor(request.uri)));
      },
    ),
  );
  return dio;
}

void main() {
  const requestedUrl = 'https://x.com/demo/status/123/video/2?secret=a';
  const normalizedUrl = 'https://x.com/demo/status/123';
  const fxUrl = 'https://api.fxtwitter.com/status/123';
  const restrictedHtml =
      '<html><head><meta property="og:description" '
      'content="Age-restricted adult content. Log in."></head></html>';

  test('原站受限后默认不访问 FxTwitter，手动重试仅请求 FxTwitter 并解析第二个视频', () async {
    final requests = <RequestOptions>[];
    final fxJson = jsonEncode({
      'code': 200,
      'tweet': {
        'id': '123',
        'media': {
          'all': [
            {'type': 'video', 'url': 'https://video.twimg.com/first.mp4'},
            {'type': 'video', 'url': 'https://video.twimg.com/second.mp4'},
          ],
        },
      },
    });

    final dio = _stubDio(
      requests: requests,
      bodyFor: (uri) =>
          uri.host == 'api.fxtwitter.com' ? fxJson : restrictedHtml,
    );
    final media = EaxLocalMedia(dio: dio);
    addTearDown(media.close);

    final requested = Uri.parse(requestedUrl);
    final initial = await media.resolve(requested);

    expect(initial.items, isEmpty);
    expect(requests, hasLength(1));
    expect(requests.single.uri.toString(), normalizedUrl);
    expect(requests.where((r) => r.uri.host == 'api.fxtwitter.com'), isEmpty);

    final retried = await media.retryXWithFxTwitter(requested, initial);

    expect(requests, hasLength(2));
    expect(requests[1].uri.toString(), fxUrl);
    expect(
      requests[1].headers.keys.any((k) => k.toLowerCase() == 'cookie'),
      isFalse,
    );
    expect(
      requests[1].headers.keys.any((k) => k.toLowerCase() == 'referer'),
      isFalse,
    );
    expect(retried.items, hasLength(1));
    expect(
      retried.items.single.uri,
      Uri.parse('https://video.twimg.com/second.mp4'),
    );
  });

  test('retry 返回非法 JSON 时 items 为空且包含 FxTwitter 提示', () async {
    final requests = <RequestOptions>[];
    final dio = _stubDio(
      requests: requests,
      bodyFor: (uri) => uri.host == 'api.fxtwitter.com'
          ? 'this-is-not-valid-json'
          : restrictedHtml,
    );
    final media = EaxLocalMedia(dio: dio);
    addTearDown(media.close);

    final requested = Uri.parse(requestedUrl);
    final initial = await media.resolve(requested);
    final retried = await media.retryXWithFxTwitter(requested, initial);

    expect(requests, hasLength(2));
    expect(requests.first.uri.toString(), normalizedUrl);
    expect(requests[1].uri.toString(), fxUrl);
    expect(retried.items, isEmpty);
    expect(retried.unavailableReason, isNotNull);
    expect(retried.unavailableReason!.toLowerCase(), contains('fxtwitter'));
  });

  testWidgets('无 onTryFxTwitter 时按钮隐藏，有回调时出现且点击才触发', (tester) async {
    final preview = EaxMediaPreview(
      Uri.parse(normalizedUrl),
      'X',
      unavailableReason: 'Age-restricted adult content. Log in.',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EaxMediaPreviewPage(
          preview,
          play: (context, item) async {},
          download: (context, item) async {},
        ),
      ),
    );
    expect(find.text('仅本次使用 FxTwitter'), findsNothing);

    var callbackCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: EaxMediaPreviewPage(
          preview,
          play: (context, item) async {},
          download: (context, item) async {},
          onTryFxTwitter: () {
            callbackCount++;
          },
        ),
      ),
    );

    expect(find.text('仅本次使用 FxTwitter'), findsOneWidget);
    expect(callbackCount, 0);

    await tester.tap(find.text('仅本次使用 FxTwitter'));
    await tester.pump();

    expect(callbackCount, 1);
  });
}
