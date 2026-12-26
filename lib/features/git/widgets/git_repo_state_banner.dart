import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/git.dart';
import '../controllers/git_controller.dart';
import 'git_helpers.dart';

/// Banner shown whenever a multi-step Git operation (merge, rebase, cherry-pick, revert) is active.
class GitRepoStateBanner extends ConsumerWidget {
  const GitRepoStateBanner({super.key, required this.repoPath});

  final String repoPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(gitControllerProvider);
    final status = state.status;
    if (status == null || status.repoState == GitRepoState.clean) {
      return const SizedBox.shrink();
    }

    final semantics = context.semantics;
    final conflictCount = status.conflicted.length;
    final controller = ref.read(gitControllerProvider.notifier);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: semantics.warning.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantics.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                size: 18,
                color: semantics.warning,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conflictCount > 0
                      ? '${GitHelpers.repoStateLabel(status.repoState)} — $conflictCount conflict(s)'
                      : GitHelpers.repoStateLabel(status.repoState),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilledButton.tonalIcon(
                onPressed: state.isOperating || conflictCount > 0
                    ? null
                    : () async {
                        final msg = await controller.continueOperation(
                          repoPath,
                        );
                        if (!context.mounted) return;
                        GitHelpers.showMessage(
                          context,
                          msg ??
                              (ref.read(gitControllerProvider).errorMessage ??
                                  'Could not continue operation.'),
                          success: msg != null,
                        );
                      },
                icon: const Icon(Icons.play_arrow_rounded, size: 16),
                label: const Text('Continue'),
              ),
              OutlinedButton.icon(
                onPressed: state.isOperating
                    ? null
                    : () async {
                        final confirmed = await GitHelpers.showConfirmDialog(
                          context,
                          title: 'Abort operation?',
                          message:
                              'This aborts the active ${GitHelpers.repoStateLabel(status.repoState).toLowerCase()} and restores the previous state.',
                          confirmLabel: 'Abort',
                          destructive: true,
                        );
                        if (!confirmed || !context.mounted) return;
                        final msg = await controller.abortOperation(repoPath);
                        if (!context.mounted) return;
                        GitHelpers.showMessage(
                          context,
                          msg ??
                              (ref.read(gitControllerProvider).errorMessage ??
                                  'Could not abort operation.'),
                          success: msg != null,
                        );
                      },
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Abort'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
