import 'package:material_ui/material_ui.dart';

import '../../theme/app_ui_metrics.dart';

/// Descriptor for one filter chip in [AppSearchFilterBar].
class AppFilterChipItem<T> {
  const AppFilterChipItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Unified search field and horizontally scrollable filter chip rail.
///
/// Shared by Projects, Template Hub, and GitHub Hub to keep input and chip
/// styling identical and prevent overflow on narrow phones.
class AppSearchFilterBar<T> extends StatelessWidget {
  const AppSearchFilterBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.onSubmitted,
    this.chips = const [],
    this.selectedChip,
    this.onChipSelected,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 8),
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final List<AppFilterChipItem<T>> chips;
  final T? selectedChip;
  final ValueChanged<T>? onChipSelected;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              return TextField(
                controller: controller,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: hintText,
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  suffixIcon: value.text.isNotEmpty
                      ? IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: context.ui.iconSize,
                          ),
                          tooltip: 'Clear search',
                          onPressed: () {
                            controller.clear();
                            onChanged('');
                          },
                        )
                      : null,
                ),
              );
            },
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < chips.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _FilterPill<T>(
                      item: chips[i],
                      selected: chips[i].value == selectedChip,
                      onTap: onChipSelected == null
                          ? null
                          : () => onChipSelected!(chips[i].value),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill<T> extends StatelessWidget {
  const _FilterPill({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final AppFilterChipItem<T> item;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    return FilterChip(
      selected: selected,
      showCheckmark: false,
      avatar: item.icon == null
          ? null
          : Icon(
              item.icon,
              size: ui.iconSize - 4,
              color: selected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
      label: Text(
        item.label,
        style: TextStyle(
          fontSize: ui.labelFontSize,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          color: selected ? colorScheme.primary : colorScheme.onSurfaceVariant,
        ),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: ui.uiSize == AppUiSize.compact ? 8 : 11,
        vertical: (ui.chipMinHeight - 24).clamp(4, 14) / 2,
      ),
      backgroundColor: colorScheme.surface,
      selectedColor: colorScheme.primary.withValues(alpha: 0.14),
      side: BorderSide(
        color: selected ? colorScheme.primary : colorScheme.outlineVariant,
      ),
      visualDensity: ui.uiSize == AppUiSize.compact
          ? VisualDensity.compact
          : VisualDensity.standard,
      materialTapTargetSize: ui.uiSize == AppUiSize.compact
          ? MaterialTapTargetSize.shrinkWrap
          : MaterialTapTargetSize.padded,
      onSelected: onTap == null ? null : (_) => onTap!(),
    );
  }
}
