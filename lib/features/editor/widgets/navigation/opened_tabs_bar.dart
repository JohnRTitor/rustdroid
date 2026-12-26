import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../core/widgets/file_type_icon.dart';
import '../../controllers/editor_controller.dart';

/// Mobile-friendly horizontal tab strip for open editor files with optional
/// contextual Markdown preview toggle anchored on the dominant thumb edge.
class OpenedTabsBar extends ConsumerWidget {
  final String projectRoot;

  const OpenedTabsBar({super.key, required this.projectRoot});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final ui = context.ui;
    final provider = editorControllerProvider(projectRoot);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final tabs = state.openTabs;
    final activeTab = state.activeTab;

    if (tabs.isEmpty) return const SizedBox.shrink();

    final tabStrip = Expanded(
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        itemBuilder: (context, index) {
          final tab = tabs[index];
          final isActive = index == state.activeTabIndex;

          return InkWell(
            onTap: () => controller.switchTab(index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              padding: const EdgeInsets.only(left: 14, right: 4),
              decoration: BoxDecoration(
                color: isActive
                    ? colorScheme.surfaceContainerLowest
                    : Colors.transparent,
                border: Border(
                  bottom: BorderSide(
                    color: isActive ? colorScheme.primary : Colors.transparent,
                    width: 2.5,
                  ),
                  right: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.55),
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FileTypeIcon(tab.filename, size: ui.iconSize - 4),
                  const SizedBox(width: 8),
                  Text(
                    tab.filename,
                    style: monoStyle(
                      fontSize: ui.labelFontSize + 0.5,
                      color: isActive
                          ? colorScheme.onSurface
                          : colorScheme.onSurfaceVariant,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (tab.isDirty && !isActive)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: semantics.warning,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  else
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _confirmAndCloseTab(
                        context,
                        controller,
                        index,
                        tab.filename,
                        tab.isDirty,
                      ),
                      child: SizedBox(
                        width: 34,
                        height: ui.tabBarHeight,
                        child: Center(
                          child: Icon(
                            tab.isDirty ? Icons.circle : Icons.close_rounded,
                            size: tab.isDirty ? 8 : 16,
                            color: tab.isDirty
                                ? semantics.warning
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );

    final Widget? markdownToggle = (activeTab != null && activeTab.isMarkdown)
        ? Container(
            decoration: BoxDecoration(
              border: Border(
                left: ui.handedness.isLeft
                    ? BorderSide.none
                    : BorderSide(color: colorScheme.outlineVariant),
                right: ui.handedness.isLeft
                    ? BorderSide(color: colorScheme.outlineVariant)
                    : BorderSide.none,
              ),
            ),
            child: IconButton(
              icon: Icon(
                state.isMarkdownPreviewActive
                    ? Icons.code_rounded
                    : Icons.visibility_outlined,
                size: ui.iconSize,
                color: state.isMarkdownPreviewActive
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              tooltip: state.isMarkdownPreviewActive
                  ? 'Switch to Editor'
                  : 'Markdown Preview',
              constraints: BoxConstraints(
                minWidth: ui.minTouchTarget,
                minHeight: ui.tabBarHeight,
              ),
              onPressed: controller.toggleMarkdownPreview,
            ),
          )
        : null;

    return Container(
      height: ui.tabBarHeight,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: ui.handedness.isLeft
            ? [?markdownToggle, tabStrip]
            : [tabStrip, ?markdownToggle],
      ),
    );
  }

  Future<void> _confirmAndCloseTab(
    BuildContext context,
    EditorController controller,
    int index,
    String filename,
    bool isDirty,
  ) async {
    if (!isDirty) {
      controller.closeTab(index);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved Changes'),
        content: Text('Save changes to "$filename" before closing?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: Text(
              'Discard',
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'save'),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (choice == 'discard') {
      controller.closeTab(index);
    } else if (choice == 'save') {
      controller.switchTab(index);
      final saved = await controller.saveCurrentFile();
      if (saved) controller.closeTab(index);
    }
  }
}
