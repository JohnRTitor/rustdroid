import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/secret_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/git.dart';
import '../controllers/git_controller.dart';

/// Shared helper utilities and compact dialogs for the Git feature.
class GitHelpers {
  const GitHelpers._();

  /// Short letter badge for a [GitChangeKind].
  static String badgeFor(GitChangeKind kind) => switch (kind) {
    GitChangeKind.added => 'A',
    GitChangeKind.modified => 'M',
    GitChangeKind.deleted => 'D',
    GitChangeKind.renamed => 'R',
    GitChangeKind.copied => 'C',
    GitChangeKind.typechange => 'T',
    GitChangeKind.untracked => 'U',
    GitChangeKind.conflicted => '!',
  };

  /// Semantic color for a [GitChangeKind].
  static Color colorFor(BuildContext context, GitChangeKind kind) {
    final s = context.semantics;
    return switch (kind) {
      GitChangeKind.added => s.added,
      GitChangeKind.modified => s.modified,
      GitChangeKind.deleted => s.deleted,
      GitChangeKind.renamed || GitChangeKind.copied => s.info,
      GitChangeKind.typechange => s.purple,
      GitChangeKind.untracked => s.info,
      GitChangeKind.conflicted => s.error,
    };
  }

  /// Human-readable label for a [GitPullMode].
  static String pullModeLabel(GitPullMode mode) => switch (mode) {
    GitPullMode.fastForwardOnly => 'Fast-forward only',
    GitPullMode.merge => 'Merge',
    GitPullMode.rebase => 'Rebase',
  };

  /// Human-readable label for an active [GitRepoState].
  static String repoStateLabel(GitRepoState state) => switch (state) {
    GitRepoState.clean => 'Clean',
    GitRepoState.merge => 'Merge in progress',
    GitRepoState.revert => 'Revert in progress',
    GitRepoState.cherryPick => 'Cherry-pick in progress',
    GitRepoState.bisect => 'Bisect in progress',
    GitRepoState.rebase ||
    GitRepoState.rebaseInteractive ||
    GitRepoState.rebaseMerge => 'Rebase in progress',
    GitRepoState.applyMailbox => 'Patch apply in progress',
    GitRepoState.other => 'Operation in progress',
  };

