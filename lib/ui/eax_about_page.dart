import 'desktop_sections.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'common.dart';

class EaxAboutPage extends StatelessWidget {
  const EaxAboutPage({
    super.key,
    required this.version,
    required this.onCheckUpdates,
    required this.openUrl,
    this.updateNotice,
  });

  final String version;
  final VoidCallback onCheckUpdates;
  final Future<void> Function(Uri) openUrl;
  final String? updateNotice;

  static const _site = 'https://eaxsite.pages.dev/';
  static String get _repository => Platform.isWindows
      ? 'https://github.com/EAXMAX123/EAXExtractor-Windows'
      : 'https://github.com/EAXMAX123/EAXExtractor';
  static const _groups = ['1077681089', '279654219'];

  @override
  Widget build(BuildContext context) => Platform.isWindows
      ? DesktopSections([
          (
            title: '公告',
            icon: Icons.campaign_outlined,
            content: _announcements(),
          ),
          (title: '说明', icon: Icons.menu_book_outlined, content: _guide()),
          (
            title: '关于软件',
            icon: Icons.info_outline,
            content: _aboutApp(context),
          ),
        ])
      : DefaultTabController(
          length: 3,
          child: Column(
            children: [
              const TabBar(
                tabs: [
                  Tab(text: '公告'),
                  Tab(text: '说明'),
                  Tab(text: '关于软件'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [_announcements(), _guide(), _aboutApp(context)],
                ),
              ),
            ],
          ),
        );

  Widget _list(String key, List<Widget> children) => ListView(
    key: PageStorageKey(key),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
    children: children,
  );

  Widget _section(String title, String body, {List<Widget> links = const []}) =>
      Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(body, style: const TextStyle(height: 1.55)),
              ...links,
            ],
          ),
        ),
      );

  Widget _announcements() => _list('eax-announcements', [
    if (updateNotice case final notice?) _section('新版本公告', notice),
    _section(
      Platform.isWindows ? 'Windows 版首次发布 · v0.3.3' : 'EAX提取器首次发布 · v0.3.0',
      'EAX提取器是在本机预览、提取和下载资源的工具。支持常见文件直链、部分网盘及媒体分享，以及磁力、BT 种子、ED2K 和其他文件传输协议。\n\n'
      '在「预览」粘贴分享文案或地址，也可以导入种子。软件会显示原站当时可提供的内容，选择资源后即可下载。\n\n'
      '在「下载记录」查看进度，点已完成记录旁的箭头打开保存位置。「设置」里可以切换明暗外观和管理网盘账号。「关于软件」里可以检查并下载新版本。',
    ),
  ]);

  Widget _guide() => _list('eax-guide', [
    _section(
      '网盘登录与账号风控',
      '登录第三方客户端可能遇到安全验证、功能限制或账号封控。平台未公布适用于本应用的封控概率。夸克要求第三方自动化访问事先取得许可，阿里云盘协议限制使用未经授权的软件，123 云盘也可能限制异常高频或持续的自动化操作。请先查看对应平台的现行规则。\n\n'
          '使用需要登录的功能时，只使用自己有权操作的账号。遇到验证、访问受限或异常登录提示，先暂停任务，再到网盘官方客户端或客服处理。账号密码、验证码、会话凭据和带提取码的分享链接请自行保管。反馈问题前应给截图和日志脱敏。',
      links: [
        _link(
          '夸克网盘服务协议',
          'https://terms.alicdn.com/legal-agreement/terms/b_end_product_protocol/20230516173016165/20230516173016165.html',
        ),
        _link('阿里云盘服务协议', 'https://www.alipan.com/protocol/service'),
        _link('123 云盘会员服务协议', 'https://www.123pan.com/MemberAgreement/'),
      ],
    ),
    _section(
      '下载与移动流量',
      '只下载自己有权获取的内容。预览、清晰度和下载速度取决于原站、账号权限、网络和资源来源。BT、磁力和 ED2K 在传输时可能同时上传分片，移动网络也会消耗流量。FTP 会明文传输登录信息，可优先使用由服务端提供并可核对主机指纹的 SFTP。',
    ),
    _section(
      '更新与安装',
      '打开「关于软件」即可手动检查更新。应用通过项目的 GitHub Release 获取新版本，下载完成后按系统提示安装。',
    ),
  ]);

  Widget _link(String label, String url) => ListTile(
    title: Text(label),
    trailing: const Icon(Icons.open_in_new, size: 18),
    onTap: () => openUrl(Uri.parse(url)),
  );

  Widget _aboutApp(BuildContext context) => _list('eax-about-app', [
    Center(
      child: Column(
        children: [
          if (!Platform.isWindows) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset('assets/icons/app.png', width: 68, height: 68),
            ),
            const SizedBox(height: 8),
          ],
          Text('EAX提取器', style: Theme.of(context).textTheme.titleLarge),
          Text('版本 $version'),
        ],
      ),
    ),
    const SizedBox(height: 16),
    Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.system_update_outlined),
            title: const Text('检查更新'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onCheckUpdates,
          ),
          _link('软件官网', _site),
          _link('GitHub 项目', _repository),
        ],
      ),
    ),
    const SizedBox(height: 12),
    Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.forum_outlined),
            title: Text('交流群'),
          ),
          for (final number in _groups)
            ListTile(
              title: Text(number),
              subtitle: const Text('点击复制群号'),
              trailing: const Icon(Icons.copy_outlined, size: 18),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: number));
                if (context.mounted) message(context, '已复制群号 $number');
              },
            ),
          _qr(context, '扫码加入交流群', 'assets/eax_about/qq_group_1077681089.jpg'),
        ],
      ),
    ),
    const SizedBox(height: 12),
    Card(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.favorite_border),
            title: Text('支持作者'),
          ),
          _qr(context, '赞赏码', 'assets/eax_about/reward_code.png'),
        ],
      ),
    ),
    _link('上游文析助手 · AGPL-3.0', 'https://github.com/z7786/wenxi'),
  ]);

  Widget _qr(BuildContext context, String title, String asset) => InkWell(
    onTap: () => showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: InteractiveViewer(
          child: Image.asset(asset, fit: BoxFit.contain),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('关闭'),
          ),
        ],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Column(
        children: [
          Image.asset(asset, width: 200, height: 200, fit: BoxFit.contain),
          const SizedBox(height: 8),
          Text(title),
        ],
      ),
    ),
  );
}
