import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:synchronized/synchronized.dart';

import '../../../app/providers.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_paths_service.dart';
import '../../../core/services/secret_store.dart';
import '../../../core/services/settings_store.dart';
import '../../../src/rust/api/toolchain.dart';
import '../models/toolchain_release.dart';
import '../services/toolchain_install_store.dart';
import '../services/toolchain_release_service.dart';

part 'toolchain_controller.freezed.dart';
part 'toolchain_controller.g.dart';

final Logger _log = appLogger('toolchain.controller');

/// Directory the on-device toolchain is installed into by default.
String get defaultToolchainInstallDirectory =>
    AppPathsService.currentOrNull?.toolchainDir.path ?? 'toolchain';

/// Minimum time between two progress notifications for one download.
const Duration _kProgressNotificationInterval = Duration(milliseconds: 200);

/// Matches the drive letter of an absolute Windows path, e.g. `C:\toolchain`.
final RegExp _kWindowsDrivePattern = RegExp(r'^[A-Za-z]:');

/// The release source the toolchain manager works with.
@immutable
class ToolchainConfig {
  const ToolchainConfig({
    this.repository = kToolchainReleaseRepository,
    this.releaseTag,
    this.useGithubToken = false,
  });

  final String repository;
  final String? releaseTag;
  final bool useGithubToken;
}

@Riverpod(keepAlive: true)
ToolchainConfig toolchainConfig(Ref ref) {
  final store = ref.watch(settingsStoreProvider);
  final String repository = store.toolchainRepo.trim();
  final String releaseTag = store.toolchainReleaseTag.trim();
  return ToolchainConfig(
    repository: repository.isEmpty ? kToolchainReleaseRepository : repository,
    releaseTag: releaseTag.isEmpty ? null : releaseTag,
    useGithubToken: store.useGithubTokenForReleases,
  );
}

@Riverpod(keepAlive: true)
ToolchainReleaseService? toolchainReleaseService(Ref ref) => null;

@Riverpod(keepAlive: true)
Directory? toolchainDownloadDirectory(Ref ref) => null;

/// Persisted install-manifest and release-cache store.
///
/// Overridable in tests so each test gets an isolated temp directory.
@Riverpod(keepAlive: true)
ToolchainInstallStore toolchainInstallStore(Ref ref) =>
    const ToolchainInstallStore();

/// The streaming downloader of the toolchain archives.
typedef ToolchainArchiveDownloader = Stream<ToolchainProgress> Function({
  required String url,
  required String destination,
  String? expectedSha256,
  required BigInt maxBytes,
});

@Riverpod(keepAlive: true)
ToolchainArchiveDownloader toolchainArchiveDownloader(Ref ref) =>
    ({
      required String url,
      required String destination,
      String? expectedSha256,
      required BigInt maxBytes,
    }) => downloadToolchainArchive(
      url: url,
      destination: destination,
      expectedSha256: expectedSha256,
      maxBytes: maxBytes,
    );

/// Queries the availability and versions of the tools of the toolchain.
typedef ToolchainInfoLoader = Future<ToolchainInfo> Function({
  String? customPath,
});

@Riverpod(keepAlive: true)
ToolchainInfoLoader toolchainInfoLoader(Ref ref) =>
    ({String? customPath}) => getToolchainInfo(customPath: customPath);

/// Maximum number of concurrent archive downloads.
///
/// Reads from [settingsStoreProvider], falling back to the default when the
/// store is not overridden (e.g. isolated unit tests).
@Riverpod(keepAlive: true)
int toolchainMaxConcurrentDownloads(Ref ref) {
  try {
    return ref.watch(settingsStoreProvider).maxConcurrentDownloads;
  } catch (_) {
    return SettingsStore.defaultMaxConcurrentDownloads;
  }
}

/// Whether freshly downloaded toolchain archives should be kept on disk for
/// offline repair/restore instead of deleted after extraction.
@Riverpod(keepAlive: true)
bool toolchainKeepDownloadedArchives(Ref ref) {
  try {
    return ref.watch(settingsStoreProvider).keepDownloadedArchives;
  } catch (_) {
    return SettingsStore.defaultKeepDownloadedArchives;
  }
}

/// Computes the SHA-256 hex digest of a local file. Overridable in tests.
typedef ToolchainFileHasher = Future<String> Function({required String path});

@Riverpod(keepAlive: true)
ToolchainFileHasher toolchainFileHasher(Ref ref) =>
    ({required String path}) => hashToolchainArchive(path: path);

/// The availability fields of [ToolchainState].
typedef ToolchainAvailability = ({
  bool? rustc,
  bool? cargo,
  bool? analyzer,
  bool isProbed,
  bool isLoading,
});

/// The state of the toolchain manager.
@freezed
abstract class ToolchainState with _$ToolchainState {
  const ToolchainState._();

  const factory ToolchainState({
    /// The status and versions of the local Rust toolchain.
    ToolchainInfo? toolchainInfo,

    /// Whether the toolchain status is being refreshed.
    @Default(false) bool isLoading,

    /// The newest published toolchain release, `null` when none was discovered.
    ToolchainRelease? latestRelease,

    /// Whether a release lookup is in flight.
    @Default(false) bool isCheckingRelease,

    /// The last release lookup or installation failure, ready to be shown.
    String? releaseError,

    /// The download progress of the release assets, between 0.0 and 1.0.
    @Default(<String, double>{}) Map<String, double> releaseProgress,

    /// The human readable status of the release assets.
    @Default(<String, String>{}) Map<String, String> releaseStatus,

    /// The ids of the release assets that are being downloaded or installed.
    @Default(<String>{}) Set<String> activeReleaseDownloads,

    /// The ids of the release assets that are currently installed (and match
    /// the active release digest when known).
    @Default(<String>{}) Set<String> installedReleaseAssets,

    /// Persisted metadata for installed components keyed by asset id.
    @Default(<String, InstalledComponentRecord>{})
    Map<String, InstalledComponentRecord> installedComponents,

    /// The ids of installed components for which the fetched release publishes
    /// a newer SHA-256 digest.
    @Default(<String>{}) Set<String> updateAvailableAssets,

    /// Downloaded archive files and `.part` transfers currently in the
    /// download cache directory.
    @Default(<CachedToolchainArchive>[])
    List<CachedToolchainArchive> cachedArchives,
  }) = _ToolchainState;

