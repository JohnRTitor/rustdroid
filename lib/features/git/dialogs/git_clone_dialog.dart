import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/path_service.dart';
import '../../../core/theme/app_theme.dart';
import '../controllers/git_controller.dart';

/// Modal dialog for cloning remote Git repositories with branch and PAT support.
class GitCloneDialog extends ConsumerStatefulWidget {
  final ValueChanged<String>? onCloned;
  final String? initialUrl;
  final String? initialBranch;
  final String? initialPat;

  const GitCloneDialog({
    super.key,
    this.onCloned,
    this.initialUrl,
    this.initialBranch,
    this.initialPat,
  });

  static Future<void> show({
    required BuildContext context,
    ValueChanged<String>? onCloned,
    String? initialUrl,
    String? initialBranch,
    String? initialPat,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => GitCloneDialog(
        onCloned: onCloned,
        initialUrl: initialUrl,
        initialBranch: initialBranch,
        initialPat: initialPat,
      ),
    );
  }

  @override
  ConsumerState<GitCloneDialog> createState() => _GitCloneDialogState();
}

class _GitCloneDialogState extends ConsumerState<GitCloneDialog> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _nameController = TextEditingController();
  final _branchController = TextEditingController();
  final _usernameController = TextEditingController();
  final _patController = TextEditingController();

  bool _obscurePat = true;
  bool _isCloning = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final url = widget.initialUrl?.trim();
    if (url != null && url.isNotEmpty) {
      _urlController.text = url;
      final derived = _extractRepoName(url);
      if (derived.isNotEmpty) _nameController.text = derived;
    }
    final branch = widget.initialBranch?.trim();
    if (branch != null && branch.isNotEmpty) {
      _branchController.text = branch;
    }
    final pat = widget.initialPat?.trim();
    if (pat != null && pat.isNotEmpty) {
      _patController.text = pat;
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _nameController.dispose();
    _branchController.dispose();
    _usernameController.dispose();
    _patController.dispose();
    super.dispose();
  }

  void _onUrlChanged(String url) {
    if (_nameController.text.isEmpty ||
        _nameController.text == _extractRepoName(_urlController.text)) {
      final name = _extractRepoName(url);
      if (name.isNotEmpty) {
        _nameController.text = name;
      }
    }
  }

  String _extractRepoName(String url) {
    var trimmed = url.trim();
    if (trimmed.endsWith('.git')) {
      trimmed = trimmed.substring(0, trimmed.length - 4);
    }
    final segments = trimmed.split('/');
    return segments.isNotEmpty ? segments.last : '';
  }

  Future<void> _startClone() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isCloning = true;
      _error = null;
    });

    try {
      final projectsDir = await PathService.getProjectsRoot();
      final targetPath = '$projectsDir/${_nameController.text.trim()}';

      final success = await ref
          .read(gitControllerProvider.notifier)
          .cloneRepo(
            url: _urlController.text.trim(),
            targetPath: targetPath,
            branch: _branchController.text.trim().isNotEmpty
                ? _branchController.text.trim()
                : null,
            username: _usernameController.text.trim().isNotEmpty
                ? _usernameController.text.trim()
                : null,
            pat: _patController.text.trim().isNotEmpty
                ? _patController.text.trim()
                : null,
          );

      if (success) {
        if (mounted) {
          Navigator.pop(context);
          widget.onCloned?.call(targetPath);
        }
      } else {
        setState(() {
          _error =
              ref.read(gitControllerProvider).errorMessage ??
              'Clone operation failed.';
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Error during clone: $e';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isCloning = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantics = context.semantics;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.alt_route, color: semantics.purple),
          const SizedBox(width: 10),
          const Text('Clone Git Repository'),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Container(
                  padding: const EdgeInsets.all(8),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: semantics.error,
                      fontSize: 12,
                    ),
                  ),
                ),

              // Repository URL
              TextFormField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: 'Repository URL *',
                  hintText: 'https://github.com/user/repo.git',
                  prefixIcon: Icon(Icons.link),
                ),
                onChanged: _onUrlChanged,
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Repository URL is required';
                  }
                  if (!val.startsWith('http://') &&
                      !val.startsWith('https://') &&
                      !val.startsWith('git@')) {
                    return 'Must be a valid Git URL (https:// or git@)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Project Name
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Local Project Name *',
                  hintText: 'my_rust_repo',
                  prefixIcon: Icon(Icons.folder_outlined),
                ),
                validator: (val) {
                  final trimmed = val?.trim() ?? '';
                  if (trimmed.isEmpty) {
                    return 'Project name is required';
                  }
                  if (trimmed == '.' ||
                      trimmed == '..' ||
                      trimmed.startsWith('-') ||
                      trimmed.contains('/') ||
                      trimmed.contains(r'\') ||
                      !RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$').hasMatch(trimmed)) {
                    return 'Use a valid folder name (no slashes, .., or leading -)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // Target Branch
              TextFormField(
                controller: _branchController,
                decoration: const InputDecoration(
                  labelText: 'Branch (optional)',
                  hintText: 'main',
                  prefixIcon: Icon(Icons.fork_right),
                ),
              ),
              const SizedBox(height: 12),

              // Authentication Accordion Header
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_outline, size: 20),
                title: Text(
                  'Authentication (Private Repos)',
                  style: theme.textTheme.bodyMedium,
                ),
                children: [
                  TextFormField(
                    controller: _usernameController,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      hintText: 'git or GitHub username',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _patController,
                    obscureText: _obscurePat,
                    decoration: InputDecoration(
                      labelText: 'Personal Access Token (PAT)',
                      hintText: 'ghp_...',
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePat ? Icons.visibility_off : Icons.visibility,
                          size: 18,
                        ),
                        onPressed: () =>
                            setState(() => _obscurePat = !_obscurePat),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),

              if (_isCloning) ...[
                const SizedBox(height: 16),
                const Center(
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 8),
                      Text(
                        'Cloning repository...',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isCloning ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _isCloning ? null : _startClone,
          icon: const Icon(Icons.download_rounded, size: 18),
          label: const Text('Clone'),
        ),
      ],
    );
  }
}
