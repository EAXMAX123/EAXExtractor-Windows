import 'package:flutter/material.dart';

import '../data/eax_local_media.dart';

class EaxMediaPreviewPage extends StatelessWidget {
  const EaxMediaPreviewPage(
    this.preview, {
    super.key,
    required this.play,
    required this.download,
    this.openBrowser,
    this.onTryFxTwitter,
  });

  final EaxMediaPreview preview;
  final Future<void> Function(BuildContext, EaxMediaItem) play;
  final Future<void> Function(BuildContext, EaxMediaItem) download;
  final VoidCallback? openBrowser;
  final VoidCallback? onTryFxTwitter;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = Theme.of(context).textTheme.headlineSmall;
    return Scaffold(
      appBar: AppBar(title: const Text('内容预览')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (preview.cover case final cover?)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Image.network(
                  cover.toString(),
                  headers: preview.headers,
                  fit: BoxFit.contain,
                  height: 212,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  frameBuilder: (_, child, frame, synchronous) =>
                      AnimatedOpacity(
                        opacity: synchronous || frame != null ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: child,
                      ),
                ),
              ),
            if (preview.cover case final cover?)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => download(
                    context,
                    EaxMediaItem(cover, '封面', playable: false),
                  ),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('保存封面'),
                ),
              ),
            const SizedBox(height: 12),
            Text(preview.title, style: title),
            const SizedBox(height: 4),
            Text(
              preview.source.host,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            if (preview.description case final description?)
              if (description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(description),
                ),
            const SizedBox(height: 16),
            if (preview.items.isEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.info_outline),
                title: const Text('暂时没有可下载的媒体'),
                subtitle: Text(
                  preview.unavailableReason ?? '可用的标题、封面和简介已显示在这里。',
                ),
              ),
            if (preview.items.isEmpty && onTryFxTwitter != null) ...[
              Text(
                '使用第三方解析会将这条帖子的 ID 发给 FxTwitter。视频仍从 X 下载，不会更改设置。',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onTryFxTwitter,
                icon: const Icon(Icons.refresh),
                label: const Text('仅本次使用 FxTwitter'),
              ),
            ],
            if (preview.items.isEmpty && openBrowser != null)
              OutlinedButton.icon(
                onPressed: openBrowser,
                icon: const Icon(Icons.open_in_browser),
                label: const Text('在内置浏览器打开'),
              ),
            for (final (index, item) in preview.items.indexed)
              Card(
                child: ListTile(
                  leading: Icon(
                    item.playable
                        ? Icons.play_circle_outline
                        : item.image
                        ? Icons.image_outlined
                        : Icons.description_outlined,
                  ),
                  title: Text(
                    preview.items.length == 1
                        ? item.label
                        : '${item.label} ${index + 1}',
                  ),
                  onTap: item.playable
                      ? () => play(context, item)
                      : item.image
                      ? () => showDialog<void>(
                          context: context,
                          builder: (_) => Dialog(
                            child: InteractiveViewer(
                              child: Image.network(
                                item.uri.toString(),
                                headers: preview.headers,
                                errorBuilder: (_, _, _) => const Padding(
                                  padding: EdgeInsets.all(20),
                                  child: Text('图片暂时无法预览'),
                                ),
                              ),
                            ),
                          ),
                        )
                      : null,
                  trailing: IconButton(
                    tooltip: '下载${item.label}',
                    onPressed: () => download(context, item),
                    icon: const Icon(Icons.download_outlined),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