  /// Total bytes occupied by downloaded archives & partial transfers.
  int get cachedArchivesTotalBytes =>
      cachedArchives.fold<int>(0, (sum, item) => sum + item.sizeBytes);

  /// Total mebibytes occupied by downloaded archives & partial transfers.
  double get cachedArchivesTotalMb => cachedArchivesTotalBytes / (1024 * 1024);

  /// Returns the complete cached archive matching [asset], if present.
  CachedToolchainArchive? cachedArchiveFor(ToolchainReleaseAsset asset) {
    final target = asset.fileName.trim().toLowerCase();
    if (target.isEmpty) return null;
    for (final item in cachedArchives) {
      if (!item.isPartial && item.fileName.toLowerCase() == target) {
        return item;
      }
    }
    return null;
  }

  /// Whether a complete cached archive exists locally for [asset].
  bool hasCachedArchiveFor(ToolchainReleaseAsset asset) =>
      cachedArchiveFor(asset) != null;

  /// Whether the release asset [assetId] is being downloaded or installed.
  bool isDownloadingReleaseAsset(String assetId) =>
      activeReleaseDownloads.contains(assetId);

  /// The download progress of the release asset [assetId].
  double getReleaseProgress(String assetId) => releaseProgress[assetId] ?? 0.0;

  /// The status of the release asset [assetId].
  String getReleaseStatus(String assetId) =>
      releaseStatus[assetId] ?? 'Available';

  /// Whether the release asset [assetId] is installed and up to date.
  bool isReleaseAssetInstalled(String assetId) =>
      installedReleaseAssets.contains(assetId);

  /// Whether a newer archive digest is available for [assetId].
  bool hasReleaseAssetUpdate(String assetId) =>
      updateAvailableAssets.contains(assetId);

  /// Whether the toolchain was probed already.
  bool get isProbed => toolchainInfo != null;

  bool? get rustcAvailable => toolchainInfo?.rustc.available;
  bool? get cargoAvailable => toolchainInfo?.cargo.available;
  bool? get rustAnalyzerAvailable => toolchainInfo?.rustAnalyzer.available;

  bool get isFullyAvailable =>
      rustcAvailable == true &&
      cargoAvailable == true &&
      rustAnalyzerAvailable == true;

  bool get rustcUsable =>
      rustcAvailable == true && toolchainInfo?.rustc.version != null;

  bool get cargoUsable =>
      cargoAvailable == true && toolchainInfo?.cargo.version != null;

  bool get rustAnalyzerUsable =>
      rustAnalyzerAvailable == true &&
      toolchainInfo?.rustAnalyzer.version != null;

  bool get isFullyUsable => rustcUsable && cargoUsable && rustAnalyzerUsable;

  ToolchainAvailability get availability => (
    rustc: rustcAvailable,
    cargo: cargoAvailable,
    analyzer: rustAnalyzerAvailable,
    isProbed: isProbed,
    isLoading: isLoading,
  );
}

/// Manages the toolchain release and the parallel download / serialized
/// extraction of its components.
@Riverpod(keepAlive: true)
class ToolchainController extends _$ToolchainController {
  ToolchainReleaseService? _ownedReleaseService;
  Future<void>? _releaseLookup;

  /// Serializes archive extraction and manifest writes because toolchain
  /// archives merge into the same directory tree.
  final Lock _extractLock = Lock();

  /// Per-asset progress throttles so concurrent downloads never suppress each
  /// other's UI updates.
  final Map<String, _ProgressThrottle> _progressThrottles =
      <String, _ProgressThrottle>{};

  /// Deduplicates concurrent install requests for the same asset id.
  final Map<String, Future<bool>> _inFlightInstalls = <String, Future<bool>>{};

  /// Persisted install manifest cache, mirrored for updates under [_extractLock].
  Map<String, InstalledComponentRecord> _manifestComponents =
      <String, InstalledComponentRecord>{};
  String? _manifestReleaseTag;

  bool _isDisposed = false;

  @override
  ToolchainState build() {
    ref.onDispose(() {
      _isDisposed = true;
      _ownedReleaseService?.close();
      _ownedReleaseService = null;
    });
    ref.listen(toolchainConfigProvider, (previous, next) {
      if (previous?.repository == next.repository &&
          previous?.releaseTag == next.releaseTag &&
          previous?.useGithubToken == next.useGithubToken) {
        return;
      }
      _ownedReleaseService?.close();
      _ownedReleaseService = null;
    });
    return const ToolchainState();
  }

  ToolchainConfig get _config => ref.read(toolchainConfigProvider);
  ToolchainInstallStore get _installStore =>
      ref.read(toolchainInstallStoreProvider);

  Future<void>? _toolchainProbe;
  String? _toolchainProbePath;
  int _toolchainGeneration = 0;

  bool? get cargoAvailable => state.cargoAvailable;
  bool? get rustAnalyzerAvailable => state.rustAnalyzerAvailable;

  /// Load current toolchain state, persisted install manifest, and cached
  /// release metadata (when no release is loaded yet).
  Future<void> loadToolchainInfo({String? customPath, bool force = false}) {
    final running = _toolchainProbe;
    if (running != null && _toolchainProbePath == customPath) return running;
    if (!force && customPath == null && state.isProbed) {
      return Future<void>.value();
    }
    if (_isDisposed) return Future<void>.value();

    final int generation = _toolchainGeneration;
    final probe = _loadToolchainInfo(customPath, generation);
    _toolchainProbe = probe;
    _toolchainProbePath = customPath;
    return probe.whenComplete(() {
      if (identical(_toolchainProbe, probe)) {
        _toolchainProbe = null;
        _toolchainProbePath = null;
      }
    });
  }

