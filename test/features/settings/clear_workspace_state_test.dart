import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/features/settings/pages/storage_advanced_settings_page.dart';

import '../../helpers/toast_test_helper.dart';

void main() {
  setUp(() {
    SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
  });

  tearDown(() {
    SecretStore.shared = null;
  });

  testWidgets(
    'Clear All Workspace State confirms, invokes seam, bumps epoch, and reports count',
    (tester) async {
      var calls = 0;
      final container = ProviderContainer(
        overrides: [
          settingsStoreProvider.overrideWithValue(
            SettingsStore(InMemorySettingsBackend()),
          ),
          clearAllWorkspacesFnProvider.overrideWithValue(() async {
            calls += 1;
            return BigInt.from(3);
          }),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: StorageAdvancedSettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Clear All Workspace State'));
      await tester.pumpAndSettle();

      expect(find.text('Clear all workspace state?'), findsOneWidget);
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(container.read(workspaceResetEpochProvider), 1);
      expect(
        find.text('Cleared workspace state for 3 projects.'),
        findsOneWidget,
      );
      resetToasts();
    },
  );

  testWidgets('Clear All Workspace State reports empty store cleanly', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(
          SettingsStore(InMemorySettingsBackend()),
        ),
        clearAllWorkspacesFnProvider.overrideWithValue(() async => BigInt.zero),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StorageAdvancedSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Clear All Workspace State'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(find.text('No saved workspace state to clear.'), findsOneWidget);
    expect(container.read(workspaceResetEpochProvider), 1);
    resetToasts();
  });

  testWidgets('Clear All Workspace State shows error message on failure', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        settingsStoreProvider.overrideWithValue(
          SettingsStore(InMemorySettingsBackend()),
        ),
        clearAllWorkspacesFnProvider.overrideWithValue(() async {
          throw Exception('db locked');
        }),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: StorageAdvancedSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Clear All Workspace State'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Could not clear workspace state:'),
      findsOneWidget,
    );
    expect(container.read(workspaceResetEpochProvider), 0);
    resetToasts();
  });
}
