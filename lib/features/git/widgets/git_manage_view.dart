import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../editor/widgets/preview/diff_viewer_modal.dart';
import '../controllers/git_controller.dart';
import 'git_helpers.dart';

/// Manage tab hosting Remotes, Stashes, and Tags.
class GitManageView extends ConsumerWidget {
  const GitManageView({super.key, required this.repoPath});

  final String repoPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(gitControllerProvider);
    final controller = ref.read(gitControllerProvider.notifier);
    final busy = state.isOperating || state.isSyncing;

    return Column(
      children: [
        if (state.isLoadingManage) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
            children: [
              // --- Remotes ---
              AppSectionHeader(
                'Remotes (${state.remotes.length})',
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state.remotes.isNotEmpty)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => GitHelpers.runFetch(
                                context,
                                repoPath: repoPath,
                                prune: true,
                              ),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Fetch All'),
                      ),
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              final res =
                                  await GitHelpers.showRemoteEditorDialog(
                                    context,
                                  );
                              if (res == null || !context.mounted) return;
                              final ok = await controller.addRemote(
                                repoPath,
                                res.name,
                                res.fetchUrl,
                              );
                              if (!context.mounted) return;
                              GitHelpers.showMessage(
                                context,
                                ok
                                    ? 'Added remote ${res.name}'
                                    : (ref
                                              .read(gitControllerProvider)
                                              .errorMessage ??
                                          'Failed to add remote'),
                                success: ok,
                              );
                            },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 16),
                      label: const Text('Add'),
                    ),
                  ],
                ),
              ),
              if (state.remotes.isEmpty)
                const AppGroupedCard(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'No remotes configured.',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  ],
                )
              else
                AppGroupedCard(
                  children: [
                    for (final r in state.remotes)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.cloud_outlined,
                          size: 18,
                          color: context.semantics.info,
                        ),
                        title: Text(
                          r.name,
                          style: monoStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          r.fetchUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(fontSize: 11),
                        ),
                        trailing: PopupMenuButton<String>(
                          enabled: !busy,
                          onSelected: (value) async {
                            switch (value) {
                              case 'fetch':
                                await GitHelpers.runFetch(
                                  context,
                                  repoPath: repoPath,
                                  remote: r.name,
                                );
                              case 'fetch_prune':
                                await GitHelpers.runFetch(
                                  context,
                                  repoPath: repoPath,
                                  remote: r.name,
                                  prune: true,
                                );
                              case 'edit':
                                final res =
                                    await GitHelpers.showRemoteEditorDialog(
                                      context,
                                      existing: r,
                                    );
                                if (res == null || !context.mounted) return;
                                final ok = await controller.updateRemote(
                                  repoPath,
                                  r.name,
                                  res.fetchUrl,
                                  pushUrl: res.pushUrl,
                                );
                                if (!context.mounted) return;
                                GitHelpers.showMessage(
                                  context,
                                  ok
                                      ? 'Updated remote ${r.name}'
                                      : (ref
                                                .read(gitControllerProvider)
                                                .errorMessage ??
                                            'Failed to update remote'),
                                  success: ok,
                                );
                              case 'delete':
                                final confirm =
                                    await GitHelpers.showConfirmDialog(
                                      context,
                                      title: 'Delete remote "${r.name}"?',
                                      message:
                                          'This removes the remote configuration locally.',
                                      confirmLabel: 'Delete',
                                      destructive: true,
                                    );
                                if (!confirm || !context.mounted) return;
                                await controller.deleteRemote(repoPath, r.name);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'fetch',
                              child: Text('Fetch'),
                            ),
                            const PopupMenuItem(
                              value: 'fetch_prune',
                              child: Text('Fetch (prune)'),
                            ),
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit URLs'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

              // --- Stashes ---
              AppSectionHeader(
                'Stashes (${state.stashes.length})',
                trailing: TextButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final res = await GitHelpers.showSaveStashDialog(
                            context,
                          );
                          if (res == null || !context.mounted) return;
                          final settings = ref.read(settingsStoreProvider);
                          final ok = await controller.saveStash(
                            repoPath,
                            message: res.message,
                            includeUntracked: res.includeUntracked,
                            keepIndex: res.keepIndex,
                            authorName: settings.gitAuthorName,
                            authorEmail: settings.gitAuthorEmail,
                          );
                          if (!context.mounted) return;
                          GitHelpers.showMessage(
                            context,
                            ok
                                ? 'Saved stash'
                                : (ref
                                          .read(gitControllerProvider)
                                          .errorMessage ??
                                      'Failed to save stash'),
                            success: ok,
                          );
                        },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.inventory_2_outlined, size: 16),
                  label: const Text('Save Stash'),
                ),
              ),
              if (state.stashes.isEmpty)
                const AppGroupedCard(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'No stashes saved.',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  ],
                )
              else
                AppGroupedCard(
                  children: [
                    for (final s in state.stashes)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.layers_outlined,
                          size: 18,
                          color: context.semantics.purple,
                        ),
                        title: Text(
                          'stash@{${s.index}} · ${s.message}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: monoStyle(fontSize: 12),
                        ),
                        subtitle: s.timestampSecs != null
                            ? Text(
                                '${s.oid} · ${GitHelpers.formatRelativeTime(s.timestampSecs!.toInt())}',
                                style: const TextStyle(fontSize: 11),
                              )
                            : Text(s.oid, style: const TextStyle(fontSize: 11)),
                        onTap: () => _openStashDiff(
                          context,
                          controller,
                          s.index.toInt(),
                        ),
                        trailing: PopupMenuButton<String>(
                          enabled: !busy,
                          onSelected: (value) async {
                            final idx = s.index.toInt();
                            switch (value) {
                              case 'diff':
                                await _openStashDiff(context, controller, idx);
                              case 'apply':
                                final ok = await controller.applyStash(
                                  repoPath,
                                  idx,
                                );
                                if (!context.mounted) return;
                                GitHelpers.showMessage(
                                  context,
                                  ok
                                      ? 'Applied stash@{$idx}'
                                      : (ref
                                                .read(gitControllerProvider)
                                                .errorMessage ??
                                            'Apply failed'),
                                  success: ok,
                                );
                              case 'pop':
                                final ok = await controller.popStash(
                                  repoPath,
                                  idx,
                                );
                                if (!context.mounted) return;
                                GitHelpers.showMessage(
                                  context,
                                  ok
                                      ? 'Popped stash@{$idx}'
                                      : (ref
                                                .read(gitControllerProvider)
                                                .errorMessage ??
                                            'Pop failed'),
                                  success: ok,
                                );
                              case 'drop':
                                final confirm =
                                    await GitHelpers.showConfirmDialog(
                                      context,
                                      title: 'Drop stash@{$idx}?',
                                      message:
                                          'This permanently deletes this stash entry.',
                                      confirmLabel: 'Drop',
                                      destructive: true,
                                    );
                                if (!confirm || !context.mounted) return;
                                await controller.dropStash(repoPath, idx);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'diff',
                              child: Text('View diff'),
                            ),
                            const PopupMenuItem(
                              value: 'apply',
                              child: Text('Apply'),
                            ),
                            const PopupMenuItem(
                              value: 'pop',
                              child: Text('Pop'),
                            ),
                            PopupMenuItem(
                              value: 'drop',
                              child: Text(
                                'Drop',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),

              // --- Tags ---
              AppSectionHeader(
                'Tags (${state.tags.length})',
                trailing: TextButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final res = await GitHelpers.showNewTagDialog(
                            context,
                          );
                          if (res == null || !context.mounted) return;
                          final settings = ref.read(settingsStoreProvider);
                          final ok = await controller.createTag(
                            repoPath,
                            name: res.name,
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
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.local_offer_outlined, size: 16),
                  label: const Text('New Tag'),
                ),
              ),
              if (state.tags.isEmpty)
                const AppGroupedCard(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(
                        'No tags yet.',
                        style: TextStyle(fontSize: 12.5, color: Colors.grey),
                      ),
                    ),
                  ],
                )
              else
                AppGroupedCard(
                  children: [
                    for (final t in state.tags)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.local_offer_outlined,
                          size: 18,
                          color: context.semantics.pin,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                t.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (t.isAnnotated) ...[
                              const SizedBox(width: 6),
                              const AppStatusBadge(
                                'annotated',
                                tone: AppBadgeTone.purple,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Text(
                          t.message?.isNotEmpty == true
                              ? '${t.targetId} · ${t.message}'
                              : t.targetId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: PopupMenuButton<String>(
                          enabled: !busy,
                          onSelected: (value) async {
                            switch (value) {
                              case 'push':
                                final token = await GitHelpers.requestToken(
                                  context,
                                );
                                if (token == null || !context.mounted) return;
                                final summary = await controller.pushTag(
                                  repoPath,
                                  tagName: t.name,
                                  pat: token,
                                );
                                if (!context.mounted) return;
                                GitHelpers.showMessage(
                                  context,
                                  summary ??
                                      (ref
                                                .read(gitControllerProvider)
                                                .errorMessage ??
                                            'Push tag failed'),
                                  success: summary != null,
                                );
                              case 'delete':
                                final confirm =
                                    await GitHelpers.showConfirmDialog(
                                      context,
                                      title: 'Delete tag "${t.name}"?',
                                      message:
                                          'Deletes this tag from the local repository.',
                                      confirmLabel: 'Delete',
                                      destructive: true,
                                    );
                                if (!confirm || !context.mounted) return;
                                await controller.deleteTag(repoPath, t.name);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'push',
                              child: Text('Push tag'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete tag',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openStashDiff(
    BuildContext context,
    GitController controller,
    int index,
  ) async {
    final diff = await controller.loadStashDiff(
      repoPath: repoPath,
      index: index,
    );
    if (!context.mounted) return;
    if (diff == null || diff.files.isEmpty) {
      GitHelpers.showMessage(context, 'No diff available for stash@{$index}');
      return;
    }
    await DiffViewerModal.showDiffFile(
      context: context,
      diffFile: diff.files.first,
      title: 'stash@{$index} · ${diff.files.first.path}',
    );
  }
}
