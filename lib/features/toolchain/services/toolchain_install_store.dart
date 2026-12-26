import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/services/app_logger.dart';
import '../models/toolchain_release.dart';

final Logger _log = appLogger('toolchain.install_store');

/// File stored inside the toolchain directory tracking installed components.
const String kInstalledManifestFileName = '.rustdroid-installed.json';

/// File stored in the app support directory caching the last fetched release.
const String kCachedReleaseFileName = 'toolchain-release-cache.json';

/// Metadata recorded when a toolchain component archive finishes installing.
class InstalledComponentRecord {
  const InstalledComponentRecord({
    required this.id,
    required this.fileName,
    this.sha256,
    this.releaseTag,
    this.version,
    this.installedAt,
  });

  final String id;
  final String fileName;
  final String? sha256;
  final String? releaseTag;
  final String? version;
  final DateTime? installedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'fileName': fileName,
    if (sha256 != null) 'sha256': sha256,
    if (releaseTag != null) 'releaseTag': releaseTag,
    if (version != null) 'version': version,
    if (installedAt != null)
      'installedAt': installedAt!.toUtc().toIso8601String(),
  };

  factory InstalledComponentRecord.fromJson(
    String fallbackId,
    Map<String, dynamic> json,
  ) {
    final installedRaw = json['installedAt'];
    return InstalledComponentRecord(
      id: (json['id'] as String?)?.trim().isNotEmpty == true
          ? (json['id'] as String).trim()
          : fallbackId,
      fileName: json['fileName'] as String? ?? '',
      sha256: (json['sha256'] as String?)?.trim().toLowerCase(),
      releaseTag: json['releaseTag'] as String?,
      version: (json['version'] as String?)?.trim().isNotEmpty == true
          ? (json['version'] as String).trim()
          : null,
      installedAt: installedRaw is String
          ? DateTime.tryParse(installedRaw)
          : null,
    );
  }
}

/// Snapshot persisted to `<toolchain_dir>/.rustdroid-installed.json`.
class InstalledToolchainManifest {
  const InstalledToolchainManifest({
    this.schemaVersion = 1,
    this.lastReleaseTag,
    this.components = const <String, InstalledComponentRecord>{},
  });

  final int schemaVersion;
  final String? lastReleaseTag;
  final Map<String, InstalledComponentRecord> components;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'schemaVersion': schemaVersion,
    if (lastReleaseTag != null) 'lastReleaseTag': lastReleaseTag,
    'components': <String, dynamic>{
      for (final entry in components.entries) entry.key: entry.value.toJson(),
    },
  };

  factory InstalledToolchainManifest.fromJson(Map<String, dynamic> json) {
    final rawComponents = json['components'];
    final components = <String, InstalledComponentRecord>{};
    if (rawComponents is Map<String, dynamic>) {
      for (final entry in rawComponents.entries) {
        final value = entry.value;
        if (value is Map<String, dynamic>) {
          components[entry.key] = InstalledComponentRecord.fromJson(
            entry.key,
            value,
          );
        }
      }
    }
    return InstalledToolchainManifest(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      lastReleaseTag: json['lastReleaseTag'] as String?,
      components: Map<String, InstalledComponentRecord>.unmodifiable(
        components,
      ),
    );
  }
}

/// Describes a downloaded archive (or partial transfer) present in the
/// toolchain download cache directory.
class CachedToolchainArchive {
  const CachedToolchainArchive({
    required this.path,
    required this.fileName,
    required this.sizeBytes,
    required this.isPartial,
    this.matchedAssetId,
    this.matchedAssetName,
    this.modifiedAt,
  });

  final String path;
  final String fileName;
  final int sizeBytes;
  final bool isPartial;
  final String? matchedAssetId;
  final String? matchedAssetName;
  final DateTime? modifiedAt;

  double get sizeMb => sizeBytes / (1024 * 1024);
}

/// Summary returned after cleaning up downloaded toolchain archives.
class CachedArchivesClearReport {
  const CachedArchivesClearReport({
    this.deletedCount = 0,
    this.freedBytes = 0,
    this.errors = const <String>[],
  });

  final int deletedCount;
  final int freedBytes;
  final List<String> errors;

