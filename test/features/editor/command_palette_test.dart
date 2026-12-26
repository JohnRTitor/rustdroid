import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/widgets/search/command_palette_dialog.dart';

void main() {
  group('CommandPaletteDialog Widget Tests', () {
    testWidgets(
      'renders action list, filters by search query, and executes selection',
      (tester) async {
        bool cargoBuildExecuted = false;
        bool gitCommitExecuted = false;

        final testActions = [
          CommandPaletteAction(
            id: 'cargo_build',
            title: 'Build Debug',
            category: 'Cargo',
            icon: Icons.play_arrow_rounded,
            shortcut: 'F5',
            onExecute: () => cargoBuildExecuted = true,
          ),
          CommandPaletteAction(
            id: 'cargo_test',
            title: 'Run Tests',
            category: 'Cargo',
            icon: Icons.quiz_outlined,
            onExecute: () {},
          ),
          CommandPaletteAction(
            id: 'git_commit',
            title: 'Git Commit Staged',
            category: 'Git',
            icon: Icons.commit_rounded,
            shortcut: 'Ctrl+K',
            onExecute: () => gitCommitExecuted = true,
          ),
          CommandPaletteAction(
            id: 'editor_format',
            title: 'Format Document',
            category: 'Editor',
            icon: Icons.format_align_left_rounded,
            onExecute: () {},
          ),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CommandPaletteDialog.show(
                    context: context,
                    actions: testActions,
                  ),
                  child: const Text('Open Palette'),
                ),
              ),
            ),
          ),
        );

        // Open the dialog
        await tester.tap(find.text('Open Palette'));
        await tester.pumpAndSettle();

        // Verify all commands are rendered
        expect(find.text('Build Debug'), findsOneWidget);
        expect(find.text('Run Tests'), findsOneWidget);
        expect(find.text('Git Commit Staged'), findsOneWidget);
        expect(find.text('Format Document'), findsOneWidget);
        expect(find.text('F5'), findsOneWidget);
        expect(find.text('Ctrl+K'), findsOneWidget);

        // Search filter for "Git"
        await tester.enterText(find.byType(TextField), 'Git');
        await tester.pumpAndSettle();

        expect(find.text('Git Commit Staged'), findsOneWidget);
        expect(find.text('Build Debug'), findsNothing);
        expect(find.text('Format Document'), findsNothing);

        // Tap on Git Commit Staged
        await tester.tap(find.text('Git Commit Staged'));
        await tester.pumpAndSettle();

        // Dialog is dismissed and callback executed
        expect(find.byType(CommandPaletteDialog), findsNothing);
        expect(gitCommitExecuted, isTrue);
        expect(cargoBuildExecuted, isFalse);
      },
    );

    testWidgets('shows empty state when no commands match query', (
      tester,
    ) async {
      final testActions = [
        CommandPaletteAction(
          id: 'action_1',
          title: 'Format Code',
          category: 'Editor',
          icon: Icons.code,
          onExecute: () {},
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CommandPaletteDialog(actions: testActions)),
        ),
      );

      expect(find.text('Format Code'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'NonexistentCommandXYZ');
      await tester.pumpAndSettle();

      expect(find.text('Format Code'), findsNothing);
      expect(find.text('No matching commands found.'), findsOneWidget);
    });
    testWidgets('a disabled command shows its reason and cannot be tapped', (
      tester,
    ) async {
      bool executed = false;

      final testActions = [
        CommandPaletteAction(
          id: 'cargo_build',
          title: 'Build Debug',
          category: 'Cargo',
          icon: Icons.play_arrow_rounded,
          enabled: false,
          disabledReason: 'cargo is not installed',
          onExecute: () => executed = true,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CommandPaletteDialog(actions: testActions)),
        ),
      );

      expect(find.text('Build Debug'), findsOneWidget);
      expect(find.text('cargo is not installed'), findsOneWidget);

      await tester.tap(find.text('Build Debug'));
      await tester.pumpAndSettle();

      expect(executed, isFalse, reason: 'a disabled command must not run');
    });

    testWidgets('renders and filters commands by description', (tester) async {
      final testActions = [
        CommandPaletteAction(
          id: 'easter_crab',
          title: ':crab  Crab Dance',
          description: 'Celebrate in the corner',
          category: 'Fun',
          icon: Icons.celebration_rounded,
          onExecute: () {},
        ),
        CommandPaletteAction(
          id: 'format',
          title: 'Format Document',
          description: 'Run rustfmt on active file',
          category: 'Editor',
          icon: Icons.format_align_left_rounded,
          onExecute: () {},
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CommandPaletteDialog(actions: testActions)),
        ),
      );

      expect(find.text('Celebrate in the corner'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'rustfmt');
      await tester.pumpAndSettle();

      expect(find.text('Format Document'), findsOneWidget);
      expect(find.text(':crab  Crab Dance'), findsNothing);
    });
  });
}