  Future<void> _loadToolchainInfo(String? customPath, int generation) async {
    state = state.copyWith(isLoading: true);

    try {
      final ToolchainInfo info = await ref.read(toolchainInfoLoaderProvider)(
        customPath: customPath,
      );
      if (_isDisposed || generation != _toolchainGeneration) return;

      final String installDir = await _resolveInstallDirectory(
        customPath ?? info.installPath,
        null,
      );
      final InstalledToolchainManifest manifest = await _installStore
          .loadManifest(installDir);
      final Set<String> diskFound = _installStore
          .probeInstalledComponentsOnDisk(installDir);
      final ToolchainRelease? cachedRelease =
          state.latestRelease ?? await _loadCachedRelease();

      if (_isDisposed || generation != _toolchainGeneration) return;

      _manifestComponents = Map<String, InstalledComponentRecord>.from(
        manifest.components,
      );
      _manifestReleaseTag = manifest.lastReleaseTag;

      final reconciled = _reconcileInstalledState(
        manifestComponents: _manifestComponents,
        diskFound: diskFound,
        info: info,
        release: cachedRelease,
      );
      final cachedArchives = await _loadCachedArchives(cachedRelease);

      state = state.copyWith(
        toolchainInfo: info,
        latestRelease: cachedRelease,
        installedComponents: Map<String, InstalledComponentRecord>.unmodifiable(
          _manifestComponents,
        ),
        installedReleaseAssets: reconciled.installed,
        updateAvailableAssets: reconciled.updates,
        cachedArchives: cachedArchives,
      );
    } catch (e) {
      _log.warning('Failed to query toolchain info: $e');
    } finally {
      if (!_isDisposed) state = state.copyWith(isLoading: false);
    }
  }

  /// Look up the newest published toolchain release and reconcile it against
  /// installed components (without wiping already-installed state).
  Future<void> checkLatestRelease({String? installDirectory}) {
    final running = _releaseLookup;
    if (running != null) return running;
    if (_isDisposed) return Future<void>.value();

    final lookup = _lookUpRelease(installDirectory: installDirectory);
    _releaseLookup = lookup;
    return lookup.whenComplete(() {
      if (identical(_releaseLookup, lookup)) _releaseLookup = null;
    });
  }

  Future<void> _lookUpRelease({String? installDirectory}) async {
    if (_isDisposed) return;

    state = state.copyWith(isCheckingRelease: true, releaseError: null);

    try {
      final service = await _releaseService();
      if (service == null || _isDisposed) return;

      final release = await service.fetchRelease();
      if (_isDisposed) return;

      final String resolvedDir = await _resolveInstallDirectory(
        installDirectory ?? state.toolchainInfo?.installPath,
        null,
      );
      if (_manifestComponents.isEmpty) {
        final manifest = await _installStore.loadManifest(resolvedDir);
        _manifestComponents = Map<String, InstalledComponentRecord>.from(
          manifest.components,
        );
        _manifestReleaseTag = manifest.lastReleaseTag;
      }
      final Set<String> diskFound = _installStore
          .probeInstalledComponentsOnDisk(resolvedDir);
      final reconciled = _reconcileInstalledState(
        manifestComponents: _manifestComponents,
        diskFound: diskFound,
        info: state.toolchainInfo,
        release: release,
      );

      await _saveCachedRelease(release);
      final cachedArchives = await _loadCachedArchives(release);
      if (_isDisposed) return;

      state = state.copyWith(
        latestRelease: release,
        installedComponents: Map<String, InstalledComponentRecord>.unmodifiable(
          _manifestComponents,
        ),
        installedReleaseAssets: reconciled.installed,
        updateAvailableAssets: reconciled.updates,
        cachedArchives: cachedArchives,
        releaseError: null,
      );
    } on ToolchainReleaseException catch (error) {
      _log.warning(
        'Failed to look up the latest toolchain release: ${error.message}',
      );
      if (!_isDisposed) state = state.copyWith(releaseError: error.message);
    } catch (error) {
      _log.warning('Failed to look up the latest toolchain release: $error');
      if (!_isDisposed) {
        state = state.copyWith(
          releaseError: 'GitHub release lookup failed: $error',
        );
      }
    } finally {
      if (!_isDisposed) state = state.copyWith(isCheckingRelease: false);
    }
  }

  /// Download and install [asset] (and any missing transitive prerequisites),
  /// downloading concurrently up to the configured limit while keeping
  /// extractions serialized.
  Future<bool> downloadAndInstallReleaseAsset(
    ToolchainReleaseAsset asset, {
    String? installDirectory,
  }) async {
    if (_isDisposed) return false;

    final release = state.latestRelease;
    final List<ToolchainReleaseAsset> targets = release == null
        ? <ToolchainReleaseAsset>[asset]
        : <ToolchainReleaseAsset>[
            ...release.resolveMissingDependencies(
              asset,
              state.installedReleaseAssets,
            ),
            asset,
          ];

    return _installAssetDag(
      targets,
      release: release,
      installDirectory: installDirectory,
      requestedRoot: asset,
    );
  }

  /// The release assets that need installing or updating.
  List<ToolchainReleaseAsset> missingReleaseAssets(ToolchainRelease release) {
    final info = state.toolchainInfo;
    final bool hasManifestOrDiskState =
        state.installedReleaseAssets.isNotEmpty ||
        state.updateAvailableAssets.isNotEmpty;

    if (info == null && !hasManifestOrDiskState) {
      return release.essentialAssets;
    }

    bool isUpToDate(String id) {
      if (state.updateAvailableAssets.contains(id)) return false;
      if (state.installedReleaseAssets.contains(id)) return true;
      if (info == null) return false;
      return switch (id) {
        'rustc' || 'rust_std' || 'rust_src' => info.rustc.available,
        'cargo' => info.cargo.available,
        'rust_analyzer' || 'clippy_fmt' => info.rustAnalyzer.available,
        _ => false,
      };
    }

    return release.essentialAssets
        .where((asset) => !isUpToDate(asset.id))
        .toList();
  }

  /// Install every missing (or all) component(s) of the latest release.
  ///
  /// Downloads run in parallel up to [toolchainMaxConcurrentDownloadsProvider];
  /// extractions remain strictly serialized via [_extractLock].
  Future<bool> downloadAndInstallAllReleaseAssets({
    String? installDirectory,
    bool onlyMissing = false,
  }) async {
    if (_isDisposed) return false;

    final release = state.latestRelease;
    if (release == null) {
      state = state.copyWith(
        releaseError:
            state.releaseError ??
            'No toolchain release has been discovered yet.',
      );
      return false;
    }

    final assets = onlyMissing
        ? missingReleaseAssets(release)
        : release.essentialAssets;
    if (assets.isEmpty) {
      state = state.copyWith(
        releaseError: 'The latest release publishes no installable component.',
      );
      return false;
    }

    // Include any missing transitive prerequisites required by the selection.
    final expanded = <String, ToolchainReleaseAsset>{};
    for (final asset in assets) {
      for (final prereq in release.resolveMissingDependencies(
        asset,
        state.installedReleaseAssets,
      )) {
        expanded.putIfAbsent(prereq.id, () => prereq);
      }
      expanded.putIfAbsent(asset.id, () => asset);
    }

    return _installAssetDag(
      expanded.values.toList(growable: false),
      release: release,
      installDirectory: installDirectory,
    );
  }

