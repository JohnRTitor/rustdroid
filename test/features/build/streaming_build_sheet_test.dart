import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/build/widgets/streaming_build_sheet.dart';
import 'package:rustdroid/src/rust/api/build.dart';

/// An output event.
BuildEvent output(String line) => BuildEvent.output(line: line);

/// The final event of a build.
BuildEvent finished({required bool success}) => BuildEvent.finished(
  outcome: BuildOutcome(
    success: success,
    exitCode: success ? 0 : 1,
    durationMs: BigInt.from(42),
  ),
);

void main() {
  group('StreamingBuildSheet', () {
    Future<StreamController<BuildEvent>> pumpSheet(
      WidgetTester tester,
      void Function(BuildResult) onFinished,
    ) async {
      final controller = StreamController<BuildEvent>();
      addTearDown(controller.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StreamingBuildSheet(
              events: controller.stream,
              commandName: 'cargo build',
              stopBuild: () {},
              onFinished: onFinished,
            ),
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    testWidgets('shows the output while the build runs', (tester) async {
      final controller = await pumpSheet(tester, (_) {});

      controller.add(output('Compiling rustdroid_core v0.1.0'));
      await tester.pump();

      expect(find.text('Compiling rustdroid_core v0.1.0'), findsOneWidget);
      expect(find.text('RUNNING'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
    });

    testWidgets('reports the assembled result of a successful build', (
      tester,
    ) async {
      BuildResult? result;
      final controller = await pumpSheet(tester, (value) => result = value);

      controller.add(output('Compiling'));
      controller.add(finished(success: true));
      await tester.pump();

      expect(result, isNotNull);
      expect(result!.outcome.success, isTrue);
      expect(result!.outcome.exitCode, 0);
      expect(result!.rawOutput, contains('Compiling'));
      expect(result!.outcome.durationMs, BigInt.from(42));
      expect(find.text('SUCCESS'), findsOneWidget);
    });

    testWidgets('reports a failed build', (tester) async {
      BuildResult? result;
      final controller = await pumpSheet(tester, (value) => result = value);

      controller.add(finished(success: false));
      await tester.pump();

      expect(result, isNotNull);
      expect(result!.outcome.success, isFalse);
      expect(find.text('FAILED'), findsOneWidget);
    });

    testWidgets(
      'a cargo spawn failure explains itself and offers the installer',
      (tester) async {
        var installed = false;
        final controller = StreamController<BuildEvent>();
        addTearDown(controller.close);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TextButton(onPressed: () {}, child: const Text('open')),
            ),
          ),
        );

        unawaited(
          StreamingBuildSheet.show(
            tester.element(find.text('open')),
            events: controller.stream,
            commandName: 'cargo build',
            stopBuild: () {},
            onInstallToolchain: () => installed = true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        controller.add(
          BuildEvent.toolMissing(
            tool: 'cargo',
            message:
                'Failed to invoke cargo (cargo): No such file or directory',
          ),
        );
        await tester.pump();

        // The typed event names the missing tool: the sheet says so and leads
        // to the installer.
        expect(
          find.textContaining('hint: cargo could not be started'),
          findsOneWidget,
        );

        await tester.tap(find.text('Install toolchain'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(installed, isTrue);
      },
    );

    testWidgets('a closed sheet resolves without a result', (tester) async {
      final controller = StreamController<BuildEvent>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TextButton(onPressed: () {}, child: const Text('open')),
          ),
        ),
      );

      final Future<BuildResult?> future = StreamingBuildSheet.show(
        tester.element(find.text('open')),
        events: controller.stream,
        commandName: 'cargo build',
        stopBuild: () {},
      );
      // The running sheet spins forever, so pumpAndSettle would never settle:
      // pump the entry animation instead.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The build never finished: closing the sheet resolves with null.
      Navigator.of(tester.element(find.text('open'))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(await future, isNull);
    });
  });
}
