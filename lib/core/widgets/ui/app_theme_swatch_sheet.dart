import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../theme/app_ui_metrics.dart';
import 'app_sheet_header.dart';

/// Visual bottom-sheet picker for RustDroid themes shared by Settings & Editor.
class AppThemeSwatchSheet extends ConsumerWidget {
  const AppThemeSwatchSheet({
    super.key,
    required this.selectedThemeId,
    required this.onSelected,
    this.onCreateCustom,
  });

  final String selectedThemeId;
  final ValueChanged<String> onSelected;
  final VoidCallback? onCreateCustom;

  static Future<String?> show(
    BuildContext context, {
    required String selectedThemeId,
    VoidCallback? onCreateCustom,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AppThemeSwatchSheet(
        selectedThemeId: selectedThemeId,
        onSelected: (id) => Navigator.pop(ctx, id),
        onCreateCustom: onCreateCustom == null
            ? null
            : () {
                Navigator.pop(ctx);
                onCreateCustom();
              },
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    final themes = ref.watch(allThemesProvider);
    final maxHeight =
        MediaQuery.sizeOf(context).height * ui.sheetMaxHeightFraction;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSheetHeader(
              title: 'Color Theme',
              subtitle: '${themes.length} themes available',
              trailing: onCreateCustom == null
                  ? null
                  : TextButton.icon(
                      onPressed: onCreateCustom,
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Custom'),
                    ),
            ),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.all(12),
                itemCount: themes.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final palette = themes[index];
                  final selected = palette.id == selectedThemeId;
                  return InkWell(
                    onTap: () => onSelected(palette.id),
                    borderRadius: BorderRadius.circular(10),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: ui.minTouchTarget),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: ui.listRowVerticalPadding,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? colorScheme.primary.withValues(alpha: 0.12)
                              : colorScheme.surfaceContainerHigh.withValues(
                                  alpha: 0.45,
                                ),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: selected
                                ? colorScheme.primary
                                : colorScheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          children: [
                            // Mini 3-swatch preview
                            Container(
                              width: 34,
                              height: 22,
                              decoration: BoxDecoration(
                                color: palette.background,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: palette.border),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _dot(palette.primary),
                                  const SizedBox(width: 3),
                                  _dot(palette.accent),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                palette.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: colorScheme.onSurface,
                                ),
                              ),
                            ),
                            Text(
                              palette.isDark ? 'Dark' : 'Light',
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: ui.iconSize,
                              color: selected
                                  ? colorScheme.primary
                                  : colorScheme.outlineVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
