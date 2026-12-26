import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/terminal/controllers/terminal_controller.dart';
import 'package:rustdroid/features/terminal/controllers/terminal_workspace_controller.dart';
import 'package:rustdroid/features/terminal/pages/terminal_page.dart';
import 'package:rustdroid/features/terminal/widgets/terminal_drawer.dart';

/// Records the terminal tab controllers that were disposed.
///
/// The page disposes the controller of a tab explicitly when the tab is
/// closed, so the observer sees that the PTY of the closed tab is stopped.
final class _DisposalObserver extends ProviderObserver {
  final List<TerminalArgs> disposed = <TerminalArgs>[];

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    final provider = context.provider;
    if (provider is TerminalControllerProvider) {
      disposed.add(provider.argument as TerminalArgs);
    }
  }
}

void main() {
  group('TerminalPage Multi-Tab Tests', () {
    testWidgets('renders initial tab, adds new tab, switches, and closes tab', (
      tester,
    ) async {
      final observer = _DisposalObserver();

      await tester.pumpWidget(
        ProviderScope(
          observers: [observer],
          overrides: [
            settingsStoreProvider.overrideWithValue(
              SettingsStore(InMemorySettingsBackend()),
            ),
          ],
          child: const MaterialApp(home: TerminalPage(cwd: '/dummy/project')),
        ),
      );
      await tester.pump();

      // Initial tab Term 1
      expect(find.text('Term 1'), findsOneWidget);
      expect(find.text('Term 2'), findsNothing);

      // Add second tab via header action or tab bar '+'
      final addTabButtons = find.byTooltip('Add Tab');
      expect(addTabButtons, findsOneWidget);
      await tester.tap(addTabButtons);
      await tester.pumpAndSettle();

      // Both Term 1 and Term 2 should now exist
      expect(find.text('Term 1'), findsOneWidget);
      expect(find.text('Term 2'), findsOneWidget);

      // Switch back to Term 1
      await tester.tap(find.text('Term 1'));
      await tester.pumpAndSettle();

      // Close Term 2 (both tabs show close button when tabs > 1)
      final closeTabButtons = find.byIcon(Icons.close_rounded);
      expect(closeTabButtons, findsNWidgets(2));
      final disposedBefore = observer.disposed.length;
      await tester.tap(closeTabButtons.last);
      await tester.pumpAndSettle();

      // The controller of the closed tab is disposed (its PTY is stopped),
      // the controller of the remaining tab is kept alive.
      expect(observer.disposed.length, disposedBefore + 1);

      // Term 2 is removed, only Term 1 remains
      expect(find.text('Term 1'), findsOneWidget);
      expect(find.text('Term 2'), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsNothing);
    });

    testWidgets(
      'popping TerminalPage keeps session alive and drawer allows killing it',
      (tester) async {
        final observer = _DisposalObserver();

        await tester.pumpWidget(
          ProviderScope(
            observers: [observer],
            overrides: [
              settingsStoreProvider.overrideWithValue(
                SettingsStore(InMemorySettingsBackend()),
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: TerminalDrawerHost(
                    defaultCwd: '/dummy/project',
                    child: Center(
                      child: ElevatedButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const TerminalPage(cwd: '/dummy/project'),
                          ),
                        ),
                        child: const Text('Open Full Terminal'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Full Terminal'));
        await tester.pumpAndSettle();
        expect(find.text('Term 1'), findsOneWidget);

        // Press Back (minimize) -> controller MUST NOT be disposed!
        final disposedBefore = observer.disposed.length;
        await tester.tap(find.byTooltip('Minimize (keep running)'));
        await tester.pumpAndSettle();

        expect(observer.disposed.length, disposedBefore);
        expect(find.text('1 terminal open'), findsOneWidget);

        // Expand drawer, then explicitly kill terminal.
        await tester.tap(find.byTooltip('Expand Terminal Drawer'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Kill Terminal'), findsOneWidget);

        await tester.tap(find.byTooltip('Kill Terminal'));
        await tester.pumpAndSettle();

        expect(observer.disposed.length, disposedBefore + 1);
        final container = ProviderScope.containerOf(
          tester.element(find.text('Open Full Terminal')),
        );
        expect(
          container.read(terminalWorkspaceControllerProvider).tabs,
          isEmpty,
        );
      },
    );
  });
}
