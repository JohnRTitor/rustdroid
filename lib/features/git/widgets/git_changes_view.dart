import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/git.dart';
import '../../editor/widgets/preview/diff_viewer_modal.dart';
import '../controllers/git_controller.dart';
import 'git_commit_composer.dart';
import 'git_file_tile.dart';
import 'git_helpers.dart';
import 'git_repo_state_banner.dart';

/// Reusable Changes & Commit view shared by [GitStatusSheet] and [GitPage].
class GitChangesView extends ConsumerStatefulWidget {
  const GitChangesView({super.key, required this.repoPath});

  final String repoPath;

  @override
  ConsumerState<GitChangesView> createState() => _GitChangesViewState();
}

class _GitChangesViewState extends ConsumerState<GitChangesView> {
  bool _conflictsExpanded = true;
  bool _stagedExpanded = true;
  bool _unstagedExpanded = true;
  bool _untrackedExpanded = true;

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  Future<void> _openFileDiff(GitFileEntry entry, {required bool staged}) async {
    final diff = await _controller.loadWorktreeDiff(
      repoPath: widget.repoPath,
      staged: staged,
      filePath: entry.path,
      context: 3,
    );
    if (!mounted) return;

    final file = diff?.files.isNotEmpty == true ? diff!.files.first : null;
    if (file != null) {
      await DiffViewerModal.showDiffFile(
        context: context,
        diffFile: file,
        title: staged ? 'Staged · ${entry.path}' : entry.path,
        isStaged: staged,
        onStage: staged
            ? null
            : () async {
                await _controller.stagePaths(widget.repoPath, [entry.path]);
              },
        onUnstage: staged
            ? () async {
                await _controller.unstagePaths(widget.repoPath, [entry.path]);
              }
            : null,
        onHunkAction: (hunkIndex, action) async {
          final ok = await _controller.applyHunk(
            repoPath: widget.repoPath,
            filePath: entry.path,
            hunkIndex: hunkIndex,
            action: action,
          );
          if (mounted) {
            GitHelpers.showMessage(
              context,
              ok
                  ? 'Applied hunk action.'
                  : (ref.read(gitControllerProvider).errorMessage ??
                        'Failed to apply hunk.'),
              success: ok,
            );
          }
          return ok;
        },
        onDiscard: () async {
          await _controller.discardPaths(
            widget.repoPath,
            [entry.path],
            scope: staged ? GitDiscardScope.all : GitDiscardScope.unstaged,
          );
        },
        discardDeletesFile: entry.kind == GitChangeKind.untracked,
      );
      return;
    }

    await _controller.loadDiff(repoPath: widget.repoPath, filePath: entry.path);
    if (!mounted) return;
    final raw = ref.read(gitControllerProvider).currentDiff;
    await DiffViewerModal.showPatch(
      context: context,
      patchContent: (raw == null || raw.isEmpty) ? 'No textual diff.' : raw,
      title: entry.path,
      onDiscard: () async {
        await _controller.discardPaths(
          widget.repoPath,
          [entry.path],
          scope: GitDiscardScope.all,
        );
      },
      discardDeletesFile: entry.kind == GitChangeKind.untracked,
    );
  }

  Future<void> _ignoreEntry(GitFileEntry entry) async {
    final defaultPattern = entry.path;
    final pattern = await GitHelpers.showTextPromptDialog(
      context,
      title: 'Add to .gitignore',
      label: 'Pattern',
      initialValue: defaultPattern,
      hint: '*.log or build/',
      confirmLabel: 'Ignore',
      icon: Icons.visibility_off_outlined,
    );
    if (pattern == null || pattern.isEmpty || !mounted) return;
    final ok = await _controller.addToGitignore(widget.repoPath, pattern);
    if (!mounted) return;
    GitHelpers.showMessage(
      context,
      ok
          ? 'Added "$pattern" to .gitignore'
          : (ref.read(gitControllerProvider).errorMessage ??
                'Failed to update .gitignore'),
      success: ok,
    );
  }