  /// Schedules [assets] respecting `effectiveRequires` edges, running up to
  /// `maxConcurrentDownloads` archive downloads in parallel while extracting
  /// one archive at a time.
  Future<bool> _installAssetDag(
    List<ToolchainReleaseAsset> assets, {
    required ToolchainRelease? release,
    required String? installDirectory,
    ToolchainReleaseAsset? requestedRoot,
  }) async {
    if (_isDisposed) return false;
    if (assets.isEmpty) return true;

    // Validate cycles and missing prerequisite definitions upfront.
    final targetsById = <String, ToolchainReleaseAsset>{
      for (final asset in assets) asset.id: asset,
    };
    final effectiveDeps = <String, List<String>>{};
    for (final asset in assets) {
      final deps = release == null
          ? asset.requires
          : release.effectiveRequires(asset);
      effectiveDeps[asset.id] = deps;
    }

    final cycle = _findCycle(targetsById.keys, effectiveDeps);
    if (cycle != null) {
      final offender = targetsById[cycle.last] ?? requestedRoot ?? assets.first;
      return _failReleaseAsset(
        offender,
        'The release declares a cyclic dependency: ${cycle.join(' → ')}',
      );
    }

    for (final asset in assets) {
      for (final reqId in effectiveDeps[asset.id] ?? const <String>[]) {
        if (state.installedReleaseAssets.contains(reqId) &&
            !targetsById.containsKey(reqId)) {
          continue;
        }
        if (targetsById.containsKey(reqId)) continue;
        final known = release?.assetById(reqId);
        if (known == null) {
          return _failReleaseAsset(
            asset,
            'The release does not publish "$reqId", which is required by '
            '${asset.name}.',
          );
        }
        // Pull in missing prerequisite not yet in targetsById.
        targetsById[known.id] = known;
        effectiveDeps[known.id] = release!.effectiveRequires(known);
      }
    }

    // Track remaining work (skipping already-installed non-update items).
    final pending = <String>{
      for (final asset in targetsById.values)
        if (!state.installedReleaseAssets.contains(asset.id) ||
            state.updateAvailableAssets.contains(asset.id))
          asset.id,
    };
    if (pending.isEmpty) return true;

    final int maxConcurrent = _maxConcurrentDownloads();
    final completers = <String, Completer<bool>>{};
    final started = <String>{};
    final failed = <String>{};
    final succeeded = <String>{};

    // Wait for any already in-flight install for overlapping targets.
    final initialStatuses = <String, String>{};
    final initialProgress = <String, double>{};
    for (final id in pending) {
      if (_inFlightInstalls.containsKey(id)) continue;
      if (!state.activeReleaseDownloads.contains(id)) {
        initialProgress[id] = 0.0;
        initialStatuses[id] = 'Queued...';
      }
    }
    if (initialStatuses.isNotEmpty && !_isDisposed) {
      state = state.copyWith(
        activeReleaseDownloads: <String>{
          ...state.activeReleaseDownloads,
          ...initialStatuses.keys,
        },
        releaseProgress: <String, double>{
          ...state.releaseProgress,
          ...initialProgress,
        },
        releaseStatus: <String, String>{
          ...state.releaseStatus,
          ...initialStatuses,
        },
      );
    }

    final workerDone = Completer<void>();
    var activeWorkers = 0;
    var aborted = false;

    bool depsReady(String id) {
      final deps = effectiveDeps[id] ?? const <String>[];
      for (final dep in deps) {
        if (pending.contains(dep)) {
          if (!succeeded.contains(dep)) return false;
        }
      }
      return true;
    }

    bool depsFailed(String id) {
      final deps = effectiveDeps[id] ?? const <String>[];
      return deps.any(failed.contains);
    }

    void failDependents() {
      bool changed = true;
      while (changed) {
        changed = false;
        for (final id in pending) {
          if (started.contains(id) ||
              failed.contains(id) ||
              succeeded.contains(id)) {
            continue;
          }
          if (depsFailed(id)) {
            failed.add(id);
            changed = true;
            final asset = targetsById[id]!;
            final reason =
                state.releaseError ?? 'A required prerequisite failed.';
            _failReleaseAsset(asset, reason);
            _removeActive(id);
          }
        }
      }
    }

    void pump() {
      failDependents();

      while (!aborted && !_isDisposed && activeWorkers < maxConcurrent) {
        final readyId = pending.firstWhereOrNull(
          (id) =>
              !started.contains(id) &&
              !failed.contains(id) &&
              !succeeded.contains(id) &&
              depsReady(id),
        );
        if (readyId == null) break;

        started.add(readyId);
        activeWorkers++;
        final asset = targetsById[readyId]!;

        final existingFlight = _inFlightInstalls[readyId];
        final Future<bool> job =
            existingFlight ??
            _downloadAndExtractOne(
              asset,
              releaseTag: release?.tag,
              installDirectory: installDirectory,
              isAborted: () => aborted,
              markAborted: () => aborted = true,
            );
        if (existingFlight == null) {
          final c = Completer<bool>();
          completers[readyId] = c;
          _inFlightInstalls[readyId] = c.future;
        }

        unawaited(
          job
              .then((ok) {
                if (existingFlight == null) {
                  _inFlightInstalls.remove(readyId);
                  completers[readyId]?.complete(ok);
                }
                activeWorkers--;
                if (ok) {
                  succeeded.add(readyId);
                } else {
                  failed.add(readyId);
                  aborted = true;
                }
                _removeActive(readyId);
                pump();
              })
              .catchError((Object error) {
                if (existingFlight == null) {
                  _inFlightInstalls.remove(readyId);
                  completers[readyId]?.complete(false);
                }
                activeWorkers--;
                failed.add(readyId);
                aborted = true;
                _failReleaseAsset(asset, 'The installation failed: $error');
                _removeActive(readyId);
                pump();
              }),
        );
      }

      if (activeWorkers == 0) {
        // Clear any leftover queued markers if aborted early.
        if (aborted || _isDisposed) {
          for (final id in pending) {
            if (!succeeded.contains(id) && !failed.contains(id)) {
              _removeActive(id);
            }
          }
        }
        if (!workerDone.isCompleted) workerDone.complete();
      }
    }

    pump();
    await workerDone.future;

    return failed.isEmpty &&
        !aborted &&
        pending.every((id) => succeeded.contains(id));
  }

