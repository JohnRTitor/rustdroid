import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/build/controllers/build_controller.dart';
import 'package:rustdroid/features/build/widgets/build_output_sheet.dart';
import 'package:rustdroid/src/rust/api/build.dart';
import 'package:rustdroid/src/rust/api/runtime.dart';

void main() {
  group('BuildController Unit Tests', () {
    late ProviderContainer container;
    late BuildController controller;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(buildControllerProvider.notifier);
    });

    tearDown(() => container.dispose());

    test('initial state is clean', () {
      final BuildState state = container.read(buildControllerProvider);
      expect(state.isBuilding, isFalse);
      expect(state.lastResult, isNull);
      expect(state.activeCommand, isNull);
      expect(state.profile, equals(BuildProfile.debug));
    });

    test('profile toggle works', () {
      controller.setProfile(BuildProfile.release);
      expect(
        container.read(buildControllerProvider).profile,
        equals(BuildProfile.release),
      );
    });

    test('toEditorDiagnostics maps CompilerMessages correctly', () {
      final messages = [
        CompilerMessage(
          level: CompilerLevel.error,
          message: 'mismatched types',
          filePath: 'src/main.rs',
          range: const TextRange(
            start: TextPosition(line: 12, column: 5),
            end: TextPosition(line: 12, column: 15),
          ),
          rendered: 'error: mismatched types\n',
        ),
        CompilerMessage(
          level: CompilerLevel.warning,
          message: 'unused variable `x`',
          filePath: 'src/lib.rs',
          range: const TextRange(
            start: TextPosition(line: 4, column: 9),
            end: TextPosition(line: 4, column: 10),
          ),
          rendered: 'warning: unused variable `x`\n',
        ),
        CompilerMessage(
          level: CompilerLevel.note,
          message: 'global compiler note',
          filePath: null, // Should be filtered out
          range: const TextRange(
            start: TextPosition(line: 0, column: 0),
            end: TextPosition(line: 0, column: 0),
          ),
          rendered: 'note: build started\n',
        ),
      ];

      final diags = controller.toEditorDiagnostics(messages);
      expect(diags.length, equals(2));

      expect(diags[0].fromLine, equals(12));
      expect(diags[0].toLine, equals(12));
      expect(diags[0].fromCol, equals(5));
      expect(diags[0].toCol, equals(15));
      expect(diags[0].severity, equals('error'));
      expect(diags[0].message, equals('mismatched types'));

      expect(diags[1].fromLine, equals(4));
      expect(diags[1].severity, equals('warning'));
      expect(diags[1].message, equals('unused variable `x`'));
    });
  });

  group('BuildOutputSheet Widget Tests', () {
    testWidgets('renders success result with messages and raw output',
        (tester) async {
      final result = BuildResult(
        outcome: BuildOutcome(
          success: true,
          exitCode: 0,
          durationMs: BigInt.from(420),
        ),
        messages: [
          CompilerMessage(
            level: CompilerLevel.warning,
            message: 'unused import `std::io`',
            filePath: 'src/main.rs',
            range: const TextRange(
              start: TextPosition(line: 2, column: 5),
              end: TextPosition(line: 2, column: 14),
            ),
            rendered: 'warning: unused import\n',
          ),
        ],
        rawOutput: '   Compiling my_project v0.1.0\n    Finished dev [unoptimized + debuginfo] target(s) in 0.42s',
      );

      CompilerMessage? selectedMsg;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BuildOutputSheet(
              result: result,
              commandName: 'cargo build',
              onSelectMessage: (msg) => selectedMsg = msg,
            ),
          ),
        ),
      );

      // Verify Header
      expect(find.text('cargo build'), findsOneWidget);
      expect(find.text('SUCCESS'), findsOneWidget);
      expect(find.text('420 ms'), findsOneWidget);

      // Verify Tab title
      expect(find.text('Messages (1)'), findsOneWidget);

      // Verify Message Item
      expect(find.text('unused import `std::io`'), findsOneWidget);
      expect(find.text('src/main.rs:2:5'), findsOneWidget);

      // Switch to Raw Output Tab
      await tester.tap(find.text('Raw Output'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Compiling my_project'), findsOneWidget);

      // Switch back to Messages Tab
      await tester.tap(find.text('Messages (1)'));
      await tester.pumpAndSettle();

      // Tap the message item
      await tester.tap(find.text('unused import `std::io`'));
      await tester.pump();
      expect(selectedMsg?.filePath, equals('src/main.rs'));
    });

    testWidgets('renders failed result with error icon and message',
        (tester) async {
      final result = BuildResult(
        outcome: BuildOutcome(
          success: false,
          exitCode: 101,
          durationMs: BigInt.from(150),
        ),
        messages: [
          CompilerMessage(
            level: CompilerLevel.error,
            message: 'cannot find value `foo` in this scope',
            filePath: 'src/main.rs',
            range: const TextRange(
              start: TextPosition(line: 7, column: 5),
              end: TextPosition(line: 7, column: 8),
            ),
            rendered: 'error: cannot find value `foo`\n',
          ),
        ],
        rawOutput: 'error[E0425]: cannot find value `foo` in this scope',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BuildOutputSheet(
              result: result,
              commandName: 'cargo check',
            ),
          ),
        ),
      );

      expect(find.text('cargo check'), findsOneWidget);
      expect(find.text('FAILED'), findsOneWidget);
      expect(find.text('cannot find value `foo` in this scope'), findsOneWidget);
    });
  });
}
