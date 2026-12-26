import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';
import 'package:rustdroid/features/terminal/controllers/terminal_controller.dart';
import 'package:rustdroid/features/terminal/dialogs/terminal_settings_dialog.dart';
import 'package:rustdroid/features/terminal/models/ssh_target.dart';
import 'package:rustdroid/features/terminal/widgets/terminal_extra_keys_bar.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';
import 'package:rustdroid/src/rust/api/terminal.dart';

import 'fake_terminal_api.dart';

void main() {
  final args = TerminalArgs(
    tabId: 1,
    target: LocalTerminalTarget(cwd: '/test/cwd'),
  );

  group('TerminalController Tests', () {
    test('initial state and customization', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = terminalControllerProvider(args);
      final controller = container.read(provider.notifier);

      expect((args.target as LocalTerminalTarget).cwd, '/test/cwd');
      final initial = container.read(provider);
      expect(initial.sessionId, isNull);
      expect(initial.isRunning, isFalse);
      expect(initial.fontSize, 13.0);
      expect(initial.showExtraKeys, isTrue);
      expect(initial.isCtrlActive, isFalse);
      expect(initial.isAltActive, isFalse);

      // Font size adjustment
      controller.setFontSize(16.0);
      expect(container.read(provider).fontSize, 16.0);

      // Extra keys toggle
      controller.toggleShowExtraKeys();
      expect(container.read(provider).showExtraKeys, isFalse);
      controller.toggleShowExtraKeys();
      expect(container.read(provider).showExtraKeys, isTrue);

      // Modifier keys toggle
      controller.sendExtraKey('CTRL');
      expect(container.read(provider).isCtrlActive, isTrue);
      controller.sendExtraKey('CTRL');
      expect(container.read(provider).isCtrlActive, isFalse);

      controller.sendExtraKey('ALT');
      expect(container.read(provider).isAltActive, isTrue);
      controller.sendExtraKey('ALT');
      expect(container.read(provider).isAltActive, isFalse);
    });

    test('two tabs with equal configuration get independent controllers', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final firstArgs = TerminalArgs(
        tabId: 1,
        target: LocalTerminalTarget(cwd: '/test'),
      );
      final secondArgs = TerminalArgs(
        tabId: 2,
        target: LocalTerminalTarget(cwd: '/test'),
      );
      final first = terminalControllerProvider(firstArgs);
      final second = terminalControllerProvider(secondArgs);

      expect(container.read(first).fontSize, 13.0);
      expect(container.read(second).fontSize, 13.0);

      container.read(first.notifier).setFontSize(18.0);
      expect(container.read(first).fontSize, 18.0);
      expect(container.read(second).fontSize, 13.0);
      expect(
        identical(
          container.read(first.notifier),
          container.read(second.notifier),
        ),
        isFalse,
      );
    });

    test('spawns an independent PTY per tab and stops it when disposed', () async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final firstArgs = TerminalArgs(
        tabId: 10,
        target: LocalTerminalTarget(cwd: '/test/first'),
      );
      final secondArgs = TerminalArgs(
        tabId: 11,
        target: LocalTerminalTarget(cwd: '/test/second'),
      );
      final first = terminalControllerProvider(firstArgs);
      final second = terminalControllerProvider(secondArgs);

      final firstController = container.read(first.notifier)
        ..configure(
          homeDir: '/home/test',
          gitUserName: 'Dev',
          gitUserEmail: 'dev@example.com',
        );
      final secondController = container.read(second.notifier);
      await firstController.startSession();
      await secondController.startSession();

      expect(api.spawned, hasLength(2));
      final firstSession = container.read(first).sessionId;
      final secondSession = container.read(second).sessionId;
      expect(firstSession, isNotNull);
      expect(secondSession, isNotNull);
      expect(firstSession, isNot(secondSession));
      expect(container.read(first).isRunning, isTrue);
      expect(container.read(second).isRunning, isTrue);

      // The home directory and the Git identity of the settings reach the PTY.
      final spawn = api.spawnCalls.first;
      expect(spawn['cwd'], '/test/first');
      final env = spawn['env']! as Map<String, String>;
      expect(env['HOME'], '/home/test');
      expect(env['GIT_AUTHOR_NAME'], 'Dev');
      expect(env['GIT_AUTHOR_EMAIL'], 'dev@example.com');

      // Disposing the provider instance (what closing a tab does) stops the
      // PTY of that tab only.
      container.invalidate(first);
      await Future<void>.value();
      expect(api.killed, <int>[firstSession!]);
      expect(api.killed, isNot(contains(secondSession)));
      expect(container.read(second).isRunning, isTrue);
    });

    test('routes SSH credentials to the SSH spawn only', () async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final args = TerminalArgs(
        tabId: 21,
        target: const SshTerminalTarget(
          SshTarget(host: 'example.com', port: 2222, username: 'dev'),
        ),
      );
      final provider = terminalControllerProvider(args);
      final controller = container.read(provider.notifier)
        ..configure(sshPassword: 'hunter2');
      await controller.startSession();

      expect(api.spawnCalls, isEmpty);
      final call = api.sshSpawnCalls.single;
      expect(call['host'], 'example.com');
      expect(call['port'], 2222);
      expect(call['username'], 'dev');
      expect(call['password'], 'hunter2');
      expect(call['privateKeyPath'], isNull);
      expect(call['passphrase'], isNull);

      // The key method forwards the key and the passphrase, never a password.
      final keyArgs = TerminalArgs(
        tabId: 22,
        target: const SshTerminalTarget(
          SshTarget(
            host: 'example.com',
            username: 'dev',
            authMethod: SshAuthMethod.privateKey,
            privateKeyPath: '/keys/id_ed25519',
          ),
        ),
      );
      final keyProvider = terminalControllerProvider(keyArgs);
      final keyController = container.read(keyProvider.notifier)
        ..configure(sshPassphrase: 'secret');
      await keyController.startSession();

      final keyCall = api.sshSpawnCalls.last;
      expect(keyCall['privateKeyPath'], '/keys/id_ed25519');
      expect(keyCall['passphrase'], 'secret');
      expect(keyCall['password'], isNull);
    });

    test('consumes the terminal event stream instead of polling', () async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      final args = TerminalArgs(
        tabId: 12,
        target: LocalTerminalTarget(cwd: '/test/stream'),
      );
      final provider = terminalControllerProvider(args);
      final controller = container.read(provider.notifier);
      await controller.startSession();

      final sessionId = container.read(provider).sessionId;
      expect(sessionId, isNotNull);

      final stream = api.streamOf(sessionId!);
      stream.add(
        TerminalEvent.output(Uint8List.fromList(utf8.encode('streamed '))),
      );
      // Split a 3-byte UTF-8 character (`€` = E2 82 AC) across two chunks.
      stream.add(TerminalEvent.output(Uint8List.fromList(<int>[0xE2, 0x82])));
      stream.add(TerminalEvent.output(Uint8List.fromList(<int>[0xAC])));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(provider).isRunning, isTrue);
      // Output must reach the terminal buffer immediately before session exit.
      expect(controller.terminal.buffer.getText(), contains('streamed €'));

      stream.add(const TerminalEvent.exited(0));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(provider).isRunning, isFalse);
      expect(container.read(provider).sessionId, isNull);

      // Resizing after the session exited must not call into Rust with a stale
      // session id.
      controller.resize(100, 40);
      expect(api.resizeCalls, isEmpty);
    });

    test(
      'absorbs errors from write and resize racing with session exit',
      () async {
        final api = FakeTerminalApi();
        RustLib.initMock(api: api);
        addTearDown(api.closeStreams);
        addTearDown(RustLib.dispose);

        final container = ProviderContainer();
        addTearDown(container.dispose);

        final args = TerminalArgs(
          tabId: 13,
          target: LocalTerminalTarget(cwd: '/test/race'),
        );
        final provider = terminalControllerProvider(args);
        final controller = container.read(provider.notifier);
        await controller.startSession();

        api.ioError = StateError('Session not found');
        controller.resize(90, 30);
        controller.sendExtraKey('TAB');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // No unhandled zone error occurred.
        expect(container.read(provider).isRunning, isTrue);
      },
    );
  });

  group('Terminal Widgets Tests', () {
    testWidgets(
      'TerminalExtraKeysBar renders all virtual buttons and toggles modifiers',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final provider = terminalControllerProvider(args);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(body: TerminalExtraKeysBar(args: args)),
            ),
          ),
        );

        expect(find.text('ESC'), findsOneWidget);
        expect(find.text('TAB'), findsOneWidget);
        expect(find.text('CTRL'), findsOneWidget);
        expect(find.text('ALT'), findsOneWidget);
        expect(find.text('↑'), findsOneWidget);
        expect(find.text('↓'), findsOneWidget);
        expect(find.text('←'), findsOneWidget);
        expect(find.text('→'), findsOneWidget);
        expect(find.text('HOME'), findsOneWidget);
        expect(find.text('END'), findsOneWidget);
        expect(find.text('DEL'), findsOneWidget);

        // Tap CTRL to activate modifier
        await tester.tap(find.text('CTRL'));
        await tester.pump();
        expect(container.read(provider).isCtrlActive, isTrue);

        // Tap ALT to activate modifier
        await tester.tap(find.text('ALT'));
        await tester.pump();
        expect(container.read(provider).isAltActive, isTrue);
      },
    );

    for (final layout in TerminalKeysLayout.values) {
      testWidgets(
        'TerminalExtraKeysBar renders ${layout.name} at 360dp without overflow',
        (tester) async {
          tester.view.physicalSize = const Size(360, 800);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final container = ProviderContainer();
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: AppThemes.buildTheme(
                  AppThemes.githubDark,
                  uiMetrics: AppUiMetrics.fromSettings(
                    terminalKeysLayout: layout,
                  ),
                ),
                home: Scaffold(body: TerminalExtraKeysBar(args: args)),
              ),
            ),
          );

          expect(find.text('ESC'), findsOneWidget);
          if (layout == TerminalKeysLayout.twoRow) {
            expect(find.text('HOME'), findsOneWidget);
            expect(find.text('END'), findsOneWidget);
            expect(find.text('DEL'), findsOneWidget);
            expect(find.text('↑'), findsOneWidget);
            expect(find.text('←'), findsOneWidget);
            expect(find.text('↓'), findsOneWidget);
            expect(find.text('→'), findsOneWidget);
            // Inverted-T check: ↑ sits above ↓ vertically.
            final upCenter = tester.getCenter(find.text('↑'));
            final downCenter = tester.getCenter(find.text('↓'));
            final leftCenter = tester.getCenter(find.text('←'));
            final rightCenter = tester.getCenter(find.text('→'));
            expect(upCenter.dy, lessThan(downCenter.dy));
            expect(upCenter.dx, closeTo(downCenter.dx, 2.0));
            expect(leftCenter.dx, lessThan(downCenter.dx));
            expect(rightCenter.dx, greaterThan(downCenter.dx));
          } else {
            await tester.scrollUntilVisible(
              find.text('DEL'),
              120,
              scrollable: find.byType(Scrollable).first,
            );
            expect(find.text('DEL'), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('TerminalSettingsDialog modifies font size and settings', (
      tester,
    ) async {
      final store = SettingsStore(InMemorySettingsBackend());
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final provider = terminalControllerProvider(args);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: TerminalSettingsDialog(args: args)),
          ),
        ),
      );

      expect(find.text('Terminal Settings'), findsOneWidget);
      expect(find.text('Font Size'), findsOneWidget);
      expect(find.text('13 px'), findsOneWidget);
      expect(find.text('Virtual Extra Keys Bar'), findsOneWidget);

      // Tap + button to increase font size
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      expect(container.read(provider).fontSize, 14.0);
      expect(store.terminalFontSize, 14.0);
      expect(find.text('14 px'), findsOneWidget);

      // Tap - button to decrease font size
      await tester.tap(find.byIcon(Icons.remove_circle_outline));
      await tester.pump();
      expect(container.read(provider).fontSize, 13.0);
      expect(store.terminalFontSize, 13.0);
      expect(find.text('13 px'), findsOneWidget);

      // Tap Reset Defaults
      await tester.tap(find.text('Reset Defaults'));
      await tester.pump();
      expect(container.read(provider).fontSize, 13.0);
      expect(container.read(provider).showExtraKeys, isTrue);
      expect(store.terminalFontSize, 13.0);
      expect(store.showExtraKeys, isTrue);
    });
  });

  group('TerminalController rerun/shift', () {
    test('SHIFT applies to - and / extra keys and clears', () async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = terminalControllerProvider(
        TerminalArgs(tabId: 90, target: LocalTerminalTarget(cwd: '/tmp')),
      );
      final controller = container.read(provider.notifier);
      await controller.startSession();

      controller.sendExtraKey('SHIFT');
      expect(container.read(provider).isShiftActive, isTrue);
      controller.sendExtraKey('-');
      expect(container.read(provider).isShiftActive, isFalse);
      expect(api.writes.last['data'], [95]); // '_'

      controller.sendExtraKey('SHIFT');
      controller.sendExtraKey('/');
      expect(container.read(provider).isShiftActive, isFalse);
      expect(api.writes.last['data'], [63]); // '?'
    });

    test('SHIFT clears on non-printable extra key', () async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = terminalControllerProvider(
        TerminalArgs(tabId: 91, target: LocalTerminalTarget(cwd: '/tmp')),
      );
      final controller = container.read(provider.notifier);
      await controller.startSession();

      controller.sendExtraKey('SHIFT');
      expect(container.read(provider).isShiftActive, isTrue);
      controller.sendExtraKey('RIGHT');
      expect(container.read(provider).isShiftActive, isFalse);
      expect(api.writes.last['data'], [0x1B, 0x5B, 0x43]);
    });

    test(
      'rerunLastCommand restarts command tab and no-ops shell tab',
      () async {
        final api = FakeTerminalApi();
        RustLib.initMock(api: api);
        addTearDown(api.closeStreams);
        addTearDown(RustLib.dispose);

        final container = ProviderContainer();
        addTearDown(container.dispose);

        final cmdProvider = terminalControllerProvider(
          TerminalArgs(
            tabId: 92,
            target: LocalTerminalTarget(cwd: '/tmp', command: 'echo hi'),
          ),
        );
        final cmdController = container.read(cmdProvider.notifier);
        await cmdController.startSession();
        expect(api.spawnCalls.length, 1);
        await cmdController.rerunLastCommand();
        expect(api.spawnCalls.length, 2);
        expect(api.spawnCalls.last['command'], 'echo hi');
        expect(api.spawnCalls.last['cwd'], '/tmp');

        final shellProvider = terminalControllerProvider(
          TerminalArgs(tabId: 93, target: LocalTerminalTarget(cwd: '/tmp')),
        );
        final shellController = container.read(shellProvider.notifier);
        await shellController.startSession();
        final before = api.spawnCalls.length;
        await shellController.rerunLastCommand();
        expect(api.spawnCalls.length, before); // no restart without command
      },
    );

    testWidgets('holding arrow key repeats writes and stops on release', (
      tester,
    ) async {
      final api = FakeTerminalApi();
      RustLib.initMock(api: api);
      addTearDown(api.closeStreams);
      addTearDown(RustLib.dispose);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final holdArgs = TerminalArgs(
        tabId: 94,
        target: LocalTerminalTarget(cwd: '/tmp'),
      );
      await tester.runAsync(
        () => container
            .read(terminalControllerProvider(holdArgs).notifier)
            .startSession(),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: TerminalExtraKeysBar(args: holdArgs)),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('↑')),
      );
      // Trigger long-press threshold and allow several repeat ticks.
      await tester.pump(const Duration(milliseconds: 900));
      await gesture.up();
      await tester.pump();

      final upWrites = api.writes.where((w) {
        final data = w['data'] as List<int>;
        return data.length == 3 &&
            data[0] == 0x1B &&
            data[1] == 0x5B &&
            data[2] == 0x41;
      }).length;
      expect(upWrites, greaterThanOrEqualTo(3));

      final countAfterRelease = api.writes.length;
      await tester.pump(const Duration(milliseconds: 300));
      expect(api.writes.length, countAfterRelease);
    });
  });
}
