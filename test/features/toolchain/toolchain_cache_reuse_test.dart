import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/features/toolchain/models/toolchain_release.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_install_store.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_release_service.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

const String _sampleDigest =
    '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08';

class _StubToolchainController extends ToolchainController {
  _StubToolchainController(this._initial);
  final ToolchainState _initial;

  @override
  ToolchainState build() => _initial;
}

void main() {
  group('Toolchain release component versions', () {
    test(
      'parses per-component version from manifest and preserves in cache',
      () {
        final asset = ToolchainReleaseAsset.fromJson(
          const <String, dynamic>{
            'name': 'shell_utils_aarch64.tar.xz',
            'size': 102400,
            'browser_download_url': 'https://github.com/owner/repo/releases/download/v1/shell_utils_aarch64.tar.xz',
          },
          manifestEntry: const <String, dynamic>{
            'id': 'shell_utils',
            'name': 'BusyBox Shell Utilities',
            'file': 'shell_utils_aarch64.tar.xz',
            'sizeBytes': 102400,
            'sha256': _sampleDigest,
            'version': '1.38.0',
            'description': 'Minimal BusyBox utilities',
          },
        );

        expect(asset.version, '1.38.0');
        final restored = ToolchainReleaseAsset.fromCacheJson(
          asset.toCacheJson(),
        );
        expect(restored.version, '1.38.0');
      },
    );

    test('InstalledComponentRecord round-trips version', () {
      const record = InstalledComponentRecord(
        id: 'shell_utils',
        fileName: 'shell_utils_aarch64.tar.xz',
        sha256: _sampleDigest,
        releaseTag: 'v1.0.0',
        version: '1.38.0',
      );
      final restored = InstalledComponentRecord.fromJson(
        'fallback',
        record.toJson(),
      );
      expect(restored.version, '1.38.0');
    });
  });

  group('ToolchainInstallStore cached archives', () {
    late Directory tempDir;
    const store = ToolchainInstallStore();

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('rustdroid_cache_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'lists archives and .part files, deletes safely, and clears all',
      () async {
        final archive = File(p.join(tempDir.path, 'shell_utils_aarch64.tar.xz'))
          ..writeAsBytesSync(List<int>.filled(1024, 1));
        final partial = File(
          p.join(tempDir.path, 'curl_aarch64.tar.xz.abc.part'),
        )..writeAsBytesSync(List<int>.filled(512, 2));
        File(p.join(tempDir.path, 'unrelated.txt')).writeAsStringSync('ignore');

        final release = ToolchainRelease(
          tag: 'v1',
          title: 'v1',
          assets: const [
            ToolchainReleaseAsset(
              id: 'shell_utils',
              name: 'BusyBox Shell Utilities',
              fileName: 'shell_utils_aarch64.tar.xz',
              sizeBytes: 1024,
              downloadUrl: 'https://github.com/o/r/shell_utils_aarch64.tar.xz',
              isManifestComponent: true,
            ),
            ToolchainReleaseAsset(
              id: 'curl_aarch64',
              name: 'curl & TLS Runtime',
              fileName: 'curl_aarch64.tar.xz',
              sizeBytes: 2048,
              downloadUrl: 'https://github.com/o/r/curl_aarch64.tar.xz',
              isManifestComponent: true,
            ),
          ],
        );

        final items = await store.listCachedArchives(
          tempDir.path,
          release: release,
        );
        expect(items.length, 2);
        expect(items.first.fileName, 'shell_utils_aarch64.tar.xz');
        expect(items.first.isPartial, isFalse);
        expect(items.first.matchedAssetName, 'BusyBox Shell Utilities');
        expect(items.last.isPartial, isTrue);
        expect(items.last.matchedAssetName, 'curl & TLS Runtime');

        // Refuses deleting outside download directory.
        final outsideFile = File(
          p.join(tempDir.parent.path, 'outside_safe.txt'),
        );
        outsideFile.writeAsStringSync('safe');
        addTearDown(() {
          if (outsideFile.existsSync()) outsideFile.deleteSync();
        });
        final refused = await store.deleteCachedArchive(
          outsideFile.path,
          downloadDir: tempDir.path,
        );
        expect(refused, isFalse);
        expect(outsideFile.existsSync(), isTrue);

        // Deletes single archive.
        final deleted = await store.deleteCachedArchive(
          archive.path,
          downloadDir: tempDir.path,
        );
        expect(deleted, isTrue);
        expect(archive.existsSync(), isFalse);
        expect(partial.existsSync(), isTrue);

        // Clears remaining.
        final report = await store.clearCachedArchives(tempDir.path);
        expect(report.deletedCount, 1);
        expect(report.freedBytes, 512);
        expect(report.isSuccess, isTrue);
        expect(partial.existsSync(), isFalse);
      },
    );
  });

  group('ToolchainController offline cache reuse', () {
    test('detects cached archive matching asset file name in state', () {
      const asset = ToolchainReleaseAsset(
        id: 'shell_utils',
        name: 'BusyBox Shell Utilities',
        fileName: 'shell_utils_aarch64.tar.xz',
        sizeBytes: 1024,
        downloadUrl: 'https://github.com/o/r/shell_utils_aarch64.tar.xz',
        sha256: _sampleDigest,
        version: '1.38.0',
        isManifestComponent: true,
      );
      const cached = CachedToolchainArchive(
        path: '/tmp/shell_utils_aarch64.tar.xz',
        fileName: 'shell_utils_aarch64.tar.xz',
        sizeBytes: 2048,
        isPartial: false,
        matchedAssetId: 'shell_utils',
        matchedAssetName: 'BusyBox Shell Utilities',
      );
      const state = ToolchainState(cachedArchives: [cached]);

      expect(state.hasCachedArchiveFor(asset), isTrue);
      expect(state.cachedArchiveFor(asset), cached);
      expect(state.cachedArchivesTotalBytes, 2048);
    });

    test(
      'refreshCachedArchives populates state from download dir override',
      () async {
        final dlDir = await Directory.systemTemp.createTemp(
          'rustdroid_dl_ctrl_',
        );
        addTearDown(() {
          if (dlDir.existsSync()) dlDir.deleteSync(recursive: true);
        });
        File(p.join(dlDir.path, 'shell_utils_aarch64.tar.xz'))
            .writeAsBytesSync(List<int>.filled(256, 7));

        final container = ProviderContainer(
          overrides: [
            toolchainDownloadDirectoryProvider.overrideWithValue(dlDir),
            toolchainReleaseServiceProvider.overrideWithValue(
              ToolchainReleaseService(repository: 'owner/repo'),
            ),
            toolchainFileHasherProvider.overrideWithValue(
              ({required String path}) async => _sampleDigest,
            ),
            toolchainInfoLoaderProvider.overrideWithValue(
              ({String? customPath}) async => ToolchainInfo(
                installPath: dlDir.path,
                diskUsageMb: BigInt.zero,
                rustc: const ToolInfo(available: false),
                cargo: const ToolInfo(available: false),
                rustAnalyzer: const ToolInfo(available: false),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container
            .read(toolchainControllerProvider.notifier)
            .refreshCachedArchives();

        final items = container
            .read(toolchainControllerProvider)
            .cachedArchives;
        expect(items.length, 1);
        expect(items.first.fileName, 'shell_utils_aarch64.tar.xz');
        expect(items.first.sizeBytes, 256);
      },
    );

    test('cleanUpDownloadedArchives deletes files and updates state', () async {
      final dlDir = await Directory.systemTemp.createTemp('rustdroid_dl_clr_');
      addTearDown(() {
        if (dlDir.existsSync()) dlDir.deleteSync(recursive: true);
      });
      final f = File(p.join(dlDir.path, 'curl_aarch64.tar.xz'))
        ..writeAsBytesSync(List<int>.filled(128, 3));

      final container = ProviderContainer(
        overrides: [
          toolchainDownloadDirectoryProvider.overrideWithValue(dlDir),
        ],
      );
      addTearDown(container.dispose);

      final report = await container
          .read(toolchainControllerProvider.notifier)
          .cleanUpDownloadedArchives();

      expect(report.deletedCount, 1);
      expect(report.freedBytes, 128);
      expect(f.existsSync(), isFalse);
      expect(
        container.read(toolchainControllerProvider).cachedArchives,
        isEmpty,
      );
    });

    test('state tracks version pill via stubbed controller', () {
      const state = ToolchainState(latestRelease: null, cachedArchives: []);
      final container = ProviderContainer(
        overrides: [
          toolchainControllerProvider.overrideWith(
            () => _StubToolchainController(state),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(toolchainControllerProvider).cachedArchivesTotalBytes,
        0,
      );
    });
  });
}
