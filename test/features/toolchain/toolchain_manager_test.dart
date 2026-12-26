import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/features/toolchain/models/toolchain_release.dart';
import 'package:rustdroid/features/toolchain/pages/toolchain_manager_page.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_install_store.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_release_service.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

const String _repository = 'owner/repo';
const String _releaseTag = 'clang-toolchain-v1.0.0';
const String _clangDigest =
    '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';
const String _rustDigest =
    '5e884898da28047151d0e56f8dc6292773603d0d6aabbdd62a11ef721d1542d8';
const String _linkerDigest =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const String _alphaDigest =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _betaDigest =
    'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const String _gammaDigest =
    'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
const String _deltaDigest =
    'dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd';

/// Builds a GitHub `releases/latest` payload.
Map<String, dynamic> _releasePayload({
  String tag = _releaseTag,
  List<Map<String, dynamic>> assets = const <Map<String, dynamic>>[],
}) {
  return <String, dynamic>{
    'tag_name': tag,
    'name': 'Clang Toolchain v1.0.0',
    'published_at': '2026-10-20T12:00:00Z',
    'html_url': 'https://github.com/owner/repo/releases/tag/$tag',
    'assets': assets,
  };
}

/// Builds a GitHub release asset payload.
Map<String, dynamic> _assetPayload(
  String fileName, {
  Object? size = 1048576,
  Object? digest,
}) {
  return <String, dynamic>{
    'name': fileName,
    'size': size,
    'digest': digest,
    'browser_download_url':
        'https://github.com/owner/repo/releases/download/$_releaseTag/$fileName',
  };
}

/// Builds a `toolchain-release.json` manifest payload.
///
/// The [assets] are appended to the components every release publishes.
/// The [clangInstallPath] is the sub directory the clang toolchain is
/// installed into, the release manifest declares it for every component.
Map<String, dynamic> _manifestPayload({
  List<Map<String, dynamic>> assets = const <Map<String, dynamic>>[],
  String clangInstallPath = '',
  String? clangDigest,
}) {
  return <String, dynamic>{
    'version': '1.0.0',
    'tag': _releaseTag,
    'assets': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'clang_toolchain',
        'file': 'clang_toolchain_aarch64.zip',
        'name': 'Clang Toolchain (aarch64)',
        'sha256': clangDigest ?? _clangDigest,
        'sizeBytes': 1048576,
        'description': 'LLVM/Clang compiler toolchain for aarch64 Android.',
        'installPath': clangInstallPath,
      },
      <String, dynamic>{
        'id': 'rust_aarch64',
        'file': 'rust_aarch64.zip',
        'name': 'Rust Compiler & Cargo (aarch64)',
        'sha256': _rustDigest,
        'sizeBytes': 2097152,
        'description': 'rustc, cargo and the aarch64 standard library.',
        'installPath': '',
      },
      ...assets,
    ],
  };
}

/// The manifest entries of two components that require each other.
///
/// The relation is cyclic, a manifest like this must not make the app
/// install the components over and over again.
List<Map<String, dynamic>> _cyclicManifestEntries() {
  return <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'alpha',
      'file': 'alpha.zip',
      'name': 'Alpha',
      'sha256': _alphaDigest,
      'sizeBytes': 1048576,
      'description': 'The first component of the cycle.',
      'installPath': '',
      'requires': <String>['beta'],
    },
    <String, dynamic>{
      'id': 'beta',
      'file': 'beta.zip',
      'name': 'Beta',
      'sha256': _betaDigest,
      'sizeBytes': 1048576,
      'description': 'The second component of the cycle.',
      'installPath': '',
      'requires': <String>['alpha'],
    },
  ];
}

/// The manifest entry of the `linker_tools` component.
///
/// The component requires the `clang_toolchain` component, exactly like the
/// manifest the CI pipeline publishes.
Map<String, dynamic> _linkerManifestEntry() {
  return <String, dynamic>{
    'id': 'linker_tools',
    'file': 'linker_tools.zip',
    'name': 'Linker Tools',
    'sha256': _linkerDigest,
    'sizeBytes': 1048576,
    'description': 'The LLVM linker and the binutils of the toolchain.',
    'installPath': '',
    'requires': <String>['clang_toolchain'],
  };
}

/// The manifest entries of a diamond shaped dependency relation.
///
/// `alpha` requires `beta` and `gamma`, both of them require `delta`. The
/// shared component must be installed exactly once, even though two
/// components depend on it.
List<Map<String, dynamic>> _diamondManifestEntries() {
  return <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'alpha',
      'file': 'alpha.zip',
      'name': 'Alpha',
      'sha256': _alphaDigest,
      'sizeBytes': 1048576,
      'description': 'The component that requires two other components.',
      'installPath': '',
      'requires': <String>['beta', 'gamma'],
    },
    <String, dynamic>{
      'id': 'beta',
      'file': 'beta.zip',
      'name': 'Beta',
      'sha256': _betaDigest,
      'sizeBytes': 1048576,
      'description': 'The first component that requires the shared one.',
      'installPath': '',
      'requires': <String>['delta'],
    },
    <String, dynamic>{
      'id': 'gamma',
      'file': 'gamma.zip',
      'name': 'Gamma',
      'sha256': _gammaDigest,
      'sizeBytes': 1048576,
      'description': 'The second component that requires the shared one.',
      'installPath': '',
      'requires': <String>['delta'],
    },
    <String, dynamic>{
      'id': 'delta',
      'file': 'delta.zip',
      'name': 'Delta',
      'sha256': _deltaDigest,
      'sizeBytes': 1048576,
      'description': 'The component both of them require.',
      'installPath': '',
      'requires': <String>[],
    },
  ];
}

