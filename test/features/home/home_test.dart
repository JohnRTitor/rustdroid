import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/home/pages/home_page.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';
import 'package:rustdroid/src/rust/api/project.dart';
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
    'HomePage renders compact welcome banner, quick actions, and recent projects',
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
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const HomePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('RustDroid'), findsOneWidget);
      expect(find.text('Welcome to RustDroid'), findsOneWidget);
      expect(find.text('1 project'), findsOneWidget);
      expect(find.text('Browse Templates'), findsOneWidget);
      expect(find.text('QUICK ACTIONS'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.text('Clone'), findsOneWidget);
      expect(find.text('REST API'), findsOneWidget);
      expect(find.text('RECENT PROJECTS'), findsOneWidget);
      expect(find.text('recent_crate'), findsOneWidget);

      // Dismissing the banner persists the preference and shows the compact strip.
      await tester.tap(find.byTooltip('Hide welcome banner'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome to RustDroid'), findsNothing);
      expect(store.showWelcomeBanner, isFalse);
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
            (ref) => ({String? customPath}) async => _toolchain(analyzer: false),
          ),
        ],
        child: MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: const HomePage(),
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
            (ref) => ({String? customPath}) => completer.future,
          ),
        ],
        child: MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: const HomePage(),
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
}
