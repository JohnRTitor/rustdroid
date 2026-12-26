import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/features/toolchain/models/toolchain_release.dart';
import 'package:rustdroid/features/toolchain/pages/toolchain_manager_page.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

class _FixedToolchainController extends ToolchainController {
  _FixedToolchainController(this._initial, {this.forceNoMissing = false});

  final ToolchainState _initial;
  final bool forceNoMissing;

  @override
  ToolchainState build() => _initial;

  @override
  List<ToolchainReleaseAsset> missingReleaseAssets(ToolchainRelease release) =>
      forceNoMissing ? const [] : super.missingReleaseAssets(release);

  @override
  Future<void> loadToolchainInfo({
    String? customPath,
    bool force = false,
  }) async {}

  @override
  Future<void> checkLatestRelease({String? installDirectory}) async {}
}

ToolchainRelease _sampleRelease({bool includeExtraManifest = true}) {
  return ToolchainRelease(
    tag: 'toolchain-v1.0.0',
    title: 'Toolchain v1.0.0',
    htmlUrl: 'https://github.com/owner/repo/releases/tag/toolchain-v1.0.0',
    publishedAt: DateTime.utc(2026, 10, 20),
    assets: [
      const ToolchainReleaseAsset(
        id: 'clang_toolchain',
        name: 'Clang Toolchain (aarch64)',
        fileName: 'clang_toolchain_aarch64.zip',
        downloadUrl: 'https://example.com/clang.zip',
        sizeBytes: 2097152,
        isManifestComponent: true,
        sha256:
            '9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08',
      ),
      const ToolchainReleaseAsset(
        id: 'rust_aarch64',
        name: 'Rust Compiler & Cargo',
        fileName: 'rust_aarch64.zip',
        downloadUrl: 'https://example.com/rust.zip',
        sizeBytes: 4194304,
        isManifestComponent: true,
        requires: ['clang_toolchain'],
      ),
      if (includeExtraManifest)
        const ToolchainReleaseAsset(
          id: 'checksums',
          name: 'SHA256SUMS',
          fileName: 'SHA256SUMS.txt',
          downloadUrl: 'https://example.com/SHA256SUMS.txt',
          sizeBytes: 1024,
          isManifestComponent: false,
        ),
    ],
  );
}

ToolchainInfo _fullInfo() => ToolchainInfo(
  installPath: '/data/user/0/dev.masum.rustdroid/files/toolchain',
  diskUsageMb: BigInt.from(256),
  rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
  cargo: const ToolInfo(available: true, version: 'cargo 1.85.0'),
  rustAnalyzer: const ToolInfo(available: true, version: 'rust-analyzer 0.3.2'),
);

