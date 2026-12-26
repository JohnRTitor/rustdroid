import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../../app/routes.dart';
import '../../../../core/services/file_opener_service.dart';
import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../core/widgets/file_type_icon.dart';
import '../../../../src/rust/editor/models.dart';
import '../../../../src/rust/api/git.dart';
import '../../../file_viewer/file_viewer_kind.dart';
import '../../../git/controllers/git_controller.dart';
import '../../../git/dialogs/git_status_sheet.dart';
import '../../../git/widgets/git_helpers.dart';
import '../../../settings/controllers/settings_providers.dart';
import '../../controllers/editor_controller.dart';
import 'file_tree_rows.dart';

/// Workspace file explorer drawer allowing navigation and CRUD on project files.
class FileTreeDrawer extends ConsumerStatefulWidget {
  /// The root of the project the drawer explores.
  final String projectRoot;
  final String projectName;

  const FileTreeDrawer({
    super.key,
    required this.projectRoot,
    required this.projectName,
  });

  @override
  ConsumerState<FileTreeDrawer> createState() => _FileTreeDrawerState();
}

class _FileTreeDrawerState extends ConsumerState<FileTreeDrawer> {
  /// The editor controller of the project.
  EditorController get _controller =>
      ref.read(editorControllerProvider(widget.projectRoot).notifier);

  /// The Git operations of the drawer.
  GitController get _gitController => ref.read(gitControllerProvider.notifier);

  /// The current Git state.
  GitState get _gitState => ref.read(gitControllerProvider);

  /// The Git state of the files, kept as lookup maps for badges.
  Map<String, GitChangeKind> get _unstaged {
    final map = <String, GitChangeKind>{};
    for (final e in _gitState.status?.unstaged ?? const <GitFileEntry>[]) {
      map[e.path] = e.kind;
    }
    return map;
  }

  Set<String> get _conflicted =>
      (_gitState.status?.conflicted ?? const <GitFileEntry>[])
          .map((e) => e.path)
          .toSet();

  Set<String> get _untracked =>
      (_gitState.status?.untracked ?? const <GitFileEntry>[])
          .map((e) => e.path)
          .toSet();

  Map<String, GitChangeKind> get _staged {
    final map = <String, GitChangeKind>{};
    for (final e in _gitState.status?.staged ?? const <GitFileEntry>[]) {
      map[e.path] = e.kind;
    }
    return map;
  }

  /// The reason why the branches could not be loaded.
  ///
  /// The controller shares a single error message between all of its
  /// operations, so the message of the branch load is kept apart.
  String? _branchesError;