  Future<void> _confirmDiscard(
    List<String> paths, {
    required GitDiscardScope scope,
    required bool deletesUntracked,
    required String label,
  }) async {
    final ok = await GitHelpers.showConfirmDialog(
      context,
      title: deletesUntracked ? 'Delete untracked $label?' : 'Discard $label?',
      message: deletesUntracked
          ? 'This permanently deletes $label. This cannot be undone.'
          : (scope == GitDiscardScope.all
                ? 'Staged and unstaged changes in $label will be discarded permanently.'
                : 'Unstaged changes in $label will be discarded. Staged changes stay intact.'),
      confirmLabel: deletesUntracked ? 'Delete' : 'Discard',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _controller.discardPaths(widget.repoPath, paths, scope: scope);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gitControllerProvider);
    final status = state.status;
    final busy = state.isOperating || state.isSyncing;

    if (status == null && state.isLoadingStatus) {
      return const Center(child: CircularProgressIndicator());
    }

    if (status == null) {
      return AppEmptyState(
        icon: Icons.folder_off_outlined,
        title: 'Not a Git repository yet',
        subtitle: state.statusError,
        action: FilledButton.icon(
          onPressed: busy ? null : () => _controller.initRepo(widget.repoPath),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Initialize Git Repo'),
        ),
      );
    }

    return Column(
      children: [
        if (state.isLoadingStatus || state.isOperating)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
            children: [
              GitRepoStateBanner(repoPath: widget.repoPath),
              GitCommitComposer(repoPath: widget.repoPath),
              const SizedBox(height: 12),
              if (status.isClean)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: AppEmptyState(
                    icon: Icons.verified_outlined,
                    title: 'Working tree is clean',
                    subtitle: 'No staged, modified, or untracked files.',
                  ),
                )
              else ...[
                if (status.conflicted.isNotEmpty)
                  _SectionCard(
                    title: 'Conflicts (${status.conflicted.length})',
                    color: context.semantics.error,
                    expanded: _conflictsExpanded,
                    onToggle: () => setState(
                      () => _conflictsExpanded = !_conflictsExpanded,
                    ),
                    children: [
                      for (final entry in status.conflicted)
                        GitFileTile(
                          entry: entry,
                          section: GitFileSection.conflicted,
                          busy: busy,
                          onTap: () => _openFileDiff(entry, staged: false),
                          onResolveOurs: () => _controller.resolveConflict(
                            repoPath: widget.repoPath,
                            filePath: entry.path,
                            strategy: GitConflictStrategy.ours,
                          ),
                          onResolveTheirs: () => _controller.resolveConflict(
                            repoPath: widget.repoPath,
                            filePath: entry.path,
                            strategy: GitConflictStrategy.theirs,
                          ),
                          onMarkResolved: () => _controller.resolveConflict(
                            repoPath: widget.repoPath,
                            filePath: entry.path,
                            strategy: GitConflictStrategy.markResolved,
                          ),
                        ),
                    ],
                  ),
                if (status.staged.isNotEmpty)
                  _SectionCard(
                    title: 'Staged Changes (${status.staged.length})',
                    color: context.semantics.success,
                    expanded: _stagedExpanded,
                    onToggle: () =>
                        setState(() => _stagedExpanded = !_stagedExpanded),
                    trailing: TextButton(
                      onPressed: busy
                          ? null
                          : () => _controller.unstageAll(widget.repoPath),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text(
                        'Unstage All',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    children: [
                      for (final entry in status.staged)
                        GitFileTile(
                          entry: entry,
                          section: GitFileSection.staged,
                          busy: busy,
                          onTap: () => _openFileDiff(entry, staged: true),
                          onUnstage: () => _controller.unstagePaths(
                            widget.repoPath,
                            [entry.path],
                          ),
                          onDiscardAll: () => _confirmDiscard(
                            [entry.path],
                            scope: GitDiscardScope.all,
                            deletesUntracked: false,
                            label: entry.path,
                          ),
                        ),
                    ],
                  ),
                if (status.unstaged.isNotEmpty)
                  _SectionCard(
                    title: 'Changes (${status.unstaged.length})',
                    color: context.semantics.modified,
                    expanded: _unstagedExpanded,
                    onToggle: () =>
                        setState(() => _unstagedExpanded = !_unstagedExpanded),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Discard all unstaged',
                          icon: const Icon(Icons.undo_rounded, size: 17),
                          visualDensity: VisualDensity.compact,
                          onPressed: busy
                              ? null
                              : () => _confirmDiscard(
                                  status.unstaged.map((e) => e.path).toList(),
                                  scope: GitDiscardScope.unstaged,
                                  deletesUntracked: false,
                                  label:
                                      '${status.unstaged.length} modified file(s)',
                                ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _controller.stagePaths(
                                  widget.repoPath,
                                  status.unstaged.map((e) => e.path).toList(),
                                ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text(
                            'Stage All',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    children: [
                      for (final entry in status.unstaged)
                        GitFileTile(
                          entry: entry,
                          section: GitFileSection.unstaged,
                          busy: busy,
                          onTap: () => _openFileDiff(entry, staged: false),
                          onStage: () => _controller.stagePaths(
                            widget.repoPath,
                            [entry.path],
                          ),
                          onDiscardUnstaged: () => _confirmDiscard(
                            [entry.path],
                            scope: GitDiscardScope.unstaged,
                            deletesUntracked: false,
                            label: entry.path,
                          ),
                          onDiscardAll: () => _confirmDiscard(
                            [entry.path],
                            scope: GitDiscardScope.all,
                            deletesUntracked: false,
                            label: entry.path,
                          ),
                          onIgnore: () => _ignoreEntry(entry),
                        ),
                    ],
                  ),
                if (status.untracked.isNotEmpty)
                  _SectionCard(
                    title: 'Untracked (${status.untracked.length})',
                    color: context.semantics.info,
                    expanded: _untrackedExpanded,
                    onToggle: () => setState(
                      () => _untrackedExpanded = !_untrackedExpanded,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Delete all untracked',
                          icon: const Icon(
                            Icons.delete_sweep_outlined,
                            size: 17,
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: busy
                              ? null
                              : () => _confirmDiscard(
                                  status.untracked.map((e) => e.path).toList(),
                                  scope: GitDiscardScope.unstaged,
                                  deletesUntracked: true,
                                  label:
                                      '${status.untracked.length} untracked item(s)',
                                ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _controller.stagePaths(
                                  widget.repoPath,
                                  status.untracked.map((e) => e.path).toList(),
                                ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          child: const Text(
                            'Stage All',
                            style: TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    children: [
                      for (final entry in status.untracked)
                        GitFileTile(
                          entry: entry,
                          section: GitFileSection.untracked,
                          busy: busy,
                          onTap: entry.isDir
                              ? null
                              : () => _openFileDiff(entry, staged: false),
                          onStage: () => _controller.stagePaths(
                            widget.repoPath,
                            [entry.path],
                          ),
                          onIgnore: () => _ignoreEntry(entry),
                          onDiscardAll: () => _confirmDiscard(
                            [entry.path],
                            scope: GitDiscardScope.unstaged,
                            deletesUntracked: true,
                            label: entry.path,
                          ),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.color,
    required this.expanded,
    required this.onToggle,
    required this.children,
    this.trailing,
  });

  final String title;
  final Color color;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              child: Row(
                children: [
                  Icon(
                    expanded
                        ? Icons.expand_more_rounded
                        : Icons.chevron_right_rounded,
                    size: 18,
                    color: color,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, color: colorScheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Column(children: children),
            ),
          ],
        ],
      ),
    );
  }
}