/// Builds a client that serves the latest release, its manifest and the
/// assets themselves.
///
/// The requested URLs are recorded in [requests] when it is given.
MockClient _releaseClient({
  List<Map<String, dynamic>> assets = const <Map<String, dynamic>>[],
  bool withManifest = true,
  bool withDigests = true,
  bool publishClang = true,
  Map<String, dynamic>? manifest,
  List<String>? requests,
  int assetStatus = 200,
}) {
  final published = <Map<String, dynamic>>[
    if (publishClang)
      _assetPayload(
        'clang_toolchain_aarch64.zip',
        digest: withDigests ? 'sha256:$_clangDigest' : null,
      ),
    _assetPayload(
      'rust_aarch64.zip',
      size: 2097152,
      digest: withDigests ? 'sha256:$_rustDigest' : null,
    ),
    _assetPayload('SHA256SUMS', size: 512),
    if (withManifest) _assetPayload('toolchain-release.json', size: 1024),
    ...assets,
  ];

  return MockClient((request) async {
    final url = request.url.toString();
    requests?.add(url);
    if (url.contains('/releases/latest')) {
      return http.Response(jsonEncode(_releasePayload(assets: published)), 200);
    }
    if (url.endsWith('toolchain-release.json')) {
      return http.Response(jsonEncode(manifest ?? _manifestPayload()), 200);
    }
    if (assetStatus != 200) {
      return http.Response('the asset is not available', assetStatus);
    }
    // The asset payload itself.
    return http.Response.bytes(<int>[1, 2, 3, 4], 200);
  });
}

/// Builds a client whose release lookup always fails.
MockClient _failingClient() {
  return MockClient(
    (request) async => http.Response('{"message": "Not Found"}', 404),
  );
}

/// A recorded call of the native installer.
class _InstallCall {
  _InstallCall({
    required this.zipPath,
    required this.targetDir,
    required this.expectedSha256,
    required this.startedAt,
  });

  /// The archive the installer was asked to unpack.
  final String zipPath;

  /// The directory the archive was installed into.
  final String targetDir;

  /// The digest the installer was asked to verify.
  final String? expectedSha256;

  /// The moment the installation started.
  final DateTime startedAt;

  /// The moment the installation finished.
  DateTime? finishedAt;
}

/// A fake native API that records the calls of the toolchain installer.
///
/// Every member that is not implemented explicitly is forwarded to
/// [noSuchMethod], which reports it as an unimplemented member.
///
/// The native API only offers the verified installer: the unverified
/// in-memory installer does not exist any more, so the app cannot install an
/// archive without checking its digest.
class _FakeRustLibApi implements RustLibApi {
  /// The calls of the verified installer.
  final List<_InstallCall> installCalls = <_InstallCall>[];

  /// The number of toolchain queries.
  int toolchainInfoCalls = 0;

  /// The error the installer reports, `null` when the installation succeeds.
  Object? installError;

  /// The time the installer needs.
  Duration installDelay = Duration.zero;

  /// The highest number of installations that ran at the same time.
  int maxConcurrentInstalls = 0;

  int _runningInstalls = 0;

  /// The toolchain the queries report.
  ToolchainInfo toolchainInfo = _noToolchain();

  /// Forgets the recorded calls and the configured behaviour.
  void reset() {
    installCalls.clear();
    toolchainInfoCalls = 0;
    installError = null;
    installDelay = Duration.zero;
    maxConcurrentInstalls = 0;
    _runningInstalls = 0;
    toolchainInfo = _noToolchain();
  }

  @override
  Future<ToolchainInfo> crateApiToolchainInstallToolchainArchive({
    required String archivePath,
    required String targetDir,
    String? expectedSha256,
  }) async {
    final call = _InstallCall(
      zipPath: archivePath,
      targetDir: targetDir,
      expectedSha256: expectedSha256,
      startedAt: DateTime.now(),
    );
    installCalls.add(call);

    _runningInstalls++;
    if (_runningInstalls > maxConcurrentInstalls) {
      maxConcurrentInstalls = _runningInstalls;
    }

    try {
      if (installDelay > Duration.zero) {
        await Future<void>.delayed(installDelay);
      }
      final error = installError;
      if (error != null) throw error;

      return ToolchainInfo(
        installPath: targetDir,
        diskUsageMb: BigInt.from(1024),
        rustc: const ToolInfo(available: true, version: '1.85.0'),
        cargo: const ToolInfo(available: true, version: '1.85.0'),
        rustAnalyzer: const ToolInfo(
          available: true,
          version: '2024-01-01',
        ),
      );
    } finally {
      _runningInstalls--;
      call.finishedAt = DateTime.now();
    }
  }

  @override
  Future<ToolchainInfo> crateApiToolchainGetToolchainInfo({
    String? customPath,
  }) async {
    toolchainInfoCalls++;
    return toolchainInfo;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    throw UnimplementedError(
      '${invocation.memberName} is not implemented by the fake native API',
    );
  }
}

/// A toolchain where nothing is installed.
ToolchainInfo _noToolchain() => ToolchainInfo(
  installPath: '',
  diskUsageMb: BigInt.zero,
  rustc: const ToolInfo(available: false),
  cargo: const ToolInfo(available: false),
  rustAnalyzer: const ToolInfo(available: false),
);

/// Creates a temporary directory for a test.
Directory _createTempDirectory() {
  return Directory.systemTemp.createTempSync('rustdroid_toolchain_test');
}

/// Removes a temporary directory of a test.
void _deleteTempDirectory(Directory directory) {
  if (directory.existsSync()) {
    directory.deleteSync(recursive: true);
  }
}

/// In-memory [ToolchainInstallStore] keeping unit tests completely isolated.
class _InMemoryToolchainInstallStore extends ToolchainInstallStore {
  _InMemoryToolchainInstallStore();

  InstalledToolchainManifest manifest = const InstalledToolchainManifest();
  ToolchainRelease? cachedRelease;

  @override
  Future<InstalledToolchainManifest> loadManifest(String toolchainDir) async =>
      manifest;

  @override
  Future<void> saveManifest(
    String toolchainDir,
    InstalledToolchainManifest manifest,
  ) async {
    this.manifest = manifest;
  }

  @override
  Future<ToolchainRelease?> loadCachedRelease(String supportDir) async =>
      cachedRelease;

