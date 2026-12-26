import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../git/dialogs/git_clone_dialog.dart';
import '../controllers/github_controller.dart';
import '../dialogs/github_device_login_dialog.dart';
import '../models/github_repo.dart';
import '../services/github_device_flow.dart';

/// GitHub repository explorer and clone manager.
///
/// Supports both standalone navigation and [embedded] rendering inside [HubPage].
class GithubPage extends ConsumerStatefulWidget {
  final ValueChanged<String>? onProjectCloned;
  final bool embedded;

  const GithubPage({
    super.key,
    this.onProjectCloned,
    this.embedded = false,
  });

  @override
  ConsumerState<GithubPage> createState() => _GithubPageState();
}

class _GithubPageState extends ConsumerState<GithubPage> {
  GithubController get _controller =>
      ref.read(githubControllerProvider.notifier);
  final _searchController = TextEditingController();
  final _patController = TextEditingController();
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.searchPublicRepos('language:rust stars:>500');
      unawaited(_loadStoredToken());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _patController.dispose();
    super.dispose();
  }

  Future<void> _loadStoredToken() async {
    final stored = await _controller.loadStoredToken();
    if (!mounted || stored.isEmpty) return;
    if (_patController.text.isEmpty) _patController.text = stored;
    if (ref.read(githubControllerProvider).userProfile == null) {
      await _controller.connect(stored);
    }
  }

  Future<void> _signInWithDeviceFlow() async {
    final token = await GitHubDeviceLoginDialog.show(context);
    if (token == null || !mounted) return;
    _patController.text = token;
    await _controller.connect(token);
  }

  void _showAuthSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppSheetHeader(
                title: 'Connect GitHub',
                subtitle: 'Access private repositories and clone directly',
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (GitHubDeviceFlow.configuredClientId.isNotEmpty) ...[
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          unawaited(_signInWithDeviceFlow());
                        },
                        icon: const Icon(Icons.login_rounded, size: 17),
                        label: const Text('Sign in with GitHub'),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showTokenDialog();
                      },
                      icon: const Icon(Icons.key_outlined, size: 17),
                      label: const Text('Use Personal Access Token'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTokenDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Personal Access Token'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter a GitHub PAT with `repo` scope.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _patController,
                obscureText: _obscureToken,
                autocorrect: false,
                enableSuggestions: false,
                style: monoStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Token',
                  hintText: 'ghp_...',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureToken
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setDialogState(() => _obscureToken = !_obscureToken),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final token = _patController.text.trim();
                Navigator.pop(ctx);
                if (token.isNotEmpty) unawaited(_controller.connect(token));
              },
              child: const Text('Connect'),
            ),
          ],
        ),
      ),
    );
  }

  void _onCloneRepo(GithubRepo repo) {
    final pat = _patController.text.trim();
    GitCloneDialog.show(
      context: context,
      initialUrl: repo.cloneUrl,
      initialBranch: repo.defaultBranch,
      initialPat: pat.isNotEmpty ? pat : null,
      onCloned: (targetPath) {
        widget.onProjectCloned?.call(targetPath);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Successfully cloned ${repo.name}!')),
        );
      },
    );
  }

  Color _getLanguageColor(BuildContext context, String? lang) {
    final semantics = context.semantics;
    return switch (lang?.toLowerCase()) {
      'rust' => const Color(0xFFDEA584),
      'dart' => const Color(0xFF00B4AB),
      'c' || 'c++' || 'cpp' => const Color(0xFFF34B7D),
      'python' => const Color(0xFF3572A5),
      'javascript' || 'typescript' => semantics.warning,
      'shell' || 'bash' => semantics.success,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final state = ref.watch(githubControllerProvider);
    final profile = state.userProfile;
    final repos = state.filteredRepos;

    final body = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                if (profile != null) ...[
                  Builder(
                    builder: (_) {
                      final avatarUrl = (profile['avatar_url'] as String?) ?? '';
                      return CircleAvatar(
                        radius: 17,
                        backgroundColor: colorScheme.surfaceContainerHigh,
                        backgroundImage: avatarUrl.isNotEmpty
                            ? NetworkImage(avatarUrl)
                            : null,
                        child: avatarUrl.isEmpty
                            ? Icon(
                                Icons.person_outline_rounded,
                                size: 18,
                                color: colorScheme.onSurfaceVariant,
                              )
                            : null,
                      );
                    },
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile['name'] ?? profile['login'] ?? 'GitHub User',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '@${profile['login']}',
                          style: monoStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const AppStatusBadge(
                    'CONNECTED',
                    tone: AppBadgeTone.success,
                  ),
                ] else ...[
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: colorScheme.surfaceContainerHigh,
                    child: Icon(
                      Icons.person_outline_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Not connected',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Sign in for private repos',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                    ),
                    onPressed: _showAuthSheet,
                    child: const Text('Sign in', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          ),
        ),
        AppSearchFilterBar<String>(
          controller: _searchController,
          hintText: 'Search repositories…',
          onChanged: _controller.setSearchQuery,
          onSubmitted: _controller.searchPublicRepos,
          selectedChip: state.filter,
          onChipSelected: _controller.setFilter,
          chips: const [
            AppFilterChipItem(value: 'all', label: 'All'),
            AppFilterChipItem(value: 'public', label: 'Public'),
            AppFilterChipItem(value: 'private', label: 'Private'),
            AppFilterChipItem(value: 'forks', label: 'Forks'),
          ],
        ),
        Expanded(
          child: state.isLoading
              ? const Center(child: CircularProgressIndicator())
              : state.errorMessage != null
              ? AppEmptyState(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load repositories',
                  subtitle: state.errorMessage,
                )
              : repos.isEmpty
              ? const AppEmptyState(
                  icon: Icons.book_outlined,
                  title: 'No repositories found.',
                  subtitle: 'Try another search query or filter.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: repos.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildRepoCard(context, repos[index]),
                ),
        ),
      ],
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: AppBar(
        title: const Text('GitHub Hub'),
        actions: [
          IconButton(
            icon: const Icon(Icons.account_circle_outlined, size: 20),
            tooltip: 'Connect Token',
            onPressed: _showAuthSheet,
          ),
        ],
      ),
      body: body,
    );
  }

  Widget _buildRepoCard(BuildContext context, GithubRepo repo) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final langColor = _getLanguageColor(context, repo.language);

    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                repo.isPrivate
                    ? Icons.lock_outline_rounded
                    : Icons.book_outlined,
                size: 15,
                color: repo.isPrivate ? semantics.purple : colorScheme.primary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  repo.fullName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              FilledButton.tonal(
                onPressed: () => _onCloneRepo(repo),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
                child: const Text('Clone'),
              ),
            ],
          ),
          if (repo.description != null && repo.description!.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              repo.description!,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              if (repo.language != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: langColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  repo.language!,
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Icon(Icons.star_rounded, size: 13, color: semantics.warning),
              const SizedBox(width: 3),
              Text(
                '${repo.stars}',
                style: monoStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                Icons.call_split_rounded,
                size: 13,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 3),
              Text(
                '${repo.forks}',
                style: monoStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
