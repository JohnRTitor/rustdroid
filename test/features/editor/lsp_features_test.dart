import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/features/editor/models/diagnostic_item.dart';
import 'package:rustdroid/features/editor/widgets/diagnostics/diagnostic_hover_popover.dart';
import 'package:rustdroid/src/rust/api/lsp.dart';
import 'package:rustdroid/src/rust/api/runtime.dart';

void main() {
  test(
    'findDiagnosticsAtPosition hits normal and zero-width EOL diagnostics',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(
        editorControllerProvider('/proj').notifier,
      );

      final lines = <String>[
        'fn main() {',
        '    let x = 1',
        '    prfintln!("x");',
        '}',
      ];
      final diags = <DiagnosticItem>[
        const DiagnosticItem(
          fromLine: 2,
          toLine: 2,
          fromCol: 14,
          toCol: 14,
          severity: 'error',
          message: 'Syntax Error: expected SEMICOLON',
          filePath: '/proj/src/main.rs',
          source: 'rust-analyzer',
          code: 'syntax-error',
        ),
        const DiagnosticItem(
          fromLine: 3,
          toLine: 3,
          fromCol: 5,
          toCol: 13,
          severity: 'error',
          message: 'unresolved macro `prfintln!`',
          filePath: '/proj/src/main.rs',
          source: 'rust-analyzer',
          code: 'unresolved-macro-call',
        ),
      ];

      final eolHits = controller.findDiagnosticsAtPosition(
        diags,
        '/proj/src/main.rs',
        lines,
        2,
        14,
      );
      expect(eolHits.map((d) => d.code), contains('syntax-error'));

      final macroHits = controller.findDiagnosticsAtPosition(
        diags,
        '/proj/src/main.rs',
        lines,
        3,
        7,
      );
      expect(macroHits.map((d) => d.code), contains('unresolved-macro-call'));

      final miss = controller.findDiagnosticsAtPosition(
        diags,
        '/proj/src/main.rs',
        lines,
        1,
        2,
      );
      expect(miss, isEmpty);
    },
  );

  test('applyLspTextEditsToString applies reverse-ordered edits cleanly', () {
    const src = 'fn main() {\n    prfintln!("hi")\n}\n';
    final out = EditorController.applyLspTextEditsToString(src, const [
      LspTextEdit(
        range: TextRange(
          start: TextPosition(line: 2, column: 5),
          end: TextPosition(line: 2, column: 14),
        ),
        newText: 'println!',
      ),
      LspTextEdit(
        range: TextRange(
          start: TextPosition(line: 2, column: 20),
          end: TextPosition(line: 2, column: 20),
        ),
        newText: ';',
      ),
    ]);
    expect(out, 'fn main() {\n    println!("hi");\n}\n');
  });

  testWidgets(
    'DiagnosticHoverPopover displays metadata, hover, and quick fix',
    (tester) async {
      LspCodeAction? applied;
      var dismissed = false;

      const action = LspCodeAction(
        title: 'Change to println!',
        kind: 'quickfix',
        isPreferred: true,
        edits: [],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiagnosticHoverPopover(
              diagnostics: const [
                DiagnosticItem(
                  fromLine: 2,
                  toLine: 2,
                  fromCol: 5,
                  toCol: 13,
                  severity: 'error',
                  message: 'unresolved macro `prfintln!`',
                  source: 'rust-analyzer',
                  code: 'unresolved-macro-call',
                ),
              ],
              hoverInfo: const LspHoverInfo(markdown: '`macro_rules! println`'),
              codeActions: const [action],
              onDismiss: () => dismissed = true,
              onApplyCodeAction: (a) => applied = a,
            ),
          ),
        ),
      );

      expect(find.text('Diagnostics (1)'), findsOneWidget);
      expect(
        find.text('rust-analyzer · unresolved-macro-call'),
        findsOneWidget,
      );
      expect(find.text('unresolved macro `prfintln!`'), findsOneWidget);
      expect(find.text('Change to println!'), findsOneWidget);

      await tester.tap(find.text('Change to println!'));
      expect(applied, equals(action));

      await tester.tap(find.byTooltip('Dismiss'));
      expect(dismissed, isTrue);
    },
  );
}
