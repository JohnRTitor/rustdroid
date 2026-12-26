import 'package:material_ui/material_ui.dart';

import '../../theme/app_fonts.dart';

/// Shortens a deep filesystem path to its last [segments] components prefixed
/// with an ellipsis so app storage prefixes never crowd mobile UI.
String formatShortPath(String path, {int segments = 2}) {
  final normalized = path.replaceAll('\\', '/');
  final parts = normalized.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.length <= segments) return normalized;
  return '…/${parts.sublist(parts.length - segments).join('/')}';
}

/// Monospace path label that keeps the tail of long paths readable.
class AppPathText extends StatelessWidget {
  const AppPathText(
    this.path, {
    super.key,
    this.segments = 2,
    this.fontSize = 11,
    this.color,
    this.maxLines = 1,
  });

  final String path;
  final int segments;
  final double fontSize;
  final Color? color;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final effectiveColor =
        color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    return Text(
      formatShortPath(path, segments: segments),
      style: monoStyle(fontSize: fontSize, color: effectiveColor),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