  @override
  Future<void> saveCachedRelease(
    String supportDir,
    ToolchainRelease release,
  ) async {
    cachedRelease = release;
  }

  @override
  Set<String> probeInstalledComponentsOnDisk(String toolchainDir) =>
      const <String>{};
}

/// The container of the Toolchain controller of the running test.
ProviderContainer? _container;

/// Creates the Toolchain controller of a fresh container.
///
/// The container is disposed after the test and [_pumpToolchain] pumps the
/// widgets inside it, so the test and the widgets share one controller.
ToolchainController _toolchainController({
  ToolchainReleaseService? releaseService,
  Directory? downloadDirectory,
  ToolchainConfig config = const ToolchainConfig(),
  ToolchainArchiveDownloader downloader = _simulatedDownload,
  ToolchainInstallStore? installStore,
  int maxConcurrentDownloads = 2,
}) {
  final store = installStore ?? _InMemoryToolchainInstallStore();
  final container = ProviderContainer(
    overrides: [
      toolchainConfigProvider.overrideWith((ref) => config),
      toolchainInstallStoreProvider.overrideWith((ref) => store),
      toolchainMaxConcurrentDownloadsProvider.overrideWith(
        (ref) => maxConcurrentDownloads,
      ),
      // The archive download runs in the Rust core in production; the tests
      // simulate it so they do not depend on the native bridge or a network.
      toolchainArchiveDownloaderProvider.overrideWith((ref) => downloader),
      if (releaseService != null)
        toolchainReleaseServiceProvider.overrideWith((ref) => releaseService),
      if (downloadDirectory != null)
        toolchainDownloadDirectoryProvider.overrideWith(
          (ref) => downloadDirectory,
        ),
    ],
  );
  addTearDown(container.dispose);
  _container = container;
  return container.read(toolchainControllerProvider.notifier);
}

/// The state of the Toolchain controller of the running test.
ToolchainState get _toolchainState =>
    _container!.read(toolchainControllerProvider);

/// Pumps [app] inside the container of the last [_toolchainController].
Future<void> _pumpToolchain(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(container: _container!, child: app),
  );
}

