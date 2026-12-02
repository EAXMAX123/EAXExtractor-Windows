import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:dio/dio.dart';
import 'package:ftpconnect/ftpconnect.dart';

import '../core/json.dart';
import '../domain/models.dart';
import 'state_store.dart';

class EaxFileTransfer {
  static const _timeout = Duration(seconds: 20);
  static const _storage = StateStore.secureStorage;

  static bool accepts(Uri uri) =>
      const {'ftp', 'sftp'}.contains(uri.scheme) &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      uri.pathSegments.isNotEmpty &&
      uri.pathSegments.last.isNotEmpty &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(uri.pathSegments.join('/'));

  static Future<DownloadSpec> specification(
    Uri uri, {
    required String user,
    required String password,
    required String fingerprint,
  }) async {
    require(accepts(uri), '请输入指向文件的 FTP 或 SFTP 地址');
    require(
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch('$user$password'),
      '登录信息含有无效字符',
    );
    final ssh = uri.scheme == 'sftp';
    final account = user.trim().isEmpty && !ssh ? 'anonymous' : user.trim();
    require(account.isNotEmpty, '请输入 SFTP 用户名');
    final pin = fingerprint.trim().replaceAll('=', '');
    require(
      !ssh || RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(pin),
      '请输入服务端的 SHA256 主机密钥指纹',
    );
    final key = _credentialKey(uri, account);
    if (ssh || account != 'anonymous' || password.isNotEmpty) {
      await _storage.write(key: key, value: password);
    }
    return DownloadSpec(
      url: uri.toString(),
      fileName: uri.pathSegments.last,
      source: {
        'kind': 'eaxFileTransfer',
        'user': account,
        if (ssh || account != 'anonymous' || password.isNotEmpty)
          'authKey': key,
        if (ssh) 'fingerprint': pin,
      },
    );
  }

  static int _port(Uri uri) =>
      uri.hasPort ? uri.port : (uri.scheme == 'sftp' ? 22 : 21);

  static String _credentialKey(Uri uri, String account) {
    final endpoint = '${uri.scheme}|${uri.host}|${_port(uri)}|$account';
    return 'eax-file-transfer-${sha256.convert(utf8.encode(endpoint))}';
  }

  static Future<void> download(
    DownloadSpec spec,
    File output,
    CancelToken cancel, {
    required Future<void> Function(int size) prepare,
    required void Function(int received, int total) progress,
  }) async {
    final uri = Uri.parse(spec.url);
    require(
      accepts(uri) && spec.source?['kind'] == 'eaxFileTransfer',
      '缺少文件传输配置，请重新添加任务',
    );
    final user = spec.source!.str('user');
    final auth = spec.source!.str('authKey');
    require(
      auth == _credentialKey(uri, user) ||
          (auth.isEmpty && uri.scheme == 'ftp' && user == 'anonymous'),
      '登录配置与下载地址不匹配，请重新添加任务',
    );
    final password = auth.isEmpty ? '' : await _storage.read(key: auth);
    require(
      password != null &&
          user.isNotEmpty &&
          !RegExp(r'[\x00-\x1f\x7f]').hasMatch('$user$password'),
      '登录信息已失效，请重新添加任务',
    );
    final path = '/${uri.pathSegments.join('/')}';
    try {
      if (uri.scheme == 'ftp') {
        await _ftp(
          uri,
          path,
          user,
          password!,
          output,
          cancel,
          prepare,
          progress,
        );
      } else {
        await _sftp(
          uri,
          path,
          user,
          password!,
          spec.source!.str('fingerprint'),
          output,
          cancel,
          prepare,
          progress,
        );
      }
    } on AppException {
      rethrow;
    } on SSHHostkeyError {
      throw const AppException('SFTP 主机密钥指纹不匹配');
    } catch (_) {
      throw AppException('${uri.scheme.toUpperCase()} 连接或下载失败，请检查账号、路径和网络后重试');
    }
  }

