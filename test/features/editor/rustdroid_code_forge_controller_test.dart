// ignore_for_file: invalid_use_of_protected_member

import 'package:code_forge/code_forge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/controllers/rustdroid_code_forge_controller.dart';

void main() {
  group('RustDroidCodeForgeController & rustdroid-code_forge behaviors', () {
    test('loadDocument sets text and resets caret to offset 0', () {
      final ctrl = RustDroidCodeForgeController();
      addTearDown(ctrl.dispose);

      ctrl.loadDocument('fn main() {}');
      expect(ctrl.text, 'fn main() {}');
      expect(ctrl.selection, const TextSelection.collapsed(offset: 0));
    });

    test('delegates saveFile, getCodeAction, and showCompletions hooks', () {
      var saves = 0;
      var actions = 0;
      var completions = 0;
      final ctrl = RustDroidCodeForgeController(
        onSaveRequested: () => saves++,
        onCodeActionRequested: () => actions++,
        onCompletionsRequested: () => completions++,
      );
      addTearDown(ctrl.dispose);

      ctrl.saveFile();
      ctrl.getCodeAction();
      ctrl.showCompletions();

      expect(saves, 1);
      expect(actions, 1);
      expect(completions, 1);
    });

    test('autoCloseBrackets false inserts opening bracket verbatim', () {
      final ctrl = RustDroidCodeForgeController(autoCloseBrackets: false);
      addTearDown(ctrl.dispose);
      ctrl.loadDocument('fn main');
      ctrl.selection = const TextSelection.collapsed(offset: 7);

      ctrl.updateEditingValueWithDeltas([
        const TextEditingDeltaInsertion(
          oldText: 'fn main',
          textInserted: '(',
          insertionOffset: 7,
          selection: TextSelection.collapsed(offset: 8),
          composing: TextRange.empty,
        ),
      ]);

      expect(ctrl.text, 'fn main(');
      expect(ctrl.selection, const TextSelection.collapsed(offset: 8));
    });

    test('quote at offset 0 in non-empty buffer does not throw RangeError', () {
      final ctrl = RustDroidCodeForgeController(autoCloseBrackets: true);
      addTearDown(ctrl.dispose);
      ctrl.loadDocument('hello');
      ctrl.selection = const TextSelection.collapsed(offset: 0);

      expect(
        () => ctrl.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: 'hello',
            textInserted: '"',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]),
        returnsNormally,
      );
    });

    test('acceptSuggestion inserts insertText instead of display label', () {
      final ctrl = RustDroidCodeForgeController();
      addTearDown(ctrl.dispose);
      ctrl.loadDocument('pr');
      ctrl.selection = const TextSelection.collapsed(offset: 2);
      ctrl.suggestionsNotifier.value = [
        LspCompletion(
          label: 'println!(…)',
          itemType: CompletionItemType.function,
          completionItem: const <String, dynamic>{'insertText': 'println!()'},
        ),
      ];

      ctrl.acceptSuggestion(selectedIndex: 0);
      expect(ctrl.text, 'println!()');
      expect(ctrl.suggestionsNotifier.value, isNull);
    });

    test('setDocumentHighlights updates and clears token ranges', () {
      final ctrl = RustDroidCodeForgeController();
      addTearDown(ctrl.dispose);

      ctrl.setDocumentHighlights(const [
        DocumentHighlight(
          startLine: 0,
          startColumn: 3,
          endLine: 0,
          endColumn: 7,
        ),
      ]);
      expect(ctrl.documentHighlights, hasLength(1));
      expect(ctrl.documentHighlights.first.startColumn, 3);
      expect(ctrl.documentHighlights.first.endColumn, 7);

      ctrl.clearDocumentHighlights();
      expect(ctrl.documentHighlights, isEmpty);
    });

    test('CodeSelectionStyle defaults to discrete 2-second blink cycle', () {
      final style = CodeSelectionStyle();
      expect(style.cursorBlinkEnabled, isTrue);
      expect(style.cursorBlinkInterval, const Duration(seconds: 2));
      expect(style.cursorWidth, 1.5);
    });
  });
}
