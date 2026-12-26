import 'package:code_forge/code_forge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/controllers/rustdroid_code_forge_controller.dart';

void main() {
  group('RustDroidCodeForgeController.shouldPromoteToFullSelectAll', () {
    const fullDoc = 'line 1\nline 2\nline 3\nline 4\nline 5\nline 6\nline 7';
    const partialWindow = 'line 2\nline 3\nline 4\nline 5\nline 6';

    test('promotes full-window selection when projection is partial', () {
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection(
            baseOffset: 0,
            extentOffset: partialWindow.length,
          ),
          projectedText: partialWindow,
          fullDocumentText: fullDoc,
        ),
        isTrue,
      );
    });

    test('promotes reverse full-window selection too', () {
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection(
            baseOffset: partialWindow.length,
            extentOffset: 0,
          ),
          projectedText: partialWindow,
          fullDocumentText: fullDoc,
        ),
        isTrue,
      );
    });

    test('does not promote when projection already equals full document', () {
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection(
            baseOffset: 0,
            extentOffset: fullDoc.length,
          ),
          projectedText: fullDoc,
          fullDocumentText: fullDoc,
        ),
        isFalse,
      );
    });

    test('does not promote partial or collapsed selections', () {
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection(baseOffset: 2, extentOffset: 10),
          projectedText: partialWindow,
          fullDocumentText: fullDoc,
        ),
        isFalse,
      );
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection.collapsed(offset: 3),
          projectedText: partialWindow,
          fullDocumentText: fullDoc,
        ),
        isFalse,
      );
      expect(
        RustDroidCodeForgeController.shouldPromoteToFullSelectAll(
          selection: const TextSelection(baseOffset: 0, extentOffset: 0),
          projectedText: '',
          fullDocumentText: fullDoc,
        ),
        isFalse,
      );
    });
  });

  group('RustDroidCodeForgeController helpers & hooks', () {
    test('isAutoPairChar identifies brackets and quotes only', () {
      for (final ch in ['(', ')', '{', '}', '[', ']', '"', "'"]) {
        expect(RustDroidCodeForgeController.isAutoPairChar(ch), isTrue);
      }
      expect(RustDroidCodeForgeController.isAutoPairChar('a'), isFalse);
      expect(RustDroidCodeForgeController.isAutoPairChar('()'), isFalse);
      expect(RustDroidCodeForgeController.isAutoPairChar(''), isFalse);
    });

    test('extractCompletionInsertText prefers completionItem insertText', () {
      final completion = LspCompletion(
        label: 'println!(…)',
        itemType: CompletionItemType.function,
        completionItem: const <String, dynamic>{'insertText': 'println!()'},
      );
      expect(
        RustDroidCodeForgeController.extractCompletionInsertText(completion),
        'println!()',
      );

      final fallback = LspCompletion(
        label: 'String',
        itemType: CompletionItemType.struct,
        completionItem: const <String, dynamic>{},
      );
      expect(
        RustDroidCodeForgeController.extractCompletionInsertText(fallback),
        'String',
      );
    });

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
  });
}
