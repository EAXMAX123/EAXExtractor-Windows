import 'eax_desktop_workspace.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/json.dart';
import '../data/eax_web_resource.dart';
import '../data/http.dart';
import '../domain/models.dart';
import '../download/hls.dart';
import '../download/transfer_http.dart';
import 'common.dart';

class EaxBrowserPage extends StatefulWidget {
  const EaxBrowserPage({
    super.key,
    this.initial,
    this.environment,
    required this.transfer,
    required this.onResource,
  });

  final WebViewEnvironment? environment;
  final Uri? initial;
  final TransferHttp transfer;
  final Future<void> Function(BuildContext, DownloadSpec) onResource;

  @override
  State<EaxBrowserPage> createState() => _EaxBrowserPageState();
}

class _EaxBrowserPageState extends State<EaxBrowserPage> {
  static const _limit = 100;
  static const _scanSource = r'''
(() => {
  const resources = [];
  const frames = [window];
  for (let i = 0; i < frames.length && i < 8; i++) {
    const view = frames[i];
    let doc;
    try { doc = view.document; } catch (_) { continue; }
    for (let j = 0; j < view.frames.length && frames.length < 8; j++) {
      frames.push(view.frames[j]);
    }
    for (const node of [...doc.querySelectorAll('video,audio')].slice(0, 20)) {
      if (node.mediaKeys) continue;
      const url = node.currentSrc || node.src;
      if (url) resources.push({
        url,
        media: node.readyState > 0 ? node.localName : '',
        height: node.videoHeight || 0
      });
      for (const source of [...node.querySelectorAll('source[src]')].slice(0, 8)) {
        resources.push({url: source.src, mime: source.type});
      }
    }
    for (const node of [...doc.querySelectorAll('track[src],a[download][href]')].slice(0, 30)) {
      resources.push({url: node.src || node.href, name: node.download ?? '', attachment: node.localName === 'a'});
    }
    for (const entry of view.performance.getEntriesByType('resource').slice(-160)) {
      const mime = entry.contentType || '';
      if (/\.(m3u8|mpd|mp4|m4v|mov|webm|mkv|flv|mp3|m4a|aac|flac|opus|wav|vtt|srt)([?#]|$)/i.test(entry.name) ||
          /^(video\/|audio\/)|(?:mpegurl|dash\+xml)/i.test(mime)) {
        resources.push({url: entry.name, mime});
      }
    }
  }
  return JSON.stringify({ page: location.href, items: resources.slice(0, 150) });
})()
''';

  late final _address = TextEditingController(text: widget.initial?.toString());
  final _resources = <Uri, EaxWebResource>{};
  InAppWebViewController? _web;
  Uri? _page;
  Timer? _scanTimer;
  RequestScope? _inspection;
  int _navigation = 0;
  bool _scanning = false;
  bool _selecting = false;
  double _progress = 0;
  String? _userAgent;

  void _setPage(Uri? page) {
    _inspection?.cancel();
    _navigation++;
    _resources.clear();
    _page = page;
    if (page != null) _address.text = page.toString();
  }

  Future<void> _navigate() async {
    final raw = _address.text.trim();
    final candidate = EaxWebResource.httpUri(
      raw.contains('://') ? raw : 'https://$raw',
    );
    if (candidate == null) {
      message(context, '请输入有效的网页地址');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _setPage(null));
    await _web?.loadUrl(
      urlRequest: URLRequest(url: WebUri(candidate.toString())),
    );
  }

  bool _remember(EaxWebResource? candidate) {
    if (candidate == null) return false;
    final existing = _resources[candidate.uri];
    if (existing != null) {
      final kind = switch (candidate.kind) {
        EaxWebResourceKind.hls || EaxWebResourceKind.dash => candidate.kind,
        _ =>
          existing.kind == EaxWebResourceKind.file
              ? candidate.kind
              : existing.kind,
      };
      final height = candidate.height ?? existing.height;
      final name = candidate.suggestedName ?? existing.suggestedName;
      if (kind == existing.kind &&
          height == existing.height &&
          name == existing.suggestedName) {
        return false;
      }
      // A later attachment or metadata event can supply the missing name or height.
      _resources[candidate.uri] = EaxWebResource(
        candidate.uri,
        kind,
        height: height,
        suggestedName: name,
      );
      return true;
    }
    if (_resources.length == _limit) return false;
    _resources[candidate.uri] = candidate;
    return true;
  }