  /// Downloads [asset] outside [_extractLock], then acquires [_extractLock]
  /// solely to unpack and persist the install manifest.
  Future<bool> _downloadAndExtractOne(
    ToolchainReleaseAsset asset, {
    required String? releaseTag,
    required String? installDirectory,
    required bool Function() isAborted,
    required void Function() markAborted,
  }) async {
    final digest = asset.sha256?.trim();
    if (digest == null || digest.isEmpty) {
      return _failReleaseAsset(
        asset,
        'The release does not publish a checksum for ${asset.name}; '
        'refusing to install an unverified archive.',
      );
    }

    File? archive;
    var phase = 'download';
    var reusedCache = false;
    var keepAfterFinish = _keepDownloadedArchives();

    try {
      final service = await _releaseService();
      if (service == null) {
        return _failReleaseAsset(asset, 'The toolchain manager was closed.');
      }
      if (_isDisposed) return false;

      final Directory downloadDirectory;
      try {
        downloadDirectory = await _resolveDownloadDirectory();
      } on ToolchainReleaseException catch (error) {
        return _failReleaseAsset(asset, error.message);
      }

      final targetDirectory = await _resolveInstallDirectory(
        installDirectory,
        asset.installPath,
      );

      final throttle = _progressThrottles.putIfAbsent(
        asset.id,
        _ProgressThrottle.new,
      )..reset();

      archive = File(
        p.join(downloadDirectory.path, safeArchiveFileName(asset)),
      );

      // Reuse an existing verified local archive if present on disk.
      if (archive.existsSync()) {
        _setStatus(asset, 'Checking cached archive...');
        try {
          final existingHash = await ref.read(toolchainFileHasherProvider)(
            path: archive.path,
          );
          if (existingHash.trim().toLowerCase() == digest.toLowerCase()) {
            reusedCache = true;
            _reportProgress(
              asset,
              progress: 1.0,
              status: 'Restoring from cache...',
            );
          } else {
            _log.warning(
              'Cached archive for "${asset.id}" failed checksum; re-downloading.',
            );
            await _deleteQuietly(archive);
          }
        } catch (error) {
          _log.warning(
            'Could not verify cached archive for "${asset.id}": $error; re-downloading.',
          );
          await _deleteQuietly(archive);
        }
      }

      if (!reusedCache) {
        _setStatus(asset, 'Downloading...');

        final int limit = service.downloadSizeLimit(asset);
        await for (final progress
            in ref
                .read(toolchainArchiveDownloaderProvider)
                .call(
                  url: asset.downloadUrl,
                  destination: archive.path,
                  expectedSha256: digest,
                  maxBytes: BigInt.from(limit),
                )) {
          if (_isDisposed) break;
          switch (progress.stage) {
            case ToolchainStage.downloading:
              final int received = progress.received.toInt();
              final int total = progress.total.toInt();
              final double fraction = total > 0
                  ? (received / total).clamp(0.0, 1.0)
                  : 0.0;
              final int percent = (fraction * 100).toInt();
              if (!throttle.shouldNotify(percent)) continue;
              final String mb = (received / (1024 * 1024)).toStringAsFixed(1);
              _reportProgress(
                asset,
                progress: fraction,
                status: total > 0 ? '$mb MB ($percent%)' : '$mb MB',
              );
            case ToolchainStage.verifying:
              _setStatus(asset, 'Verifying...');
            case ToolchainStage.done:
              _setStatus(asset, 'Waiting to install...');
          }
        }
        if (_isDisposed) return false;
        if (!archive.existsSync()) {
          return _failReleaseAsset(
            asset,
            'The download of ${asset.name} did not produce an archive.',
          );
        }
      }

      phase = 'install';
      final archivePath = archive.path;
      return await _extractLock.synchronized(() async {
        if (_isDisposed || isAborted()) return false;
        _setStatus(
          asset,
          reusedCache ? 'Restoring from cache...' : 'Verifying & installing...',
        );
        final ToolchainInfo info;
        try {
          info = await installToolchainArchive(
            archivePath: archivePath,
            targetDir: targetDirectory,
            expectedSha256: digest,
          );
        } catch (_) {
          // Set abort before releasing `_extractLock` so queued downloads
          // waiting for the lock never start extracting after a failure.
          markAborted();
          rethrow;
        }
        if (_isDisposed) return false;

        final record = InstalledComponentRecord(
          id: asset.id,
          fileName: asset.fileName,
          sha256: digest.toLowerCase(),
          releaseTag: releaseTag,
          version: asset.version,
          installedAt: clock.now().toUtc(),
        );
        _manifestComponents[asset.id] = record;
        if (releaseTag != null && releaseTag.isNotEmpty) {
          _manifestReleaseTag = releaseTag;
        }
        final baseInstallDir = await _resolveInstallDirectory(
          installDirectory,
          null,
        );
        await _installStore.saveManifest(
          baseInstallDir,
          InstalledToolchainManifest(
            lastReleaseTag: _manifestReleaseTag,
            components: _manifestComponents,
          ),
        );

        _toolchainGeneration++;
        final nextUpdates = <String>{...state.updateAvailableAssets}
          ..remove(asset.id);
        state = state.copyWith(
          toolchainInfo: info,
          installedComponents:
              Map<String, InstalledComponentRecord>.unmodifiable(
                _manifestComponents,
              ),
          installedReleaseAssets: <String>{
            ...state.installedReleaseAssets,
            asset.id,
          },
          updateAvailableAssets: nextUpdates,
          releaseProgress: <String, double>{
            ...state.releaseProgress,
            asset.id: 1.0,
          },
          releaseStatus: <String, String>{
            ...state.releaseStatus,
            asset.id: reusedCache ? 'Restored from cache' : 'Installed',
          },
          releaseError: null,
        );
        return true;
      });
    } catch (error) {
      final message = _describeReleaseFailure(error, phase, asset.name);
      _log.warning('Failed to $phase the release asset "${asset.id}": $error');
      return _failReleaseAsset(asset, message);
    } finally {
      _progressThrottles.remove(asset.id);
      keepAfterFinish = _keepDownloadedArchives();
      if (archive != null && !keepAfterFinish && !reusedCache) {
        await _deleteQuietly(archive);
      }
      if (!_isDisposed) {
        await refreshCachedArchives();
      }
    }
  }

