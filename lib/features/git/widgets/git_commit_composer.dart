import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../controllers/git_controller.dart';

/// Commit composer supporting summary + expandable body, amend mode, and smart staged-only commit.
class GitCommitComposer extends ConsumerStatefulWidget {
  const GitCommitComposer({super.key, required this.repoPath});

  final String repoPath;

  @override
  ConsumerState<GitCommitComposer> createState() => _GitCommitComposerState();
}

class _GitCommitComposerState extends ConsumerState<GitCommitComposer> {
  final _summaryController = TextEditingController();
  final _bodyController = TextEditingController();
  bool _showBody = false;
  bool _amend = false;
  String? _statusMessage;
  bool _statusIsError = false;

  @override
  void dispose() {
    _summaryController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  void _toggleAmend(bool value) {
    setState(() {
      _amend = value;
      _statusMessage = null;
    });
    if (value) {
      final history = ref.read(gitControllerProvider).history;
      if (history.isNotEmpty && _summaryController.text.trim().isEmpty) {
        final head = history.first;
        _summaryController.text = head.message;
        if (head.body.isNotEmpty) {
          _bodyController.text = head.body;
          _showBody = true;
        }
      }
    }
  }

  Future<void> _submit({required bool stageAll}) async {
    final summary = _summaryController.text.trim();
    if (summary.isEmpty) {
      setState(() {
        _statusMessage = 'Enter a commit message first.';
        _statusIsError = true;
      });
      return;
    }
    final body = _bodyController.text.trim();
    final fullMessage = body.isEmpty ? summary : '$summary\n\n$body';
    final settings = ref.read(settingsStoreProvider);
    final hash = await ref
        .read(gitControllerProvider.notifier)
        .commit(
          repoPath: widget.repoPath,
          message: fullMessage,
          stageAll: stageAll,
          amend: _amend,
          authorName: settings.gitAuthorName,
          authorEmail: settings.gitAuthorEmail,
        );

    if (!mounted) return;
    if (hash != null) {
      final short = hash.length >= 7 ? hash.substring(0, 7) : hash;
      setState(() {
        _statusMessage = _amend ? 'Amended HEAD ($short)' : 'Committed $short';
        _statusIsError = false;
        _amend = false;
        _summaryController.clear();
        _bodyController.clear();
        _showBody = false;
      });
    } else {
      setState(() {
        _statusMessage =
            ref.read(gitControllerProvider).errorMessage ?? 'Commit failed.';
        _statusIsError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final state = ref.watch(gitControllerProvider);
    final status = state.status;
    final stagedCount = status?.staged.length ?? 0;
    final hasAnyChanges = state.totalChanges > 0;
    final hasHead = status != null && !status.isUnborn;
    final busy = state.isOperating || state.isSyncing;

    final bool willStageAll = !_amend && stagedCount == 0 && hasAnyChanges;
    final String primaryLabel = _amend
        ? (stagedCount > 0 ? 'Amend ($stagedCount)' : 'Amend Commit')
        : (stagedCount > 0
              ? 'Commit ($stagedCount)'
              : (hasAnyChanges ? 'Stage All & Commit' : 'Commit'));
    final bool canCommit =
        !busy && (stagedCount > 0 || willStageAll || (_amend && hasHead));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('git-commit-summary'),
            controller: _summaryController,
            textInputAction: _showBody
                ? TextInputAction.next
                : TextInputAction.done,
            decoration: const InputDecoration(
              hintText: 'Commit summary...',
              isDense: true,
            ),
          ),
          if (_showBody) ...[
            const SizedBox(height: 8),
            TextField(
              key: const Key('git-commit-body'),
              controller: _bodyController,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Extended description (optional)...',
                isDense: true,
              ),
            ),
          ],
          if (_statusMessage != null) ...[
            const SizedBox(height: 6),
            Text(
              _statusMessage!,
              style: monoStyle(
                fontSize: 11,
                color: _statusIsError
                    ? context.semantics.error
                    : context.semantics.success,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FilterChip(
                    label: const Text(
                      'Amend',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    selected: _amend,
                    visualDensity: VisualDensity.compact,
                    onSelected: hasHead && !busy ? _toggleAmend : null,
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: _showBody ? 'Hide description' : 'Add description',
                    icon: Icon(
                      _showBody
                          ? Icons.notes_rounded
                          : Icons.add_comment_outlined,
                      size: 18,
                    ),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () => setState(() => _showBody = !_showBody),
                  ),
                ],
              ),
              FilledButton.icon(
                key: const Key('git-commit-button'),
                onPressed: canCommit
                    ? () => _submit(stageAll: willStageAll)
                    : null,
                icon: busy
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded, size: 16),
                label: Text(primaryLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
