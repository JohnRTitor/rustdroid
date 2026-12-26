import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/git.dart';
import '../../editor/widgets/preview/diff_viewer_modal.dart';
import '../controllers/git_controller.dart';
import '../widgets/git_helpers.dart';

/// Bottom sheet displaying full commit metadata, file stats, diff preview, and commit actions.
class GitCommitDetailSheet extends ConsumerStatefulWidget {
  const GitCommitDetailSheet({
    super.key,
    required this.repoPath,
    required this.commit,
  });

  final String repoPath;
  final GitCommitInfo commit;

  static Future<void> show({
    required BuildContext context,
    required String repoPath,
    required GitCommitInfo commit,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => GitCommitDetailSheet(repoPath: repoPath, commit: commit),
    );
  }

  @override
  ConsumerState<GitCommitDetailSheet> createState() =>
      _GitCommitDetailSheetState();
}

class _GitCommitDetailSheetState extends ConsumerState<GitCommitDetailSheet> {
  GitCommitDetail? _detail;
  bool _loading = true;
  String? _error;

  GitController get _controller => ref.read(gitControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final detail = await _controller.loadCommitDetail(
      widget.repoPath,
      widget.commit.fullHash,
    );
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loading = false;
      _error = detail == null
          ? ref.read(gitControllerProvider).errorMessage
          : null;
    });
  }

  Future<void> _openFileDiff(GitCommitFileStat file) async {
    final diff = await _controller.loadCommitDiff(
      repoPath: widget.repoPath,
      oid: widget.commit.fullHash,
      filePath: file.path,
    );
    if (!mounted) return;
    if (diff == null || diff.files.isEmpty) {
      GitHelpers.showMessage(context, 'No textual diff for ${file.path}');
      return;
    }
    await DiffViewerModal.showDiffFile(
      context: context,
      diffFile: diff.files.first,
      title: '${widget.commit.id} · ${file.path}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final info = _detail?.info ?? widget.commit;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
        child: Column(
          children: [
            AppSheetHeader(
              title: info.id,
              subtitle:
                  '${info.author} · ${GitHelpers.formatRelativeTime(info.timestampSecs.toInt())}',
              leading: Icon(
                Icons.commit_rounded,
                color: context.semantics.info,
                size: 20,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Copy full hash',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: info.fullHash));
                      GitHelpers.showMessage(context, 'Copied ${info.id}');
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    info.message.isEmpty ? '(no message)' : info.message,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (info.body.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      info.body,
                      style: monoStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (info.refs.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final r in info.refs)
                            AppStatusBadge(
                              r,
                              tone: r.contains('/')
                                  ? AppBadgeTone.info
                                  : AppBadgeTone.success,
                            ),
                        ],
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final name = await GitHelpers.showTextPromptDialog(
                            context,
                            title: 'Create Branch from ${info.id}',
                            label: 'Branch name',
                            confirmLabel: 'Create',
                            icon: Icons.call_split_rounded,
                          );
                          if (name == null || name.isEmpty || !context.mounted) {
                            return;
                          }
                          final ok = await _controller.createBranch(
                            widget.repoPath,
                            name,
                            targetRef: info.fullHash,
                            checkout: true,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            ok
                                ? 'Created branch $name'
                                : (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Failed to create branch'),
                            success: ok,
                          );
                        },
                        icon: const Icon(Icons.call_split_rounded, size: 16),
                        label: const Text('Branch'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final res = await GitHelpers.showNewTagDialog(
                            context,
                            targetLabel: info.id,
                          );
                          if (res == null || !context.mounted) return;
                          final settings = ref.read(settingsStoreProvider);
                          final ok = await _controller.createTag(
                            widget.repoPath,
                            name: res.name,
                            targetRef: info.fullHash,
                            message: res.message,
                            authorName: settings.gitAuthorName,
                            authorEmail: settings.gitAuthorEmail,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            ok
                                ? 'Created tag ${res.name}'
                                : (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Failed to create tag'),
                            success: ok,
                          );
                        },
                        icon: const Icon(Icons.local_offer_outlined, size: 16),
                        label: const Text('Tag'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final out = await _controller.cherryPickCommit(
                            widget.repoPath,
                            info.fullHash,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            out?.summary ??
                                (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Cherry-pick failed'),
                            success: out != null && out.succeeded,
                          );
                        },
                        icon: const Icon(Icons.merge_type_rounded, size: 16),
                        label: const Text('Cherry-pick'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final confirm = await GitHelpers.showConfirmDialog(
                            context,
                            title: 'Revert ${info.id}?',
                            message:
                                'Creates a new commit that undoes the changes introduced by ${info.id}.',
                            confirmLabel: 'Revert',
                          );
                          if (!confirm || !context.mounted) return;
                          final out = await _controller.revertCommit(
                            widget.repoPath,
                            info.fullHash,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            out?.summary ??
                                (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Revert failed'),
                            success: out != null && out.succeeded,
                          );
                        },
                        icon: const Icon(Icons.undo_rounded, size: 16),
                        label: const Text('Revert'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final mode = await GitHelpers.showResetModeDialog(
                            context,
                            info.id,
                          );
                          if (mode == null || !context.mounted) return;
                          if (mode == GitResetMode.hard) {
                            final confirm = await GitHelpers.showConfirmDialog(
                              context,
                              title: 'Hard reset to ${info.id}?',
                              message:
                                  'All uncommitted and staged changes will be permanently discarded.',
                              confirmLabel: 'Hard Reset',
                              destructive: true,
                            );
                            if (!confirm || !context.mounted) return;
                          }
                          final ok = await _controller.resetTo(
                            widget.repoPath,
                            info.fullHash,
                            mode,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            ok
                                ? 'Reset (${mode.name}) to ${info.id}'
                                : (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Reset failed'),
                            success: ok,
                          );
                          if (ok && context.mounted) Navigator.pop(context);
                        },
                        icon: const Icon(Icons.restart_alt_rounded, size: 16),
                        label: const Text('Reset'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final confirm = await GitHelpers.showConfirmDialog(
                            context,
                            title: 'Checkout detached ${info.id}?',
                            message: 'Moves HEAD directly to this commit.',
                            confirmLabel: 'Checkout',
                          );
                          if (!confirm || !context.mounted) return;
                          final ok = await _controller.checkoutDetached(
                            widget.repoPath,
                            info.fullHash,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            ok
                                ? 'Checked out detached ${info.id}'
                                : (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Checkout failed'),
                            success: ok,
                          );
                        },
                        icon: const Icon(Icons.alt_route_rounded, size: 16),
                        label: const Text('Detach'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_loading)
                    const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  else if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(color: colorScheme.error, fontSize: 12),
                    )
                  else if (_detail != null) ...[
                    Row(
                      children: [
                        AppSectionHeader(
                          'Changed Files (${_detail!.filesChanged})',
                          padding: EdgeInsets.zero,
                        ),
                        const Spacer(),
                        Text(
                          '+${_detail!.insertions}',
                          style: monoStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: context.semantics.added,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '−${_detail!.deletions}',
                          style: monoStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: context.semantics.deleted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AppGroupedCard(
                      children: [
                        for (final f in _detail!.files)
                          ListTile(
                            dense: true,
                            leading: AppStatusBadge(
                              GitHelpers.badgeFor(f.kind),
                              tone: switch (f.kind) {
                                GitChangeKind.added => AppBadgeTone.success,
                                GitChangeKind.deleted => AppBadgeTone.error,
                                GitChangeKind.modified => AppBadgeTone.warning,
                                _ => AppBadgeTone.info,
                              },
                            ),
                            title: Text(
                              f.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(fontSize: 12),
                            ),
                            subtitle: f.oldPath != null
                                ? Text(
                                    'from ${f.oldPath}',
                                    style: monoStyle(fontSize: 10.5),
                                  )
                                : null,
                            trailing: f.isBinary
                                ? const Text(
                                    'bin',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey,
                                    ),
                                  )
                                : Text(
                                    '+${f.added} −${f.removed}',
                                    style: monoStyle(
                                      fontSize: 11,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                            onTap: () => _openFileDiff(f),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