  Future<void> _scan() async {
    final web = _web;
    final page = _page;
    if (web == null || page == null || _scanning) return;
    final navigation = _navigation;
    _scanning = true;
    try {
      final value = await web.evaluateJavascript(source: _scanSource);
      if (!mounted ||
          _navigation != navigation ||
          value is! String ||
          value.length > 1024 * 1024) {
        return;
      }
      final decoded = jsonDecode(value);
      if (decoded is! Map ||
          decoded['page'] is! String ||
          EaxWebResource.httpUri(decoded['page'] as String) != page ||
          decoded['items'] is! List) {
        return;
      }
      var changed = false;
      for (final row in (decoded['items'] as List).take(150).whereType<Map>()) {
        final url = row['url'];
        if (url is! String) continue;
        changed =
            _remember(
              EaxWebResource.recognize(
                url,
                mimeType: row['mime'] is String ? row['mime'] as String : null,
                media: row['media'] is String ? row['media'] as String : null,
                height: row['height'] is int ? row['height'] as int : null,
                attachment: row['attachment'] == true,
                suggestedName: row['name'] is String
                    ? row['name'] as String
                    : null,
              ),
            ) ||
            changed;
      }
      if (changed) setState(() {});
    } on Exception {
      // The page may be navigating or its script environment may be unavailable.
    } finally {
      _scanning = false;
    }
  }

  Map<String, String> _headers(Uri resource) {
    final page = _page;
    return {
      'User-Agent': ?_userAgent,
      if (page != null &&
          !(page.scheme == 'https' && resource.scheme == 'http'))
        'Referer': page.origin == resource.origin
            ? Uri(
                scheme: page.scheme,
                host: page.host,
                port: page.hasPort ? page.port : null,
                path: page.path.isEmpty ? '/' : page.path,
              ).toString()
            : '${page.origin}/',
    };
  }

