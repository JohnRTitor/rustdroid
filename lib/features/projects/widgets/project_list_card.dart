import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../core/models/edition_ext.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../src/rust/api/project.dart';

/// Compact 2-line project card shared by Home and Projects List.
class ProjectListCard extends StatelessWidget {
  const ProjectListCard({
    super.key,
    required this.project,
    required this.onTap,
    this.trailing,
  });

  final ProjectInfo project;
  final VoidCallback? onTap;
  final Widget? trailing;

  String _formatTimestamp(String isoString) {
    try {
      final dt = DateTime.parse(isoString).toLocal();
      return DateFormat('MMM d · HH:mm').format(dt);
    } catch (_) {
      return isoString;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final isLib = project.metadata.projectType == ProjectType.library_;
    final iconColor = isLib ? semantics.purple : colorScheme.primary;
    final isShared = project.path.contains('/storage/emulated/');

    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: context.ui.listRowVerticalPadding,
          ),
          child: Row(
            children: [
              Container(
                width: context.ui.uiSize == AppUiSize.large ? 46 : 42,
                height: context.ui.uiSize == AppUiSize.large ? 46 : 42,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  isLib ? Icons.library_books_rounded : Icons.terminal_rounded,
                  color: iconColor,
                  size: context.ui.iconSize + 1,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            project.metadata.name,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (project.metadata.pin != null) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.push_pin_rounded,
                            size: 13,
                            color: semantics.pin,
                          ),
                        ],
                        if (isShared) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.folder_shared_outlined,
                            size: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${isLib ? 'lib' : 'bin'} · Rust ${project.metadata.edition.displayName} · ${_formatTimestamp(project.metadata.lastEditedAt)}',
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              trailing ??
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