  /// Detects a dependency cycle within [nodeIds] using DFS.
  List<String>? _findCycle(
    Iterable<String> nodeIds,
    Map<String, List<String>> deps,
  ) {
    final visiting = <String>[];
    final visited = <String>{};
    final allowed = nodeIds.toSet();

    List<String>? dfs(String id) {
      final idx = visiting.indexOf(id);
      if (idx >= 0) {
        return <String>[...visiting.sublist(idx), id];
      }
      if (visited.contains(id)) return null;
      visiting.add(id);
      for (final next in deps[id] ?? const <String>[]) {
        if (!allowed.contains(next)) continue;
        final found = dfs(next);
        if (found != null) return found;
      }
      visiting.removeLast();
      visited.add(id);
      return null;
    }

    for (final id in nodeIds) {
      final found = dfs(id);
      if (found != null) return found;
    }
    return null;
  }

  /// Reconciles persisted manifest records, disk markers, and [release].
  ({Set<String> installed, Set<String> updates}) _reconcileInstalledState({
    required Map<String, InstalledComponentRecord> manifestComponents,
    required Set<String> diskFound,
    required ToolchainInfo? info,
    required ToolchainRelease? release,
  }) {
    final installed = <String>{};
    final updates = <String>{};

    final knownIds = <String>{
      ...manifestComponents.keys,
      ...diskFound,
      if (info?.rustc.available == true) 'rustc',
      if (info?.cargo.available == true) 'cargo',
      if (info?.rustAnalyzer.available == true) 'rust_analyzer',
    };

    for (final id in knownIds) {
      final record = manifestComponents[id];
      final hasBinary =
          diskFound.contains(id) ||
          (id == 'rustc' && info?.rustc.available == true) ||
          (id == 'cargo' && info?.cargo.available == true) ||
          (id == 'rust_analyzer' && info?.rustAnalyzer.available == true);

      // If the component has a known disk marker and disk probing ran (i.e.
      // non-empty disk or explicit probe), drop stale records whose binary was
      // deleted.
      if (record == null && !hasBinary) continue;
      if (record != null &&
          _installStore.hasDiskMarker(id) &&
          !hasBinary &&
          diskFound.isNotEmpty) {
        continue;
      }

      final releaseAsset = release?.assetById(id);
      final remoteDigest = releaseAsset?.sha256?.trim().toLowerCase();
      final localDigest = record?.sha256?.trim().toLowerCase();

      if (releaseAsset != null &&
          remoteDigest != null &&
          remoteDigest.isNotEmpty &&
          localDigest != null &&
          localDigest.isNotEmpty &&
          remoteDigest != localDigest) {
        updates.add(id);
      } else {
        installed.add(id);
      }
    }

    return (installed: installed, updates: updates);
  }

  int _maxConcurrentDownloads() {
    try {
      return ref
          .read(toolchainMaxConcurrentDownloadsProvider)
          .clamp(
            SettingsStore.minMaxConcurrentDownloads,
            SettingsStore.maxMaxConcurrentDownloads,
          );
    } catch (_) {
      return SettingsStore.defaultMaxConcurrentDownloads;
    }
  }

  bool _keepDownloadedArchives() {
    try {
      return ref.read(toolchainKeepDownloadedArchivesProvider);
    } catch (_) {
      return SettingsStore.defaultKeepDownloadedArchives;
    }
  }

  String? _downloadDirectoryForInspection() {
    final injected = ref.read(toolchainDownloadDirectoryProvider);
    if (injected != null) return injected.path;
    final paths = AppPathsService.currentOrNull;
    if (paths != null) {
      return p.join(paths.cacheDir.path, kToolchainDownloadDirectoryName);
    }
    return null;
  }

  Future<List<CachedToolchainArchive>> _loadCachedArchives(
    ToolchainRelease? release,
  ) async {
    try {
      final path = _downloadDirectoryForInspection();
      if (path == null) return const <CachedToolchainArchive>[];
      return await _installStore.listCachedArchives(path, release: release);
    } catch (error) {
      _log.warning('Could not inspect cached toolchain archives: $error');
      return const <CachedToolchainArchive>[];
    }
  }

  /// Refreshes the list of downloaded archive files in the cache directory.
  Future<void> refreshCachedArchives() async {
    if (_isDisposed) return;
    final archives = await _loadCachedArchives(state.latestRelease);
    if (_isDisposed) return;
    state = state.copyWith(cachedArchives: archives);
  }

  /// Removes a single downloaded archive or `.part` file from the cache dir.
  Future<bool> deleteCachedArchive(CachedToolchainArchive archive) async {
    if (_isDisposed) return false;
    try {
      final dir = await _resolveDownloadDirectory();
      final ok = await _installStore.deleteCachedArchive(
        archive.path,
        downloadDir: dir.path,
      );
      await refreshCachedArchives();
      return ok;
    } catch (error) {
      _log.warning('Could not delete cached archive: $error');
      return false;
    }
  }

  /// Removes all downloaded archives and `.part` files from the cache dir.
  Future<CachedArchivesClearReport> cleanUpDownloadedArchives() async {
    if (_isDisposed) return const CachedArchivesClearReport();
    try {
      final dir = await _resolveDownloadDirectory();
      final report = await _installStore.clearCachedArchives(dir.path);
      await refreshCachedArchives();
      return report;
    } catch (error) {
      _log.warning('Could not clean up cached archives: $error');
      return CachedArchivesClearReport(errors: <String>['$error']);
    }
  }

