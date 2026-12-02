import 'dart:io';
import 'package:flutter/material.dart';
import '../download/navigation_transfers.dart';

Duration deskMotion(BuildContext context, [int milliseconds = 155]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: milliseconds);

class EaxDesktopRail extends StatelessWidget {
  const EaxDesktopRail({
    super.key,
    required this.selected,
    required this.select,
    required this.newTask,
    required this.compact,
    required this.transfers,
  });
  final int selected;
  final ValueChanged<int> select;
  final VoidCallback newTask;
  final bool compact;
  final NavigationTransfers transfers;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final base = colors.surface;
    final ink = colors.onSurface;
    Widget nav(int id, String label, IconData icon, int shortcut) {
      final active = selected == id;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Tooltip(
          message: '$label  ·  Ctrl+$shortcut',
          child: Semantics(
            selected: active,
            button: true,
            label: label,
            child: AnimatedContainer(
              duration: deskMotion(context),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: active
                    ? colors.surfaceContainerHighest
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
              ),
              child: InkWell(
                key: ValueKey('navigation-$id'),
                onTap: () => select(id),
                borderRadius: BorderRadius.circular(7),
                hoverColor: ink.withValues(alpha: .07),
                focusColor: ink.withValues(alpha: .15),
                child: SizedBox(
                  height: 42,
                  child: Row(
                    mainAxisAlignment: compact
                        ? MainAxisAlignment.center
                        : MainAxisAlignment.start,
                    children: [
                      if (!compact) const SizedBox(width: 13),
                      Icon(
                        icon,
                        size: 19,
                        color: active ? ink : colors.onSurfaceVariant,
                      ),
                      if (!compact) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              color: active ? ink : colors.onSurfaceVariant,
                              fontSize: 14,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (active)
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: ink,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: base,
      child: SizedBox(
        width: compact ? 60 : 188,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 13,
              vertical: 16,
            ),
            child: Column(
              children: [
                if (!compact) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 0, 20),
                      child: Text(
                        'EAX提取器',
                        style: TextStyle(
                          fontSize: 19,
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                Tooltip(
                  message: '新建下载  ·  Ctrl+N',
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ink,
                      foregroundColor: base,
                      minimumSize: const Size(double.infinity, 38),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    onPressed: newTask,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.add, size: 19),
                        if (!compact) const Text('  新建下载'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 19),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      nav(0, '预览', Icons.dashboard_outlined, 1),
                      nav(3, '下载记录', Icons.download_outlined, 2),
                      Divider(height: 24, color: ink.withValues(alpha: .15)),
                      nav(4, '设置', Icons.tune, 3),
                      nav(5, '关于', Icons.info_outline, 4),
                    ],
                  ),
                ),
                if (!compact && MediaQuery.sizeOf(context).height > 450)
                  ValueListenableBuilder(
                    valueListenable: transfers,
                    builder: (context, v, _) => Semantics(
                      liveRegion: false,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          v.downloads == 0 ? '队列空闲' : '正在下载 · ${v.downloads}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DesktopPageMotion extends StatefulWidget {
  const DesktopPageMotion({
    super.key,
    required this.index,
    required this.child,
  });
  final int index;
  final Widget child;
  @override
  State<DesktopPageMotion> createState() => _DesktopPageMotionState();
}

class _DesktopPageMotionState extends State<DesktopPageMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 165),
    value: 1,
  );
  @override
  void didUpdateWidget(DesktopPageMotion old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      if (MediaQuery.disableAnimationsOf(context)) {
        controller.value = 1;
      } else {
        controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    child: widget.child,
    builder: (context, child) {
      final t = Curves.easeOutCubic.transform(controller.value);
      return Opacity(
        opacity: .70 + .30 * t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * 6),
          child: child,
        ),
      );
    },
  );
}

class DesktopCommand extends StatefulWidget {
  const DesktopCommand(
    this.label,
    this.icon,
    this.run, {
    super.key,
    this.shortcut,
    this.compact = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback run;
  final String? shortcut;
  final bool compact;
  @override
  State<DesktopCommand> createState() => _DesktopCommandState();
}

class _DesktopCommandState extends State<DesktopCommand> {
  bool hover = false, pressed = false;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Tooltip(
      message: [widget.label, ?widget.shortcut].join('  ·  '),
      child: AnimatedScale(
        scale: pressed ? 0.97 : 1.0,
        duration: deskMotion(context, 90),
        child: AnimatedContainer(
          duration: deskMotion(context, 110),
          decoration: BoxDecoration(
            color: hover ? c.surfaceContainerHighest : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onHover: (v) => setState(() => hover = v),
            onHighlightChanged: (v) => setState(() => pressed = v),
            onTap: widget.run,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, size: 17),
                  if (!widget.compact) ...[
                    const SizedBox(width: 7),
                    Text(widget.label, style: const TextStyle(fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<T?> eaxChoiceDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  bool isScrollControlled = false,
}) {
  if (!Platform.isWindows) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      showDragHandle: showDragHandle,
      isScrollControlled: isScrollControlled,
    );
  }
  return showDialog<T>(
    context: context,
    builder: (dialog) {
      final size = MediaQuery.sizeOf(dialog);
      return Dialog(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: SizedBox(
          width: 560,
          height: (size.height * .77).clamp(0, 650).toDouble(),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.pop(dialog),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ),
              Expanded(child: builder(dialog)),
            ],
          ),
        ),
      );
    },
  );
}
