import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import '../domain/models.dart';
import '../diagnostics/app_log.dart';

class BrowserInbox {
  BrowserInbox(this.directory, this.contains, this.enqueue);
  final Directory directory;
  final bool Function(String id) contains;
  final Future<void> Function(DownloadSpec spec) enqueue;
  Timer? _timer;
  bool _busy = false;

  void start() {
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => drain(),
    );
    unawaited(drain());
  }

  void close() => _timer?.cancel();

  Future<void> drain() async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await directory.exists()) return;
      final resolved = Directory(await directory.resolveSymbolicLinks());
      await for (final entry in resolved.list(followLinks: false)) {
        if (entry is! File) continue;
        final match = RegExp(
          r'^([0-9a-f]{32})\.(offer|claimed)$',
        ).firstMatch(p.basename(entry.path));
        if (match == null) continue;
        final id = match[1]!;
        final base = p.join(resolved.path, id);
        final claimed = File('$base.claimed');
        if (match[2] == 'offer') {
          try {
            await entry.rename(claimed.path);
          } on FileSystemException {
            continue;
          }
        }
        var result = 'error';
        try {
          if (!contains(id)) {
            if (await claimed.length() > 65536) throw const FormatException();
            final data = jsonDecode(await claimed.readAsString()) as Map;
            final uri = Uri.parse(data['url'] as String);
            if (!{'http', 'https'}.contains(uri.scheme) ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty) {
              throw const FormatException();
            }
            final name = p.windows
                .basename(data['name'] as String? ?? '')
                .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
                .trim();
            final referer = data['referer'] as String?;
            final audio = Uri.tryParse(data['audio'] as String? ?? '');
            if (audio != null &&
                audio.toString().isNotEmpty &&
                (!{'http', 'https'}.contains(audio.scheme) ||
                    audio.host.isEmpty ||
                    audio.userInfo.isNotEmpty)) {
              throw const FormatException();
            }

            await enqueue(
              DownloadSpec(
                url: uri.toString(),
                fileName: name.isEmpty ? 'download' : name,
                headers: {
                  if (referer != null && referer.isNotEmpty) 'Referer': referer,
                },
                source: {
                  'eaxBrowserId': id,
                  if (audio != null && audio.host.isNotEmpty) ...{
                    'kind': 'eaxSplitHls',
                    'audio': audio.toString(),
                  },
                },
              ),
            );
          }
          result = 'ok';
        } catch (error, stack) {
          DiagnosticLog.error('browser.enqueue_failed', error, stack);
        }
        final receipt = File('$base.ack');
        await receipt.writeAsString(result, flush: true);
        await receipt.rename('$base.result');
        await claimed.delete();
      }
    } on FileSystemException catch (error, stack) {
      DiagnosticLog.error('browser.inbox_failed', error, stack);
    } finally {
      _busy = false;
    }
  }
}
