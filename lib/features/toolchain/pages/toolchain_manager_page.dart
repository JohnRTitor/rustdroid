import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/toolchain.dart' as toolchain_api;
import '../../settings/controllers/settings_providers.dart';
import '../controllers/toolchain_controller.dart';
import '../models/toolchain_release.dart';
import '../services/toolchain_install_store.dart';

enum _ComponentFilter { all, installed, pending, cached }

enum _ComponentGroup {
  core('Core Compiler & Runtime'),
  ide('IDE & Dev Tools'),
  shell('Shell & Utilities'),
  other('Other Components');

  const _ComponentGroup(this.title);
  final String title;
}

_ComponentGroup _groupForAssetId(String id) => switch (id) {
  'clang_toolchain' ||
  'linker_tools' ||
  'rust_std' ||
  'rustc' ||
  'cargo' ||
  'rust_aarch64' => _ComponentGroup.core,
  'rust_analyzer' || 'rust_src' || 'clippy_fmt' => _ComponentGroup.ide,
  'git_aarch64' || 'shell_utils' || 'curl_aarch64' => _ComponentGroup.shell,
  _ => _ComponentGroup.other,
};

String _formatVersionLabel(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed.startsWith('v') ? trimmed : 'v$trimmed';
}

/// Modern manager for inspecting, installing, repairing, and cleaning up
/// on-device Rust toolchain components and cached archives.
class ToolchainManagerPage extends ConsumerStatefulWidget {
  final String? installDirectory;
  final SettingsStore? settingsStore;

  const ToolchainManagerPage({
    super.key,
    this.installDirectory,
    this.settingsStore,
  });

  @override
  ConsumerState<ToolchainManagerPage> createState() =>
      _ToolchainManagerPageState();
}

class _ToolchainManagerPageState extends ConsumerState<ToolchainManagerPage> {
  final Set<String> _expandedAssets = <String>{};
  bool _showMetadata = false;
  bool _showCachedFiles = false;
  _ComponentFilter _filter = _ComponentFilter.all;