  /// Clears the installed manifest entry for [asset] and immediately restores
  /// it, reusing a matching cached archive if present on disk.
  Future<bool> repairAndRestoreComponent(
    ToolchainReleaseAsset asset, {
    String? installDirectory,
  }) async {
    if (_isDisposed) return false;
    await repairComponent(asset.id, installDirectory: installDirectory);
    if (_isDisposed) return false;
    return downloadAndInstallReleaseAsset(
      asset,
      installDirectory: installDirectory,
    );
  }

  Future<ToolchainRelease?> _loadCachedRelease() async {
    final support = _supportDirectoryForCache();
    if (support == null) return null;
    return _installStore.loadCachedRelease(support);
  }

  Future<void> _saveCachedRelease(ToolchainRelease release) async {
    final support = _supportDirectoryForCache();
    if (support == null) return;
    await _installStore.saveCachedRelease(support, release);
  }

  String? _supportDirectoryForCache() {
    final paths = AppPathsService.currentOrNull;
    if (paths != null) return paths.supportDir.path;
    final injectedDownload = ref.read(toolchainDownloadDirectoryProvider);
    return injectedDownload?.path;
  }

  void _removeActive(String assetId) {
    if (_isDisposed) return;
    if (!state.activeReleaseDownloads.contains(assetId)) return;
    state = state.copyWith(
      activeReleaseDownloads: <String>{...state.activeReleaseDownloads}
        ..remove(assetId),
    );
  }

  Future<ToolchainReleaseService?> _releaseService() async {
    if (_isDisposed) return null;
    final injected = ref.read(toolchainReleaseServiceProvider);
    if (injected != null) return injected;

    final existing = _ownedReleaseService;
    if (existing != null) return existing;

    final config = _config;
    String? token;
    if (config.useGithubToken) {
      try {
        token = await SecretStore.shared.githubToken();
      } catch (error) {
        _log.warning('Could not read the GitHub token: ${error.runtimeType}');
      }
    }
    if (_isDisposed) return null;

    return _ownedReleaseService ??= ToolchainReleaseService(
      repository: config.repository,
      tag: config.releaseTag,
      token: token,
    );
  }

  Future<Directory> _resolveDownloadDirectory() async {
    final injected = ref.read(toolchainDownloadDirectoryProvider);
    if (injected != null) return injected;

    try {
      final directory = await getTemporaryDirectory();
      return Directory(p.join(directory.path, 'rustdroid_toolchain_release'));
    } catch (error) {
      if (_isAndroid) {
        throw const ToolchainReleaseException(
          'The private download directory of the app is not available: '
          'the toolchain cannot be downloaded on this device.',
        );
      }
      _log.warning('Falling back to the system temp directory: $error');
      return Directory(
        p.join(Directory.systemTemp.path, 'rustdroid_toolchain_release'),
      );
    }
  }

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<String> _resolveInstallDirectory(
    String? explicit,
    String? installPath,
  ) async {
    final requested = explicit?.trim();
    final base = requested != null && requested.isNotEmpty
        ? requested
        : await _defaultInstallDirectory();

    final subdirectory = installPath?.trim();
    if (subdirectory == null || subdirectory.isEmpty) return base;
    if (_isUnsafeInstallPath(subdirectory)) {
      _log.warning('Ignoring the unsafe install path "$subdirectory".');
      return base;
    }
    return p.join(base, subdirectory);
  }

  /// Imports and installs a local toolchain archive (offline/side-load).
  ///
  /// [componentId] must be a known component id (e.g. rustc/cargo/rust_analyzer).
  /// [expectedSha256] should come from a trusted sidecar/manifest when available.
  Future<bool> installLocalArchive({
    required String archivePath,
    required String componentId,
    String? expectedSha256,
    String? installDirectory,
  }) async {
    if (_isDisposed) return false;
    if (_inFlightInstalls.containsKey(componentId)) {
      return false;
    }
    final completer = Completer<bool>();
    _inFlightInstalls[componentId] = completer.future;

    try {
      final file = File(archivePath);
      if (!await file.exists()) {
        state = state.copyWith(releaseError: 'Archive not found: $archivePath');
        if (!completer.isCompleted) completer.complete(false);
        return false;
      }

      final target = ToolchainReleaseAsset(
        id: componentId,
        name: p.basename(archivePath),
        fileName: p.basename(archivePath),
        downloadUrl: Uri.file(archivePath).toString(),
        sha256: expectedSha256 ?? '',
        sizeBytes: await file.length(),
        description: 'Local import',
        requires: const <String>[],
      );

      state = state.copyWith(
        releaseError: null,
        activeReleaseDownloads: <String>{
          ...state.activeReleaseDownloads,
          componentId,
        },
        releaseProgress: <String, double>{
          ...state.releaseProgress,
          componentId: 0.0,
        },
        releaseStatus: <String, String>{
          ...state.releaseStatus,
          componentId: 'Installing local archive...',
        },
      );

      final info = await _extractLock.synchronized(() async {
        final resolvedDir = await _resolveInstallDirectory(
          installDirectory,
          target.installPath,
        );
        _reportProgress(
          target,
          progress: 0.4,
          status: 'Verifying and extracting...',
        );
        final info = await installToolchainArchive(
          archivePath: archivePath,
          targetDir: resolvedDir,
          expectedSha256: expectedSha256,
        );

        final installDir = await _resolveInstallDirectory(
          installDirectory,
          null,
        );
        final manifest = await _installStore.loadManifest(installDir);
        _manifestComponents = Map<String, InstalledComponentRecord>.from(
          manifest.components,
        );
        _manifestReleaseTag = manifest.lastReleaseTag;
        _manifestComponents[componentId] = InstalledComponentRecord(
          id: componentId,
          fileName: p.basename(archivePath),
          sha256: expectedSha256?.trim().toLowerCase(),
          releaseTag: _manifestReleaseTag ?? 'local-import',
          installedAt: DateTime.now().toUtc(),
        );
        await _installStore.saveManifest(
          installDir,
          InstalledToolchainManifest(
            lastReleaseTag: _manifestReleaseTag,
            components: _manifestComponents,
          ),
        );
        return info;
      });

      if (_isDisposed) {
        if (!completer.isCompleted) completer.complete(false);
        return false;
      }
      final nextActive = Set<String>.from(state.activeReleaseDownloads)
        ..remove(componentId);
      final nextInstalled = Set<String>.from(state.installedReleaseAssets)
        ..add(componentId);
      final nextUpdates = Set<String>.from(state.updateAvailableAssets)
        ..remove(componentId);
      state = state.copyWith(
        toolchainInfo: info,
        activeReleaseDownloads: nextActive,
        installedReleaseAssets: nextInstalled,
        updateAvailableAssets: nextUpdates,
        installedComponents: Map<String, InstalledComponentRecord>.from(
          _manifestComponents,
        ),
        releaseProgress: <String, double>{
          ...state.releaseProgress,
          componentId: 1.0,
        },
        releaseStatus: <String, String>{
          ...state.releaseStatus,
          componentId: 'Installed (local import)',
        },
      );
      await loadToolchainInfo(customPath: installDirectory);
      if (!completer.isCompleted) completer.complete(true);
      return true;
    } catch (error) {
      if (_isDisposed) {
        if (!completer.isCompleted) completer.complete(false);
        return false;
      }
      final nextActive = Set<String>.from(state.activeReleaseDownloads)
        ..remove(componentId);
      state = state.copyWith(
        activeReleaseDownloads: nextActive,
        releaseStatus: <String, String>{
          ...state.releaseStatus,
          componentId: 'Failed: $error',
        },
        releaseError: _describeReleaseFailure(
          error,
          'install',
          p.basename(archivePath),
        ),
      );
      if (!completer.isCompleted) completer.complete(false);
      return false;
    } finally {
      _inFlightInstalls.remove(componentId);
    }
  }