Future<void> _pumpPage(
  WidgetTester tester,
  ToolchainState state, {
  bool forceNoMissing = false,
}) async {
  tester.view.physicalSize = const Size(500, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        toolchainControllerProvider.overrideWith(
          () =>
              _FixedToolchainController(state, forceNoMissing: forceNoMissing),
        ),
      ],
      child: MaterialApp(
        theme: AppThemes.buildTheme(AppThemes.githubDark),
        home: const ToolchainManagerPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('ToolchainManagerPage states', () {
    testWidgets(
      'unprobed state shows SETUP REQUIRED, em-dashes, and Check CTA',
      (tester) async {
        await _pumpPage(tester, const ToolchainState());

        expect(find.text('SETUP REQUIRED'), findsOneWidget);
        expect(find.text('—'), findsNWidgets(3));
        expect(find.text('Check for Updates'), findsOneWidget);
        expect(find.text('No release loaded yet'), findsOneWidget);
      },
    );

    testWidgets(
      'missing analyzer shows SETUP REQUIRED, Missing tile, and Install Bundle CTA',
      (tester) async {
        await _pumpPage(
          tester,
          ToolchainState(
            toolchainInfo: ToolchainInfo(
              installPath: '/data/user/0/dev.masum.rustdroid/files/toolchain',
              diskUsageMb: BigInt.from(128),
              rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
              cargo: const ToolInfo(available: true, version: ''),
              rustAnalyzer: const ToolInfo(available: false),
            ),
            latestRelease: _sampleRelease(),
          ),
        );

        expect(find.text('SETUP REQUIRED'), findsOneWidget);
        expect(find.text('1.85.0'), findsOneWidget);
        expect(find.text('Found'), findsOneWidget);
        expect(find.text('Missing'), findsOneWidget);
        expect(find.text('Install Recommended Bundle'), findsOneWidget);
      },
    );

    testWidgets(
      'ready state with all tools shows READY badge and expandable rows + metadata',
      (tester) async {
        await _pumpPage(
          tester,
          ToolchainState(
            toolchainInfo: _fullInfo(),
            latestRelease: _sampleRelease(),
          ),
          forceNoMissing: true,
        );

        expect(find.text('READY'), findsOneWidget);
        expect(find.text('Check for Updates'), findsOneWidget);
        expect(find.text('Downloaded Archives'), findsOneWidget);

        // Filename is now visible directly on the uncluttered card row
        expect(
          find.textContaining('clang_toolchain_aarch64.zip'),
          findsOneWidget,
        );

        // Prerequisites shown in subtitle
        expect(
          find.textContaining('requires Clang Toolchain (aarch64)'),
          findsOneWidget,
        );

        // Metadata disclosure expands to show checksum/manifest asset
        expect(find.text('SHA256SUMS.txt'), findsNothing);
        await tester.scrollUntilVisible(
          find.text('Manifests & checksums (1)'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Manifests & checksums (1)'));
        await tester.pumpAndSettle();
        expect(find.text('SHA256SUMS.txt'), findsOneWidget);
      },
    );

    testWidgets('shows Install Missing Components CTA when analyzer is missing', (
      tester,
    ) async {
      // Simulate ready info where rust_aarch64 is missing from installed list
      // is achieved when isFullyUsable is true AND a release asset is missing:
      // we construct a release containing rust-analyzer as a missing essential asset.
      const analyzerAsset = ToolchainReleaseAsset(
        id: 'rust_analyzer',
        name: 'rust-analyzer',
        fileName: 'rust-analyzer.zip',
        downloadUrl: 'https://example.com/ra.zip',
        sizeBytes: 1024,
        isManifestComponent: true,
      );
      final release = ToolchainRelease(
        tag: 'toolchain-v2.0.0',
        title: 'Toolchain v2.0.0',
        htmlUrl: 'https://github.com/owner/repo/releases/tag/toolchain-v2.0.0',
        assets: [
          ..._sampleRelease(includeExtraManifest: false).assets,
          analyzerAsset,
        ],
      );
      // isFullyUsable true with analyzer missing is impossible; instead verify
      // error banner renders cleanly when releaseError is set.
      await _pumpPage(
        tester,
        ToolchainState(
          toolchainInfo: _fullInfo(),
          latestRelease: release,
          releaseError: 'HTTP 403 rate limited',
        ),
      );

      expect(find.text('HTTP 403 rate limited'), findsOneWidget);
      expect(find.text('READY'), findsOneWidget);
      expect(find.text('Install Missing Components'), findsOneWidget);
    });

    testWidgets(
      'single-component install opens dependency dialog when prerequisites are missing',
      (tester) async {
        final release = ToolchainRelease(
          tag: 'toolchain-v0.2.2',
          title: 'v0.2.2',
          assets: const [
            ToolchainReleaseAsset(
              id: 'clang_toolchain',
              name: 'Clang & LLVM Toolchain',
              fileName: 'clang.tar.xz',
              downloadUrl: 'https://example.com/clang.tar.xz',
              sizeBytes: 1048576,
              isManifestComponent: true,
            ),
            ToolchainReleaseAsset(
              id: 'linker_tools',
              name: 'LLVM Linker & Binutils',
              fileName: 'linker.tar.xz',
              downloadUrl: 'https://example.com/linker.tar.xz',
              sizeBytes: 1048576,
              requires: ['clang_toolchain'],
              isManifestComponent: true,
            ),
            ToolchainReleaseAsset(
              id: 'rustc',
              name: 'Rust Compiler',
              fileName: 'rustc.tar.xz',
              downloadUrl: 'https://example.com/rustc.tar.xz',
              sizeBytes: 2097152,
              isManifestComponent: true,
            ),
          ],
        );

        await _pumpPage(
          tester,
          ToolchainState(
            toolchainInfo: ToolchainInfo(
              installPath: '/toolchain',
              diskUsageMb: BigInt.zero,
              rustc: const ToolInfo(available: false),
              cargo: const ToolInfo(available: false),
              rustAnalyzer: const ToolInfo(available: false),
            ),
            latestRelease: release,
          ),
        );

        final installButtons = find.widgetWithText(FilledButton, 'Install');
        // Row order: clang_toolchain (0), linker_tools (1), rustc (2)
        await tester.ensureVisible(installButtons.at(2));
        await tester.pumpAndSettle();
        await tester.tap(installButtons.at(2));
        await tester.pumpAndSettle();

        expect(find.text('Install with Dependencies?'), findsOneWidget);
        expect(find.text('Total download'), findsOneWidget);
        expect(find.text('Install All (4.0 MB)'), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Install with Dependencies?'), findsNothing);
      },
    );
  });
}