  @override
  void initState() {
    super.initState();

    if (_isGitRepository) {
      // The calls mutate the Git provider: they must run after the first
      // frame, not while the widget tree is building.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadBranches();
        // The status may have changed while the drawer was closed.
        _gitController.refreshStatus(widget.projectRoot);
      });
    }
  }

  /// Loads the branches of the repository.
  Future<void> _loadBranches() async {
    await _gitController.loadBranches(widget.projectRoot);
    if (!mounted) return;
    final String? error = _gitState.errorMessage;
    if (error == _branchesError) return;
    setState(() => _branchesError = error);
  }

  /// Whether the project is a Git repository.
  ///
  /// A repository holds a `.git` entry in its root: a directory for a regular
  /// clone and a file for a worktree or a submodule.
  bool get _isGitRepository {
    final String gitPath = p.join(widget.projectRoot, '.git');
    final FileSystemEntityType type = FileSystemEntity.typeSync(gitPath);
    return type == FileSystemEntityType.directory ||
        type == FileSystemEntityType.file;
  }

  /// Opens [path] with the app the user chooses.
  Future<void> _openWithSystemApp(String path) async {
    try {
      await FileOpenerService.openWithSystemApp(path);
    } on FileOpenerException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  void _toggleDir(String path) {
    // The Riverpod session is the only source of the expanded folders: the
    // tree rebuilds from the new state.
    final EditorController controller = _controller;
    final bool expanded = !controller.expandedFolders.contains(path);
    controller.setFolderExpanded(path, expanded);
  }

  Future<void> _showCreateDialog({
    required BuildContext context,
    required String parentPath,
    required bool isDirectory,
  }) async {
    final textController = TextEditingController();
    final title = isDirectory ? 'New Directory' : 'New File';
    final hint = isDirectory ? 'e.g. models' : 'e.g. main.rs';

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: hint,
            labelText: 'Name',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textController.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty && mounted) {
      if (isDirectory) {
        await _controller.createNewDirectory(parentPath, result);
      } else {
        await _controller.createNewFile(parentPath, result);
      }
    }
  }

  Future<void> _showRenameDialog(
    BuildContext context,
    String currentPath,
    String currentName,
  ) async {
    final textController = TextEditingController(text: currentName);

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: textController,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textController.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );

    if (result != null &&
        result.isNotEmpty &&
        result != currentName &&
        mounted) {
      await _controller.renameItem(currentPath, result);
    }
  }

  /// Move a file or directory into another directory of the project.
  Future<void> _showMoveDialog(
    BuildContext context,
    String currentPath,
    String currentName,
  ) async {
    final String root = widget.projectRoot;
    final List<String> directories = <String>[root];
    void walk(List<FileEntry> entries) {
      for (final FileEntry entry in entries) {
        if (entry.kind case FileEntryKind_Dir(:final children)) {
          directories.add(entry.path);
          walk(children);
        }
      }
    }

    walk(_controller.fileTree);
    // The source and everything below it cannot be a destination.
    directories.removeWhere(
      (dir) => dir == currentPath || dir.startsWith('$currentPath/'),
    );
    if (directories.isEmpty) return;

    final String? target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.drive_file_move_outline),
            const SizedBox(width: 10),
            Expanded(child: Text('Move "$currentName"')),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          height: 320,
          child: ListView.builder(
            itemCount: directories.length,
            itemBuilder: (ctx, index) {
              final String dir = directories[index];
              final String relative = dir == root
                  ? 'Project root'
                  : dir.substring(root.length + 1);
              return ListTile(
                dense: true,
                leading: const Icon(Icons.folder_outlined, size: 20),
                title: Text(relative, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.pop(ctx, dir),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (target != null && mounted) {
      await _controller.moveItem(currentPath, target);
    }
  }

  Future<void> _showDeleteConfirmDialog(
    BuildContext context,
    String path,
    String name,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Item'),
        content: Text('Are you sure you want to permanently delete "$name"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _controller.deleteItem(path);
    }
  }

  void _toggleHiddenFiles(bool currentlyHidden) {
    final nextHidden = !currentlyHidden;
    try {
      ref.read(editorSettingsProvider.notifier).setHideDotfiles(nextHidden);
    } catch (_) {
      // Standalone widget tests may not mount settingsStoreProvider.
      _controller.setHideDotfiles(nextHidden);
    }
  }

  /// Paints subtle vertical guide lines for each visible indent level.
  Widget _buildIndentGuides(
    BuildContext context, {
    required int visualDepth,
    required double baseIndent,
    required double stepWidth,
  }) {
    if (visualDepth <= 0) return const SizedBox.shrink();
    final guideColor = Theme.of(context).colorScheme.outlineVariant
        .withValues(alpha: 0.35);
    return IgnorePointer(
      child: Stack(
        children: [
          for (var level = 0; level < visualDepth; level++)
            Positioned(
              left: baseIndent + level * stepWidth + 5,
              top: 0,
              bottom: 0,
              child: Container(width: 1, color: guideColor),
            ),
        ],
      ),
    );
  }

  /// Compact, inline label rendering intermediate compacted folder segments
  /// slightly muted and the final segment emphasized.
  Widget _buildRowLabel(
    BuildContext context, {
    required FileTreeRow row,
    required bool isActive,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
      color: isActive ? colorScheme.primary : colorScheme.onSurface,
      fontWeight: row.isDirectory
          ? FontWeight.w600
          : (isActive ? FontWeight.bold : FontWeight.normal),
    );

    if (row.segments.length <= 1) {
      return Text(
        row.entry.name,
        style: baseStyle,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
      );
    }

    final prefix =
        '${row.segments.sublist(0, row.segments.length - 1).join('/')}/';
    final leaf = row.segments.last;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: prefix,
            style: baseStyle?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w400,
            ),
          ),
          TextSpan(text: leaf, style: baseStyle),
        ],
      ),
      overflow: TextOverflow.ellipsis,
      maxLines: 1,
    );
  }

  Widget _buildTreeRow(FileTreeRow row) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final entry = row.entry;
    const baseIndent = 10.0;
    const indentStep = 10.0;
    final rowIndent = baseIndent + row.visualDepth * indentStep;

    if (row.isDirectory) {
      return Stack(
        children: [
          Positioned.fill(
            child: _buildIndentGuides(
              context,
              visualDepth: row.visualDepth,
              baseIndent: baseIndent,
              stepWidth: indentStep,
            ),
          ),
          InkWell(
            onTap: () => _toggleDir(entry.path),
            onLongPress: () => _showContextMenu(entry),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: context.ui.treeRowMinHeight,
              ),
              child: Padding(
                padding: EdgeInsets.only(left: rowIndent, right: 2.0),
                child: Row(
                  children: [
                    SizedBox(
                      width: context.ui.iconSize,
                      height: context.ui.iconSize,
                      child: row.isLoadingChildren
                          ? const Padding(
                              padding: EdgeInsets.all(3),
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                              ),
                            )
                          : Icon(
                              row.isExpanded
                                  ? Icons.keyboard_arrow_down_rounded
                                  : Icons.keyboard_arrow_right_rounded,
                              size: context.ui.iconSize,
                              color: colorScheme.onSurfaceVariant,
                            ),
                    ),
                    const SizedBox(width: 4),
                    FileTypeIcon(
                      entry.name,
                      isDirectory: true,
                      isExpanded: row.isExpanded,
                      size: context.ui.iconSize - 1,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildRowLabel(context, row: row, isActive: false),
                    ),
                    if (row.isIndentClamped)
                      Container(
                        margin: const EdgeInsets.only(left: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'L${row.depth}',
                          style: monoStyle(
                            fontSize: 9,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.more_vert,
                        size: context.ui.iconSize - 1,
                      ),
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => _showContextMenu(entry),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final isCurrentActive = _controller.activeTab?.path == entry.path;
    final String? gitBadge = _gitBadgeFor(entry.path);

    return Stack(
      children: [
        Positioned.fill(
          child: _buildIndentGuides(
            context,
            visualDepth: row.visualDepth,
            baseIndent: baseIndent,
            stepWidth: indentStep,
          ),
        ),
        InkWell(
          onTap: () {
            switch (fileOpenActionFor(entry.path)) {
              case FileOpenAction.external:
                Scaffold.maybeOf(context)?.closeDrawer();
                unawaited(_openWithSystemApp(entry.path));
              case FileOpenAction.viewer:
                Scaffold.maybeOf(context)?.closeDrawer();
                ViewerRoute(path: entry.path).push(context);
              case FileOpenAction.editor:
                _controller.openFile(entry.path);
                Navigator.maybePop(context);
            }
          },
          onLongPress: () => _showContextMenu(entry),
          child: Container(
            color: isCurrentActive
                ? colorScheme.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            constraints: BoxConstraints(minHeight: context.ui.treeRowMinHeight),
            padding: EdgeInsets.only(
              left: rowIndent + context.ui.iconSize + 4,
              right: 2.0,
            ),
            child: Row(
              children: [
                FileTypeIcon(entry.name, size: context.ui.iconSize - 1),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildRowLabel(
                    context,
                    row: row,
                    isActive: isCurrentActive,
                  ),
                ),
                if (row.isIndentClamped)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'L${row.depth}',
                      style: monoStyle(
                        fontSize: 9,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (gitBadge != null) _buildGitBadge(context, gitBadge),
                IconButton(
                  icon: Icon(Icons.more_vert, size: context.ui.iconSize - 1),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => _showContextMenu(entry),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The Git badge of [path], `null` when the file is unchanged.
  ///
  /// The letters follow VS Code: `M` modified, `A` added (staged), `U`
  /// untracked. An untracked directory is reported by Git as one entry
  /// (`newdir/`), so a path below it is untracked too.
  String? _gitBadgeFor(String path) {
    final String relative = p
        .relative(path, from: widget.projectRoot)
        .replaceAll(r'\', '/');
    if (_conflicted.contains(relative)) return '!';
    final unstagedKind = _unstaged[relative];
    if (unstagedKind != null) return GitHelpers.badgeFor(unstagedKind);
    if (_isUntracked(relative)) return 'U';
    final stagedKind = _staged[relative];
    if (stagedKind != null) return GitHelpers.badgeFor(stagedKind);
    return null;
  }

  /// Whether [relative] is untracked, directly or inside an untracked
  /// directory.
  bool _isUntracked(String relative) {
    for (final String entry in _untracked) {
      final String dir = entry.endsWith('/')
          ? entry.substring(0, entry.length - 1)
          : entry;
      if (relative == dir || relative.startsWith('$dir/')) return true;
    }
    return false;
  }

  /// The colored Git badge of a file.
  Widget _buildGitBadge(BuildContext context, String badge) {
    final semantics = context.semantics;
    final Color color = switch (badge) {
      'M' => semantics.modified,
      'A' => semantics.added,
      'U' || 'R' || 'C' => semantics.info,
      'D' => semantics.deleted,
      '!' => semantics.error,
      'T' => semantics.purple,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };

    return Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        badge,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  void _showContextMenu(FileEntry entry) {
    final isDir = entry.kind is FileEntryKind_Dir;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(
                isDir ? Icons.folder : Icons.insert_drive_file,
                color: Theme.of(ctx).colorScheme.primary,
              ),
              title: Text(
                entry.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                entry.path,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
            const Divider(),
            if (isDir) ...[
              ListTile(
                leading: const Icon(Icons.note_add_outlined),
                title: const Text('New File'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateDialog(
                    context: context,
                    parentPath: entry.path,
                    isDirectory: false,
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
                title: const Text('New Folder'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateDialog(
                    context: context,
                    parentPath: entry.path,
                    isDirectory: true,
                  );
                },
              ),
            ],
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline_rounded),
              title: const Text('Rename'),
              onTap: () {
                Navigator.pop(ctx);
                _showRenameDialog(context, entry.path, entry.name);
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Move'),
              onTap: () {
                Navigator.pop(ctx);
                _showMoveDialog(context, entry.path, entry.name);
              },
            ),
            if (!isDir)
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('Open in Viewer'),
                onTap: () {
                  Navigator.pop(ctx);
                  ViewerRoute(path: entry.path).push(context);
                },
              ),
            ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: Theme.of(ctx).colorScheme.error,
              ),
              title: Text(
                'Delete',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _showDeleteConfirmDialog(context, entry.path, entry.name);
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Opens the sheet that shows the working tree, the commits and the
  /// branches of the repository.
  void _openGitStatusSheet() {
    Scaffold.maybeOf(context)?.closeDrawer();
    GitStatusSheet.show(
      context: context,
      repoPath: widget.projectRoot,
      projectName: widget.projectName,
    );
  }

  /// Opens the full-screen Git Workspace page.
  void _openGitWorkspace() {
    Scaffold.maybeOf(context)?.closeDrawer();
    GitRoute(
      projectPath: widget.projectRoot,
      projectName: widget.projectName,
    ).push(context);
  }

  /// Switches to [branch].
  ///
  /// A remote branch is checked out through the local branch that tracks it.
  Future<void> _checkoutBranch(GitBranch branch) async {
    final String? target = _localBranchOf(branch);
    if (target == null) {
      _report("No local branch tracks '${branch.name}'.");
      return;
    }

    final bool switched = await _gitController.checkoutBranch(
      widget.projectRoot,
      target,
    );
    if (!mounted) return;

    _report(
      switched
          ? 'Switched to $target'
          : (_gitState.errorMessage ?? 'Could not switch to $target'),
      success: switched,
    );
  }

  /// The local branch [branch] refers to.
  ///
  /// `null` is returned when the branch is a remote branch that no local
  /// branch tracks.
  String? _localBranchOf(GitBranch branch) =>
      GitStatusSheet.localBranchName(_gitState.branches, branch);

  /// Pushes the current branch to the remote.
  Future<void> _push() async {
    await GitStatusSheet.runRemoteSync(
      context,
      repoPath: widget.projectRoot,
      isPush: true,
    );
  }

  /// Pulls the remote branch into the current branch.
  Future<void> _pull() async {
    await GitStatusSheet.runRemoteSync(
      context,
      repoPath: widget.projectRoot,
      isPush: false,
    );
  }

  /// Shows a message with a snack bar.
  void _report(String message, {bool success = true}) =>
      GitStatusSheet.showMessage(context, message, success: success);

  /// The reason why no branch is listed.
  ///
  /// The message of the failed branch load is preferred over the generic
  /// text, so that a repository that cannot be read stays visible.
  String get _branchesMessage {
    final String? error = _branchesError;
    if (error != null && error.isNotEmpty) return error;
    return 'No branches found';
  }

  /// The Git section of the drawer.
  ///
  /// It offers the quick actions of the plan: the status of the repository,
  /// the branches and the synchronisation with the remote.
  Widget _buildGitSection(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Consumer(
      builder: (context, ref, _) {
        final List<GitBranch> branches = ref
            .watch(gitControllerProvider)
            .branches;
        String? currentBranch;
        for (final GitBranch branch in branches) {
          if (branch.isCurrent) {
            currentBranch = branch.name;
            break;
          }
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.fork_right_rounded,
                    size: 16,
                    color: context.semantics.purple,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Git',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  if (currentBranch != null)
                    Text(
                      currentBranch,
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.list_alt_rounded, size: 18),
                title: const Text(
                  'Status & Commits',
                  style: TextStyle(fontSize: 13),
                ),
                trailing: IconButton(
                  tooltip: 'Open full Git workspace',
                  icon: const Icon(Icons.open_in_full_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                  onPressed: _openGitWorkspace,
                ),
                onTap: _openGitStatusSheet,
              ),
              if (branches.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 4),
                  child: Text(
                    _branchesMessage,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                ...branches.map<Widget>(
                  (branch) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      branch.isCurrent
                          ? Icons.check_circle_rounded
                          : Icons.fork_right_rounded,
                      size: 16,
                      color: branch.isCurrent
                          ? context.semantics.success
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      branch.name,
                      style: monoStyle(fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: branch.isRemote
                        ? const Text(
                            'remote',
                            style: TextStyle(fontSize: 9, color: Colors.grey),
                          )
                        : null,
                    onTap: () => _checkoutBranch(branch),
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _push,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 14),
                      label: const Text('Push', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pull,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      icon: const Icon(Icons.cloud_download_outlined, size: 14),
                      label: const Text('Pull', style: TextStyle(fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final editorState = ref.watch(editorControllerProvider(widget.projectRoot));
    // The Git badges of the tree read the Git state: watching it here rebuilds
    // the tree when a status refresh finishes.
    ref.watch(gitControllerProvider);

    return Drawer(
      backgroundColor: colorScheme.surfaceContainerLowest,
      child: SafeArea(
        child: Column(
          children: [
            // Header (two-row explorer header so long project names stay
            // readable alongside hidden-files, collapse-all, and CRUD icons).
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.folder_copy_rounded,
                        color: context.semantics.pin,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.projectName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          editorState.hideDotfiles
                              ? 'FILES'
                              : 'FILES · HIDDEN SHOWN',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: editorState.hideDotfiles
                                ? colorScheme.onSurfaceVariant
                                : colorScheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            fontSize: 10,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          editorState.hideDotfiles
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18,
                          color: editorState.hideDotfiles
                              ? colorScheme.onSurfaceVariant
                              : colorScheme.primary,
                        ),
                        tooltip: editorState.hideDotfiles
                            ? 'Show hidden files'
                            : 'Hide hidden files',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            _toggleHiddenFiles(editorState.hideDotfiles),
                      ),
                      IconButton(
                        icon: const Icon(Icons.unfold_less_rounded, size: 18),
                        tooltip: 'Collapse all folders',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => _controller.collapseAllFolders(),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        tooltip: 'Refresh Tree',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => _controller.loadFileTree(),
                      ),
                      IconButton(
                        icon: const Icon(Icons.note_add_outlined, size: 18),
                        tooltip: 'New File at Root',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => _showCreateDialog(
                          context: context,
                          parentPath: widget.projectRoot,
                          isDirectory: false,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.create_new_folder_outlined,
                          size: 18,
                        ),
                        tooltip: 'New Folder at Root',
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () => _showCreateDialog(
                          context: context,
                          parentPath: widget.projectRoot,
                          isDirectory: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Git actions
            if (_isGitRepository) _buildGitSection(context),

            // Explorer Tree View (flattened + virtualized for deep repos)
            Expanded(
              child: editorState.isLoadingTree
                  ? const Center(child: CircularProgressIndicator())
                  : () {
                      final rows = flattenFileTree(
                        editorState.visibleFileTree,
                        projectRoot: widget.projectRoot,
                        expandedDirs: editorState.expandedFolders,
                        loadingDirs: editorState.loadingDirectories,
                      );
                      if (rows.isEmpty) {
                        return Center(
                          child: Text(
                            editorState.hideDotfiles &&
                                    editorState.fileTree.isNotEmpty
                                ? 'Only hidden files exist in this project'
                                : 'Empty Project Directory',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        );
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: rows.length,
                        itemBuilder: (context, index) =>
                            _buildTreeRow(rows[index]),
                      );
                    }(),
            ),
          ],
        ),
      ),
    );
  }
}
