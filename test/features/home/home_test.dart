import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/mascot/crab_companion_controller.dart';
import 'package:rustdroid/core/mascot/crab_state.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/home/pages/home_page.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';
import 'package:rustdroid/src/rust/api/project.dart';

import '../../helpers/toast_test_helper.dart';
import '../projects/projects_test.dart';

/// A probed toolchain with the given tools available.
ToolchainInfo _toolchain({
  bool rustc = true,
  bool cargo = true,
  bool analyzer = true,
  bool withVersions = true,
}) => ToolchainInfo(
  installPath: '/toolchain',
  diskUsageMb: BigInt.zero,
  rustc: ToolInfo(
    available: rustc,
    version: rustc && withVersions ? 'rustc 1.85.0' : null,
  ),
  cargo: ToolInfo(
    available: cargo,
    version: cargo && withVersions ? 'cargo 1.85.0' : null,
  ),
  rustAnalyzer: ToolInfo(
    available: analyzer,
    version: analyzer && withVersions ? 'rust-analyzer 1.85.0' : null,
  ),
);

void main() {
  testWidgets(
    'HomePage renders greeting card without duplicate branding or dismiss icon',
    (tester) async {
      final controller = MockProjectsController([
        const ProjectInfo(
          id: '1',
          path: '/projects/recent_crate',
          metadata: ProjectMetadata(
            name: 'recent_crate',
            language: 'Rust',
            projectType: ProjectType.binary,
            edition: RustEdition.e2021,
            createdAt: '2026-10-14T00:00:00Z',
            lastEditedAt: '2026-10-14T01:00:00Z',
            pin: 1,
          ),
          targetBinary: 'recent_crate',
        ),
      ]);
      final store = SettingsStore(InMemorySettingsBackend());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsStoreProvider.overrideWithValue(store),
            projectsControllerProvider.overrideWith(() => controller),
          ],
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const HomePage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // App name appears exactly once (AppBar only, never duplicated in hero).
      expect(find.text('RustDroid'), findsOneWidget);
      expect(find.text('Welcome to RustDroid'), findsNothing);
      expect(find.byTooltip('Hide welcome banner'), findsNothing);

      expect(find.text('~/crates \$'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('project'), findsOneWidget);
      expect(find.text('Templates'), findsOneWidget);
      expect(find.text('QUICK ACTIONS'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.text('Clone'), findsOneWidget);
      expect(find.text('REST API'), findsOneWidget);
      expect(find.text('RECENT PROJECTS'), findsOneWidget);
      expect(find.text('recent_crate'), findsOneWidget);

      // Secret 5-tap easter egg on the greeting prompt area.
      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('~/crates \$'));
        await tester.pump();
      }
      await pumpToast(tester);
      expect(activeToastCount(), 1);
      resetToasts();
    },
  );

  testWidgets('the welcome banner stops claiming the LSP is ready', (
    tester,
  ) async {
    final store = SettingsStore(InMemorySettingsBackend());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          projectsControllerProvider.overrideWith(
            () => MockProjectsController([]),
          ),
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) async => _toolchain(analyzer: false),
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const HomePage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The badge no longer claims a language server that is not installed.
    expect(find.text('LSP ready'), findsNothing);
    expect(find.text('Setup LSP'), findsOneWidget);
  });

  testWidgets('the status strip separates checking from a failed probe', (
    tester,
  ) async {
    final store = SettingsStore(InMemorySettingsBackend());
    await store.setShowWelcomeBanner(false);
    final completer = Completer<ToolchainInfo>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          projectsControllerProvider.overrideWith(
            () => MockProjectsController([]),
          ),
          toolchainInfoLoaderProvider.overrideWith(
            (ref) =>
                ({String? customPath}) => completer.future,
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const HomePage(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Checking toolchain…'), findsOneWidget);

    completer.completeError(StateError('probe failed'));
    await tester.pumpAndSettle();

    // A failed probe is not "still checking": the strip says so and stays
    // tappable to the toolchain manager.
    expect(find.textContaining('Checking toolchain…'), findsNothing);
    expect(find.textContaining('Toolchain status unknown'), findsOneWidget);
  });

  testWidgets('tapping hero crab triggers tickled state and giggle bubble', (
    tester,
  ) async {
    final store = SettingsStore(InMemorySettingsBackend());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          projectsControllerProvider.overrideWith(
            () => MockProjectsController([]),
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const HomePage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    expect(container.read(crabCompanionControllerProvider).state, CrabState.idle);

    await tester.tap(find.bySemanticsLabel('Tickle the crab mascot'));
    await tester.pump();
    expect(
      container.read(crabCompanionControllerProvider).state,
      CrabState.tickled,
    );
    expect(find.text('Hehe!'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200));
    expect(container.read(crabCompanionControllerProvider).state, CrabState.idle);
    expect(find.text('Hehe!'), findsNothing);
  });
}