  /// Relative timestamp formatter (e.g. `2h ago`, `3d ago`).
  static String formatRelativeTime(int timestampSecs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampSecs * 1000);
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative || diff.inSeconds < 45) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    if (diff.inDays < 365) return '${diff.inDays ~/ 30}mo ago';
    return '${diff.inDays ~/ 365}y ago';
  }

  /// Maps a remote branch to a local branch that tracks it, or returns its own name.
  static String? localBranchName(List<GitBranch> branches, GitBranch branch) {
    if (!branch.isRemote) return branch.name;
    for (final GitBranch local in branches) {
      if (!local.isRemote && local.upstream == branch.name) return local.name;
    }
    return branch.name;
  }

  /// Shows a floating snackbar with optional error styling.
  static void showMessage(
    BuildContext context,
    String message, {
    bool success = true,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: success ? null : Theme.of(context).colorScheme.error,
        ),
      );
  }

  /// Returns the Keystore-backed GitHub PAT, or prompts the user if none is stored.
  /// Returns `null` if the user cancelled the dialog.
  static Future<String?> requestToken(BuildContext context) async {
    final String stored = (await SecretStore.shared.githubToken()).trim();
    if (stored.isNotEmpty) return stored;
    if (!context.mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => const _TokenDialog(),
    );
  }

  /// Runs a push or pull operation with PAT lookup and snackbar feedback.
  static Future<String?> runRemoteSync(
    BuildContext context, {
    required String repoPath,
    required bool isPush,
    String? remote,
    String? branch,
    GitPullMode? pullMode,
    bool setUpstream = false,
    bool forceWithLease = false,
    bool pushTags = false,
    ValueChanged<bool>? onBusyChanged,
  }) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final controller = container.read(gitControllerProvider.notifier);
    final token = await requestToken(context);
    if (token == null) return null;

    onBusyChanged?.call(true);
    try {
      if (isPush) {
        final summary = await controller.push(
          repoPath,
          remote: remote,
          branch: branch,
          setUpstream: setUpstream,
          forceWithLease: forceWithLease,
          pushTags: pushTags,
          pat: token,
        );
        if (!context.mounted) return summary;
        showMessage(
          context,
          summary != null
              ? 'Push complete: $summary'
              : (container.read(gitControllerProvider).errorMessage ??
                    'Push failed.'),
          success: summary != null,
        );
        return summary;
      } else {
        final outcome = await controller.pull(
          repoPath,
          remote: remote,
          branch: branch,
          mode: pullMode,
          pat: token,
        );
        if (!context.mounted) return outcome?.summary;
        final ok = outcome != null && outcome.succeeded;
        showMessage(
          context,
          outcome != null
              ? outcome.summary
              : (container.read(gitControllerProvider).errorMessage ??
                    'Pull failed.'),
          success: ok,
        );
        return outcome?.summary;
      }
    } finally {
      onBusyChanged?.call(false);
    }
  }

  /// Fetches from one remote (or all remotes when `remote` is null).
  static Future<String?> runFetch(
    BuildContext context, {
    required String repoPath,
    String? remote,
    bool prune = false,
  }) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final controller = container.read(gitControllerProvider.notifier);
    final token = await requestToken(context);
    if (token == null) return null;

    final summary = await controller.fetch(
      repoPath,
      remote: remote,
      prune: prune,
      pat: token,
    );
    if (!context.mounted) return summary;
    showMessage(
      context,
      summary ??
          (container.read(gitControllerProvider).errorMessage ??
              'Fetch failed.'),
      success: summary != null,
    );
    return summary;
  }

  static Future<String?> showTextPromptDialog(
    BuildContext context, {
    required String title,
    required String label,
    String? hint,
    String initialValue = '',
    String confirmLabel = 'Confirm',
    Key? fieldKey,
    IconData icon = Icons.edit_outlined,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => _TextPromptDialog(
        title: title,
        label: label,
        hint: hint,
        initialValue: initialValue,
        confirmLabel: confirmLabel,
        fieldKey: fieldKey,
        icon: icon,
      ),
    );
  }

  static Future<bool> showConfirmDialog(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'Confirm',
    bool destructive = false,
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    foregroundColor: Theme.of(ctx).colorScheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return res == true;
  }

  static Future<({String message, bool includeUntracked, bool keepIndex})?>
  showSaveStashDialog(BuildContext context) {
    return showDialog<({String message, bool includeUntracked, bool keepIndex})>(
      context: context,
      builder: (_) => const _SaveStashDialog(),
    );
  }

  static Future<({String name, String message})?> showNewTagDialog(
    BuildContext context, {
    String? targetLabel,
  }) {
    return showDialog<({String name, String message})>(
      context: context,
      builder: (_) => _NewTagDialog(targetLabel: targetLabel),
    );
  }

  static Future<({String name, String fetchUrl, String pushUrl})?>
  showRemoteEditorDialog(BuildContext context, {GitRemote? existing}) {
    return showDialog<({String name, String fetchUrl, String pushUrl})>(
      context: context,
      builder: (_) => _RemoteEditorDialog(existing: existing),
    );
  }

  static Future<GitResetMode?> showResetModeDialog(
    BuildContext context,
    String shortHash,
  ) {
    return showDialog<GitResetMode>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Reset HEAD to $shortHash'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, GitResetMode.soft),
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Soft'),
              subtitle: Text('Keep all changes staged'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, GitResetMode.mixed),
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('Mixed'),
              subtitle: Text('Keep changes unstaged in working tree'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, GitResetMode.hard),
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Hard',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              subtitle: const Text('Discard all staged and unstaged changes'),
            ),
          ),
        ],
      ),
    );
  }
}

class _TokenDialog extends StatefulWidget {
  const _TokenDialog();

  @override
  State<_TokenDialog> createState() => _TokenDialogState();
}