  Future<HlsVariant?> _chooseQuality(List<HlsVariant> variants) async {
    final sorted = [...variants]
      ..sort((a, b) {
        final height = (b.height ?? 0).compareTo(a.height ?? 0);
        return height == 0
            ? (b.bandwidth ?? 0).compareTo(a.bandwidth ?? 0)
            : height;
      });
    return eaxChoiceDialog<HlsVariant>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          children: [
            const ListTile(title: Text('选择清晰度')),
            for (final variant in sorted)
              ListTile(
                leading: const Icon(Icons.high_quality_outlined),
                enabled:
                    !variant.separateAudio ||
                    Platform.isWindows && variant.audioUri != null,
                title: Text(
                  variant.height != null
                      ? '${variant.height}p'
                      : variant.bandwidth != null
                      ? '${(variant.bandwidth! / 1000).round()} kbps'
                      : '清晰度未标注',
                ),
                subtitle: Text(
                  variant.separateAudio
                      ? (Platform.isWindows && variant.audioUri != null
                            ? '下载后在本机合并音轨'
                            : '独立音轨，暂不支持下载')
                      : variant.bandwidth != null && variant.height != null
                      ? '${(variant.bandwidth! / 1000).round()} kbps'
                      : variant.uri.host,
                ),
                onTap:
                    variant.separateAudio &&
                        !(Platform.isWindows && variant.audioUri != null)
                    ? null
                    : () => Navigator.pop(sheet, variant),
              ),
          ],
        ),
      ),
    );
  }

  Future<DownloadSpec?> _prepare(EaxWebResource resource) async {
    final kind = resource.kind;
    if (kind == EaxWebResourceKind.dash) {
      message(context, '此视频使用 DASH 清单，当前下载器暂不支持');
      return null;
    }
    final base = DownloadSpec(
      url: resource.uri.toString(),
      fileName: resource.name,
      headers: _headers(resource.uri),
    );
    if (kind != EaxWebResourceKind.hls) return base;

    final scope = RequestScope();
    final navigation = _navigation;
    _inspection = scope;
    var uri = resource.uri;
    int? height;
    try {
      setState(() {});
      for (var depth = 0; depth < 4; depth++) {
        final response = await scope
            .run(
              () => widget.transfer.textResponse(uri.toString(), _headers(uri)),
            )
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () {
                scope.cancel();
                throw const AppException('读取播放列表超时，请重试');
              },
            );
        if (!mounted || scope.token.isCancelled) return null;
        final variants = HlsPlaylist.variants(response.url, response.text);
        if (variants.isEmpty) {
          HlsPlaylist.media(response.url, response.text);
          final finalUri = EaxWebResource.httpUri(response.url);
          require(finalUri != null, '播放列表地址无效');
          final stem = resource.name.replaceFirst(
            RegExp(r'\.m3u8$', caseSensitive: false),
            '',
          );
          return base.copyWith(
            url: finalUri!.toString(),
            fileName: '$stem${height == null ? '' : ' - ${height}p'}.m3u8',
            headers: _headers(finalUri),
          );
        }
        final variant = await _chooseQuality(variants);
        if (!mounted || scope.token.isCancelled || variant == null) return null;
        if (Platform.isWindows && variant.audioUri != null) {
          final stem = resource.name.replaceFirst(
            RegExp(r'\.m3u8$', caseSensitive: false),
            '',
          );
          return base.copyWith(
            url: variant.uri.toString(),
            fileName:
                '$stem${variant.height == null ? '' : ' - ${variant.height}p'}.mp4',
            source: {
              'kind': 'eaxSplitHls',
              'audio': variant.audioUri.toString(),
            },
          );
        }
        uri = variant.uri;
        height = variant.height ?? height;
      }
      throw const AppException('视频播放列表嵌套过多');
    } catch (error) {
      if (mounted && _navigation == navigation) {
        message(context, errorText(error));
      }
      return null;
    } finally {
      if (identical(_inspection, scope)) {
        _inspection = null;
        if (mounted) setState(() {});
      }
    }
  }

  String _label(EaxWebResource resource) => switch (resource.kind) {
    EaxWebResourceKind.hls => 'HLS 视频 · 查看清晰度',
    EaxWebResourceKind.dash => 'DASH 视频 · 暂不支持下载',
    EaxWebResourceKind.video =>
      resource.height == null ? '视频' : '视频 · ${resource.height}p',
    EaxWebResourceKind.audio => '音频',
    EaxWebResourceKind.file => '下载文件',
  };

  Future<void> _selectResource() async {
    if (_selecting) return;
    final navigation = _navigation;
    setState(() => _selecting = true);
    try {
      await _scan();
      if (!mounted || _navigation != navigation) return;
      if (_resources.isEmpty) {
        message(context, '先在网页里播放视频，或点击网页上的下载按钮');
        return;
      }
      final resources = _resources.values.toList()
        ..sort((a, b) => a.kind.index.compareTo(b.kind.index));
      final picked = await eaxChoiceDialog<EaxWebResource>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            children: [
              const ListTile(title: Text('已识别资源')),
              for (final resource in resources)
                ListTile(
                  leading: Icon(
                    resource.kind == EaxWebResourceKind.hls
                        ? Icons.video_library_outlined
                        : Icons.download_outlined,
                  ),
                  title: Text(_label(resource)),
                  subtitle: Text(
                    '${resource.name} · ${resource.uri.host}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(sheet, resource),
                ),
            ],
          ),
        ),
      );
      if (!mounted || _navigation != navigation || picked == null) return;
      final spec = await _prepare(picked);
      if (mounted && _navigation == navigation && spec != null) {
        await widget.onResource(context, spec);
      }
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  Future<void> _loadUserAgent() async {
    try {
      final agent = await InAppWebViewController.getDefaultUserAgent();
      if (mounted &&
          agent.isNotEmpty &&
          agent.length <= 1024 &&
          !RegExp(r'[\r\n]').hasMatch(agent)) {
        _userAgent = agent;
      }
    } on Exception {
      // The existing download client's default user agent remains available.
    }
  }

  @override
  void initState() {
    super.initState();
    _scanTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted && !_selecting) unawaited(_scan());
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _inspection?.cancel();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('内置浏览器'),
      actions: [
        TextButton(
          onPressed: _selecting ? null : _selectResource,
          child: Text(
            _resources.isEmpty ? '识别资源' : '资源 (${_resources.length})',
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _navigate(),
              decoration: InputDecoration(
                hintText: '输入网页地址',
                suffixIcon: IconButton(
                  tooltip: '打开网页',
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: _navigate,
                ),
              ),
            ),
          ),
          if (_inspection != null)
            const LinearProgressIndicator()
          else if (_progress > 0 && _progress < 1)
            LinearProgressIndicator(value: _progress),
          Expanded(
            child: InAppWebView(
              webViewEnvironment: widget.environment,
              initialUrlRequest: widget.initial == null
                  ? null
                  : URLRequest(url: WebUri(widget.initial.toString())),
              initialSettings: InAppWebViewSettings(
                useShouldOverrideUrlLoading: true,
                useOnDownloadStart: true,
                useOnLoadResource: true,
                allowFileAccess: false,
                allowContentAccess: false,
                thirdPartyCookiesEnabled: false,
              ),
              onWebViewCreated: (controller) {
                _web = controller;
                unawaited(_loadUserAgent());
              },
              shouldOverrideUrlLoading: (controller, action) async =>
                  EaxWebResource.httpUri(action.request.url.toString()) == null
                  ? NavigationActionPolicy.CANCEL
                  : NavigationActionPolicy.ALLOW,
              onLoadStart: (controller, url) {
                if (mounted) {
                  setState(
                    () => _setPage(EaxWebResource.httpUri(url.toString())),
                  );
                }
              },
              onUpdateVisitedHistory: (controller, url, _) {
                final page = EaxWebResource.httpUri(url.toString());
                if (mounted && page != null && page != _page) {
                  setState(() => _setPage(page));
                }
              },
              onLoadStop: (controller, _) => _scan(),
              onProgressChanged: (controller, progress) {
                if (mounted) setState(() => _progress = progress / 100);
              },
              onLoadResource: (controller, request) {
                if (mounted &&
                    _page != null &&
                    _remember(
                      EaxWebResource.recognize(request.url.toString()),
                    )) {
                  setState(() {});
                }
              },
              onDownloadStartRequest: (controller, request) {
                if (mounted &&
                    _remember(
                      EaxWebResource.recognize(
                        request.url.toString(),
                        mimeType: request.mimeType,
                        attachment: true,
                        suggestedName: request.suggestedFilename,
                      ),
                    )) {
                  setState(() {});
                }
              },
            ),
          ),
        ],
      ),
    ),
  );
}
