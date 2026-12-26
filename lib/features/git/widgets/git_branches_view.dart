import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/git.dart';
import '../controllers/git_controller.dart';
import 'git_helpers.dart';

/// Branches view listing local branches and remote branches grouped by remote.
class GitBranchesView extends ConsumerStatefulWidget {
  const GitBranchesView({super.key, required this.repoPath});

  final String repoPath;

  @override
  ConsumerState<GitBranchesView> createState() => _GitBranchesViewState();
}

class _GitBranchesViewState extends ConsumerState<GitBranchesView> {
  final _searchController = TextEditingController();
  String _filter = '';

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createBranch() async {
    final name = await GitHelpers.showTextPromptDialog(
      context,
      title: 'New Branch',
      label: 'Branch name',
      hint: 'feature/my-feature',
      confirmLabel: 'Create',
      fieldKey: const Key('git-branch-name-field'),
      icon: Icons.call_split_rounded,
    );
    if (name == null || name.isEmpty || !mounted) return;
    final ok = await _controller.createBranch(
      widget.repoPath,
      name,
      checkout: true,
    );
    if (!mounted) return;
    GitHelpers.showMessage(
      context,
      ok
          ? 'Created and switched to $name'
          : (ref.read(gitControllerProvider).errorMessage ??
                'Could not create branch $name'),
      success: ok,
    );
  }

  Future<void> _renameBranch(GitBranch branch) async {
    final newName = await GitHelpers.showTextPromptDialog(
      context,
      title: 'Rename Branch',
      label: 'New name',
      initialValue: branch.name,
      confirmLabel: 'Rename',
      icon: Icons.drive_file_rename_outline_rounded,
    );
    if (newName == null ||
        newName.isEmpty ||
        newName == branch.name ||
        !mounted) {
      return;
    }
    final ok = await _controller.renameBranch(
      widget.repoPath,
      branch.name,
      newName,
    );
    if (!mounted) return;
    GitHelpers.showMessage(
      context,
      ok
          ? 'Renamed ${branch.name} to $newName'
          : (ref.read(gitControllerProvider).errorMessage ??
                'Failed to rename branch'),
      success: ok,
    );
  }

