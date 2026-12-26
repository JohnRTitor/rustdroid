import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/git.dart';
import '../controllers/git_controller.dart';
import '../widgets/git_changes_view.dart';
import '../widgets/git_helpers.dart';
import '../widgets/git_history_view.dart';

/// Compact quick-access bottom sheet for fast staging, committing, syncing, and history preview.
class GitStatusSheet extends ConsumerStatefulWidget {
  const GitStatusSheet({super.key, required this.repoPath, this.projectName});

  final String repoPath;
  final String? projectName;

  static Future<void> show({
    required BuildContext context,
    required String repoPath,
    String? projectName,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) =>
          GitStatusSheet(repoPath: repoPath, projectName: projectName),
    );
  }

  /// Compatibility delegate to [GitHelpers.runRemoteSync].
  static Future<String?> runRemoteSync(
    BuildContext context, {
    required String repoPath,
    required bool isPush,
    ValueChanged<bool>? onBusyChanged,
  }) => GitHelpers.runRemoteSync(
    context,
    repoPath: repoPath,
    isPush: isPush,
    onBusyChanged: onBusyChanged,
  );

  /// Compatibility delegate to [GitHelpers.localBranchName].
  static String? localBranchName(List<GitBranch> branches, GitBranch branch) =>
      GitHelpers.localBranchName(branches, branch);

  /// Compatibility delegate to [GitHelpers.showMessage].
  static void showMessage(
    BuildContext context,
    String message, {
    bool success = true,
  }) => GitHelpers.showMessage(context, message, success: success);

  @override
  ConsumerState<GitStatusSheet> createState() => _GitStatusSheetState();
}

class _GitStatusSheetState extends ConsumerState<GitStatusSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_controller.refreshStatus(widget.repoPath));
      unawaited(_controller.loadBranches(widget.projectPathOrRepo));
      unawaited(
        _controller.loadHistory(repoPath: widget.repoPath, reset: true),
      );
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _openFullPage() {
    Navigator.pop(context);
    GitRoute(
      projectPath: widget.repoPath,
      projectName: widget.projectName,
    ).push(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(gitControllerProvider);
    final status = state.status;
    final ahead = status?.ahead.toInt() ?? 0;
    final behind = status?.behind.toInt() ?? 0;
    final busy = state.isSyncing;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: Column(
          children: [
            AppSheetHeader(
              title: status?.branch ?? state.currentBranch?.name ?? 'Git',
              subtitle: status == null
                  ? null
                  : [
                      status.isClean
                          ? 'Clean'
                          : '${state.totalChanges} change(s)',
                      if (ahead > 0 || behind > 0) '↑$ahead ↓$behind',
                      if (status.upstream != null) status.upstream!,
                    ].join(' · '),
              leading: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: context.semantics.purple.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.fork_right_rounded,
                  color: context.semantics.purple,
                  size: 16,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Open full Git workspace',
                    icon: const Icon(Icons.open_in_full_rounded, size: 18),
                    onPressed: _openFullPage,
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                    onPressed: () {
                      unawaited(_controller.refreshStatus(widget.repoPath));
                      unawaited(_controller.loadBranches(widget.repoPath));
                      unawaited(
                        _controller.loadHistory(
                          repoPath: widget.repoPath,
                          reset: true,
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, size: 19),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            // Quick sync bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => GitHelpers.runFetch(
                              context,
                              repoPath: widget.repoPath,
                            ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text(
                        'Fetch',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => GitHelpers.runRemoteSync(
                              context,
                              repoPath: widget.repoPath,
                              isPush: false,
                            ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.cloud_download_outlined, size: 17),
                      label: const Text(
                        'Pull',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  PopupMenuButton<GitPullMode>(
                    tooltip: 'Pull mode',
                    initialValue: state.pullMode,
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 42,
                    ),
                    icon: const Icon(Icons.arrow_drop_down_rounded, size: 22),
                    onSelected: (mode) => _controller.setPullMode(mode),
                    itemBuilder: (_) => [
                      for (final mode in GitPullMode.values)
                        PopupMenuItem(
                          value: mode,
                          child: Row(
                            children: [
                              if (state.pullMode == mode)
                                const Icon(Icons.check_rounded, size: 16)
                              else
                                const SizedBox(width: 16),
                              const SizedBox(width: 8),
                              Text(GitHelpers.pullModeLabel(mode)),
                            ],
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () => GitHelpers.runRemoteSync(
                              context,
                              repoPath: widget.repoPath,
                              isPush: true,
                            ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                      label: const Text(
                        'Push',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            TabBar(
              controller: _tabController,
              tabs: [
                Tab(
                  text: state.totalChanges > 0
                      ? 'Changes (${state.totalChanges})'
                      : 'Changes',
                ),
                const Tab(text: 'History'),
              ],
            ),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  GitChangesView(repoPath: widget.repoPath),
                  GitHistoryView(repoPath: widget.repoPath),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on GitStatusSheet {
  String get projectPathOrRepo => repoPath;
}