  static Future<void> _ftp(
    Uri uri,
    String path,
    String user,
    String password,
    File output,
    CancelToken cancel,
    Future<void> Function(int) prepare,
    void Function(int, int) progress,
  ) async {
    final ftp = FTPConnect(
      uri.host,
      port: _port(uri),
      user: user,
      pass: password,
      timeout: _timeout.inSeconds,
    );
    Socket? data;
    try {
      require(await ftp.connect(), 'FTP 登录失败');
      await ftp.setTransferType(TransferType.binary);
      final size = await ftp.sizeFile(path);
      require(size >= 0, 'FTP 服务端无法读取指定文件大小');
      await prepare(size);
      final ext = await ftp.sendCustomCommand('EPSV');
      final String? rawPort;
      if (ext.code == 229) {
        rawPort = RegExp(
          r'\(\|\|\|(\d+)\|\)',
        ).firstMatch(ext.message)?.group(1);
      } else {
        final passive = await ftp.sendCustomCommand('PASV');
        final parts = RegExp(
          r'\((?:\d+,){4}(\d+),(\d+)\)',
        ).firstMatch(passive.message);
        rawPort = parts == null
            ? null
            : '${int.parse(parts[1]!) * 256 + int.parse(parts[2]!)}';
      }
      final port = int.tryParse(rawPort ?? '');
      require(port != null && port > 0 && port <= 65535, 'FTP 服务端未提供有效的数据端口');
      require(!cancel.isCancelled, '下载已取消');
      data = await Socket.connect(uri.host, port!, timeout: _timeout);
      final socket = data;
      unawaited(cancel.whenCancel.then((_) => socket.destroy()));
      final reply = await ftp.sendCustomCommand('RETR $path');
      require(const {125, 150, 226}.contains(reply.code), 'FTP 文件无法读取');
      await _write(socket, output, cancel, size, progress);
    } finally {
      data?.destroy();
      try {
        await ftp.disconnect().timeout(_timeout);
      } catch (_) {}
    }
  }

  static Future<void> _sftp(
    Uri uri,
    String path,
    String user,
    String password,
    String fingerprint,
    File output,
    CancelToken cancel,
    Future<void> Function(int) prepare,
    void Function(int, int) progress,
  ) async {
    final socket = await SSHSocket.connect(
      uri.host,
      _port(uri),
      timeout: _timeout,
    );
    final client = SSHClient(
      socket,
      username: user,
      onPasswordRequest: () => password,
      onVerifyHostKey: (_, key) => utf8.decode(key) == fingerprint,
    );
    unawaited(cancel.whenCancel.then((_) => client.close()));
    try {
      require(!cancel.isCancelled, '下载已取消');
      final remote = await client.sftp().timeout(_timeout);
      final file = await remote
          .open(path, mode: SftpFileOpenMode.read)
          .timeout(_timeout);
      try {
        final size = (await file.stat().timeout(_timeout)).size;
        require(size != null && size >= 0, 'SFTP 服务端没有提供文件大小');
        await prepare(size!);
        final data = size == 0
            ? const Stream<List<int>>.empty()
            : file.read(length: size);
        await _write(data, output, cancel, size, progress);
      } finally {
        await file.close().timeout(_timeout);
      }
    } finally {
      client.close();
    }
  }

  static Future<void> _write(
    Stream<List<int>> input,
    File file,
    CancelToken cancel,
    int size,
    void Function(int, int) progress,
  ) async {
    final output = await file.open(mode: FileMode.write);
    var received = 0;
    try {
      await for (final bytes in input.timeout(_timeout)) {
        require(!cancel.isCancelled, '下载已取消');
        received += bytes.length;
        require(received <= size, '服务器返回的文件大小已变化');
        await output.writeFrom(bytes);
        progress(received, size);
      }
      require(!cancel.isCancelled && received == size, '文件未下载完整，可重试');
      await output.flush();
    } finally {
      await output.close();
    }
  }
}