class _TokenDialogState extends State<_TokenDialog> {
  final _tokenController = TextEditingController();
  bool _obscured = true;

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.key_rounded, color: context.semantics.purple),
          const SizedBox(width: 8),
          const Expanded(child: Text('Access Token Required')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'The remote needs a GitHub Personal Access Token. It is used for this operation only.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('git-pat-field'),
            controller: _tokenController,
            obscureText: _obscured,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Personal Access Token (PAT)',
              hintText: 'ghp_...',
              prefixIcon: const Icon(Icons.key_outlined),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscured ? Icons.visibility_off : Icons.visibility,
                  size: 18,
                ),
                onPressed: () => setState(() => _obscured = !_obscured),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _tokenController.text.trim()),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
    required this.icon,
    this.hint,
    this.initialValue = '',
    this.fieldKey,
  });

  final String title;
  final String label;
  final String? hint;
  final String initialValue;
  final String confirmLabel;
  final Key? fieldKey;
  final IconData icon;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(widget.icon, color: context.semantics.purple, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.title)),
        ],
      ),
      content: TextField(
        key: widget.fieldKey,
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: widget.hint,
        ),
        onSubmitted: (v) => Navigator.pop(context, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _SaveStashDialog extends StatefulWidget {
  const _SaveStashDialog();

  @override
  State<_SaveStashDialog> createState() => _SaveStashDialogState();
}

class _SaveStashDialogState extends State<_SaveStashDialog> {
  final _msgController = TextEditingController();
  bool _includeUntracked = true;
  bool _keepIndex = false;

  @override
  void dispose() {
    _msgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save Stash'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _msgController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Message (optional)',
              hintText: 'WIP: feature',
            ),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _includeUntracked,
            onChanged: (v) => setState(() => _includeUntracked = v ?? true),
            title: const Text('Include untracked files'),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: _keepIndex,
            onChanged: (v) => setState(() => _keepIndex = v ?? false),
            title: const Text('Keep staged changes'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            message: _msgController.text.trim(),
            includeUntracked: _includeUntracked,
            keepIndex: _keepIndex,
          )),
          child: const Text('Save Stash'),
        ),
      ],
    );
  }
}

class _NewTagDialog extends StatefulWidget {
  const _NewTagDialog({this.targetLabel});

  final String? targetLabel;

  @override
  State<_NewTagDialog> createState() => _NewTagDialogState();
}

class _NewTagDialogState extends State<_NewTagDialog> {
  final _nameController = TextEditingController();
  final _messageController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.targetLabel == null
            ? 'Create Tag'
            : 'Tag ${widget.targetLabel}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Tag name',
              hintText: 'v1.0.0',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _messageController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Message (optional — creates annotated tag)',
              hintText: 'Release notes...',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            if (name.isEmpty) return;
            Navigator.pop(context, (
              name: name,
              message: _messageController.text.trim(),
            ));
          },
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _RemoteEditorDialog extends StatefulWidget {
  const _RemoteEditorDialog({this.existing});

  final GitRemote? existing;

  @override
  State<_RemoteEditorDialog> createState() => _RemoteEditorDialogState();
}

class _RemoteEditorDialogState extends State<_RemoteEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _fetchController;
  late final TextEditingController _pushController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.existing?.name ?? '');
    _fetchController = TextEditingController(
      text: widget.existing?.fetchUrl ?? '',
    );
    _pushController = TextEditingController(
      text: widget.existing?.pushUrl ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _fetchController.dispose();
    _pushController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      title: Text(isEdit ? 'Edit Remote' : 'Add Remote'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            enabled: !isEdit,
            decoration: const InputDecoration(
              labelText: 'Remote name',
              hintText: 'origin',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _fetchController,
            decoration: const InputDecoration(
              labelText: 'Fetch URL',
              hintText: 'https://github.com/user/repo.git',
            ),
          ),
          if (isEdit) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _pushController,
              decoration: const InputDecoration(
                labelText: 'Push URL (optional)',
                hintText: 'Leave empty to match fetch URL',
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final name = _nameController.text.trim();
            final fetchUrl = _fetchController.text.trim();
            if (name.isEmpty || fetchUrl.isEmpty) return;
            Navigator.pop(context, (
              name: name,
              fetchUrl: fetchUrl,
              pushUrl: _pushController.text.trim(),
            ));
          },
          child: Text(isEdit ? 'Save' : 'Add'),
        ),
      ],
    );
  }
}
