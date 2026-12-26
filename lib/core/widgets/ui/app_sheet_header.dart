import 'package:material_ui/material_ui.dart';

import '../../theme/app_ui_metrics.dart';

/// Unified header for modal bottom sheets (drag handle, title, subtitle, trailing).
class AppSheetHeader extends StatelessWidget {
  const AppSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.showDragHandle = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showDragHandle)
          SizedBox(
            height: ui.drawerHandleHeight * 0.78,
            child: Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: ui.minTouchTarget),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 8, 8),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 10)],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: ui.uiSize == AppUiSize.large ? 17 : 15.5,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: ui.labelFontSize,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
        Divider(height: 1, color: colorScheme.outlineVariant),
      ],
    );
  }
}