  ToolchainController get _controller =>
      ref.read(toolchainControllerProvider.notifier);
  ToolchainState get _state => ref.read(toolchainControllerProvider);
  String? get _installDirectory => widget.installDirectory;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _controller.loadToolchainInfo(customPath: _installDirectory);
    });
  }

  Future<void> _primaryAction(bool isReady) async {
    final release = _state.latestRelease;
    if (release == null || release.essentialAssets.isEmpty) {
      await _controller.checkLatestRelease(installDirectory: _installDirectory);
      return;
    }
    final missing = _controller.missingReleaseAssets(release);
    if (!isReady || missing.isNotEmpty) {
      final ok = await _controller.downloadAndInstallAllReleaseAssets(
        installDirectory: _installDirectory,
        onlyMissing: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? 'Successfully installed the toolchain release!'
                : 'Failed to install the toolchain release.',
          ),
        ),
      );
      return;
    }
    await _controller.checkLatestRelease(installDirectory: _installDirectory);
  }

  Future<void> _installReleaseAsset(ToolchainReleaseAsset asset) async {
    final release = _state.latestRelease;
    final missingDeps = release == null
        ? const <ToolchainReleaseAsset>[]
        : release.resolveMissingDependencies(
            asset,
            _state.installedReleaseAssets,
          );

    if (missingDeps.isNotEmpty) {
      final confirmed = await _showDependenciesDialog(asset, missingDeps);
      if (!confirmed || !mounted) return;
    }

    final ok = await _controller.downloadAndInstallReleaseAsset(
      asset,
      installDirectory: _installDirectory,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (missingDeps.isNotEmpty
                    ? 'Installed ${asset.name} and ${missingDeps.length} required '
                          '${missingDeps.length == 1 ? 'dependency' : 'dependencies'}.'
                    : 'Successfully installed ${asset.name}!')
              : 'Failed to install ${asset.name}.',
        ),
      ),
    );
  }

  Future<void> _repairAndRestore(ToolchainReleaseAsset asset) async {
    final hasCache = _state.hasCachedArchiveFor(asset);
    final ok = await _controller.repairAndRestoreComponent(
      asset,
      installDirectory: _installDirectory,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? (hasCache
                    ? 'Restored ${asset.name} from cached archive.'
                    : 'Reinstalled ${asset.name}.')
              : 'Failed to restore ${asset.name}.',
        ),
      ),
    );
  }

  Future<void> _confirmCleanUpArchives() async {
    final archives = _state.cachedArchives;
    if (archives.isEmpty) return;
    final totalMb = _state.cachedArchivesTotalMb.toStringAsFixed(1);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clean Up Downloaded Archives?'),
        content: Text(
          'Remove ${archives.length} downloaded '
          '${archives.length == 1 ? 'file' : 'files'} ($totalMb MB)? '
          'Installed toolchain components will not be affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Delete ($totalMb MB)'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final report = await _controller.cleanUpDownloadedArchives();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          report.isSuccess
              ? 'Removed ${report.deletedCount} '
                    '${report.deletedCount == 1 ? 'file' : 'files'} '
                    '(${report.freedMb.toStringAsFixed(1)} MB freed).'
              : 'Cleaned up with errors: ${report.errors.join(', ')}',
        ),
      ),
    );
  }

  Future<void> _deleteSingleArchive(CachedToolchainArchive archive) async {
    final ok = await _controller.deleteCachedArchive(archive);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Deleted ${archive.fileName} (${archive.sizeMb.toStringAsFixed(1)} MB).'
              : 'Could not delete ${archive.fileName}.',
        ),
      ),
    );
  }

  Future<bool> _showDependenciesDialog(
    ToolchainReleaseAsset target,
    List<ToolchainReleaseAsset> dependencies,
  ) async {
    final totalBytes =
        target.sizeBytes +
        dependencies.fold<int>(0, (sum, dep) => sum + dep.sizeBytes);
    final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);

    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: const Text('Install with Dependencies?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${target.name} depends on the following components to work properly:',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                for (final dep in dependencies)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          Icons.subdirectory_arrow_right_rounded,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            dep.name,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        Text(
                          '${dep.sizeMb.toStringAsFixed(1)} MB',
                          style: monoStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        target.name,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${target.sizeMb.toStringAsFixed(1)} MB',
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Total download',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '$totalMb MB',
                      style: monoStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Install All ($totalMb MB)'),
            ),
          ],
        );
      },
    );
    return result == true;
  }

  Future<void> _importLocalArchive() async {
    final pathController = TextEditingController();
    final shaController = TextEditingController();
    String componentId = kEssentialToolchainAssetIds.first;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final colorScheme = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: const Text('Import local toolchain archive'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Install a component from a local .zip/.tar.xz archive (offline side-load). If a .sha256 sidecar exists it will be used; otherwise the checksum is computed locally.',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pathController,
                    decoration: const InputDecoration(
                      labelText: 'Archive path',
                      hintText: '/storage/.../rustc.tar.xz',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: componentId,
                    decoration: const InputDecoration(
                      labelText: 'Component',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final id in kEssentialToolchainAssetIds)
                        DropdownMenuItem(value: id, child: Text(id)),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      setModalState(() => componentId = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: shaController,
                    decoration: const InputDecoration(
                      labelText: 'SHA-256 (optional: sidecar/computed)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Install'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;

    final archivePath = pathController.text.trim();
    if (archivePath.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Archive path is required.')),
      );
      return;
    }

    String? sha = shaController.text.trim().isEmpty
        ? null
        : shaController.text.trim();
    if (sha == null) {
      for (final candidate in <String>[
        '$archivePath.sha256',
        '$archivePath.sha256sum',
      ]) {
        final f = File(candidate);
        if (await f.exists()) {
          final raw = (await f.readAsString()).trim();
          final token = raw
              .split(RegExp(r'\s+'))
              .firstWhere((e) => e.isNotEmpty, orElse: () => '');
          if (token.isNotEmpty) {
            sha = token;
            break;
          }
        }
      }
    }

    if (sha == null || sha.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Computing archive checksum...')),
        );
      }
      try {
        sha = await toolchain_api.hashToolchainArchive(path: archivePath);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not compute checksum: $e')),
        );
        return;
      }
    }

    final ok = await _controller.installLocalArchive(
      archivePath: archivePath,
      componentId: componentId,
      expectedSha256: sha,
      installDirectory: _installDirectory,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Local archive installed.'
              : (_state.releaseError ?? 'Failed to install local archive.'),
        ),
      ),
    );
  }

  Future<void> _repairReleaseAsset(String assetId) async {
    await _controller.repairComponent(
      assetId,
      installDirectory: _installDirectory,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Component marked for repair. Reinstall it to restore.'),
      ),
    );
  }

  Future<void> _showDownloadSettingsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => Consumer(
        builder: (context, ref, _) {
          final colorScheme = Theme.of(context).colorScheme;
          final current = ref.watch(
            toolchainOverridesProvider.select((s) => s.maxConcurrentDownloads),
          );
          final keepArchives = ref.watch(
            toolchainOverridesProvider.select((s) => s.keepDownloadedArchives),
          );
          final notifier = ref.read(toolchainOverridesProvider.notifier);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Download Settings',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      AppStatusBadge(
                        '$current at once',
                        tone: AppBadgeTone.info,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Choose how many toolchain archives download simultaneously. Extraction stays sequential.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    value: current.toDouble(),
                    min: SettingsStore.minMaxConcurrentDownloads.toDouble(),
                    max: SettingsStore.maxMaxConcurrentDownloads.toDouble(),
                    divisions:
                        SettingsStore.maxMaxConcurrentDownloads -
                        SettingsStore.minMaxConcurrentDownloads,
                    label: '$current',
                    onChanged: (value) =>
                        notifier.setMaxConcurrentDownloads(value.round()),
                  ),
                  const Divider(height: 16),
                  AppSwitchRow(
                    title: 'Keep downloaded archives',
                    subtitle: 'Retain .tar.xz/.zip files for offline repair & restore',
                    value: keepArchives,
                    onChanged: notifier.setKeepDownloadedArchives,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(toolchainControllerProvider);
    final info = state.toolchainInfo;
    final isInstalled = state.isFullyUsable;
    final release = state.latestRelease;
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final isInstallingAny =
        release != null &&
        release.essentialAssets.any(
          (a) => state.isDownloadingReleaseAsset(a.id),
        );

    final installableAssets =
        release?.essentialAssets ?? const <ToolchainReleaseAsset>[];
    final metadataAssets =
        release?.assets
            .where(
              (a) =>
                  !a.isManifestComponent &&
                  !kEssentialToolchainAssetIds.contains(a.id),
            )
            .toList() ??
        const <ToolchainReleaseAsset>[];

    final missing = release == null
        ? const <ToolchainReleaseAsset>[]
        : _controller.missingReleaseAssets(release);
    final hasUpdates = state.updateAvailableAssets.isNotEmpty;
    final installedCount = installableAssets
        .where(
          (a) =>
              state.isReleaseAssetInstalled(a.id) &&
              !state.hasReleaseAssetUpdate(a.id),
        )
        .length;
    final cachedComponentCount = installableAssets
        .where(state.hasCachedArchiveFor)
        .length;
    final pendingCount = installableAssets
        .where(
          (a) =>
              !state.isReleaseAssetInstalled(a.id) ||
              state.hasReleaseAssetUpdate(a.id),
        )
        .length;

    final ctaLabel = release == null
        ? 'Check for Updates'
        : isInstalled && missing.isEmpty && !hasUpdates
        ? 'Check for Updates'
        : (isInstalled
              ? (hasUpdates ? 'Install Updates' : 'Install Missing Components')
              : 'Install Recommended Bundle');

    final filteredAssets = installableAssets.where((asset) {
      final isAssetInstalled =
          state.isReleaseAssetInstalled(asset.id) &&
          !state.hasReleaseAssetUpdate(asset.id);
      return switch (_filter) {
        _ComponentFilter.all => true,
        _ComponentFilter.installed => isAssetInstalled,
        _ComponentFilter.pending => !isAssetInstalled,
        _ComponentFilter.cached => state.hasCachedArchiveFor(asset),
      };
    }).toList();

    final grouped = <_ComponentGroup, List<ToolchainReleaseAsset>>{};
    for (final asset in filteredAssets) {
      grouped
          .putIfAbsent(
            _groupForAssetId(asset.id),
            () => <ToolchainReleaseAsset>[],
          )
          .add(asset);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Toolchain'),
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_open_rounded, size: 20),
            tooltip: 'Import local archive',
            onPressed: _importLocalArchive,
          ),
          IconButton(
            icon: const Icon(Icons.tune_rounded, size: 20),
            tooltip: 'Download Settings',
            onPressed: _showDownloadSettingsSheet,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: 'Refresh',
            onPressed: () async {
              await _controller.loadToolchainInfo(
                customPath: _installDirectory,
                force: true,
              );
              await _controller.checkLatestRelease(
                installDirectory: _installDirectory,
              );
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // Hero status card
          AppGroupedCard(
            padding: const EdgeInsets.all(16),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        isInstalled
                            ? (hasUpdates
                                  ? Icons.system_update_alt_rounded
                                  : Icons.check_circle_rounded)
                            : Icons.build_circle_outlined,
                        size: 22,
                        color: isInstalled
                            ? (hasUpdates ? semantics.info : semantics.success)
                            : semantics.warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isInstalled
                              ? (hasUpdates
                                    ? 'Updates Available'
                                    : 'Toolchain Ready')
                              : 'Setup Required',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AppStatusBadge(
                        isInstalled ? 'READY' : 'SETUP REQUIRED',
                        tone: isInstalled
                            ? AppBadgeTone.success
                            : AppBadgeTone.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _buildSummarySubtitle(
                      release: release,
                      installedCount: installedCount,
                      totalCount: installableAssets.length,
                      diskUsageMb: info?.diskUsageMb.toInt(),
                    ),
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _VersionTile(
                          label: 'rustc',
                          value: info?.rustc.version,
                          available: state.rustcAvailable,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _VersionTile(
                          label: 'cargo',
                          value: info?.cargo.version,
                          available: state.cargoAvailable,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _VersionTile(
                          label: 'analyzer',
                          value: info?.rustAnalyzer.version,
                          available: state.rustAnalyzerAvailable,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: (state.isCheckingRelease || isInstallingAny)
                        ? null
                        : () => _primaryAction(isInstalled),
                    icon: state.isCheckingRelease
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            release == null
                                ? Icons.cloud_download_outlined
                                : Icons.download_rounded,
                            size: 17,
                          ),
                    label: Text(ctaLabel),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 12),
          _buildDownloadedArchivesCard(state),

          if (state.releaseError != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colorScheme.error.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                state.releaseError!,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onErrorContainer,
                ),
              ),
            ),
          ],

          if (release != null) ...[
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip(
                    label: 'All (${installableAssets.length})',
                    filter: _ComponentFilter.all,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'Installed ($installedCount)',
                    filter: _ComponentFilter.installed,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'Updates / Missing ($pendingCount)',
                    filter: _ComponentFilter.pending,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    label: 'Cached ($cachedComponentCount)',
                    filter: _ComponentFilter.cached,
                  ),
                ],
              ),
            ),
            if (filteredAssets.isEmpty) ...[
              const SizedBox(height: 16),
              const AppEmptyState(
                icon: Icons.filter_list_off_rounded,
                title: 'No matching components',
                subtitle: 'Choose another filter to view toolchain components.',
              ),
            ] else
              for (final group in _ComponentGroup.values)
                if (grouped[group] case final assets?) ...[
                  AppSectionHeader(
                    group.title,
                    trailing: group == _ComponentGroup.core
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppStatusBadge(
                                release.tag,
                                tone: AppBadgeTone.info,
                              ),
                              if (release.publishedAt != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  DateFormat(
                                    'MMM d, y',
                                    'en_US',
                                  ).format(release.publishedAt!.toLocal()),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : null,
                  ),
                  AppGroupedCard(
                    children: assets
                        .map((a) => _buildAssetRow(a, release, state))
                        .toList(),
                  ),
                ],
            if (metadataAssets.isNotEmpty) ...[
              const SizedBox(height: 12),
              AppGroupedCard(
                children: [
                  InkWell(
                    onTap: () => setState(() => _showMetadata = !_showMetadata),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'Manifests & checksums (${metadataAssets.length})',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            _showMetadata
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showMetadata)
                    ...metadataAssets.map(
                      (a) => Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                a.fileName,
                                style: monoStyle(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${a.sizeMb.toStringAsFixed(1)} MB',
                              style: monoStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ] else if (state.releaseError == null) ...[
            const SizedBox(height: 16),
            const AppEmptyState(
              icon: Icons.new_releases_outlined,
              title: 'No release loaded yet',
              subtitle: 'Check for updates to view installable components.',
            ),
          ],
        ],
      ),
    );
  }

  String _buildSummarySubtitle({
    required ToolchainRelease? release,
    required int installedCount,
    required int totalCount,
    required int? diskUsageMb,
  }) {
    final parts = <String>[];
    if (release != null) {
      final relVersion = release.version?.trim();
      parts.add(
        relVersion != null && relVersion.isNotEmpty
            ? 'Release ${_formatVersionLabel(relVersion)}'
            : 'Release ${release.tag}',
      );
      if (totalCount > 0) {
        parts.add('$installedCount/$totalCount installed');
      }
    }
    if (diskUsageMb != null && diskUsageMb > 0) {
      parts.add('$diskUsageMb MB on disk');
    }
    return parts.isEmpty
        ? 'Check for updates to inspect available toolchain components.'
        : parts.join(' · ');
  }

  Widget _buildFilterChip({
    required String label,
    required _ComponentFilter filter,
  }) {
    final selected = _filter == filter;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filter = filter),
    );
  }

  Widget _buildDownloadedArchivesCard(ToolchainState state) {
    final colorScheme = Theme.of(context).colorScheme;
    final archives = state.cachedArchives;
    final hasArchives = archives.isNotEmpty;
    final totalMb = state.cachedArchivesTotalMb.toStringAsFixed(1);

    return AppGroupedCard(
      children: [
        InkWell(
          onTap: hasArchives
              ? () => setState(() => _showCachedFiles = !_showCachedFiles)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 19,
                  color: hasArchives
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Downloaded Archives',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        hasArchives
                            ? '${archives.length} '
                                  '${archives.length == 1 ? 'file' : 'files'} · '
                                  '$totalMb MB · reused automatically for repair'
                            : 'No cached archives on disk',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasArchives) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _confirmCleanUpArchives,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.error,
                      side: BorderSide(
                        color: colorScheme.error.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Clean Up',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  Icon(
                    _showCachedFiles
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (hasArchives && _showCachedFiles)
          for (final archive in archives)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                archive.matchedAssetName ?? archive.fileName,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (archive.isPartial) ...[
                              const SizedBox(width: 6),
                              const AppStatusBadge(
                                'Partial',
                                tone: AppBadgeTone.warning,
                              ),
                            ],
                          ],
                        ),
                        Text(
                          '${archive.fileName} · ${archive.sizeMb.toStringAsFixed(1)} MB',
                          style: monoStyle(
                            fontSize: 10.5,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colorScheme.error,
                    ),
                    tooltip: 'Delete ${archive.fileName}',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _deleteSingleArchive(archive),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  String _assetDisplayName(ToolchainRelease release, String id) {
    return release.assetById(id)?.name ?? id;
  }

  Widget _buildAssetRow(
    ToolchainReleaseAsset asset,
    ToolchainRelease release,
    ToolchainState state,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final isDownloading = state.isDownloadingReleaseAsset(asset.id);
    final hasUpdate = state.hasReleaseAssetUpdate(asset.id);
    final isInstalled = state.isReleaseAssetInstalled(asset.id) && !hasUpdate;
    final isCached = state.hasCachedArchiveFor(asset);
    final progress = state.getReleaseProgress(asset.id);
    final status = state.getReleaseStatus(asset.id);
    final expanded = _expandedAssets.contains(asset.id);
    final requiredIds = release.effectiveRequires(asset);
    final requiredNames = requiredIds
        .map((id) => _assetDisplayName(release, id))
        .toList(growable: false);
    final dependents = release.directDependents(asset.id);
    final installedVersion = state.installedComponents[asset.id]?.version;
    final remoteVersion = asset.version;
    final showVersionDiff =
        hasUpdate &&
        installedVersion != null &&
        remoteVersion != null &&
        installedVersion != remoteVersion;

    return InkWell(
      onTap: () => setState(() {
        if (expanded) {
          _expandedAssets.remove(asset.id);
        } else {
          _expandedAssets.add(asset.id);
        }
      }),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Line 1: Full-width title + verified shield + version pill
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            asset.name,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (asset.sha256 != null)
                            Icon(
                              Icons.verified_user_outlined,
                              size: 13.5,
                              color: semantics.success,
                            ),
                          if (showVersionDiff)
                            AppStatusBadge(
                              '${_formatVersionLabel(installedVersion)} → ${_formatVersionLabel(remoteVersion)}',
                              tone: AppBadgeTone.info,
                            )
                          else if (remoteVersion != null &&
                              remoteVersion.isNotEmpty)
                            AppStatusBadge(
                              _formatVersionLabel(remoteVersion),
                              tone: AppBadgeTone.neutral,
                            )
                          else if (installedVersion != null &&
                              installedVersion.isNotEmpty)
                            AppStatusBadge(
                              _formatVersionLabel(installedVersion),
                              tone: AppBadgeTone.neutral,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      // Line 2: Size · filename · Cached pill
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${asset.sizeMb.toStringAsFixed(1)} MB · ${asset.fileName}',
                            style: monoStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (isCached)
                            const AppStatusBadge(
                              'Cached',
                              tone: AppBadgeTone.info,
                              icon: Icons.inventory_2_outlined,
                            ),
                        ],
                      ),
                      if (requiredNames.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'requires ${requiredNames.join(', ')}',
                          style: monoStyle(
                            fontSize: 10.5,
                            color: colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.85,
                            ),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (isDownloading)
                  const Padding(
                    padding: EdgeInsets.only(right: 6, top: 4),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (isInstalled)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: semantics.success,
                      ),
                      _buildAssetMenu(
                        asset,
                        isInstalled: true,
                        isCached: isCached,
                      ),
                    ],
                  )
                else
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.tonal(
                        onPressed: () => _installReleaseAsset(asset),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          hasUpdate
                              ? 'Update'
                              : (isCached ? 'Restore' : 'Install'),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      _buildAssetMenu(
                        asset,
                        isInstalled: false,
                        isCached: isCached,
                      ),
                    ],
                  ),
              ],
            ),
            if (expanded) ...[
              if (asset.description != null &&
                  asset.description!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  asset.description!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (requiredIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Requires',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final id in requiredIds)
                      AppStatusBadge(
                        _assetDisplayName(release, id),
                        tone:
                            state.isReleaseAssetInstalled(id) &&
                                !state.hasReleaseAssetUpdate(id)
                            ? AppBadgeTone.success
                            : AppBadgeTone.warning,
                        icon:
                            state.isReleaseAssetInstalled(id) &&
                                !state.hasReleaseAssetUpdate(id)
                            ? Icons.check_rounded
                            : Icons.download_rounded,
                      ),
                  ],
                ),
              ],
              if (dependents.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Required by: ${dependents.map((d) => d.name).join(', ')}',
                  style: TextStyle(
                    fontSize: 11,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
            if (isDownloading) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                  minHeight: 4,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      status,
                      style: monoStyle(
                        fontSize: 10.5,
                        color: colorScheme.primary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${(progress * 100).toInt()}%',
                    style: monoStyle(
                      fontSize: 10.5,
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ] else if (status.startsWith('Failed:')) ...[
              const SizedBox(height: 6),
              Text(
                status,
                style: TextStyle(fontSize: 11.5, color: colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAssetMenu(
    ToolchainReleaseAsset asset, {
    required bool isInstalled,
    required bool isCached,
  }) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, size: 18),
      tooltip: 'Component actions',
      padding: EdgeInsets.zero,
      onSelected: (value) async {
        switch (value) {
          case 'repair_restore':
            await _repairAndRestore(asset);
          case 'mark_repair':
            await _repairReleaseAsset(asset.id);
          case 'details':
            setState(() {
              if (_expandedAssets.contains(asset.id)) {
                _expandedAssets.remove(asset.id);
              } else {
                _expandedAssets.add(asset.id);
              }
            });
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'repair_restore',
          child: Row(
            children: [
              Icon(
                isCached
                    ? Icons.restore_page_outlined
                    : Icons.build_circle_outlined,
                size: 17,
              ),
              const SizedBox(width: 10),
              Text(isCached ? 'Restore from cache' : 'Repair & reinstall'),
            ],
          ),
        ),
        if (!isInstalled)
          const PopupMenuItem(
            value: 'mark_repair',
            child: Row(
              children: [
                Icon(Icons.build_outlined, size: 17),
                SizedBox(width: 10),
                Text('Mark for repair'),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'details',
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 17),
              SizedBox(width: 10),
              Text('Toggle details'),
            ],
          ),
        ),
      ],
    );
  }
}

class _VersionTile extends StatelessWidget {
  const _VersionTile({
    required this.label,
    required this.value,
    this.available,
  });

  final String label;
  final String? value;
  final bool? available;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isMissing = available == false;
    final hasValue = value != null && value!.isNotEmpty;
    final isBroken = available == true && !hasValue;
    final fullText = hasValue
        ? value!
        : (isMissing
              ? '$label is not installed'
              : (isBroken
                    ? '$label binary was found, but version probe failed — check logs'
                    : 'Checking $label version…'));
    final stripped = hasValue
        ? value!.replaceFirst(RegExp(r'^(rustc|cargo|rust-analyzer)\s+'), '')
        : '';
    final clean = hasValue
        ? stripped.replaceFirst(RegExp(r'\s*\(.*$'), '')
        : (isMissing ? 'Missing' : (isBroken ? 'Found' : '—'));
    return Tooltip(
      message: fullText,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              clean,
              style: monoStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isMissing
                    ? colorScheme.error
                    : (isBroken
                          ? colorScheme.tertiary
                          : (hasValue
                                ? colorScheme.onSurface
                                : colorScheme.onSurfaceVariant)),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
