// SPDX-License-Identifier: AGPL-3.0-only

part of 'eax_local_media.dart';

const _xPostHosts = ['x.com', 'twitter.com'];
final _xPostPath = RegExp(
  r'^/((?:i/web|[A-Za-z0-9_]{1,15})/status/([0-9]{1,20}))'
  r'(?:/(video|photo)/([1-9][0-9]?))?/?$',
);
final _xRelayValue = RegExp(r'\bvalue:\s*"');

extension EaxXMedia on EaxLocalMedia {
  Future<EaxMediaPreview> _xPost(
    Uri requested,
    CancelToken token,
    bool allowFxTwitter,
  ) async {
    final match = _xPostPath.firstMatch(requested.path)!;
    final id = match[2]!;
    final page = Uri.https('x.com', '/${match[1]}');
    final index = int.tryParse(match[4] ?? '');
    final headers = _headers(page);
    String? title;
    String? description;
    Uri? cover;
    var items = <EaxMediaItem>[];
    var reason = 'X 未返回可下载的 MP4 视频。';

    try {
      final response = await _fetch(page, _xPostHosts, {
        ...headers,
        'Accept-Language': 'en-US,en;q=0.9',
      }, token);
      final document = html.parse(response.body);
      String? meta(String name) => document
          .querySelector('meta[property="$name"]')
          ?.attributes['content']
          ?.trim();
      title = meta('og:title');
      description = meta('og:description');
      final post = _readXPost(
        document.querySelectorAll('script:not([src])').map((node) => node.text),
        id,
      );
      if (description?.startsWith('Age-restricted adult content.') == true) {
        reason = 'X 对这条帖子有年龄限制，原帖要求登录后查看视频。';
      } else if (post?['__typename'] == 'TweetTombstone') {
        reason = 'X 未开放这条帖子的媒体，请在 X 中查看原帖。';
      } else if (post?['__typename'] == 'Tweet') {
        items = _xVideos(post?['media_entities2'], index);
        if (items.isNotEmpty) cover = _xCover(meta('og:image'));
      }
      if (items.isEmpty && description?.startsWith('Age-restricted') == true) {
        description = null;
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      reason = '暂时无法访问 X 原帖，请检查网络或在 X 中打开。';
    }

    final preview = EaxMediaPreview(
      page,
      title?.isNotEmpty == true ? title! : 'X 帖子 $id',
      description: description,
      cover: cover,
      items: items,
      headers: headers,
      unavailableReason: items.isEmpty ? reason : null,
    );
    if (items.isEmpty && allowFxTwitter) {
      return retryXWithFxTwitter(requested, preview, cancelToken: token);
    }
    return preview;
  }

  // The canonical page omits /video/N. Keep the selection from the original
  // link locally and send only the post ID to the optional provider.
  Future<EaxMediaPreview> retryXWithFxTwitter(
    Uri requested,
    EaxMediaPreview previous, {
    CancelToken? cancelToken,
  }) async {
    final match = _xPostPath.firstMatch(requested.path);
    if (match == null ||
        !EaxLocalMedia.isXPost(requested) ||
        previous.source != Uri.https('x.com', '/${match[1]}') ||
        previous.items.isNotEmpty) {
      throw ArgumentError('只能重试当前未取得视频的 X 帖子');
    }
    final id = match[2]!;
    final index = int.tryParse(match[4] ?? '');
    var failure = 'FxTwitter 也未返回可下载的视频。';
    try {
      final response = await _fetch(
        Uri.https('api.fxtwitter.com', '/status/$id'),
        const ['api.fxtwitter.com'],
        {'User-Agent': EaxLocalMedia._userAgent, 'Accept': 'application/json'},
        cancelToken ?? CancelToken(),
      );
      final data = jsonDecode(response.body);
      final tweet = data is Map && data['code'] == 200 ? data['tweet'] : null;
      if (tweet is Map && tweet['id'] == id) {
        final media = tweet['media'];
        if (media is Map) {
          final all = media['all'];
          final items = _xVideos(all is List ? all : media['videos'], index);
          if (items.isNotEmpty) {
            final text = tweet['text'];
            return EaxMediaPreview(
              previous.source,
              previous.title,
              description: text is String && text.isNotEmpty
                  ? text
                  : previous.description,
              items: items,
              headers: previous.headers,
            );
          }
        }
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      failure = '暂时无法连接 FxTwitter，请稍后重试。';
    } on FormatException {
      failure = 'FxTwitter 返回了无法识别的内容，请稍后重试。';
    }
    return EaxMediaPreview(
      previous.source,
      previous.title,
      description: previous.description,
      headers: previous.headers,
      unavailableReason: '${previous.unavailableReason ?? ''}$failure',
    );
  }
}

// X embeds the selected post and the conversation separately. Only read the
// selected post object so a reply's video cannot become this post's download.
Map<Object?, Object?>? _readXPost(Iterable<String> scripts, String id) {
  for (final script in scripts) {
    if (!script.contains('tweet_result_by_rest_id')) continue;
    for (final match in _xRelayValue.allMatches(script)) {
      final literal = _xQuotedValue(script, match.end - 1);
      if (literal == null) continue;
      try {
        final payload = jsonDecode(jsonDecode(literal) as String);
        final data = payload is Map ? payload['data'] : null;
        final post = data is Map ? data['tweet_result_by_rest_id'] : null;
        if (post is! Map || post['rest_id'] != id) continue;
        final result = post['result'];
        if (result is Map) return result;
      } on FormatException {
        // Relay scripts may have other values that are not JSON payloads.
      }
    }
  }
  return null;
}

String? _xQuotedValue(String script, int start) {
  for (var offset = start + 1; offset < script.length; offset++) {
    final code = script.codeUnitAt(offset);
    if (code == 92) {
      offset++;
    } else if (code == 34) {
      return script.substring(start, offset + 1);
    }
  }
  return null;
}

List<EaxMediaItem> _xVideos(Object? media, int? index) {
  if (media is! List) return const [];
  final entries = index == null ? media.take(8) : media.skip(index - 1).take(1);
  final seen = <Uri>{};
  final items = <EaxMediaItem>[];
  for (final entry in entries.whereType<Map>()) {
    if (!const {'video', 'animated_gif', 'gif'}.contains(entry['type'])) {
      continue;
    }
    final availability = entry['ext_media_availability'];
    if (availability is Map && availability['status'] != 'Available') continue;
    final info = entry['video_info'];
    final variants = info is Map ? info['variants'] : entry['variants'];
    Uri? best;
    var bitrate = -1;
    if (variants is List) {
      for (final variant in variants.whereType<Map>()) {
        if (variant['content_type'] != 'video/mp4') continue;
        final uri = _xMp4(variant['url']);
        final rate = variant['bitrate'];
        final score = rate is int ? rate : 0;
        if (uri != null && score > bitrate) {
          best = uri;
          bitrate = score;
        }
      }
    }
    best ??= _xMp4(entry['url']);
    if (best != null && seen.add(best)) {
      items.add(EaxMediaItem(best, '视频', extension: 'mp4'));
    }
  }
  return items;
}

Uri? _xMp4(Object? url) {
  final uri = url is String ? Uri.tryParse(url) : null;
  return uri != null &&
          uri.host == 'video.twimg.com' &&
          EaxLocalMedia._matches(uri, const ['video.twimg.com']) &&
          uri.path.toLowerCase().endsWith('.mp4')
      ? uri
      : null;
}

Uri? _xCover(String? url) {
  final uri = url == null ? null : Uri.tryParse(url);
  return uri != null &&
          uri.host == 'pbs.twimg.com' &&
          EaxLocalMedia._matches(uri, const ['pbs.twimg.com']) &&
          const {
            'ext_tw_video_thumb',
            'amplify_video_thumb',
            'tweet_video_thumb',
          }.contains(uri.pathSegments.firstOrNull)
      ? uri
      : null;
}
