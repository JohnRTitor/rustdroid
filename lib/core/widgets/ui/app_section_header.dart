import 'package:material_ui/material_ui.dart';

/// Compact uppercase section header used across Settings, Home, and lists.
class AppSectionHeader extends StatelessWidget {
  const AppSectionHeader(
    this.title, {
    super.key,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 14, 4, 6),
  });

  final String title;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final label = Text(
      title.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        color: colorScheme.onSurfaceVariant,
      ),
    );
    if (trailing == null) {
      return Padding(padding: padding, child: label);
    }
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: label),
          trailing!,
        ],
      ),
    );
  }
}