void main() {
  late _FakeRustLibApi nativeApi;

  setUpAll(() {
    nativeApi = _FakeRustLibApi();
    // The native bridge is replaced by a fake that records the calls of the
    // installer, so the tests can observe the arguments of the native call.
    RustLib.initMock(api: nativeApi);
  });

  setUp(() {
    nativeApi.reset();
  });

  group('safeArchiveFileName', () {
    ToolchainReleaseAsset asset(String fileName) => ToolchainReleaseAsset(
      id: 'test',
      name: 'Test',
      fileName: fileName,
      sizeBytes: 0,
      downloadUrl: 'https://github.com/o/r/releases/download/v1/$fileName',
    );

    test('accepts a plain file name', () {
      expect(
        safeArchiveFileName(asset('clang_toolchain_aarch64.zip')),
        'clang_toolchain_aarch64.zip',
      );
    });

    test('refuses a file name that escapes the download directory', () {
      for (final fileName in <String>[
        '',
        '.',
        '..',
        '../escape.zip',
        'a/b.zip',
        r'a\b.zip',
      ]) {
        expect(
          () => safeArchiveFileName(asset(fileName)),
          throwsA(isA<ToolchainReleaseException>()),
          reason: fileName,
        );
      }
    });
  });

  group('ToolchainConfig Tests', () {
    test('derives the release source from the settings', () {
      final backend = InMemorySettingsBackend(
        values: <String, Object?>{
          SettingsStore.toolchainRepoKey: 'owner/other',
          SettingsStore.toolchainReleaseTagKey: 'toolchain-v1.0.0',
          SettingsStore.useGithubTokenForReleasesKey: true,
        },
      );
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(SettingsStore(backend)),
        ],
      );
      addTearDown(container.dispose);

      final config = container.read(toolchainConfigProvider);

      expect(config.repository, equals('owner/other'));
      expect(config.releaseTag, equals('toolchain-v1.0.0'));
      expect(config.useGithubToken, isTrue);
    });

    test('falls back to the built-in release source', () {
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(
            SettingsStore(InMemorySettingsBackend()),
          ),
        ],
      );
      addTearDown(container.dispose);

      final config = container.read(toolchainConfigProvider);

      expect(config.repository, equals(kToolchainReleaseRepository));
      expect(config.releaseTag, isNull);
      expect(config.useGithubToken, isFalse);
    });
  });

  group('ToolchainController Release Tests', () {
    test('populates the latest release from the GitHub API', () async {
      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
      );

      expect(_toolchainState.latestRelease, isNull);
      expect(_toolchainState.releaseError, isNull);
      expect(_toolchainState.isCheckingRelease, isFalse);

      await controller.checkLatestRelease();

      final release = _toolchainState.latestRelease;
      expect(release, isNotNull);
      expect(release!.tag, equals(_releaseTag));
      expect(release.version, equals('1.0.0'));
      expect(release.publishedAt, DateTime.utc(2026, 10, 20, 12));
      expect(_toolchainState.releaseError, isNull);
      expect(_toolchainState.isCheckingRelease, isFalse);

      final clang = release.assets.firstWhere(
        (asset) => asset.fileName == 'clang_toolchain_aarch64.zip',
      );
      expect(clang.id, equals('clang_toolchain'));
      expect(clang.name, equals('Clang Toolchain (aarch64)'));
      expect(clang.sha256, equals(_clangDigest));

      expect(
        release.essentialAssets.map((asset) => asset.id).toList(),
        orderedEquals(<String>['clang_toolchain', 'rust_aarch64']),
      );
    });

    test('reports a failed lookup without throwing', () async {
      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _failingClient(),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();

      expect(_toolchainState.latestRelease, isNull);
      expect(_toolchainState.releaseError, isNotNull);
      expect(
        _toolchainState.releaseError,
        contains('GitHub release lookup failed'),
      );
      expect(_toolchainState.releaseError, contains('HTTP 404'));
      expect(_toolchainState.isCheckingRelease, isFalse);
    });

    test('keeps the known release when a later lookup fails', () async {
      var failing = false;
      final client = MockClient((request) async {
        if (failing) return http.Response('{"message": "Not Found"}', 404);
        return http.Response(
          jsonEncode(
            _releasePayload(
              assets: <Map<String, dynamic>>[
                _assetPayload('clang_toolchain_aarch64.zip'),
              ],
            ),
          ),
          200,
        );
      });

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: client,
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();
      expect(_toolchainState.latestRelease, isNotNull);

      failing = true;
      await controller.checkLatestRelease();

      expect(_toolchainState.releaseError, isNotNull);
      expect(_toolchainState.latestRelease, isNotNull);
      expect(_toolchainState.latestRelease!.tag, equals(_releaseTag));
    });

    test('reports a failed installation instead of throwing', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      // The native installer refuses the archive, the installation must fail
      // gracefully instead of throwing.
      nativeApi.installError = StateError('the archive is broken');

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.essentialAssets.first;

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, isNotNull);
      expect(_toolchainState.getReleaseStatus(asset.id), startsWith('Failed:'));
      expect(_toolchainState.isDownloadingReleaseAsset(asset.id), isFalse);

      // The downloaded archive is removed again, even though the installation
      // failed.
      final archive = File(p.join(downloadDirectory.path, asset.fileName));
      expect(archive.existsSync(), isFalse);
    });

    test('reports the missing release when installing all assets', () async {
      final controller = _toolchainController();

      final installed = await controller.downloadAndInstallAllReleaseAssets();

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, isNotNull);
    });

    test('keeps the lookup error when the release is unknown', () async {
      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _failingClient(),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();
      expect(
        _toolchainState.releaseError,
        contains('GitHub release lookup failed'),
      );

      final installed = await controller.downloadAndInstallAllReleaseAssets();

      expect(installed, isFalse);
      // The generic message must not mask why the release is unknown.
      expect(
        _toolchainState.releaseError,
        contains('GitHub release lookup failed'),
      );
      expect(_toolchainState.releaseError, contains('HTTP 404'));
    });
  });

  group('ToolchainController Verified Installation Tests', () {
    test('installs the archive with the digest of the release', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final installDirectory = p.join(downloadDirectory.path, 'toolchain');

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: installDirectory,
      );

      expect(installed, isTrue);
      expect(nativeApi.installCalls, hasLength(1));

      final call = nativeApi.installCalls.single;
      // The digest comes from the release manifest.
      expect(call.expectedSha256, equals(_clangDigest));
      // The archive is the file that was just downloaded.
      expect(p.basename(call.zipPath), equals(asset.fileName));
      expect(p.dirname(call.zipPath), equals(downloadDirectory.path));
      // The archive is installed into the resolved install directory.
      expect(call.targetDir, equals(installDirectory));
    });

    test(
      'reports the successful installation and removes the archive',
      () async {
        final downloadDirectory = _createTempDirectory();
        addTearDown(() => _deleteTempDirectory(downloadDirectory));

        final controller = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
        );

        await controller.checkLatestRelease();
        final asset = _toolchainState.latestRelease!.assets.firstWhere(
          (a) => a.id == 'rust_aarch64',
        );

        final installed = await controller.downloadAndInstallReleaseAsset(
          asset,
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        );

        expect(installed, isTrue);
        expect(_toolchainState.getReleaseStatus(asset.id), equals('Installed'));
        expect(_toolchainState.getReleaseProgress(asset.id), equals(1.0));
        expect(_toolchainState.isReleaseAssetInstalled(asset.id), isTrue);
        expect(_toolchainState.isDownloadingReleaseAsset(asset.id), isFalse);

        // The downloaded archive is removed again.
        final archive = File(p.join(downloadDirectory.path, asset.fileName));
        expect(archive.existsSync(), isFalse);

        // The installer reports the resulting toolchain, it is not queried
        // again.
        expect(_toolchainState.toolchainInfo, isNotNull);
        expect(_toolchainState.toolchainInfo!.rustc.available, isTrue);
        expect(nativeApi.toolchainInfoCalls, equals(0));
      },
    );

    test('refuses to install an asset without a checksum', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final requests = <String>[];

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          // The release publishes neither a manifest nor a checksum list, so
          // the digests of the assets stay unknown.
          client: _releaseClient(
            withManifest: false,
            withDigests: false,
            requests: requests,
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );
      expect(asset.sha256, isNull);

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(
        _toolchainState.releaseError,
        contains('refusing to install an unverified archive'),
      );
      expect(
        _toolchainState.getReleaseStatus(asset.id),
        contains('refusing to install an unverified archive'),
      );
      expect(_toolchainState.isReleaseAssetInstalled(asset.id), isFalse);

      // Nothing was downloaded and the native installer was not called.
      expect(requests.where((url) => url.endsWith(asset.fileName)), isEmpty);
      expect(nativeApi.installCalls, isEmpty);
    });

    test('installs the required components first', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            assets: <Map<String, dynamic>>[
              _assetPayload(
                'linker_tools.zip',
                digest: 'sha256:$_linkerDigest',
              ),
            ],
            manifest: _manifestPayload(
              assets: <Map<String, dynamic>>[_linkerManifestEntry()],
            ),
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'linker_tools',
      );
      expect(asset.requires, contains('clang_toolchain'));

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isTrue);

      // The prerequisite is installed before the component that needs it.
      expect(
        nativeApi.installCalls.map((call) => p.basename(call.zipPath)).toList(),
        orderedEquals(<String>[
          'clang_toolchain_aarch64.zip',
          'linker_tools.zip',
        ]),
      );
      expect(nativeApi.installCalls.first.expectedSha256, equals(_clangDigest));
      expect(nativeApi.installCalls.last.expectedSha256, equals(_linkerDigest));

      expect(
        _toolchainState.isReleaseAssetInstalled('clang_toolchain'),
        isTrue,
      );
      expect(_toolchainState.isReleaseAssetInstalled('linker_tools'), isTrue);
      expect(
        _toolchainState.getReleaseStatus('clang_toolchain'),
        equals('Installed'),
      );
    });

    test('fails when a required component is not published', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final requests = <String>[];

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            // The release does not publish the clang toolchain the linker
            // tools require.
            publishClang: false,
            assets: <Map<String, dynamic>>[
              _assetPayload(
                'linker_tools.zip',
                digest: 'sha256:$_linkerDigest',
              ),
            ],
            manifest: _manifestPayload(
              assets: <Map<String, dynamic>>[_linkerManifestEntry()],
            ),
            requests: requests,
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'linker_tools',
      );

      // The release does not publish the clang toolchain the linker tools
      // require.
      final published = _toolchainState.latestRelease!.assets
          .where((a) => a.id == 'clang_toolchain')
          .toList();
      expect(published, isEmpty);

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, contains('clang_toolchain'));
      expect(_toolchainState.releaseError, contains('does not publish'));
      expect(nativeApi.installCalls, isEmpty);
      expect(
        requests.where((url) => url.endsWith('linker_tools.zip')),
        isEmpty,
      );
    });

    test(
      'installs a shared component of two prerequisites only once',
      () async {
        final downloadDirectory = _createTempDirectory();
        addTearDown(() => _deleteTempDirectory(downloadDirectory));

        final controller = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(
              assets: <Map<String, dynamic>>[
                _assetPayload('alpha.zip', digest: 'sha256:$_alphaDigest'),
                _assetPayload('beta.zip', digest: 'sha256:$_betaDigest'),
                _assetPayload('gamma.zip', digest: 'sha256:$_gammaDigest'),
                _assetPayload('delta.zip', digest: 'sha256:$_deltaDigest'),
              ],
              manifest: _manifestPayload(assets: _diamondManifestEntries()),
            ),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
        );

        await controller.checkLatestRelease();
        final asset = _toolchainState.latestRelease!.assets.firstWhere(
          (a) => a.id == 'alpha',
        );
        expect(asset.requires, containsAll(<String>['beta', 'gamma']));

        final installed = await controller.downloadAndInstallReleaseAsset(
          asset,
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        );

        expect(installed, isTrue);

        // The shared component is installed before the components that require
        // it, and it is installed exactly once.
        expect(
          nativeApi.installCalls
              .map((call) => p.basename(call.zipPath))
              .toList(),
          orderedEquals(<String>[
            'delta.zip',
            'beta.zip',
            'gamma.zip',
            'alpha.zip',
          ]),
        );
        expect(
          nativeApi.installCalls
              .where((call) => p.basename(call.zipPath) == 'delta.zip')
              .length,
          equals(1),
        );
      },
    );

    test('refuses a cyclic dependency of the release manifest', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            assets: <Map<String, dynamic>>[
              _assetPayload('alpha.zip', digest: 'sha256:$_alphaDigest'),
              _assetPayload('beta.zip', digest: 'sha256:$_betaDigest'),
            ],
            manifest: _manifestPayload(assets: _cyclicManifestEntries()),
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'alpha',
      );
      expect(asset.requires, contains('beta'));

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      // The cycle is refused instead of installing the components over and
      // over again.
      expect(installed, isFalse);
      expect(_toolchainState.releaseError, contains('cyclic dependency'));
      expect(_toolchainState.releaseError, contains('alpha'));
      expect(_toolchainState.releaseError, contains('beta'));
      // The cycle is detected before anything is downloaded, so the native
      // installer was never called.
      expect(nativeApi.installCalls, isEmpty);
      expect(_toolchainState.isReleaseAssetInstalled('alpha'), isFalse);
      expect(_toolchainState.isReleaseAssetInstalled('beta'), isFalse);
    });

    test('refuses a component that requires itself', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            assets: <Map<String, dynamic>>[
              _assetPayload('alpha.zip', digest: 'sha256:$_alphaDigest'),
            ],
            manifest: _manifestPayload(
              assets: <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'alpha',
                  'file': 'alpha.zip',
                  'name': 'Alpha',
                  'sha256': _alphaDigest,
                  'sizeBytes': 1048576,
                  'description': 'A component that requires itself.',
                  'installPath': '',
                  'requires': <String>['alpha'],
                },
              ],
            ),
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'alpha',
      );

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, contains('cyclic dependency'));
      expect(nativeApi.installCalls, isEmpty);
    });

    test('installs a component into the declared install path', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final installDirectory = p.join(downloadDirectory.path, 'toolchain');

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            manifest: _manifestPayload(clangInstallPath: 'clang'),
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );
      expect(asset.installPath, 'clang');

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: installDirectory,
      );

      expect(installed, isTrue);
      // The archive is installed into the sub directory the manifest declares.
      expect(
        nativeApi.installCalls.single.targetDir,
        equals(p.join(installDirectory, 'clang')),
      );
    });

    test('ignores an install path that escapes the toolchain', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final installDirectory = p.join(downloadDirectory.path, 'toolchain');

      // A parent directory component, an absolute path, a Windows drive
      // letter and a parent directory in the middle of the path all escape
      // the toolchain directory.
      for (final unsafePath in <String>[
        '../escape',
        '/absolute',
        r'C:\evil',
        'a/../../b',
      ]) {
        nativeApi.installCalls.clear();

        final controller = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(
              manifest: _manifestPayload(clangInstallPath: unsafePath),
            ),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
        );

        await controller.checkLatestRelease();
        final asset = _toolchainState.latestRelease!.assets.firstWhere(
          (a) => a.id == 'clang_toolchain',
        );
        expect(asset.installPath, unsafePath);

        final installed = await controller.downloadAndInstallReleaseAsset(
          asset,
          installDirectory: installDirectory,
        );

        expect(installed, isTrue);
        // The unsafe path is ignored, the archive is installed into the
        // toolchain directory itself.
        expect(
          nativeApi.installCalls.single.targetDir,
          equals(installDirectory),
          reason: 'the install path "$unsafePath" must be ignored',
        );
      }
    });

    test('installs every component of the release', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final installDirectory = p.join(downloadDirectory.path, 'toolchain');

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final installed = await controller.downloadAndInstallAllReleaseAssets(
        installDirectory: installDirectory,
      );

      expect(installed, isTrue);
      expect(_toolchainState.releaseError, isNull);

      // Every component of the release is installed, in the order the
      // release publishes them, and every archive is verified.
      expect(
        nativeApi.installCalls.map((call) => p.basename(call.zipPath)).toList(),
        orderedEquals(<String>[
          'clang_toolchain_aarch64.zip',
          'rust_aarch64.zip',
        ]),
      );
      expect(nativeApi.installCalls.first.expectedSha256, equals(_clangDigest));
      expect(nativeApi.installCalls.last.expectedSha256, equals(_rustDigest));
      for (final call in nativeApi.installCalls) {
        expect(call.targetDir, equals(installDirectory));
      }

      expect(
        _toolchainState.isReleaseAssetInstalled('clang_toolchain'),
        isTrue,
      );
      expect(_toolchainState.isReleaseAssetInstalled('rust_aarch64'), isTrue);
    });

    test('refuses a component whose digest is malformed', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));
      final requests = <String>[];

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            // Neither the manifest nor the payload publish a usable digest.
            withDigests: false,
            manifest: _manifestPayload(clangDigest: 'not-a-digest'),
            requests: requests,
          ),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );
      expect(asset.sha256, isNull);

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(
        _toolchainState.releaseError,
        contains('refusing to install an unverified archive'),
      );
      // Nothing was downloaded and the native installer was not called.
      expect(requests.where((url) => url.endsWith(asset.fileName)), isEmpty);
      expect(nativeApi.installCalls, isEmpty);
    });

    test('never installs two components at the same time', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      // The installer needs a moment, so an overlapping installation would be
      // visible.
      nativeApi.installDelay = const Duration(milliseconds: 30);

      await controller.checkLatestRelease();
      final release = _toolchainState.latestRelease!;
      final clang = release.assets.firstWhere((a) => a.id == 'clang_toolchain');
      final rust = release.assets.firstWhere((a) => a.id == 'rust_aarch64');

      final results = await Future.wait<bool>(<Future<bool>>[
        controller.downloadAndInstallReleaseAsset(
          clang,
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        ),
        controller.downloadAndInstallReleaseAsset(
          rust,
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        ),
      ]);

      expect(results, everyElement(isTrue));
      expect(nativeApi.installCalls, hasLength(2));

      // The two installations do not overlap.
      expect(nativeApi.maxConcurrentInstalls, equals(1));
      final first = nativeApi.installCalls.first;
      final second = nativeApi.installCalls.last;
      expect(
        first.finishedAt!.compareTo(second.startedAt),
        lessThanOrEqualTo(0),
      );
    });

    test('stops the bulk installation before the second component', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      nativeApi.installError = StateError('the archive is broken');

      await controller.checkLatestRelease();
      final installed = await controller.downloadAndInstallAllReleaseAssets(
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, isNotNull);

      // Even with parallel downloads enabled, extraction stops after the
      // first failed component and never attempts to extract the second one.
      expect(nativeApi.installCalls, hasLength(1));
      expect(
        p.basename(nativeApi.installCalls.single.zipPath),
        equals('clang_toolchain_aarch64.zip'),
      );
    });

    test('reports the missing native installer', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      nativeApi.installError = StateError(
        'flutter_rust_bridge has not been initialized. '
        'Did you forget to call `await RustLib.init();`?',
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.essentialAssets.first;

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(
        _toolchainState.releaseError,
        contains('The native toolchain installer is not available'),
      );
      expect(
        _toolchainState.getReleaseStatus(asset.id),
        contains('The native toolchain installer is not available'),
      );
    });

    test('names the component when its download fails', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(assetStatus: 500),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
        downloader:
            ({
              required String url,
              required String destination,
              String? expectedSha256,
              required BigInt maxBytes,
            }) async* {
              // The native downloader reports its failures through the stream.
              throw ToolchainReleaseException('HTTP 500');
            },
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'rust_aarch64',
      );

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isFalse);
      expect(_toolchainState.releaseError, contains(asset.name));
      expect(_toolchainState.releaseError, contains('HTTP 500'));
      expect(nativeApi.installCalls, isEmpty);
    });

    test('does not rebuild the page for every downloaded chunk', () async {
      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
        // 200 progress events, like a large archive streamed in many chunks.
        downloader:
            ({
              required String url,
              required String destination,
              String? expectedSha256,
              required BigInt maxBytes,
            }) async* {
              final File archive = File(destination);
              archive.parent.createSync(recursive: true);
              archive.writeAsBytesSync(<int>[0x50, 0x4b, 0x03, 0x04]);
              for (var index = 1; index <= 200; index++) {
                yield ToolchainProgress(
                  stage: ToolchainStage.downloading,
                  received: BigInt.from(index),
                  total: BigInt.from(200),
                  message: '$index of 200 bytes',
                );
              }
              yield ToolchainProgress(
                stage: ToolchainStage.done,
                received: BigInt.from(200),
                total: BigInt.from(200),
                message: 'Download complete',
                path: destination,
                sha256: expectedSha256,
              );
            },
      );

      var notifications = 0;
      _container!.listen(
        toolchainControllerProvider,
        (_, _) => notifications++,
      );

      await controller.checkLatestRelease();
      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );

      final installed = await controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      expect(installed, isTrue);

      // The download reported the progress 200 times, the listeners were
      // notified a few times only.
      expect(notifications, lessThan(20));
      expect(_toolchainState.getReleaseProgress(asset.id), equals(1.0));
    });

    test(
      'does not talk to the network after the controller was disposed',
      () async {
        final downloadDirectory = _createTempDirectory();
        addTearDown(() => _deleteTempDirectory(downloadDirectory));
        final requests = <String>[];

        final controller = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(requests: requests),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
        );

        expect(_toolchainState.latestRelease, isNull);

        // Disposing the container disposes the controller, like closing the
        // page does.
        _container!.dispose();

        final installed = await controller.downloadAndInstallReleaseAsset(
          const ToolchainReleaseAsset(
            id: 'clang_toolchain',
            name: 'Clang Toolchain',
            fileName: 'clang_toolchain_aarch64.zip',
            sizeBytes: 1024,
            downloadUrl: 'https://github.com/owner/repo/clang_toolchain.zip',
          ),
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        );

        expect(installed, isFalse);

        await controller.checkLatestRelease();

        // No request was sent and no service was created.
        expect(requests, isEmpty);
      },
    );
  });

  group('ToolchainManagerPage Widget Tests', () {
    test('the default install directory is not tied to a package name', () {
      // The directory follows the runtime paths of the app. Without resolved
      // paths the controller falls back to the relative name and resolves
      // the real directory from the platform.
      expect(defaultToolchainInstallDirectory, equals('toolchain'));
      // The page is not told where to install by default: the controller
      // resolves the directory.
      expect(const ToolchainManagerPage().installDirectory, isNull);
    });

    testWidgets('installs a package into the default directory', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );
      await controller.checkLatestRelease();

      await _pumpToolchain(tester, MaterialApp(home: ToolchainManagerPage()));
      await tester.pump();

      // The first install button belongs to the first published component.
      final installButton = find.widgetWithText(FilledButton, 'Install').first;
      await tester.ensureVisible(installButton);
      await tester.tap(installButton);
      // The lookup of the release and the simulated download.
      for (var round = 0; round < 10; round++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();

      expect(
        nativeApi.installCalls,
        isNotEmpty,
        reason:
            _toolchainState.releaseError ??
            _toolchainState.getReleaseStatus('clang_toolchain'),
      );
      // The page was not told where to install, so the default directory is
      // used.
      expect(
        nativeApi.installCalls.first.targetDir,
        equals(defaultToolchainInstallDirectory),
      );
    });

    testWidgets('renders toolchain overview and action buttons', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      _toolchainController();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      expect(find.text('Toolchain'), findsOneWidget);
      expect(find.text('Setup Required'), findsOneWidget);
      expect(find.text('Downloaded Archives'), findsOneWidget);
      expect(find.text('Check for Updates'), findsOneWidget);
    });

    testWidgets('renders the latest published release and its assets', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      expect(find.textContaining(_releaseTag), findsOneWidget);
      expect(find.text('Clang Toolchain (aarch64)'), findsOneWidget);
      expect(find.text('Rust Compiler & Cargo (aarch64)'), findsOneWidget);
      expect(find.text('Install Recommended Bundle'), findsOneWidget);
      expect(_toolchainState.releaseError, isNull);

      // Non-installable metadata files are tucked under a disclosure row.
      expect(find.textContaining('Manifests & checksums (2)'), findsOneWidget);
    });

    testWidgets('looks up the release when the user asks for it', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
      );

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      expect(find.textContaining(_releaseTag), findsNothing);

      await tester.tap(find.text('Check for Updates'));
      await tester.pump();
      await tester.pump();

      expect(_toolchainState.latestRelease, isNotNull);
      expect(find.textContaining(_releaseTag), findsOneWidget);
      expect(_toolchainState.releaseError, isNull);
    });

    testWidgets('renders the release lookup error', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _failingClient(),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      expect(
        find.textContaining('GitHub release lookup failed'),
        findsOneWidget,
      );
      expect(find.text('Install Recommended Bundle'), findsNothing);
    });

    testWidgets('installs the recommended bundle through the verified flow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(
            installDirectory: p.join(downloadDirectory.path, 'toolchain'),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Check for Updates'), findsOneWidget);

      await tester.tap(find.text('Check for Updates'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Install Recommended Bundle'), findsOneWidget);
      await tester.tap(find.text('Install Recommended Bundle'));
      // The lookup of the release and the simulated downloads.
      for (var round = 0; round < 10; round++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();

      // The bundle is installed through the verified installer, every archive
      // is checked against the digest the release publishes. The native API
      // does not offer an unverified installer any more.
      expect(nativeApi.installCalls, isNotEmpty);
      for (final call in nativeApi.installCalls) {
        expect(call.expectedSha256, isNotNull);
        expect(
          call.targetDir,
          equals(p.join(downloadDirectory.path, 'toolchain')),
        );
      }

      // The essential components of the release are installed.
      expect(
        _toolchainState.isReleaseAssetInstalled('clang_toolchain'),
        isTrue,
      );
      expect(_toolchainState.releaseError, isNull);
    });

    testWidgets('shows the prerequisite of a release asset', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(
            assets: <Map<String, dynamic>>[
              _assetPayload(
                'linker_tools.zip',
                digest: 'sha256:$_linkerDigest',
              ),
            ],
            manifest: _manifestPayload(
              assets: <Map<String, dynamic>>[_linkerManifestEntry()],
            ),
          ),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      expect(find.text('Linker Tools'), findsOneWidget);
      expect(
        find.textContaining('requires Clang Toolchain (aarch64)'),
        findsOneWidget,
      );
    });

    testWidgets('shows the progress of a downloading release asset', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final downloadDirectory = _createTempDirectory();
      addTearDown(() => _deleteTempDirectory(downloadDirectory));

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          client: _releaseClient(),
          repository: _repository,
        ),
        downloadDirectory: downloadDirectory,
      );

      await controller.checkLatestRelease();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      final asset = _toolchainState.latestRelease!.assets.firstWhere(
        (a) => a.id == 'clang_toolchain',
      );

      controller.downloadAndInstallReleaseAsset(
        asset,
        installDirectory: p.join(downloadDirectory.path, 'toolchain'),
      );

      // The first chunk of the archive arrives, the page reports the
      // progress of the download.
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();

      expect(find.byType(LinearProgressIndicator), findsWidgets);
      expect(find.text('33%'), findsOneWidget);
      expect(
        _toolchainState.getReleaseProgress(asset.id),
        closeTo(1 / 3, 0.001),
      );

      // The download finishes.
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump();

      expect(_toolchainState.getReleaseStatus(asset.id), equals('Installed'));
    });

    testWidgets('renders a failed component in the error colour', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final controller = _toolchainController(
        releaseService: ToolchainReleaseService(
          // The release publishes neither a manifest nor a checksum list, so
          // the installation is refused before anything is downloaded.
          client: _releaseClient(withManifest: false, withDigests: false),
          repository: _repository,
        ),
      );

      await controller.checkLatestRelease();

      await _pumpToolchain(
        tester,
        MaterialApp(
          home: ToolchainManagerPage(installDirectory: '/dummy/toolchain'),
        ),
      );
      await tester.pump();

      final installButton = find.widgetWithText(FilledButton, 'Install').first;
      await tester.ensureVisible(installButton);
      await tester.tap(installButton);
      await tester.pump();
      await tester.pump();

      // The failed component is reported in the error colour instead of the
      // muted status colour.
      final failed = find.textContaining('Failed:');
      expect(failed, findsOneWidget);
      final errorColor = Theme.of(tester.element(failed)).colorScheme.error;
      expect(tester.widget<Text>(failed).style?.color, equals(errorColor));
    });
  });

  group('ToolchainController Parallel Downloads & Persistence Tests', () {
    test(
      'downloads run concurrently up to limit while extractions remain serialized',
      () async {
        final downloadDirectory = _createTempDirectory();
        addTearDown(() => _deleteTempDirectory(downloadDirectory));

        var activeDownloads = 0;
        var maxConcurrentDownloads = 0;

        Stream<ToolchainProgress> slowDownload({
          required String url,
          required String destination,
          String? expectedSha256,
          required BigInt maxBytes,
        }) async* {
          activeDownloads++;
          if (activeDownloads > maxConcurrentDownloads) {
            maxConcurrentDownloads = activeDownloads;
          }
          await Future<void>.delayed(const Duration(milliseconds: 80));
          File(destination)
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
          activeDownloads--;
          yield ToolchainProgress(
            stage: ToolchainStage.done,
            received: BigInt.from(4),
            total: BigInt.from(4),
            message: 'done',
            path: destination,
            sha256: expectedSha256,
          );
        }

        final controller = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
          downloader: slowDownload,
          maxConcurrentDownloads: 2,
        );

        await controller.checkLatestRelease();
        final ok = await controller.downloadAndInstallAllReleaseAssets(
          installDirectory: p.join(downloadDirectory.path, 'toolchain'),
        );

        expect(ok, isTrue);
        expect(maxConcurrentDownloads, equals(2));
        expect(nativeApi.maxConcurrentInstalls, equals(1));
        expect(nativeApi.installCalls, hasLength(2));
      },
    );

    test(
      'installed manifest survives controller restart and checkLatestRelease',
      () async {
        final downloadDirectory = _createTempDirectory();
        addTearDown(() => _deleteTempDirectory(downloadDirectory));
        final sharedStore = _InMemoryToolchainInstallStore();
        final installDir = p.join(downloadDirectory.path, 'toolchain');

        final firstController = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
          installStore: sharedStore,
        );
        await firstController.checkLatestRelease(installDirectory: installDir);
        final ok = await firstController.downloadAndInstallAllReleaseAssets(
          installDirectory: installDir,
        );
        expect(ok, isTrue);
        expect(
          sharedStore.manifest.components.keys,
          containsAll(<String>['clang_toolchain', 'rust_aarch64']),
        );

        // Simulate app restart with a brand-new ProviderContainer reading the
        // same persisted store.
        final restartedController = _toolchainController(
          releaseService: ToolchainReleaseService(
            client: _releaseClient(),
            repository: _repository,
          ),
          downloadDirectory: downloadDirectory,
          installStore: sharedStore,
        );
        await restartedController.loadToolchainInfo(
          customPath: installDir,
          force: true,
        );
        expect(
          _toolchainState.installedReleaseAssets,
          containsAll(<String>['clang_toolchain', 'rust_aarch64']),
        );

        // Re-fetching the same release keeps matching components Installed.
        await restartedController.checkLatestRelease(
          installDirectory: installDir,
        );
        expect(
          _toolchainState.installedReleaseAssets,
          containsAll(<String>['clang_toolchain', 'rust_aarch64']),
        );
        expect(_toolchainState.updateAvailableAssets, isEmpty);
      },
    );
  });
}

