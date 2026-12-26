import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/terminal/pages/terminal_page.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';

import 'fake_terminal_api.dart';

void main() {
  group('TerminalPage overflow menu', () {
    testWidgets(
      'lists copy, paste, restart, and stop actions and dispatches restart',
      (tester) async {
        final fakeApi = FakeTerminalApi();
        RustLib.initMock(api: fakeApi);
        addTearDown(fakeApi.closeStreams);

        final store = SettingsStore(InMemorySettingsBackend());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const TerminalPage(cwd: '.', title: 'Shell'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final startsBefore = fakeApi.spawned.length;
        await tester.tap(find.byIcon(Icons.more_vert_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Copy Selection'), findsOneWidget);
        expect(find.text('Paste'), findsOneWidget);
        expect(find.text('Restart Session'), findsOneWidget);
        expect(find.text('Stop Process'), findsOneWidget);

        await tester.tap(find.text('Restart Session'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(fakeApi.spawned.length, greaterThan(startsBefore));
      },
    );
  });
}