  Future<void> _deleteBranch(GitBranch branch, {bool force = false}) async {
    final confirmed = await GitHelpers.showConfirmDialog(
      context,
      title: force ? 'Force delete branch?' : 'Delete branch?',
      message: force
          ? 'Force-delete "${branch.name}" even if it has unmerged commits?'
          : 'Delete local branch "${branch.name}"?',
      confirmLabel: force ? 'Force Delete' : 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final ok = await _controller.deleteBranch(
      widget.repoPath,
      branch.name,
      force: force,
    );
    if (!mounted) return;
    if (!ok) {
      final err =
          ref.read(gitControllerProvider).errorMessage ??
          'Failed to delete branch';
      if (!force && err.contains('not fully merged')) {
        await _deleteBranch(branch, force: true);
        return;
      }
      GitHelpers.showMessage(context, err, success: false);
    } else {
      GitHelpers.showMessage(context, 'Deleted branch ${branch.name}');
    }
  }

  Future<void> _mergeBranch(GitBranch branch) async {
    final outcome = await _controller.mergeBranch(widget.repoPath, branch.name);
    if (!mounted) return;
    GitHelpers.showMessage(
      context,
      outcome?.summary ??
          (ref.read(gitControllerProvider).errorMessage ?? 'Merge failed'),
      success: outcome != null && outcome.succeeded,
    );
  }

  Future<void> _checkout(GitBranch branch) async {
    final ok = await _controller.checkoutBranch(widget.repoPath, branch.name);
    if (!mounted) return;
    GitHelpers.showMessage(
      context,
      ok
          ? 'Switched to ${branch.name}'
          : (ref.read(gitControllerProvider).errorMessage ??
                'Could not check out ${branch.name}'),
      success: ok,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gitControllerProvider);
    final busy = state.isOperating || state.isSyncing;
    final needle = _filter.trim().toLowerCase();

    final localBranches = state.branches
        .where((b) => !b.isRemote)
        .where((b) => needle.isEmpty || b.name.toLowerCase().contains(needle))
        .toList();

    final remoteGroups = <String, List<GitBranch>>{};
    for (final b in state.branches.where((b) => b.isRemote)) {
      if (needle.isNotEmpty && !b.name.toLowerCase().contains(needle)) {
        continue;
      }
      final key = b.remoteName ?? 'remote';
      remoteGroups.putIfAbsent(key, () => <GitBranch>[]).add(b);
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _filter = v),
                  decoration: const InputDecoration(
                    hintText: 'Filter branches...',
                    prefixIcon: Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: busy ? null : _createBranch,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('New'),
              ),
            ],
          ),
        ),
        if (state.isLoadingBranches)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: state.branches.isEmpty
              ? AppEmptyState(
                  icon: Icons.call_split_rounded,
                  title: state.branchesError ?? 'No branches found',
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                  children: [
                    AppSectionHeader(
                      'Local (${localBranches.length})',
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                    ),
                    if (localBranches.isNotEmpty)
                      AppGroupedCard(
                        children: [
                          for (final b in localBranches)
                            _buildBranchTile(context, b, busy),
                        ],
                      ),
                    for (final entry in remoteGroups.entries) ...[
                      AppSectionHeader(
                        'Remote: ${entry.key} (${entry.value.length})',
                      ),
                      AppGroupedCard(
                        children: [
                          for (final b in entry.value)
                            _buildBranchTile(context, b, busy),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildBranchTile(
    BuildContext context,
    GitBranch branch,
    bool busy,
  ) {
    final semantics = context.semantics;
    final ahead = branch.ahead.toInt();
    final behind = branch.behind.toInt();

    return ListTile(
      dense: true,
      enabled: !busy,
      leading: Icon(
        branch.isCurrent
            ? Icons.check_circle_rounded
            : (branch.isRemote
                  ? Icons.cloud_outlined
                  : Icons.fork_right_rounded),
        size: 18,
        color: branch.isCurrent
            ? semantics.success
            : (branch.isRemote
                  ? semantics.info
                  : Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              branch.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ),
          if (branch.isCurrent) ...[
            const SizedBox(width: 6),
            const AppStatusBadge('HEAD', tone: AppBadgeTone.success),
          ],
          if (ahead > 0 || behind > 0) ...[
            const SizedBox(width: 6),
            AppStatusBadge(
              '↑$ahead ↓$behind',
              tone: AppBadgeTone.info,
            ),
          ],
        ],
      ),
      subtitle: Text(
        [
          if (branch.upstream != null) 'tracks ${branch.upstream}',
          if (branch.lastCommitSummary != null &&
              branch.lastCommitSummary!.isNotEmpty)
            branch.lastCommitSummary!,
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11),
      ),
      onTap: branch.isCurrent ? null : () => _checkout(branch),
      trailing: PopupMenuButton<String>(
        enabled: !busy,
        icon: const Icon(Icons.more_vert_rounded, size: 18),
        onSelected: (value) async {
          switch (value) {
            case 'checkout':
              await _checkout(branch);
            case 'merge':
              await _mergeBranch(branch);
            case 'rename':
              await _renameBranch(branch);
            case 'delete':
              await _deleteBranch(branch);
            case 'unset_upstream':
              await _controller.setBranchUpstream(
                widget.repoPath,
                branch.name,
                null,
              );
          }
        },
        itemBuilder: (_) => [
          if (!branch.isCurrent)
            PopupMenuItem(
              value: 'checkout',
              child: Text(
                branch.isRemote ? 'Checkout tracking branch' : 'Checkout',
              ),
            ),
          if (!branch.isCurrent)
            const PopupMenuItem(
              value: 'merge',
              child: Text('Merge into current branch'),
            ),
          if (!branch.isRemote) ...[
            const PopupMenuItem(value: 'rename', child: Text('Rename')),
            if (branch.upstream != null)
              const PopupMenuItem(
                value: 'unset_upstream',
                child: Text('Unset upstream'),
              ),
            if (!branch.isCurrent)
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  'Delete',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