/// A simulated native archive download.
///
/// It writes a small archive to the destination and reports the progress in
/// three chunks, so the widget tests exercise the progress path without the
/// native bridge or the network.
Stream<ToolchainProgress> _simulatedDownload({
  required String url,
  required String destination,
  String? expectedSha256,
  required BigInt maxBytes,
}) async* {
  // Synchronous file I/O: a widget test runs in fake async, real asynchronous
  // I/O would never complete without `tester.runAsync`.
  final File archive = File(destination);
  archive.parent.createSync(recursive: true);
  archive.writeAsBytesSync(<int>[0x50, 0x4b, 0x03, 0x04]);
  const int total = 3;
  yield ToolchainProgress(
    stage: ToolchainStage.downloading,
    received: BigInt.one,
    total: BigInt.from(total),
    message: '1 of $total bytes',
  );
  await Future<void>.delayed(const Duration(milliseconds: 50));
  yield ToolchainProgress(
    stage: ToolchainStage.downloading,
    received: BigInt.from(2),
    total: BigInt.from(total),
    message: '2 of $total bytes',
  );
  await Future<void>.delayed(const Duration(milliseconds: 50));
  yield ToolchainProgress(
    stage: ToolchainStage.verifying,
    received: BigInt.from(total),
    total: BigInt.from(total),
    message: 'Verifying the SHA-256 digest',
  );
  yield ToolchainProgress(
    stage: ToolchainStage.done,
    received: BigInt.from(total),
    total: BigInt.from(total),
    message: 'Download complete',
    path: destination,
    sha256: expectedSha256,
  );
}
