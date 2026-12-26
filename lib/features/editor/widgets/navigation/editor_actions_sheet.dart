import 'package:material_ui/material_ui.dart';

/// Descriptor for an action rendered inside [EditorActionsSheet].
class EditorSheetAction {
  const EditorSheetAction({
    required this.id,
    required this.icon,
    required this.label,
    this.subtitle,
    this.enabled = true,
    this.isSelected,
  });

  final String id;
  final IconData icon;
  final String label;
  final String? subtitle;
  final bool enabled;

  /// Non-null for toggle items (`Line Numbers`, `Code Folding`).
  final bool? isSelected;
}

/// Compact, thumb-friendly bottom sheet replacing the tall editor overflow
/// dropdown. Automatically switches between 2 columns and 1 column based on
/// available width, height, and text scale.
class EditorActionsSheet extends StatelessWidget {
  const EditorActionsSheet({
    super.key,
    required this.quickActions,
    required this.actions,
    required this.toggles,
    required this.onSelected,
  });

  final List<EditorSheetAction> quickActions;
  final List<EditorSheetAction> actions;
  final List<EditorSheetAction> toggles;
  final ValueChanged<String> onSelected;

  /// Determines whether the sheet should lay out action tiles in 2 columns.
  @visibleForTesting
  static bool shouldUseTwoColumns({
    required double maxWidth,
    required double maxHeight,
    required double textScale,
  }) {
    if (textScale >= 1.35) return false;
    if (maxWidth < 320) return false;
    // In very short viewports (e.g. split-screen/landscape) use 2 columns when
    // wide enough to keep vertical scrolling minimal.
    if (maxHeight < 280 && maxWidth >= 420) return true;
    return maxWidth >= 320;
  }

  /// Presents the sheet and returns the selected action id, if any.
  static Future<String?> show(
    BuildContext context, {
    required List<EditorSheetAction> quickActions,
    required List<EditorSheetAction> actions,
    required List<EditorSheetAction> toggles,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => EditorActionsSheet(
        quickActions: quickActions,
        actions: actions,
        toggles: toggles,
        onSelected: (id) => Navigator.of(ctx).pop(id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final media = MediaQuery.of(context);
    final maxSheetHeight = (media.size.height * 0.72).clamp(240.0, 560.0);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxSheetHeight),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = media.textScaler.scale(1.0);
          final twoColumns = shouldUseTwoColumns(
            maxWidth: constraints.maxWidth,
            maxHeight: media.size.height,
            textScale: textScale,
          );

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Quick-action bar (Save, Save All, Quick Open, Format)
                Row(
                  children: [
                    for (var i = 0; i < quickActions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: _QuickActionPill(
                          action: quickActions[i],
                          onTap: quickActions[i].enabled
                              ? () => onSelected(quickActions[i].id)
                              : null,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),

                // Main responsive 2-column / 1-column action grid
                _buildActionGrid(
                  context,
                  items: actions,
                  twoColumns: twoColumns,
                ),

                if (toggles.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Divider(
                      height: 1,
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  _buildActionGrid(
                    context,
                    items: toggles,
                    twoColumns: twoColumns,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildActionGrid(
    BuildContext context, {
    required List<EditorSheetAction> items,
    required bool twoColumns,
  }) {
    if (!twoColumns) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _ActionTile(
              action: items[i],
              onTap: items[i].enabled ? () => onSelected(items[i].id) : null,
            ),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
      final left = items[i];
      final right = i + 1 < items.length ? items[i + 1] : null;
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _ActionTile(
                action: left,
                onTap: left.enabled ? () => onSelected(left.id) : null,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: right != null
                  ? _ActionTile(
                      action: right,
                      onTap: right.enabled ? () => onSelected(right.id) : null,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }
}

class _QuickActionPill extends StatelessWidget {
  const _QuickActionPill({required this.action, this.onTap});

  final EditorSheetAction action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fg = action.enabled
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.45);
    final iconColor = action.enabled
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.4);

    return Material(
      color: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(action.icon, size: 19, color: iconColor),
              const SizedBox(height: 4),
              Text(
                action.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.action, this.onTap});

  final EditorSheetAction action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isToggle = action.isSelected != null;
    final isOn = action.isSelected == true;
    final fg = action.enabled
        ? (isOn ? colorScheme.primary : colorScheme.onSurface)
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.5);

    return Material(
      color: isOn
          ? colorScheme.primary.withValues(alpha: 0.10)
          : colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isOn
              ? colorScheme.primary.withValues(alpha: 0.35)
              : colorScheme.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Icon(
                  isToggle
                      ? (isOn
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded)
                      : action.icon,
                  size: 17,
                  color: fg,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        action.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: fg,
                        ),
                      ),
                      if (action.subtitle != null)
                        Text(
                          action.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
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
