import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/features/toolchain/dialogs/toolchain_dialog.dart';
import 'package:rustdroid/features/toolchain/models/toolchain_release.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

/// A probed toolchain with the given tools available.
ToolchainInfo _info({
  bool rustc = true,
  bool cargo = true,
  bool analyzer = true,
}) => ToolchainInfo(
  installPath: '/toolchain',
  diskUsageMb: BigInt.from(42),
  rustc: ToolInfo(available: rustc, version: rustc ? 'rustc 1.85.0' : null),
  cargo: ToolInfo(available: cargo, version: cargo ? 'cargo 1.85.0' : null),
  rustAnalyzer: ToolInfo(
    available: analyzer,
    version: analyzer ? 'rust-analyzer 1.85.0' : null,
  ),
);

void main() {
  group('Toolchain availability', () {
    test('an unprobed state is unknown, not missing', () {
      const state = ToolchainState();

      expect(state.isProbed, isFalse);
      expect(state.cargoAvailable, isNull);
      expect(state.rustAnalyzerAvailable, isNull);
      // The UI treats an unknown tool as "keep enabled": only `false`
      // disables an action.
    });

    test('a fully available toolchain reports ready', () {
      final state = ToolchainState(toolchainInfo: _info());

      expect(state.isProbed, isTrue);
      expect(state.isFullyAvailable, isTrue);
    });

    test('a missing language server is not hidden by an installed Cargo', () {
      final state = ToolchainState(toolchainInfo: _info(analyzer: false));

      expect(state.cargoAvailable, isTrue);
      expect(state.rustAnalyzerAvailable, isFalse);
      expect(state.isFullyAvailable, isFalse);
    });

    test('loadToolchainInfo goes through the loader seam', () async {
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async => _info(cargo: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(toolchainControllerProvider.notifier)
          .loadToolchainInfo();

      final state = container.read(toolchainControllerProvider);
      expect(state.isProbed, isTrue);
      expect(state.cargoAvailable, isFalse);
      expect(state.rustAnalyzerAvailable, isTrue);
      expect(state.isLoading, isFalse);
    });

    test(
      'concurrent probes share one native call and the result is cached',
      () async {
        var calls = 0;
        final completer = Completer<ToolchainInfo>();
        final container = ProviderContainer(
          overrides: [
            toolchainInfoLoaderProvider.overrideWith(
              (ref) => ({String? customPath}) {
                calls++;
                return completer.future;
              },
            ),
          ],
        );
        addTearDown(container.dispose);

        final controller = container.read(toolchainControllerProvider.notifier);
        final first = controller.loadToolchainInfo();
        final second = controller.loadToolchainInfo();
        expect(calls, 1, reason: 'the running probe is shared');

        completer.complete(_info());
        await Future.wait([first, second]);
        expect(calls, 1);

        // An already probed toolchain is served from the cache.
        await controller.loadToolchainInfo();
        expect(calls, 1);

        // The refresh buttons force a new probe.
        await controller.loadToolchainInfo(force: true);
        expect(calls, 2);
      },
    );

    test('a failed probe is not cached and can be retried', () async {
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) => ({String? customPath}) async {
              calls++;
              if (calls == 1) throw StateError('probe failed');
              return _info();
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(toolchainControllerProvider.notifier);
      await controller.loadToolchainInfo();

      var state = container.read(toolchainControllerProvider);
      expect(state.isProbed, isFalse);
      expect(state.isLoading, isFalse);

      await controller.loadToolchainInfo();

      state = container.read(toolchainControllerProvider);
      expect(calls, 2, reason: 'a failure must not be cached');
      expect(state.isProbed, isTrue);
    });

    test('customPath is forwarded to the loader', () async {
      String? seen;
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) => ({String? customPath}) async {
              seen = customPath;
              return _info();
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(toolchainControllerProvider.notifier)
          .loadToolchainInfo(customPath: '/custom/toolchain');

      expect(seen, '/custom/toolchain');
    });
    test('only the components of missing tools are re-downloaded', () async {
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async => _info(analyzer: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      final controller = container.read(toolchainControllerProvider.notifier);
      await controller.loadToolchainInfo();

      // A release with one asset per tool: rustc, cargo and the analyzer.
      final release = ToolchainRelease(
        tag: 'v1',
        title: 'v1',
        assets: <ToolchainReleaseAsset>[
          for (final id in <String>[
            'rust_std',
            'rustc',
            'cargo',
            'rust_analyzer',
          ])
            ToolchainReleaseAsset(
              id: id,
              name: id,
              fileName: '$id.tar.xz',
              sizeBytes: 1024,
              downloadUrl:
                  'https://github.com/o/r/releases/download/v1/$id.tar.xz',
              isManifestComponent: true,
            ),
        ],
      );

      final missing = controller.missingReleaseAssets(release);
      // rustc, rust_std and cargo already work; only the analyzer is missing.
      expect(missing.map((a) => a.id), <String>['rust_analyzer']);
    });
  });

  group('Toolchain dialog', () {
    testWidgets('names a missing tool and offers its install', (tester) async {
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async => _info(analyzer: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ToolchainDialog())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('rust-analyzer'), findsOneWidget);
      expect(find.text('Not installed'), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
      expect(find.text('Setup required'), findsOneWidget);
    });

    testWidgets('reports every missing tool with an install entry each', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async =>
                    _info(rustc: false, cargo: false, analyzer: false),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ToolchainDialog())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not Installed'), findsOneWidget);
      expect(find.text('Install'), findsNWidgets(3));
    });

    testWidgets('a found tool without a version is not shown as ready', (
      tester,
    ) async {
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async => ToolchainInfo(
                  installPath: '/toolchain',
                  diskUsageMb: BigInt.zero,
                  rustc: const ToolInfo(
                    available: true,
                    version: 'rustc 1.85.0',
                  ),
                  cargo: const ToolInfo(
                    available: true,
                    version: 'cargo 1.85.0',
                  ),
                  // The analyzer was found but cannot run.
                  rustAnalyzer: const ToolInfo(available: true),
                ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ToolchainDialog())),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Found, but it does not report a version'),
        findsOneWidget,
      );
      // A broken tool keeps its install path.
      expect(find.text('Install'), findsOneWidget);
      expect(find.text('Installed & Ready'), findsNothing);
      expect(find.text('Setup required'), findsOneWidget);
    });

    testWidgets('shows a spinner while the first probe runs', (tester) async {
      final completer = Completer<ToolchainInfo>();
      final container = ProviderContainer(
        overrides: [
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) => completer.future,
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: ToolchainDialog())),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completer.complete(_info());
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
