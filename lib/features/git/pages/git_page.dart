import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/git.dart';
import '../controllers/git_controller.dart';
import '../widgets/git_branches_view.dart';
import '../widgets/git_changes_view.dart';
import '../widgets/git_helpers.dart';
import '../widgets/git_history_view.dart';
import '../widgets/git_manage_view.dart';

/// Full-screen Git Workspace page covering Changes, History, Branches, and Manage (Remotes/Stashes/Tags).
class GitPage extends ConsumerStatefulWidget {
  const GitPage({
    super.key,
    required this.projectPath,
    this.projectName,
    this.initialTab = 0,
  });

  final String projectPath;
  final String? projectName;
  final int initialTab;

  @override
  ConsumerState<GitPage> createState() => _GitPageState();
}

class _GitPageState extends ConsumerState<GitPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_controller.refreshAll(widget.projectPath));
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gitControllerProvider);
    final status = state.status;
    final ahead = status?.ahead.toInt() ?? 0;
    final behind = status?.behind.toInt() ?? 0;
    final changes = state.totalChanges;
    final busy = state.isSyncing;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    status?.branch ?? widget.projectName ?? 'Git Workspace',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (ahead > 0 || behind > 0) ...[
                  const SizedBox(width: 6),
                  Text(
                    '↑$ahead ↓$behind',
                    style: monoStyle(
                      fontSize: 11,
                      color: context.semantics.info,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
            if (widget.projectName != null)
              Text(
                widget.projectName!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Sync actions',
            enabled: !busy,
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded, size: 20),
            onSelected: (value) async {
              switch (value) {
                case 'fetch':
                  await GitHelpers.runFetch(
                    context,
                    repoPath: widget.projectPath,
                  );
                case 'fetch_prune':
                  await GitHelpers.runFetch(
                    context,
                    repoPath: widget.projectPath,
                    prune: true,
                  );
                case 'pull_ff':
                  _controller.setPullMode(GitPullMode.fastForwardOnly);
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: false,
                    pullMode: GitPullMode.fastForwardOnly,
                  );
                case 'pull_merge':
                  _controller.setPullMode(GitPullMode.merge);
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: false,
                    pullMode: GitPullMode.merge,
                  );
                case 'pull_rebase':
                  _controller.setPullMode(GitPullMode.rebase);
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: false,
                    pullMode: GitPullMode.rebase,
                  );
                case 'push':
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: true,
                  );
                case 'push_upstream':
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: true,
                    setUpstream: true,
                  );
                case 'push_tags':
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: true,
                    pushTags: true,
                  );
                case 'push_force':
                  final ok = await GitHelpers.showConfirmDialog(
                    context,
                    title: 'Force push with lease?',
                    message: 'This may overwrite remote commits on the current branch.',
                    confirmLabel: 'Force Push',
                    destructive: true,
                  );
                  if (!ok || !context.mounted) return;
                  await GitHelpers.runRemoteSync(
                    context,
                    repoPath: widget.projectPath,
                    isPush: true,
                    forceWithLease: true,
                  );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'fetch', child: Text('Fetch')),
              const PopupMenuItem(
                value: 'fetch_prune',
                child: Text('Fetch (prune)'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'pull_ff',
                child: Text('Pull (fast-forward only)'),
              ),
              const PopupMenuItem(
                value: 'pull_merge',
                child: Text('Pull (merge)'),
              ),
              const PopupMenuItem(
                value: 'pull_rebase',
                child: Text('Pull (rebase)'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'push', child: Text('Push')),
              const PopupMenuItem(
                value: 'push_upstream',
                child: Text('Push & set upstream'),
              ),
              const PopupMenuItem(
                value: 'push_tags',
                child: Text('Push with tags'),
              ),
              PopupMenuItem(
                value: 'push_force',
                child: Text(
                  'Force push (with lease)',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
          ),
          IconButton(
            tooltip: 'Refresh all',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: () =>
                unawaited(_controller.refreshAll(widget.projectPath)),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: false,
          tabs: [
            Tab(text: changes > 0 ? 'Changes ($changes)' : 'Changes'),
            const Tab(text: 'History'),
            const Tab(text: 'Branches'),
            const Tab(text: 'Manage'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          GitChangesView(repoPath: widget.projectPath),
          GitHistoryView(repoPath: widget.projectPath),
          GitBranchesView(repoPath: widget.projectPath),
          GitManageView(repoPath: widget.projectPath),
        ],
      ),
    );
  }
}
