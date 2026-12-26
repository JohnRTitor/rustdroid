import 'package:material_ui/material_ui.dart';

import '../../theme/app_fonts.dart';
import '../../theme/app_theme.dart';
import '../../theme/app_ui_metrics.dart';
import 'app_entrance.dart';

enum AppBadgeTone { neutral, info, success, warning, error, purple }

/// Crisp semantic status pill used for HTTP codes, toolchain status, and tags.
///
/// When [onTap] is provided the badge expands its touch area to stay easy to
/// tap on mobile screens.
class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge(
    this.label, {
    super.key,
    this.tone = AppBadgeTone.neutral,
    this.icon,
    this.uppercase = false,
    this.onTap,
  });

  final String label;
  final AppBadgeTone tone;
  final IconData? icon;
  final bool uppercase;
  final VoidCallback? onTap;

  Color _colorFor(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    return switch (tone) {
      AppBadgeTone.neutral => colorScheme.onSurfaceVariant,
      AppBadgeTone.info => colorScheme.primary,
      AppBadgeTone.success => semantics.success,
      AppBadgeTone.warning => semantics.warning,
      AppBadgeTone.error => semantics.error,
      AppBadgeTone.purple => semantics.purple,
    };
  }

  @override
  Widget build(BuildContext context) {
    final color = _colorFor(context);
    final isNeutral = tone == AppBadgeTone.neutral;
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    final badge = Container(
      padding: EdgeInsets.symmetric(
        horizontal: ui.uiSize == AppUiSize.compact ? 7 : 9,
        vertical: ui.uiSize == AppUiSize.compact ? 2.5 : 4,
      ),
      decoration: BoxDecoration(
        color: isNeutral
            ? colorScheme.surfaceContainerHigh
            : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: isNeutral
              ? colorScheme.outlineVariant
              : color.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: ui.labelFontSize + 1, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            uppercase ? label.toUpperCase() : label,
            style: monoStyle(
              fontSize: ui.labelFontSize - 1,
              fontWeight: FontWeight.w600,
              letterSpacing: uppercase ? 0.5 : 0,
              color: color,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return badge;
    return AppPressableScale(
      pressedScale: 0.94,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: ui.chipMinHeight),
            child: Center(widthFactor: 1, child: badge),
          ),
        ),
      ),
    );
  }
}
