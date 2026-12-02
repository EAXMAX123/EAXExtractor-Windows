import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../core/json.dart';
import '../domain/models.dart';

const _maximumDocumentSize = 4 * 1024 * 1024;

class MetalinkFile {
  MetalinkFile(this.name, this.size, this.sha256, List<Uri> links)
    : links = List.unmodifiable(links);

  final String name;
  final int size;
  final String? sha256;
  final List<Uri> links;

  DownloadSpec download(Uri uri) => DownloadSpec(
    url: uri.toString(),
    fileName: name,
    expectedSize: size,
    checksumType: sha256 == null ? null : 'sha256',
    checksumValue: sha256,
  );
}

List<MetalinkFile> parseMetalink(String body, Uri source) {
  require(utf8.encode(body).length <= _maximumDocumentSize, 'Metalink 文件过大');
  require(
    !RegExp(r'<!\s*(DOCTYPE|ENTITY)\b', caseSensitive: false).hasMatch(body),
    'Metalink 不接受外部实体',
  );
  final root = XmlDocument.parse(body).rootElement;
  require(root.name.local == 'metalink', '无效的 Metalink 文档');
  Iterable<XmlElement> children(XmlElement element, String tag) =>
      element.childElements.where((child) => child.name.local == tag);
  final entries = [
    ...children(root, 'file'),
    ...children(root, 'files').expand((node) => children(node, 'file')),
  ];
  require(entries.length <= 256, 'Metalink 最多读取 256 个文件');
  final result = <MetalinkFile>[];
  for (final file in entries) {
    final name = file.getAttribute('name')?.trim() ?? '';
    require(
      name.isNotEmpty &&
          name != '.' &&
          name != '..' &&
          !RegExp(r'[/\\:\x00-\x1f\x7f]').hasMatch(name),
      'Metalink 包含无效文件名',
    );
    final size =
        int.tryParse(
          children(file, 'size').firstOrNull?.innerText.trim() ?? '',
        ) ??
        0;
    String? checksum;
    for (final hash in [
      ...children(file, 'hash'),
      ...children(
        file,
        'verification',
      ).expand((node) => children(node, 'hash')),
    ]) {
      final type = (hash.getAttribute('type') ?? '').toLowerCase().replaceAll(
        '-',
        '',
      );
      final value = hash.innerText.trim().toLowerCase();
      if (type == 'sha256' && RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
        checksum = value;
        break;
      }
    }
    final mirrors = <({Uri uri, int rank, int index})>[];
    for (final node in [
      ...children(file, 'url'),
      ...children(file, 'resources').expand((entry) => children(entry, 'url')),
    ]) {
      final raw = node.innerText.trim();
      final parsed = Uri.tryParse(raw);
      if (raw.isEmpty || parsed == null) continue;
      final uri = source.resolveUri(parsed);
      if (!const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        continue;
      }
      final priority = int.tryParse(node.getAttribute('priority') ?? '');
      final preference = int.tryParse(node.getAttribute('preference') ?? '');
      final rank = priority != null && priority > 0
          ? priority
          : preference == null
          ? 999999
          : 101 - preference.clamp(0, 100);
      mirrors.add((uri: uri, rank: rank, index: mirrors.length));
    }
    mirrors.sort(
      (a, b) => a.rank == b.rank
          ? a.index.compareTo(b.index)
          : a.rank.compareTo(b.rank),
    );
    final urls = mirrors.map((entry) => entry.uri).toSet().take(16).toList();
    if (urls.isNotEmpty) {
      result.add(MetalinkFile(name, size < 0 ? 0 : size, checksum, urls));
    }
  }
  require(result.isNotEmpty, 'Metalink 中没有可用的 HTTP 下载地址');
  return List.unmodifiable(result);
}

Future<List<MetalinkFile>> readMetalink(Uri uri) async {
  final client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
      maxRedirects: 5,
    ),
  );
  try {
    final response = await client.getUri<ResponseBody>(
      uri,
      options: Options(responseType: ResponseType.stream),
    );
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.data!.stream.timeout(
      const Duration(seconds: 15),
    )) {
      require(
        bytes.length + part.length <= _maximumDocumentSize,
        'Metalink 文件过大',
      );
      bytes.add(part);
    }
    return parseMetalink(utf8.decode(bytes.takeBytes()), response.realUri);
  } finally {
    client.close(force: true);
  }
}
