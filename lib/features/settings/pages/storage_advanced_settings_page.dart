import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../app/providers.dart';
import '../../../core/services/path_service.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/runtime.dart' as runtime_api;
import '../../../src/rust/api/settings.dart' as settings_api;
import '../../editor/controllers/editor_controller.dart';
import '../../toolchain/models/toolchain_release.dart';
import '../../toolchain/services/toolchain_release_service.dart';
import '../controllers/settings_providers.dart';

/// Focused settings screen for cache, shared storage, and collapsed toolchain overrides.
class StorageAdvancedSettingsPage extends ConsumerStatefulWidget {
  const StorageAdvancedSettingsPage({super.key});

  @override
  ConsumerState<StorageAdvancedSettingsPage> createState() =>
      _StorageAdvancedSettingsPageState();
}

class _StorageAdvancedSettingsPageState
    extends ConsumerState<StorageAdvancedSettingsPage>
    with WidgetsBindingObserver {
  bool _overridesExpanded = false;
  bool _runtimePathsExpanded = false;
  String? _settingsFilePath;
  runtime_api.AppRuntimePaths? _runtimePaths;
  late final TextEditingController _repoController;
  final FocusNode _repoFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _repoController = TextEditingController(
      text: ref.read(toolchainOverridesProvider).repo,
    );
    _repoFocus.addListener(_onRepoFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(storageAccessProvider.notifier).refresh();
      _loadDiagnosticsInfo();
    });
  }

  void _loadDiagnosticsInfo() {
    try {
      setState(() {
        _settingsFilePath = settings_api.settingsFilePath();
        _runtimePaths = runtime_api.runtimePaths();
      });
    } catch (_) {
      // Native bridge may be unavailable in widget tests.
    }
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    _showMessage('$label copied to clipboard.');
  }

  Future<void> _exportSettingsToml() async {
    try {
      final settings = await settings_api.loadSettings();
      final toml = settings_api.settingsToToml(settings: settings);
      final projectsRoot = await PathService.getProjectsRoot();
      final exportsDir = Directory(
        p.join(Directory(projectsRoot).parent.path, 'exports'),
      );
      if (!await exportsDir.exists()) {
        await exportsDir.create(recursive: true);
      }
      final outFile = File(p.join(exportsDir.path, 'settings.toml'));
      await outFile.writeAsString(toml, flush: true);
      await Clipboard.setData(ClipboardData(text: toml));
      if (!mounted) return;
      _showMessage('Exported settings.toml to ${outFile.path} (and copied).');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not export settings: $error');
    }
  }

  Future<void> _importSettingsToml() async {
    String? initialToml;
    try {
      final projectsRoot = await PathService.getProjectsRoot();
      final exportFile = File(
        p.join(Directory(projectsRoot).parent.path, 'exports', 'settings.toml'),
      );
      if (await exportFile.exists()) {
        initialToml = await exportFile.readAsString();
      }
    } catch (_) {}
    if (!mounted) return;
    final String? content = await showDialog<String>(
      context: context,
      builder: (ctx) => _ImportSettingsDialog(initialToml: initialToml ?? ''),
    );
    if (content == null || content.trim().isEmpty || !mounted) return;
    try {
      final parsed = settings_api.parseSettingsToml(content: content);
      await settings_api.replaceSettings(settings: parsed);
      await ref.read(settingsStoreProvider).reload();
      ref.invalidate(appearanceSettingsProvider);
      ref.invalidate(editorSettingsProvider);
      ref.invalidate(terminalSettingsProvider);
      ref.invalidate(gitIdentityProvider);
      ref.invalidate(storageAccessProvider);
      ref.invalidate(toolchainOverridesProvider);
      ref.invalidate(customThemesProvider);
      ref.invalidate(themeIdProvider);
      if (!mounted) return;
      _showMessage('Settings imported from TOML.');
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not import settings: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(storageAccessProvider.notifier).refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _repoFocus.removeListener(_onRepoFocusChanged);
    _repoFocus.dispose();
    _repoController.dispose();
    super.dispose();
  }

  void _onRepoFocusChanged() {
    if (!_repoFocus.hasFocus && mounted) {
      ref
          .read(toolchainOverridesProvider.notifier)
          .setRepo(_repoController.text);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _clearCache() async {
    final store = ref.read(settingsStoreProvider);
    final report = await store.clearCacheWithReport();
    if (!mounted) return;
    if (!report.isSuccess) {
      _showMessage('Could not clear the cache: ${report.errors.join(' ')}');
    } else if (report.removedSomething) {
      _showMessage('Cache cleared.');
    } else {
      _showMessage('Nothing to clear.');
    }
  }

  Future<void> _clearAllWorkspaceState() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all workspace state?'),
        content: const Text(
          'Saved open tabs, cursor positions, and expanded folders for every '
          'project will be cleared. Project files, metadata, and run '
          'configurations stay untouched. Already-open editor buffers remain '
          'open until reopened.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final BigInt cleared = await ref.read(clearAllWorkspacesFnProvider)();
      ref.read(workspaceResetEpochProvider.notifier).bump();
      if (!mounted) return;
      final int count = cleared.toInt();
      if (count == 0) {
        _showMessage('No saved workspace state to clear.');
      } else {
        final String label = count == 1 ? 'project' : 'projects';
        _showMessage('Cleared workspace state for $count $label.');
      }
    } catch (error) {
      if (!mounted) return;
      _showMessage('Could not clear workspace state: $error');
    }
  }

  Future<void> _editInstallDir(ToolchainOverridesState overrides) async {
    final defaultDir = ref
        .read(toolchainOverridesProvider.notifier)
        .defaultInstallDir;
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => _InstallDirDialog(
        initialValue: overrides.installDir,
        defaultInstallDir: defaultDir,
      ),
    );
    if (updated == null || !mounted) return;
    ref.read(toolchainOverridesProvider.notifier).setInstallDir(updated);
  }

  List<DropdownMenuItem<String>> _releaseTagItems(
    ToolchainOverridesState overrides,
  ) {
    final latest = overrides.latestReleaseTag;
    final items = <DropdownMenuItem<String>>[
      DropdownMenuItem(
        value: '',
        child: Text(
          latest == null ? 'Latest release' : 'Latest release ($latest)',
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ];
    final seen = <String>{''};
    for (final ToolchainReleaseRef release in overrides.releases) {
      if (release.tag.isEmpty || !seen.add(release.tag)) continue;
      items.add(
        DropdownMenuItem(
          value: release.tag,
          child: Text(release.tag, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    if (overrides.tag.isNotEmpty && seen.add(overrides.tag)) {
      items.add(
        DropdownMenuItem(
          value: overrides.tag,
          child: Text(overrides.tag, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final storage = ref.watch(storageAccessProvider);
    final storageNotifier = ref.read(storageAccessProvider.notifier);
    final overrides = ref.watch(toolchainOverridesProvider);
    final overridesNotifier = ref.read(toolchainOverridesProvider.notifier);
    final defaultDir = overridesNotifier.defaultInstallDir;

    final granted = storage.hasPermission == true;
    final hasCustom = overrides.hasCustomOverrides(defaultDir);
    final shownDir = overrides.installDir.trim().isEmpty
        ? (defaultDir ?? 'Default')
        : overrides.installDir.trim();

    return Scaffold(
      appBar: AppBar(title: const Text('Storage & Advanced')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const AppSectionHeader(
            'Storage & Cache',
            padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
          ),
          AppGroupedCard(
            children: [
              AppNavRow(
                icon: Icons.cleaning_services_outlined,
                title: 'Clear Temporary Cache',
                subtitle: 'Remove temporary build artifacts',
                onTap: _clearCache,
              ),
              AppNavRow(
                icon: Icons.tab_unselected_rounded,
                title: 'Clear All Workspace State',
                subtitle: 'Reset saved tabs, cursors, and expanded folders',
                onTap: _clearAllWorkspaceState,
              ),
              AppSwitchRow(
                title: 'Shared Project Storage',
                subtitle: granted
                    ? (storage.useExternalProjectsRoot
                          ? 'Saved in /RustDroid/Projects'
                          : 'Saved in private app storage')
                    : 'Requires all-files access permission',
                value: storage.useExternalProjectsRoot && granted,
                onChanged: (v) async {
                  final applied = await storageNotifier
                      .setUseExternalProjectsRoot(v);
                  if (!mounted) return;
                  if (!applied) {
                    _showMessage(
                      'Grant the all-files access first, then enable the shared storage.',
                    );
                  } else {
                    _showMessage(
                      v ? 'New projects are created on the shared storage.' : 'New projects are created in the private storage of the app.',
                    );
                  }
                },
              ),
              if (!granted)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: storageNotifier.requestPermission,
                      child: const Text('Grant access'),
                    ),
                  ),
                ),
            ],
          ),

          const AppSectionHeader('Downloads'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Max Parallel Downloads',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        AppStatusBadge(
                          '${overrides.maxConcurrentDownloads} at once',
                          tone: AppBadgeTone.info,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Archives download concurrently; extraction stays sequential.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Slider(
                      value: overrides.maxConcurrentDownloads.toDouble(),
                      min: SettingsStore.minMaxConcurrentDownloads.toDouble(),
                      max: SettingsStore.maxMaxConcurrentDownloads.toDouble(),
                      divisions:
                          SettingsStore.maxMaxConcurrentDownloads -
                          SettingsStore.minMaxConcurrentDownloads,
                      label: '${overrides.maxConcurrentDownloads}',
                      onChanged: (value) => overridesNotifier
                          .setMaxConcurrentDownloads(value.round()),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const AppSectionHeader('Toolchain Overrides'),
          AppGroupedCard(
            children: [
              InkWell(
                onTap: () =>
                    setState(() => _overridesExpanded = !_overridesExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Release & Path Overrides',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      AppStatusBadge(
                        hasCustom ? 'CUSTOM' : 'DEFAULT',
                        tone: hasCustom
                            ? AppBadgeTone.warning
                            : AppBadgeTone.neutral,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _overridesExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_overridesExpanded)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _repoController,
                        focusNode: _repoFocus,
                        style: monoStyle(fontSize: 12),
                        onSubmitted: overridesNotifier.setRepo,
                        decoration: InputDecoration(
                          labelText: 'Release repo',
                          hintText: kToolchainReleaseRepository,
                          helperText: 'owner/repo — empty restores default',
                          errorText: overrides.repoError,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            'Release',
                            style: TextStyle(
                              fontSize: 13,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButton<String>(
                              value: overrides.tag,
                              isExpanded: true,
                              underline: const SizedBox.shrink(),
                              items: _releaseTagItems(overrides),
                              onChanged: (v) {
                                if (v != null) {
                                  overridesNotifier.setReleaseTag(v);
                                }
                              },
                            ),
                          ),
                          if (overrides.isLoading)
                            const Padding(
                              padding: EdgeInsets.all(8),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          else
                            IconButton(
                              icon: const Icon(Icons.refresh_rounded, size: 19),
                              tooltip: 'Load releases',
                              onPressed: () => overridesNotifier.loadReleases(
                                pendingRepo: _repoController.text,
                              ),
                            ),
                        ],
                      ),
                      if (overrides.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            overrides.error!,
                            style: TextStyle(
                              color: colorScheme.error,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () => _editInstallDir(overrides),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Install directory',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    AppPathText(
                                      shownDir,
                                      segments: 3,
                                      color: colorScheme.primary,
                                    ),
                                    if (overrides.installDirError != null)
                                      Text(
                                        overrides.installDirError!,
                                        style: TextStyle(
                                          color: colorScheme.error,
                                          fontSize: 11,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.edit_outlined,
                                size: 16,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      AppSwitchRow(
                        title: 'Use GitHub token',
                        subtitle: 'Higher API rate limit & private repos',
                        value: overrides.useGithubToken,
                        onChanged: overridesNotifier.setUseGithubToken,
                      ),
                      const SizedBox(height: 6),
                      TextButton.icon(
                        onPressed: () {
                          overridesNotifier.reset();
                          _repoController.text = kToolchainReleaseRepository;
                          _showMessage('The advanced overrides were reset.');
                        },
                        icon: Icon(
                          Icons.restart_alt_rounded,
                          size: 16,
                          color: colorScheme.error,
                        ),
                        label: Text(
                          'Reset to defaults',
                          style: TextStyle(color: colorScheme.error),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),

          const AppSectionHeader('Backup & Diagnostics'),
          AppGroupedCard(
            children: [
              AppNavRow(
                icon: Icons.description_outlined,
                title: 'Settings File',
                subtitle: _settingsFilePath == null
                    ? 'Unavailable'
                    : formatShortPath(_settingsFilePath!, segments: 3),
                onTap: _settingsFilePath == null
                    ? null
                    : () => _copyText('Settings path', _settingsFilePath!),
              ),
              AppNavRow(
                icon: Icons.file_upload_outlined,
                title: 'Export Settings (TOML)',
                subtitle: 'Save settings.toml to exports and copy',
                onTap: _exportSettingsToml,
              ),
              AppNavRow(
                icon: Icons.file_download_outlined,
                title: 'Import Settings (TOML)',
                subtitle: 'Validate and restore from a TOML snapshot',
                onTap: _importSettingsToml,
              ),
              InkWell(
                onTap: () => setState(
                  () => _runtimePathsExpanded = !_runtimePathsExpanded,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Runtime Paths',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                      AppStatusBadge(
                        _runtimePaths == null ? 'UNSET' : 'READY',
                        tone: _runtimePaths == null
                            ? AppBadgeTone.neutral
                            : AppBadgeTone.success,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _runtimePathsExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
              if (_runtimePathsExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: _runtimePaths == null
                      ? Text(
                          'Runtime paths have not been installed yet.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final entry in <(String, String)>[
                              ('files', _runtimePaths!.filesDir),
                              ('support', _runtimePaths!.supportDir),
                              ('cache', _runtimePaths!.cacheDir),
                              ('tmp', _runtimePaths!.tmpDir),
                              ('nativeLib', _runtimePaths!.nativeLibDir),
                              ('projects', _runtimePaths!.projectsRoot),
                              (
                                'externalProjects',
                                _runtimePaths!.externalProjectsRoot ?? '—',
                              ),
                              ('config', _runtimePaths!.configDir),
                              ('caBundle', _runtimePaths!.caBundlePath),
                            ])
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 3,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 108,
                                      child: Text(
                                        entry.$1,
                                        style: monoStyle(
                                          fontSize: 11,
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: SelectableText(
                                        entry.$2.isEmpty ? '—' : entry.$2,
                                        style: monoStyle(fontSize: 11),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Edits the toolchain install directory.
///
/// The dialog owns its text controller: it stays mounted during the exit
/// animation, so disposing the controller when `showDialog` returns would
/// reuse a disposed controller while the route animates out.
class _InstallDirDialog extends StatefulWidget {
  const _InstallDirDialog({
    required this.initialValue,
    required this.defaultInstallDir,
  });

  final String initialValue;
  final String? defaultInstallDir;

  @override
  State<_InstallDirDialog> createState() => _InstallDirDialogState();
}

class _InstallDirDialogState extends State<_InstallDirDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Install Directory'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            style: monoStyle(fontSize: 12),
            decoration: const InputDecoration(
              hintText: 'Leave empty for default',
            ),
          ),
          if (widget.defaultInstallDir != null) ...[
            const SizedBox(height: 8),
            Text(
              'Default: ${formatShortPath(widget.defaultInstallDir!, segments: 3)}',
              style: monoStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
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
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// Dialog for pasting or restoring a `settings.toml` snapshot.
class _ImportSettingsDialog extends StatefulWidget {
  const _ImportSettingsDialog({required this.initialToml});

  final String initialToml;

  @override
  State<_ImportSettingsDialog> createState() => _ImportSettingsDialogState();
}

class _ImportSettingsDialogState extends State<_ImportSettingsDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialToml,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Import Settings (TOML)'),
      content: SizedBox(
        width: double.maxFinite,
        child: TextField(
          controller: _controller,
          minLines: 8,
          maxLines: 14,
          style: monoStyle(fontSize: 11.5),
          decoration: const InputDecoration(
            hintText: '[editor]\nword_wrap = true',
            helperText:
                'Missing fields keep defaults; legacy keys are ignored.',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Import'),
        ),
      ],
    );
  }
}
