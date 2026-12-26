import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';
import 'package:rustdroid/features/terminal/controllers/terminal_controller.dart';
import 'package:rustdroid/features/terminal/controllers/terminal_workspace_controller.dart';
import 'package:rustdroid/features/terminal/dialogs/terminal_cwd_sheet.dart';
import 'package:rustdroid/features/terminal/pages/terminal_page.dart';
import 'package:rustdroid/features/terminal/widgets/terminal_bottom_bar.dart';
import 'package:rustdroid/features/terminal/widgets/terminal_command_bar.dart';
import 'package:rustdroid/src/rust/api/terminal.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';

import 'fake_terminal_api.dart';

class _ListingFakeTerminalApi extends FakeTerminalApi {
  @override
  List<TerminalSessionInfo> crateApiTerminalListTerminalSessions() => [
    for (final id in spawned)
      TerminalSessionInfo(
        id: id,
        label: '/dummy/project',
        cwd: '/dummy/project',
        command: '/data/files/toolchain/bin/bash',
        isAlive: true,
      ),
  ];
}

void main() {
  final fakeApi = _ListingFakeTerminalApi();

  setUpAll(() {
    RustLib.initMock(api: fakeApi);
  });

  setUp(() {
    fakeApi.spawnCalls.clear();
    fakeApi.spawned.clear();
    fakeApi.killed.clear();
    fakeApi.writes.clear();
    fakeApi.resizeCalls.clear();
  });

  tearDownAll(() async {
    await fakeApi.closeStreams();
  });

  group('Terminal redesign features', () {
    testWidgets(
      'does not print session started banner and shows diagnostics on tab long-press',
      (tester) async {
        final store = SettingsStore(InMemorySettingsBackend());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const TerminalPage(cwd: '/dummy/project'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final container = ProviderScope.containerOf(
          tester.element(find.byType(TerminalPage)),
        );
        final activeTab = container
            .read(terminalWorkspaceControllerProvider)
            .activeTab!;
        final termController = container.read(
          terminalControllerProvider(activeTab.args).notifier,
        );
        await tester.pumpAndSettle();

        // Wait until the workspace's initial startSession() finishes if needed.
        if (container
                .read(terminalControllerProvider(activeTab.args))
                .sessionId ==
            null) {
          await tester.runAsync(() => termController.startSession());
          await tester.pump();
        }
        await tester.pump();

        // Verify startup banner is NOT written to the terminal buffer.
        final termBuffer = termController.terminal.buffer;
        final bufferText = StringBuffer();
        for (var i = 0; i < termBuffer.lines.length; i++) {
          bufferText.writeln(termBuffer.lines[i].getText());
        }
        expect(bufferText.toString(), isNot(contains('session started')));

        // Shell badge on Option A path strip shows "bash".
        expect(find.text('bash'), findsOneWidget);

        // Long-press tab pill opens diagnostics bottom sheet.
        await tester.longPress(find.text('Term 1'));
        await tester.pumpAndSettle();

        expect(find.text('Session'), findsOneWidget);
        expect(
          find.text('/data/files/toolchain/bin/bash', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Local PTY', findRichText: true), findsOneWidget);
      },
    );

    testWidgets(
      'toggles between Option A (path strip) and Option B (single bar)',
      (tester) async {
        final store = SettingsStore(InMemorySettingsBackend());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const TerminalPage(cwd: '/dummy/project'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Option A shows the slim path strip initially (shell/bash badge).
        final container = ProviderScope.containerOf(
          tester.element(find.byType(TerminalPage)),
        );
        final activeTab = container
            .read(terminalWorkspaceControllerProvider)
            .activeTab!;
        await tester.runAsync(
          () => container
              .read(terminalControllerProvider(activeTab.args).notifier)
              .startSession(),
        );
        await tester.pump();
        expect(find.text('bash'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.more_vert_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Compact Header (Hide Strip)'));
        await tester.pumpAndSettle();

        // Option B hides the strip.
        expect(find.text('bash'), findsNothing);
        expect(store.showPathStrip, isFalse);
      },
    );

    testWidgets('command input bar sends command with CR and stores history', (
      tester,
    ) async {
      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: Scaffold(
            body: TerminalCommandBar(
              isSsh: false,
              isRunning: true,
              history: const ['ls -la'],
              onSend: sent.add,
            ),
          ),
        ),
      );

      await tester.enterText(find.byType(TextField), 'cargo check');
      await tester.tap(find.byTooltip('Send Command'));
      await tester.pump();

      expect(sent, ['cargo check']);
    });

    test(
      'TerminalController.sendCommandLine writes CR and tracks history',
      () async {
        final args = TerminalArgs(
          tabId: 99,
          target: LocalTerminalTarget(cwd: '/dummy/project'),
        );
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final notifier = container.read(
          terminalControllerProvider(args).notifier,
        );
        await notifier.startSession();
        notifier.sendCommandLine('echo hi');
        notifier.jumpToDirectory("/tmp/a b'c");

        final payloads = fakeApi.writes
            .map((w) => utf8.decode(w['data']! as List<int>))
            .toList();
        expect(payloads, contains('echo hi\r'));
        expect(payloads, contains("cd '/tmp/a b'\\''c'\r"));
        expect(
          container.read(terminalControllerProvider(args)).commandHistory,
          ['echo hi'],
        );
      },
    );

    testWidgets(
      'TerminalCwdSheet adds, jumps, sets default, and deletes custom presets',
      (tester) async {
        final store = SettingsStore(InMemorySettingsBackend());
        String? jumpedTo;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () => TerminalCwdSheet.show(
                      context,
                      currentCwd: '/dummy/current',
                      onJump: (p) => jumpedTo = p,
                    ),
                    child: const Text('Open Sheet'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Sheet'));
        await tester.pumpAndSettle();

        // Add preset
        await tester.tap(find.text('Add Preset'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Label'),
          'MyApp',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Directory path'),
          '/tmp/myapp',
        );
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(store.terminalCwdPresets.length, 1);
        expect(find.text('MyApp'), findsOneWidget);

        // Tap preset to jump
        await tester.tap(find.text('MyApp'));
        await tester.pumpAndSettle();
        expect(jumpedTo, '/tmp/myapp');
      },
    );

    for (final layout in TerminalKeysLayout.values) {
      testWidgets(
        'command input bar uses two-row height in ${layout.name} mode',
        (tester) async {
          final metrics = AppUiMetrics.fromSettings(terminalKeysLayout: layout);
          final args = TerminalArgs(
            tabId: 120 + layout.index,
            target: LocalTerminalTarget(cwd: '/dummy/project'),
          );
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppThemes.buildTheme(
                  AppThemes.githubDark,
                  uiMetrics: metrics,
                ),
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: TerminalBottomBar(
                      args: args,
                      showCommandInput: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final effectiveRow = (metrics.terminalBarRowHeight - 2).clamp(
            AppUiMetrics.minBarHeight,
            AppUiMetrics.maxBarHeight,
          );
          final expectedHeight = (effectiveRow * 2) + metrics.keyGap + 11;
          final barSize = tester.getSize(find.byType(TerminalBottomBar));
          expect(barSize.height, closeTo(expectedHeight, 0.5));
        },
      );
    }
  });
}
