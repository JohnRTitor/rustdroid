import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../github/dialogs/github_device_login_dialog.dart';
import '../../github/services/github_device_flow.dart';
import '../controllers/settings_providers.dart';

/// Focused settings screen for Git author identity and GitHub authentication.
///
/// Owns its text controllers and focus nodes locally and reads/writes through
/// [gitIdentityProvider] and [githubTokenProvider].
class GitSettingsPage extends ConsumerStatefulWidget {
  const GitSettingsPage({super.key});

  @override
  ConsumerState<GitSettingsPage> createState() => _GitSettingsPageState();
}

class _GitSettingsPageState extends ConsumerState<GitSettingsPage> {
  late final TextEditingController _authorNameController;
  late final TextEditingController _authorEmailController;
  late final TextEditingController _patController;

  final FocusNode _authorNameFocus = FocusNode();
  final FocusNode _authorEmailFocus = FocusNode();
  final FocusNode _patFocus = FocusNode();

  bool _obscurePat = true;
  bool _showManualPat = false;

  @override
  void initState() {
    super.initState();
    final identity = ref.read(gitIdentityProvider);
    _authorNameController = TextEditingController(text: identity.authorName);
    _authorEmailController = TextEditingController(text: identity.authorEmail);
    final loadedToken = ref.read(githubTokenProvider).value;
    _patController = TextEditingController(text: loadedToken ?? '');

    _authorNameFocus.addListener(_onAuthorNameFocusChanged);
    _authorEmailFocus.addListener(_onAuthorEmailFocusChanged);
    _patFocus.addListener(_onPatFocusChanged);
  }

  @override
  void dispose() {
    _authorNameFocus.removeListener(_onAuthorNameFocusChanged);
    _authorEmailFocus.removeListener(_onAuthorEmailFocusChanged);
    _patFocus.removeListener(_onPatFocusChanged);
    _authorNameFocus.dispose();
    _authorEmailFocus.dispose();
    _patFocus.dispose();
    _authorNameController.dispose();
    _authorEmailController.dispose();
    _patController.dispose();
    super.dispose();
  }

  void _onAuthorNameFocusChanged() {
    if (!_authorNameFocus.hasFocus && mounted) {
      ref
          .read(gitIdentityProvider.notifier)
          .setAuthorName(_authorNameController.text);
    }
  }

  void _onAuthorEmailFocusChanged() {
    if (!_authorEmailFocus.hasFocus && mounted) {
      ref
          .read(gitIdentityProvider.notifier)
          .setAuthorEmail(_authorEmailController.text);
    }
  }

  void _onPatFocusChanged() {
    if (!_patFocus.hasFocus && mounted) {
      ref.read(githubTokenProvider.notifier).saveSubmitted(_patController.text);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _signInWithGithub() async {
    final token = await GitHubDeviceLoginDialog.show(context);
    if (token == null || !mounted) return;
    _patController.text = token;
    await ref.read(githubTokenProvider.notifier).setToken(token);
    try {
      final user = await GitHubDeviceFlow().fetchUser(token);
      if (!mounted) return;
      _showMessage('Signed in as @${user.login}.');
    } catch (_) {
      if (mounted) _showMessage('The GitHub token was stored.');
    }
  }

  void _clearPat() {
    _patController.clear();
    ref.read(githubTokenProvider.notifier).clear();
    _showMessage('The stored GitHub token was removed.');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokenAsync = ref.watch(githubTokenProvider);

    ref.listen<AsyncValue<String?>>(githubTokenProvider, (prev, next) {
      final token = next.value;
      if (!_patFocus.hasFocus &&
          next.hasValue &&
          _patController.text != (token ?? '')) {
        _patController.text = token ?? '';
      }
    });

    final hasToken =
        (tokenAsync.value?.trim().isNotEmpty ?? false) ||
        _patController.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Git & GitHub')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const AppSectionHeader(
            'Commit Identity',
            padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
          ),
          AppGroupedCard(
            padding: const EdgeInsets.all(14),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _authorNameController,
                    focusNode: _authorNameFocus,
                    textInputAction: TextInputAction.next,
                    onChanged: (v) =>
                        ref.read(gitIdentityProvider.notifier).setAuthorName(v),
                    onSubmitted: (v) =>
                        ref.read(gitIdentityProvider.notifier).setAuthorName(v),
                    decoration: const InputDecoration(
                      labelText: 'Author name',
                      prefixIcon: Icon(Icons.person_outline, size: 18),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _authorEmailController,
                    focusNode: _authorEmailFocus,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    onChanged: (v) => ref
                        .read(gitIdentityProvider.notifier)
                        .setAuthorEmail(v),
                    onSubmitted: (v) => ref
                        .read(gitIdentityProvider.notifier)
                        .setAuthorEmail(v),
                    decoration: const InputDecoration(
                      labelText: 'Author email',
                      prefixIcon: Icon(Icons.email_outlined, size: 18),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const AppSectionHeader('GitHub Account'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasToken) ...[
                      Row(
                        children: [
                          const AppStatusBadge(
                            'TOKEN SAVED',
                            tone: AppBadgeTone.success,
                            icon: Icons.verified_user_outlined,
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: _clearPat,
                            child: Text(
                              'Remove',
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton.icon(
                      onPressed: _signInWithGithub,
                      icon: const Icon(Icons.login_rounded, size: 17),
                      label: Text(
                        hasToken
                            ? 'Re-authenticate with GitHub'
                            : 'Sign in with GitHub',
                      ),
                    ),
                  ],
                ),
              ),
              InkWell(
                onTap: () => setState(() => _showManualPat = !_showManualPat),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Use personal access token',
                          style: TextStyle(
                            fontSize: 13,
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Icon(
                        _showManualPat
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_showManualPat)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: TextField(
                    controller: _patController,
                    focusNode: _patFocus,
                    obscureText: _obscurePat,
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.done,
                    style: monoStyle(fontSize: 12.5),
                    onSubmitted: (v) {
                      ref.read(githubTokenProvider.notifier).saveSubmitted(v);
                      setState(() {});
                    },
                    decoration: InputDecoration(
                      labelText: 'Personal Access Token',
                      hintText: 'ghp_...',
                      helperText: 'Stored encrypted in Android Keystore.',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePat
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 18,
                        ),
                        tooltip: _obscurePat ? 'Show token' : 'Hide token',
                        onPressed: () =>
                            setState(() => _obscurePat = !_obscurePat),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
