import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/app.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/app/routes.dart';
import 'package:rustdroid/core/services/seasonal_effects.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/editor/pages/editor_page.dart';
import 'package:rustdroid/features/home/pages/home_page.dart';

/// Disables repeating ambient seasonal tickers so `pumpAndSettle` completes.
class _SeasonalOffNotifier extends SeasonalOverrideNotifier {
  @override
  SeasonalOverride? build() => SeasonalOverride.off;
}

/// Pumps the app with [store] as its persisted settings.
Future<void> pumpApp(WidgetTester tester, SettingsStore store) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        seasonalOverrideProvider.overrideWith(_SeasonalOffNotifier.new),
      ],
      child: const RustdroidApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySettingsBackend backend;

  setUp(() {
    backend = InMemorySettingsBackend();
  });

  testWidgets('RustdroidApp mounts and displays HomePage', (tester) async {
    await pumpApp(tester, SettingsStore(backend));

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.text('RustDroid'), findsOneWidget);
    expect(find.text('QUICK ACTIONS'), findsOneWidget);
  });

  testWidgets('RustdroidApp restores the persisted theme', (tester) async {
    final SettingsStore store = SettingsStore(backend);
    await store.setThemeId('dracula');

    await pumpApp(tester, store);

    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );
    expect(app.theme, isNotNull);
    expect(app.theme!.colorScheme.primary, AppThemes.dracula.primary);
    expect(app.theme!.colorScheme.surface, AppThemes.dracula.surface);
    expect(app.theme!.brightness, Brightness.dark);
  });

  testWidgets('RustdroidApp falls back to the default theme', (tester) async {
    final SettingsStore store = SettingsStore(backend);
    // A theme that does not exist must not break the start of the app.
    await store.setThemeId('a_theme_that_does_not_exist');

    await pumpApp(tester, store);

    final MaterialApp app = tester.widget<MaterialApp>(
      find.byType(MaterialApp),
    );
    expect(app.theme, isNotNull);
    expect(app.theme!.colorScheme.primary, AppThemes.githubDark.primary);
    expect(app.theme!.brightness, Brightness.dark);
  });

  testWidgets('Home "View all" switches to the Projects tab', (tester) async {
    await pumpApp(tester, SettingsStore(backend));

    await tester.tap(find.text('View all'));
    // The Projects page shows a spinner while the (unavailable in tests)
    // project backend loads, so settle a fixed amount instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final NavigationBar bar = tester.widget<NavigationBar>(
      find.byType(NavigationBar),
    );
    expect(bar.selectedIndex, 1);
  });

  testWidgets('Settings sub-pages hide the bottom navigation bar', (
    tester,
  ) async {
    await pumpApp(tester, SettingsStore(backend));

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Settings'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('EditorRoute opens EditorPage with project query parameters', (
    tester,
  ) async {
    await pumpApp(tester, SettingsStore(backend));

    final BuildContext context = tester.element(find.byType(HomePage));
    const EditorRoute(
      projectPath: '/tmp/demo_project',
      projectName: 'demo_project',
    ).push(context);
    await tester.pumpAndSettle();

    expect(find.byType(EditorPage), findsOneWidget);
    expect(find.text('Open a project to edit it.'), findsNothing);
    expect(find.text('demo_project'), findsOneWidget);
  });
}
