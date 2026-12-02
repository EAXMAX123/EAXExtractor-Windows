import '../platform/executable_path.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import '../core/json.dart';

class WindowsMedia {
  static Future<void> _run(List<String> args, {Future<void>? cancelled}) async {
    final binary = p.join(
      p.dirname(applicationExecutablePath()),
      'tools',
      'ffmpeg.exe',
    );
    require(
      await File(binary).exists(),
      '缺少 tools/ffmpeg.exe，请重新解压完整 Windows 安装包',
    );
    final process = await Process.start(binary, [
      '-hide_banner',
      '-nostdin',
      '-loglevel',
      'error',
      ...args,
    ]);
    var finished = false;
    if (cancelled != null) {
      unawaited(
        cancelled.then((_) {
          if (!finished) process.kill();
        }),
      );
    }
    final errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final drain = process.stdout.drain<void>();
    try {
      final code = await process.exitCode;
      await drain;
      final details = await errors;
      require(
        code == 0,
        details.contains('matches no streams')
            ? '文件中没有可导出的对应轨道'
            : '媒体处理失败，请检查音视频格式',
      );
    } finally {
      finished = true;
    }
  }

  static List<String> _input(String path) => [
    '-protocol_whitelist',
    'file',
    '-format_whitelist',
    'mov,mpegts,aac,mp3,matroska,avi,flac,ogg,flv,wav',
    '-i',
    path,
  ];

  static Future<String> export(String method, String source) async {
    final dir = await Directory.systemTemp.createTemp('eax-export-');
    final (ext, args) = switch (method) {
      'exportEaxAudio' => ('m4a', ['-map', '0:a:0', '-c:a', 'aac']),
      'exportEaxSubtitles' => ('srt', ['-map', '0:s:0', '-c:s', 'srt']),
      _ => ('jpg', ['-map', '0:v:0', '-frames:v', '1', '-q:v', '3']),
    };
    final output = p.join(dir.path, 'export.$ext');
    try {
      await _run([..._input(source), ...args, output]);
      return output;
    } catch (_) {
      await dir.delete(recursive: true);
      rethrow;
    }
  }

  static Future<void> mux(
    File video,
    File audio,
    File target,
    Future<void> cancelled,
  ) => _run([
    ..._input(video.path),
    ..._input(audio.path),
    '-map',
    '0:v:0',
    '-map',
    '1:a:0',
    '-c',
    'copy',
    '-movflags',
    '+faststart',
    '-f',
    'mp4',
    '-y',
    target.path,
  ], cancelled: cancelled);
}
