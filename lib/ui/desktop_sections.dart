import 'package:flutter/material.dart';
import 'eax_desktop_workspace.dart';

typedef DesktopSection = ({String title, IconData icon, Widget content});

class DesktopSections extends StatefulWidget {
  const DesktopSections(this.sections, {super.key});
  final List<DesktopSection> sections;
  @override
  State<DesktopSections> createState() => _DesktopSectionsState();
}

class _DesktopSectionsState extends State<DesktopSections> {
  int section = 0;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, bounds) {
        final horizontal =
            bounds.maxWidth < 660 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final choices = List.generate(widget.sections.length, (i) {
          final item = widget.sections[i];
          return Padding(
            padding: const EdgeInsets.all(2),
            child: ChoiceChip(
              showCheckmark: false,
              avatar: Icon(item.icon, size: 16),
              selected: section == i,
              label: Text(item.title),
              onSelected: (_) => setState(() => section = i),
            ),
          );
        });
        final content = DesktopPageMotion(
          index: section,
          child: IndexedStack(
            index: section,
            children: [
              for (int i = 0; i < widget.sections.length; i++)
                TickerMode(
                  enabled: i == section,
                  child: widget.sections[i].content,
                ),
            ],
          ),
        );
        if (horizontal) {
          return Column(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: choices),
              ),
              const Divider(height: 1),
              Expanded(child: content),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 165,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 18, 10, 20),
                children: [
                  for (var i = 0; i < widget.sections.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: AnimatedContainer(
                        duration: deskMotion(context),
                        decoration: BoxDecoration(
                          color: section == i
                              ? colors.secondaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(7),
                          ),
                          leading: Icon(widget.sections[i].icon, size: 18),
                          minLeadingWidth: 20,
                          horizontalTitleGap: 9,
                          title: Text(widget.sections[i].title),
                          selected: i == section,
                          onTap: () => setState(() => section = i),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            VerticalDivider(width: 1, color: colors.outlineVariant),
            Expanded(child: content),
          ],
        );
      },
    );
  }
}
