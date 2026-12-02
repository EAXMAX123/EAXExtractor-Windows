// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;

part 'eax_x_media.dart';

class EaxMediaItem {
  const EaxMediaItem(
    this.uri,
    this.label, {
    this.playable = true,
    this.image = false,
    this.extension,
  });

  final Uri uri;
  final String label;
  final bool playable;
  final bool image;
  final String? extension;
}

class EaxMediaPreview {
  const EaxMediaPreview(
    this.source,
    this.title, {
    this.description,
    this.cover,
    this.items = const [],
    this.headers = const {},
    this.unavailableReason,
  });

  final Uri source;
  final String title;
  final String? description;
  final Uri? cover;
  final List<EaxMediaItem> items;
  final Map<String, String> headers;
  final String? unavailableReason;
}

class EaxLocalMedia {
  EaxLocalMedia({Dio? dio})
    : _dio =
          dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 10)));

  static const _maxBytes = 4 * 1024 * 1024;
  static const _networkTimeout = Duration(seconds: 15);
  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  static const _platformHosts = {
    'B站': ['bilibili.com', 'b23.tv'],
    '抖音': ['douyin.com', 'iesdouyin.com'],
    '小红书': ['xiaohongshu.com', 'xhslink.com'],
    '快手': ['kuaishou.com', 'gifshow.com'],
    '微博': ['weibo.com', 'weibo.cn', 't.cn'],
    'AcFun': ['acfun.cn', 'acfun.com'],
    'Pixiv': ['pixiv.net', 'pixiv.me'],
    'TikTok': ['tiktok.com'],
    'YouTube': ['youtube.com', 'youtu.be', 'youtube-nocookie.com'],
  };
  static const _mediaHosts = {
    'B站': ['bilibili.com', 'bilivideo.com', 'bilivideo.cn', 'hdslb.com'],
    '抖音': [
      'douyin.com',
      'douyinpic.com',
      'douyinvod.com',
      'douyinstatic.com',
      'byteimg.com',
      'bytedance.com',
      'bytecdn.cn',
    ],
    '小红书': ['xiaohongshu.com', 'xhscdn.com', 'xhs.cn'],
    '快手': ['kuaishou.com', 'kwaicdn.com', 'yximgs.com', 'gifshow.com'],
    '微博': ['weibo.com', 'weibo.cn', 'sinaimg.cn', 'weibocdn.com'],
    'AcFun': ['acfun.cn', 'acfun.com', 'aixifan.com', 'ksyuncdn.com'],
    'Pixiv': ['pixiv.net', 'pximg.net'],
    'TikTok': [
      'tiktok.com',
      'tiktokcdn.com',
      'tiktokcdn-us.com',
      'tiktokv.com',
      'byteoversea.com',
      'ibytedtos.com',
    ],
    'YouTube': ['youtube.com', 'googlevideo.com', 'ytimg.com'],
  };
  final Dio _dio;

  void close() => _dio.close(force: true);

  static bool _matches(Uri uri, Iterable<String> domains) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      (!uri.hasPort || uri.port == 443) &&
      domains.any(
        (domain) => uri.host == domain || uri.host.endsWith('.$domain'),
      );

  static String? platformFor(Uri uri) {
    final secure = uri.scheme == 'http' ? uri.replace(scheme: 'https') : uri;
    if (isXPost(uri)) return 'X（推特）';
    for (final entry in _platformHosts.entries) {
      if (_matches(secure, entry.value)) return entry.key;
    }
    return null;
  }

  static bool isXPost(Uri uri) {
    final secure = uri.scheme == 'http' ? uri.replace(scheme: 'https') : uri;
    return _matches(secure, _xPostHosts) && _xPostPath.hasMatch(secure.path);
  }

  Future<EaxMediaPreview> resolve(
    Uri source, {
    CancelToken? cancelToken,
    bool allowFxTwitter = false,
  }) async {
    final platform = platformFor(source);
    if (platform == null) throw ArgumentError('不支持该媒体来源');
    final token = cancelToken ?? CancelToken();
    if (isXPost(source)) return _xPost(source, token, allowFxTwitter);
    var current = source.replace(scheme: 'https');
    var headers = _headers(current);
    EaxMediaPreview? preview;
    try {
      final page = await _fetch(
        current,
        _platformHosts[platform]!,
        headers,
        token,
      );
      current = page.uri;
      headers = _headers(current);
      preview = _preview(page.body, current, platform, headers);
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
    }
    if (platform == 'B站') {
      try {
        final bili = await _bilibili(current, token);
        if (bili != null &&
            (bili.items.isNotEmpty || preview?.items.isNotEmpty != true)) {
          return bili;
        }
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
      } on FormatException {
        // A platform may send an HTML page for an unavailable API response.
      }
    }
    if (platform == 'Pixiv') {
      try {
        final result = await _pixiv(current, headers, preview, token);
        if (result != null) return result;
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
      } on FormatException {
        // Keep the page preview if the artwork endpoint returns HTML.
      }
    }
    return preview ?? EaxMediaPreview(current, platform, headers: headers);
  }

  Map<String, String> _headers(Uri uri) => {
    'User-Agent': _userAgent,
    'Referer': uri.origin,
  };

  Future<({Uri uri, String body})> _fetch(
    Uri uri,
    List<String> hosts,
    Map<String, String> headers,
    CancelToken token,
  ) async {
    for (var redirect = 0; redirect < 5 && _matches(uri, hosts); redirect++) {
      final response = await _dio.getUri<ResponseBody>(
        uri,
        cancelToken: token,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          followRedirects: false,
          receiveTimeout: _networkTimeout,
          validateStatus: (status) =>
              status != null && status >= 200 && status < 400,
        ),
      );
      final stream = response.data!.stream;
      final location = response.headers.value('location');
      if (response.statusCode! >= 300 && location != null) {
        await stream.listen(null).cancel();
        final target = Uri.tryParse(location);
        if (target == null) break;
        final redirected = uri.resolveUri(target);
        if (!_matches(redirected, hosts)) break;
        uri = redirected;
        continue;
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream.timeout(_networkTimeout)) {
        if (bytes.length + chunk.length > _maxBytes) break;
        bytes.add(chunk);
      }
      return (
        uri: uri,
        body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
      );
    }
    return (uri: uri, body: '');
  }

  Uri? _media(String? value, Uri source, String platform) {
    if (value == null || value.trim().isEmpty) return null;
    final relative = Uri.tryParse(value.trim());
    if (relative == null) return null;
    final uri = source.resolveUri(relative);
    final secure = uri.scheme == 'http' ? uri.replace(scheme: 'https') : uri;
    return _matches(secure, _mediaHosts[platform]!) ? secure : null;
  }

  EaxMediaPreview _preview(
    String body,
    Uri source,
    String platform,
    Map<String, String> headers,
  ) {
    final document = html.parse(body);
    String? meta(String name) => document
        .querySelector('meta[property="$name"], meta[name="$name"]')
        ?.attributes['content']
        ?.trim();
    final title =
        meta('og:title') ?? document.querySelector('title')?.text.trim();
    final media = <Uri>{};
    for (final candidate in [
      meta('og:video:secure_url'),
      meta('og:video:url'),
      meta('og:video'),
      ...document
          .querySelectorAll('video[src], video source[src]')
          .map((el) => el.attributes['src']),
    ]) {
      final uri = _media(candidate, source, platform);
      if (uri != null &&
          RegExp(
            r'\.(mp4|webm|m3u8|mov)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        media.add(uri);
      }
    }
    final captions = <Uri>{};
    for (final track in document.querySelectorAll('video track[src]')) {
      final uri = _media(track.attributes['src'], source, platform);
      if (uri != null &&
          RegExp(
            r'\.(srt|vtt|ass|ttml)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        captions.add(uri);
      }
    }
    final audio = <Uri>{};
    for (final node in document.querySelectorAll(
      'audio[src], audio source[src]',
    )) {
      final uri = _media(node.attributes['src'], source, platform);
      if (uri != null) audio.add(uri);
    }
    final cover = _media(
      meta('og:image:secure_url') ?? meta('og:image'),
      source,
      platform,
    );
    final pictures = <Uri>{};
    for (final node in document.querySelectorAll('meta[property="og:image"]')) {
      final uri = _media(node.attributes['content'], source, platform);
      if (uri != null && uri != cover) pictures.add(uri);
    }
    for (final script
        in document
            .querySelectorAll('script[type="application/ld+json"]')
            .take(12)) {
      Object? structured;
      try {
        structured = jsonDecode(script.text);
      } on FormatException {
        continue;
      }
      _readStructuredMedia(structured, 0, (raw, type) {
        final uri = _media(raw, source, platform);
        if (uri == null) return;
        switch (type) {
          case 'ImageObject':
            if (uri != cover) pictures.add(uri);
          case 'AudioObject':
            audio.add(uri);
          case 'VideoObject':
            if (RegExp(
              r'\.(mp4|m3u8|webm|mov)$',
              caseSensitive: false,
            ).hasMatch(uri.path)) {
              media.add(uri);
            }
        }
      });
    }
    return EaxMediaPreview(
      source,
      title?.isNotEmpty == true ? title! : platform,
      description: meta('og:description') ?? meta('description'),
      cover: cover,
      items: [
        for (final uri in media) EaxMediaItem(uri, '视频'),
        if (platform == 'YouTube') ..._youtubeItems(body, source, media),
        for (final uri in audio.take(30)) EaxMediaItem(uri, '音频'),
        for (final uri in pictures.take(100))
          EaxMediaItem(uri, '图片', playable: false, image: true),
        for (final uri in captions) EaxMediaItem(uri, '字幕', playable: false),
      ],
      headers: headers,
    );
  }

  Iterable<EaxMediaItem> _youtubeItems(
    String page,
    Uri source,
    Set<Uri> seen,
  ) sync* {
    final match = RegExp(
      r'\bytInitialPlayerResponse\s*=\s*\{',
    ).firstMatch(page);
    if (match == null) return;
    final start = match.end - 1;
    var depth = 1;
    var quoted = false;
    var escaped = false;
    for (var i = start + 1; i < page.length; i++) {
      final code = page.codeUnitAt(i);
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (code == 92) {
          escaped = true;
        } else if (code == 34) {
          quoted = false;
        }
        continue;
      }
      if (code == 34) quoted = true;
      if (code == 123) depth++;
      if (code == 125) depth--;
      if (depth != 0) continue;
      Object? player;
      try {
        player = jsonDecode(page.substring(start, i + 1));
      } on FormatException {
        return;
      }
      final streams = player is Map ? player['streamingData'] : null;
      if (streams is! Map) return;
      final hls = streams['hlsManifestUrl'];
      if (hls is String) {
        final uri = _media(hls, source, 'YouTube');
        if (uri != null && uri.path.endsWith('.m3u8') && seen.add(uri)) {
          yield EaxMediaItem(uri, '视频 · HLS');
        }
      }
      final formats = streams['formats'];
      if (formats is! List) return;
      for (final format in formats.whereType<Map>().take(12)) {
        final raw = format['url'], type = format['mimeType'];
        if (raw is! String ||
            type is! String ||
            !type.startsWith('video/mp4')) {
          continue;
        }
        final uri = _media(raw, source, 'YouTube');
        if (uri != null && seen.add(uri)) {
          final quality = format['height'];
          yield EaxMediaItem(
            uri,
            quality is int ? '视频 · ${quality}p' : '视频',
            extension: 'mp4',
          );
        }
      }
      return;
    }
  }

  Future<EaxMediaPreview?> _pixiv(
    Uri source,
    Map<String, String> headers,
    EaxMediaPreview? preview,
    CancelToken token,
  ) async {
    final id =
        RegExp(
          r'/artworks/([0-9]{1,15})(?:/|$)',
        ).firstMatch(source.path)?.group(1) ??
        source.queryParameters['illust_id'];
    if (id == null || !RegExp(r'^[0-9]{1,15}$').hasMatch(id)) return null;
    final requestHeaders = {
      ...headers,
      'Referer': 'https://www.pixiv.net/artworks/$id',
    };
    final result = await _fetch(
      Uri.https('www.pixiv.net', '/ajax/illust/$id/pages'),
      const ['www.pixiv.net'],
      requestHeaders,
      token,
    );
    final response = jsonDecode(result.body);
    final pages = response is Map && response['error'] == false
        ? response['body']
        : null;
    if (pages is! List) return null;
    final items = <EaxMediaItem>[];
    for (final page in pages.whereType<Map>().take(100)) {
      final urls = page['urls'];
      if (urls is! Map) continue;
      final raw = urls['original'] ?? urls['regular'];
      if (raw is! String) continue;
      final uri = _media(raw, source, 'Pixiv');
      if (uri != null) {
        items.add(EaxMediaItem(uri, '原图', playable: false, image: true));
      }
    }
    if (items.isEmpty) return null;
    return EaxMediaPreview(
      source,
      preview?.title ?? 'Pixiv $id',
      description: preview?.description,
      cover: preview?.cover ?? items.first.uri,
      items: items,
      headers: requestHeaders,
    );
  }

  void _readStructuredMedia(
    Object? node,
    int depth,
    void Function(String, String) add,
  ) {
    if (depth >= 6) return;
    if (node is List) {
      for (final child in node.take(100)) {
        _readStructuredMedia(child, depth + 1, add);
      }
      return;
    }
    if (node is! Map) return;
    final type = node['@type'];
    final url = node['contentUrl'];
    if (type is String &&
        url is String &&
        const {'VideoObject', 'AudioObject', 'ImageObject'}.contains(type)) {
      add(url, type);
    }
    for (final key in const [
      '@graph',
      'mainEntity',
      'associatedMedia',
      'hasPart',
      'video',
      'audio',
      'image',
    ]) {
      _readStructuredMedia(node[key], depth + 1, add);
    }
  }

  Future<EaxMediaPreview?> _bilibili(Uri source, CancelToken token) async {
    final id = RegExp(
      r'/video/(BV[0-9A-Za-z]{10})(?:/|$)',
    ).firstMatch(source.path)?.group(1);
    if (id == null) return null;
    final headers = {
      ..._headers(source),
      'Referer': 'https://www.bilibili.com/video/$id/',
    };
    Future<Map<Object?, Object?>> api(
      String path,
      Map<String, String> query,
    ) async {
      final response = await _fetch(
        Uri.https('api.bilibili.com', path, {'bvid': id, ...query}),
        const ['api.bilibili.com'],
        headers,
        token,
      );
      final json = jsonDecode(response.body);
      final data = json is Map && json['code'] == 0 ? json['data'] : null;
      return data is Map ? data : const {};
    }

    final view = await api('/x/web-interface/view', const {});
    if (view.isEmpty) return null;
    final page = (int.tryParse(source.queryParameters['p'] ?? '') ?? 1) - 1;
    final pages = view['pages'];
    final part = pages is List && page >= 0 && page < pages.length
        ? pages[page]
        : null;
    final cid = part is Map
        ? part['cid']
        : page == 0
        ? view['cid']
        : null;
    Uri? video;
    if (cid is int) {
      try {
        final playback = await api('/x/player/playurl', {
          'cid': '$cid',
          'qn': '32',
          'fnval': '1',
          'platform': 'html5',
        });
        final parts = playback['durl'];
        if (playback['format'] == 'mp4' &&
            parts is List &&
            parts.length == 1 &&
            parts.single is Map) {
          final part = parts.single as Map;
          final backups = part['backup_url'];
          for (final url in [
            part['url'],
            if (backups is List) ...backups,
          ].whereType<String>()) {
            video = _media(url, source, 'B站');
            if (video != null) break;
          }
        }
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
      } on FormatException {
        // Preserve public metadata if media is unavailable for this visitor.
      }
    }
    return EaxMediaPreview(
      source,
      view['title'] is String ? view['title'] as String : 'B站',
      description: view['desc'] is String ? view['desc'] as String : null,
      cover: _media(
        view['pic'] is String ? view['pic'] as String : null,
        source,
        'B站',
      ),
      items: [if (video != null) EaxMediaItem(video, '视频', extension: 'mp4')],
      headers: headers,
    );
  }
}
