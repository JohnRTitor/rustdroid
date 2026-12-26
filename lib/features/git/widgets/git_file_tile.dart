import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../src/rust/api/git.dart';
import 'git_helpers.dart';

/// Which section a [GitFileTile] belongs to.
enum GitFileSection { staged, unstaged, untracked, conflicted }

/// Interactive row for a staged, unstaged, untracked, or conflicted Git entry.
class GitFileTile extends StatelessWidget {
  const GitFileTile({
    super.key,
    required this.entry,
    required this.section,
    this.busy = false,
    this.onTap,
    this.onStage,
    this.onUnstage,
    this.onDiscardUnstaged,
    this.onDiscardAll,
    this.onIgnore,
    this.onResolveOurs,
    this.onResolveTheirs,
    this.onMarkResolved,
  });

  final GitFileEntry entry;
  final GitFileSection section;
  final bool busy;
  final VoidCallback? onTap;
  final VoidCallback? onStage;
  final VoidCallback? onUnstage;
  final VoidCallback? onDiscardUnstaged;
  final VoidCallback? onDiscardAll;
  final VoidCallback? onIgnore;
  final VoidCallback? onResolveOurs;
  final VoidCallback? onResolveTheirs;
  final VoidCallback? onMarkResolved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final badgeColor = GitHelpers.colorFor(context, entry.kind);
    final badgeText = GitHelpers.badgeFor(entry.kind);

    final normalized = entry.path.endsWith('/')
        ? entry.path.substring(0, entry.path.length - 1)
        : entry.path;
    final slash = normalized.lastIndexOf('/');
    final fileName = slash == -1 ? normalized : normalized.substring(slash + 1);
    final dirName = slash == -1 ? null : normalized.substring(0, slash);
    final isRenamed = entry.oldPath != null && entry.oldPath!.isNotEmpty;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: entry.isDir ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: badgeColor.withValues(alpha: 0.35)),
              ),
              child: Text(
                badgeText,
                style: monoStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: badgeColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (entry.isDir) ...[
              Icon(
                Icons.folder_outlined,
                size: 16,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.isDir ? '$fileName/' : fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  if (isRenamed)
                    Text(
                      'from ${entry.oldPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(
                        fontSize: 10.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    )
                  else if (dirName != null)
                    Text(
                      dirName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(
                        fontSize: 10.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            ..._buildTrailing(context),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildTrailing(BuildContext context) {
    final actions = <Widget>[];
    if (section == GitFileSection.conflicted) {
      actions.add(
        TextButton(
          onPressed: busy ? null : onResolveOurs,
          child: const Text('Ours'),
        ),
      );
      actions.add(
        TextButton(
          onPressed: busy ? null : onResolveTheirs,
          child: const Text('Theirs'),
        ),
      );
    } else if (section == GitFileSection.staged) {
      if (onUnstage != null) {
        actions.add(
          IconButton(
            tooltip: 'Unstage',
            icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
            constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
            onPressed: busy ? null : onUnstage,
          ),
        );
      }
    } else {
      if (onStage != null) {
        actions.add(
          IconButton(
            tooltip: 'Stage',
            icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
            constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
            onPressed: busy ? null : onStage,
          ),
        );
      }
    }

    final menuItems = <PopupMenuEntry<String>>[
      if (!entry.isDir && onTap != null)
        const PopupMenuItem(value: 'diff', child: Text('View diff')),
      if (section == GitFileSection.staged && onUnstage != null)
        const PopupMenuItem(value: 'unstage', child: Text('Unstage')),
      if ((section == GitFileSection.unstaged ||
              section == GitFileSection.untracked) &&
          onStage != null)
        const PopupMenuItem(value: 'stage', child: Text('Stage')),
      if (section == GitFileSection.conflicted && onMarkResolved != null)
        const PopupMenuItem(
          value: 'mark_resolved',
          child: Text('Mark resolved'),
        ),
      if (onIgnore != null)
        const PopupMenuItem(
          value: 'ignore',
          child: Text('Add to .gitignore'),
        ),
      if (section == GitFileSection.unstaged && onDiscardUnstaged != null)
        const PopupMenuItem(
          value: 'discard_unstaged',
          child: Text('Discard unstaged changes'),
        ),
      if (onDiscardAll != null)
        PopupMenuItem(
          value: 'discard_all',
          child: Text(
            section == GitFileSection.untracked
                ? (entry.isDir ? 'Delete folder' : 'Delete file')
                : 'Discard all changes',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
    ];

    if (menuItems.isNotEmpty) {
      actions.add(
        PopupMenuButton<String>(
          tooltip: 'More actions',
          icon: const Icon(Icons.more_vert_rounded, size: 18),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
          enabled: !busy,
          onSelected: (value) {
            switch (value) {
              case 'diff':
                onTap?.call();
              case 'stage':
                onStage?.call();
              case 'unstage':
                onUnstage?.call();
              case 'mark_resolved':
                onMarkResolved?.call();
              case 'ignore':
                onIgnore?.call();
              case 'discard_unstaged':
                onDiscardUnstaged?.call();
              case 'discard_all':
                onDiscardAll?.call();
            }
          },
          itemBuilder: (_) => menuItems,
        ),
      );
    }

    return actions;
  }
}