  double get freedMb => freedBytes / (1024 * 1024);
  bool get isSuccess => errors.isEmpty;
}

/// Reads and writes persisted toolchain install metadata and release cache.
class ToolchainInstallStore {
  const ToolchainInstallStore();

  File _manifestFile(String toolchainDir) =>
      File(p.join(toolchainDir, kInstalledManifestFileName));

  File _releaseCacheFile(String supportDir) =>
      File(p.join(supportDir, kCachedReleaseFileName));

  /// Loads the installed manifest from [toolchainDir], returning an empty
  /// manifest when missing or unreadable.
  Future<InstalledToolchainManifest> loadManifest(String toolchainDir) async {
    final file = _manifestFile(toolchainDir);
    try {
      if (!file.existsSync()) {
        return const InstalledToolchainManifest();
      }
      final raw = file.readAsStringSync();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const InstalledToolchainManifest();
      }
      return InstalledToolchainManifest.fromJson(decoded);
    } catch (error) {
      _log.warning('Failed to read installed toolchain manifest: $error');
      return const InstalledToolchainManifest();
    }
  }

  /// Atomically writes [manifest] inside [toolchainDir].
  Future<void> saveManifest(
    String toolchainDir,
    InstalledToolchainManifest manifest,
  ) async {
    try {
      final dir = Directory(toolchainDir);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _writeAtomicSync(
        _manifestFile(toolchainDir),
        const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
      );
    } catch (error) {
      _log.warning('Failed to save installed toolchain manifest: $error');
    }
  }

  /// Loads the cached [ToolchainRelease] from [supportDir], or `null`.
  Future<ToolchainRelease?> loadCachedRelease(String supportDir) async {
    final file = _releaseCacheFile(supportDir);
    try {
      if (!file.existsSync()) return null;
      final raw = file.readAsStringSync();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final release = ToolchainRelease.fromCacheJson(decoded);
      return release.tag.isEmpty ? null : release;
    } catch (error) {
      _log.warning('Failed to read cached toolchain release: $error');
      return null;
    }
  }

  /// Atomically saves [release] in [supportDir].
  Future<void> saveCachedRelease(
    String supportDir,
    ToolchainRelease release,
  ) async {
    try {
      final dir = Directory(supportDir);
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _writeAtomicSync(
        _releaseCacheFile(supportDir),
        jsonEncode(release.toCacheJson()),
      );
    } catch (error) {
      _log.warning('Failed to cache toolchain release: $error');
    }
  }

  /// Checks which known components have expected marker files inside
  /// [toolchainDir] (fallback for pre-manifest installs and sanity check when
  /// a user deletes binaries).
  Set<String> probeInstalledComponentsOnDisk(String toolchainDir) {
    final dir = Directory(toolchainDir);
    if (!dir.existsSync()) return const <String>{};

    bool exists(String relative) =>
        FileSystemEntity.typeSync(p.join(toolchainDir, relative)) !=
        FileSystemEntityType.notFound;

    bool anyExists(List<String> relatives) => relatives.any(exists);

    final found = <String>{};
    if (exists('bin/rustc')) found.add('rustc');
    if (exists('bin/cargo')) found.add('cargo');
    if (exists('bin/rust-analyzer')) found.add('rust_analyzer');
    if (anyExists(const [
      'bin/clang',
      'bin/clang-20',
      'bin/clang-21',
      'bin/clang-22',
      'bin/clang-23',
    ])) {
      found.add('clang_toolchain');
    }
    if (anyExists(const ['bin/ld.lld', 'bin/lld'])) {
      found.add('linker_tools');
    }
    if (exists('bin/git')) found.add('git_aarch64');
    if (exists('bin/curl')) found.add('curl_aarch64');
    if (anyExists(const ['bin/bash', 'bin/busybox'])) {
      found.add('shell_utils');
    }
    if (anyExists(const ['bin/clippy-driver', 'bin/rustfmt'])) {
      found.add('clippy_fmt');
    }
    if (anyExists(const [
      'lib/rustlib/aarch64-linux-android/lib',
      'lib/rustlib',
    ])) {
      found.add('rust_std');
    }
    if (exists('lib/rustlib/src/rust/library')) {
      found.add('rust_src');
    }
    return found;
  }

  /// Returns `true` when [componentId] has a known on-disk marker.
  bool hasDiskMarker(String componentId) => const <String>{
    'rustc',
    'cargo',
    'rust_analyzer',
    'clang_toolchain',
    'linker_tools',
    'git_aarch64',
    'curl_aarch64',
    'shell_utils',
    'clippy_fmt',
    'rust_std',
    'rust_src',
  }.contains(componentId);

  /// Lists downloaded archive files and `.part` transfers inside [downloadDir].
  Future<List<CachedToolchainArchive>> listCachedArchives(
    String downloadDir, {
    ToolchainRelease? release,
  }) async {
    final dir = Directory(downloadDir);
    if (!dir.existsSync()) return const <CachedToolchainArchive>[];

    final assetsByFileName = <String, ToolchainReleaseAsset>{};
    if (release != null) {
      for (final asset in release.assets) {
        if (asset.fileName.isNotEmpty) {
          assetsByFileName[asset.fileName.toLowerCase()] = asset;
        }
      }
    }

    final result = <CachedToolchainArchive>[];
    try {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final fileName = p.basename(entity.path);
        final lower = fileName.toLowerCase();
        final isPartial = lower.endsWith('.part');
        final isArchive =
            lower.endsWith('.tar.xz') || lower.endsWith('.zip') || isPartial;
        if (!isArchive) continue;

        final stat = entity.statSync();
        ToolchainReleaseAsset? matched = assetsByFileName[lower];
        if (matched == null && isPartial) {
          for (final entry in assetsByFileName.entries) {
            if (lower.startsWith('${entry.key}.')) {
              matched = entry.value;
              break;
            }
          }
        }
        result.add(
          CachedToolchainArchive(
            path: entity.path,
            fileName: fileName,
            sizeBytes: stat.size,
            isPartial: isPartial,
            matchedAssetId: matched?.id,
            matchedAssetName: matched?.name,
            modifiedAt: stat.modified,
          ),
        );
      }
    } catch (error) {
      _log.warning('Failed to list cached toolchain archives: $error');
    }

    result.sort((a, b) {
      if (a.isPartial != b.isPartial) return a.isPartial ? 1 : -1;
      return a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase());
    });
    return List<CachedToolchainArchive>.unmodifiable(result);
  }

  /// Safely deletes a single cached archive inside [downloadDir].
  Future<bool> deleteCachedArchive(
    String path, {
    required String downloadDir,
  }) async {
    final normalizedRoot = p.normalize(downloadDir);
    final normalizedPath = p.normalize(path);
    if (!p.isWithin(normalizedRoot, normalizedPath)) {
      _log.warning('Refusing to delete archive outside download dir: $path');
      return false;
    }
    try {
      final file = File(normalizedPath);
      if (!file.existsSync()) return false;
      final type = FileSystemEntity.typeSync(
        normalizedPath,
        followLinks: false,
      );
      if (type != FileSystemEntityType.file) return false;
      file.deleteSync();
      return true;
    } catch (error) {
      _log.warning('Failed to delete cached archive "$path": $error');
      return false;
    }
  }

  /// Deletes all downloaded toolchain archive files and `.part` transfers in
  /// [downloadDir].
  Future<CachedArchivesClearReport> clearCachedArchives(
    String downloadDir,
  ) async {
    final archives = await listCachedArchives(downloadDir);
    var deletedCount = 0;
    var freedBytes = 0;
    final errors = <String>[];

    for (final archive in archives) {
      final ok = await deleteCachedArchive(
        archive.path,
        downloadDir: downloadDir,
      );
      if (ok) {
        deletedCount++;
        freedBytes += archive.sizeBytes;
      } else {
        errors.add('Could not remove ${archive.fileName}');
      }
    }

    return CachedArchivesClearReport(
      deletedCount: deletedCount,
      freedBytes: freedBytes,
      errors: List<String>.unmodifiable(errors),
    );
  }

  void _writeAtomicSync(File target, String content) {
    final tmp = File('${target.path}.tmp');
    tmp.writeAsStringSync(content, flush: true);
    if (target.existsSync()) {
      target.deleteSync();
    }
    tmp.renameSync(target.path);
  }
}