  /// Marks a component as needing repair/reinstall without deleting unrelated
  /// user data or other toolchain components.
  Future<void> repairComponent(
    String assetId, {
    String? installDirectory,
  }) async {
    if (_isDisposed) return;
    await _extractLock.synchronized(() async {
      final installDir = await _resolveInstallDirectory(installDirectory, null);
      final manifest = await _installStore.loadManifest(installDir);
      _manifestComponents = Map<String, InstalledComponentRecord>.from(
        manifest.components,
      )..remove(assetId);
      _manifestReleaseTag = manifest.lastReleaseTag;
      await _installStore.saveManifest(
        installDir,
        InstalledToolchainManifest(
          lastReleaseTag: _manifestReleaseTag,
          components: _manifestComponents,
        ),
      );
    });

    if (_isDisposed) return;
    final nextInstalled = Set<String>.from(state.installedReleaseAssets)
      ..remove(assetId);
    final nextUpdates = Set<String>.from(state.updateAvailableAssets)
      ..remove(assetId);
    state = state.copyWith(
      installedReleaseAssets: nextInstalled,
      updateAvailableAssets: nextUpdates,
      installedComponents: Map<String, InstalledComponentRecord>.from(
        _manifestComponents,
      ),
      releaseProgress: <String, double>{...state.releaseProgress, assetId: 0.0},
      releaseStatus: <String, String>{
        ...state.releaseStatus,
        assetId: 'Marked for repair. Reinstall to restore this component.',
      },
    );
    await loadToolchainInfo(customPath: installDirectory);
  }

  bool _isUnsafeInstallPath(String installPath) {
    if (p.isAbsolute(installPath) || p.windows.isAbsolute(installPath)) {
      return true;
    }
    if (_kWindowsDrivePattern.hasMatch(installPath)) return true;
    return p.posix.split(installPath).contains('..') ||
        p.windows.split(installPath).contains('..');
  }

  Future<String> _defaultInstallDirectory() async {
    final paths = AppPathsService.currentOrNull;
    if (paths != null) return paths.toolchainDir.path;
    return defaultToolchainInstallDirectory;
  }

  bool _failReleaseAsset(ToolchainReleaseAsset asset, String message) {
    _log.warning(
      'Refusing to install the release asset "${asset.id}": $message',
    );
    if (!_isDisposed) {
      state = state.copyWith(
        releaseStatus: <String, String>{
          ...state.releaseStatus,
          asset.id: 'Failed: $message',
        },
        releaseError: message,
      );
    }
    return false;
  }

  void _setStatus(ToolchainReleaseAsset asset, String status) {
    if (_isDisposed) return;
    state = state.copyWith(
      releaseStatus: <String, String>{...state.releaseStatus, asset.id: status},
    );
  }

  void _reportProgress(
    ToolchainReleaseAsset asset, {
    required double progress,
    required String status,
  }) {
    if (_isDisposed) return;
    state = state.copyWith(
      releaseProgress: <String, double>{
        ...state.releaseProgress,
        asset.id: progress,
      },
      releaseStatus: <String, String>{...state.releaseStatus, asset.id: status},
    );
  }

  String _describeReleaseFailure(Object error, String phase, String assetName) {
    final text = error.toString();
    if (text.contains('flutter_rust_bridge has not been initialized')) {
      return 'The native toolchain installer is not available on this device.';
    }

    final detail = error is ToolchainReleaseException ? error.message : text;
    if (phase == 'download') {
      return 'The download of "$assetName" failed: $detail';
    }
    return 'The installation of "$assetName" failed: $detail';
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException catch (error) {
      _log.warning('Failed to remove the downloaded archive: $error');
    }
  }
}

/// The plain file name [asset] is downloaded as.
@visibleForTesting
String safeArchiveFileName(ToolchainReleaseAsset asset) {
  final String name = asset.fileName.trim();
  if (name.isEmpty ||
      name == '.' ||
      name == '..' ||
      p.posix.basename(name) != name ||
      p.windows.basename(name) != name) {
    throw ToolchainReleaseException(
      'The release asset "${asset.id}" has an unsafe file name "$name".',
    );
  }
  return name;
}

/// Throttles progress notifications per download.
class _ProgressThrottle {
  int? _reportedPercent;
  DateTime? _reportedAt;

  void reset() {
    _reportedPercent = null;
    _reportedAt = null;
  }

  bool shouldNotify(int percent) {
    if (percent == _reportedPercent) return false;

    final DateTime now = clock.now();
    final reportedAt = _reportedAt;
    if (reportedAt != null &&
        now.difference(reportedAt) < _kProgressNotificationInterval) {
      return false;
    }

    _reportedPercent = percent;
    _reportedAt = now;
    return true;
  }
}
