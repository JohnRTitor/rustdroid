import 'package:code_forge/code_forge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Custom [CodeForgeController] that replaces several `code_forge` 12.x
/// workarounds with clean overrides:
///
/// 1. **Gboard Select All**: Promotes full-window selections against
///    `code_forge`'s 5-line IME projection window to full-document [selectAll].
/// 2. **`autoCloseBrackets` toggle**: Bypasses `_handleInsertion`'s hardcoded
///    auto-pairing and closer-skipping when [autoCloseBrackets] is `false`.
/// 3. **Clean LSP completion insertion**: Keeps [LspCompletion.label] purely
///    for display and inserts `completionItem['insertText']` in
///    [acceptSuggestion] (and on mobile Enter confirmation).
/// 4. **Atomic [loadDocument]**: Sets document content and resets caret to
///    offset `0` (avoiding `CodeForgeController.set text`'s EOF jump).
/// 5. **Delegated save / LSP hooks**: Routes [saveFile], [getCodeAction], and
///    [showCompletions] to RustDroid's controller callbacks instead of
///    `code_forge`'s direct `dart:io` writer.
class RustDroidCodeForgeController extends CodeForgeController {
  RustDroidCodeForgeController({
    super.lspConfig,
    this.autoCloseBrackets = true,
    this.onSaveRequested,
    this.onCodeActionRequested,
    this.onCompletionsRequested,
  });

  /// Whether opening brackets and quotes should auto-insert matching closers.
  bool autoCloseBrackets;

  /// Optional callback invoked when `code_forge` triggers [saveFile].
  VoidCallback? onSaveRequested;

  /// Optional callback invoked when `code_forge` triggers [getCodeAction].
  VoidCallback? onCodeActionRequested;

  /// Optional callback invoked when `code_forge` triggers [showCompletions].
  VoidCallback? onCompletionsRequested;

  static const Set<String> _pairChars = <String>{
    '(',
    ')',
    '{',
    '}',
    '[',
    ']',
    '"',
    "'",
  };

  bool get _isMobilePlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Loads [content] and positions the caret at the start of the document.
  void loadDocument(String content) {
    text = content;
    selection = const TextSelection.collapsed(offset: 0);
  }

  /// Returns `true` when [selection] covers the entire projected IME text
  /// while the projection is strictly shorter than [fullDocumentText].
  @visibleForTesting
  static bool shouldPromoteToFullSelectAll({
    required TextSelection selection,
    required String projectedText,
    required String fullDocumentText,
  }) {
    if (!selection.isValid || selection.isCollapsed) return false;
    final projLen = projectedText.length;
    if (projLen == 0) return false;
    if (projLen >= fullDocumentText.length) return false;
    return selection.start == 0 && selection.end == projLen;
  }

  /// Returns `true` when [inserted] is a single bracket/quote character whose
  /// pairing/skip behavior should be bypassed when [autoCloseBrackets] is off.
  @visibleForTesting
  static bool isAutoPairChar(String inserted) {
    return inserted.length == 1 && _pairChars.contains(inserted);
  }

  /// Extracts the insertion text for an LSP suggestion without smuggling it
  /// through [LspCompletion.label].
  @visibleForTesting
  static String extractCompletionInsertText(dynamic suggestion) {
    if (suggestion is LspCompletion) {
      final dynamic insertText = suggestion.completionItem['insertText'];
      if (insertText is String && insertText.isNotEmpty) return insertText;
      return suggestion.label;
    }
    if (suggestion is Map) {
      final dynamic insertText =
          suggestion['insertText'] ??
          suggestion['value'] ??
          suggestion['label'];
      return insertText is String ? insertText : '';
    }
    if (suggestion is String) return suggestion;
    return '';
  }

  @override
  void acceptSuggestion({int selectedIndex = 0}) {
    final suggestions = suggestionsNotifier.value;
    if (suggestions == null || suggestions.isEmpty) return;

    final safeIndex = _isMobilePlatform
        ? (currentlySelectedSuggestion ?? 0).clamp(0, suggestions.length - 1)
        : selectedIndex.clamp(0, suggestions.length - 1);
    final insertText = extractCompletionInsertText(suggestions[safeIndex]);
    if (insertText.isNotEmpty) {
      insertAtCurrentCursor(insertText, replaceTypedChar: true);
    }

    suggestionsNotifier.value = null;
    currentlySelectedSuggestion = 0;
  }

  @override
  void saveFile() {
    final callback = onSaveRequested;
    if (callback != null) {
      callback();
      return;
    }
    super.saveFile();
  }

  @override
  void getCodeAction() {
    final callback = onCodeActionRequested;
    if (callback != null) {
      callback();
      return;
    }
    super.getCodeAction();
  }

  @override
  void showCompletions() {
    final callback = onCompletionsRequested;
    if (callback != null) {
      callback();
      return;
    }
    super.showCompletions();
  }

  void _insertLiteral(String ch) {
    final start = selection.isValid
        ? (selection.isCollapsed ? selection.extentOffset : selection.start)
        : length;
    final end = selection.isValid
        ? (selection.isCollapsed ? selection.extentOffset : selection.end)
        : length;
    replaceRange(start.clamp(0, length), end.clamp(0, length), ch);
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> textEditingDeltas) {
    if (!readOnly && textEditingDeltas.isNotEmpty) {
      final projected = currentTextEditingValue?.text;

      // 1. Promote Gboard Select All from 5-line projection to full document.
      if (projected != null && projected.isNotEmpty) {
        final promotes = textEditingDeltas.any(
          (delta) =>
              delta is TextEditingDeltaNonTextUpdate &&
              shouldPromoteToFullSelectAll(
                selection: delta.selection,
                projectedText: projected,
                fullDocumentText: text,
              ),
        );
        if (promotes) {
          selectAll();
          return;
        }
      }

      // 2. Intercept mobile Enter while suggestions are open so insertText
      //    (not display label) is inserted.
      if (_isMobilePlatform &&
          suggestionsNotifier.value != null &&
          currentlySelectedSuggestion != null &&
          textEditingDeltas.length == 1 &&
          textEditingDeltas.first is TextEditingDeltaInsertion) {
        final ins = textEditingDeltas.first as TextEditingDeltaInsertion;
        if (ins.textInserted == '\n') {
          acceptSuggestion(selectedIndex: currentlySelectedSuggestion!);
          return;
        }
      }

      // 3. Honor autoCloseBrackets == false by inserting single brackets/quotes
      //    verbatim via replaceRange (bypassing code_forge's _handleInsertion).
      if (!autoCloseBrackets &&
          textEditingDeltas.length == 1 &&
          textEditingDeltas.first is TextEditingDeltaInsertion) {
        final ins = textEditingDeltas.first as TextEditingDeltaInsertion;
        if (isAutoPairChar(ins.textInserted)) {
          _insertLiteral(ins.textInserted);
          return;
        }
      }
    }

    super.updateEditingValueWithDeltas(textEditingDeltas);
  }

  @override
  void updateEditingValue(TextEditingValue value) {
    if (!readOnly) {
      final projected = currentTextEditingValue?.text;
      if (projected != null &&
          value.text == projected &&
          shouldPromoteToFullSelectAll(
            selection: value.selection,
            projectedText: projected,
            fullDocumentText: text,
          )) {
        selectAll();
        return;
      }

      if (!autoCloseBrackets &&
          projected != null &&
          value.text.length == projected.length + 1 &&
          (!value.composing.isValid || value.composing.isCollapsed)) {
        final diff = _singleCharInsertion(projected, value.text);
        if (diff != null && isAutoPairChar(diff)) {
          _insertLiteral(diff);
          return;
        }
      }
    }

    super.updateEditingValue(value);
  }

  /// Returns the inserted single character when [next] differs from [prev]
  /// by exactly one inserted character, otherwise `null`.
  static String? _singleCharInsertion(String prev, String next) {
    if (next.length != prev.length + 1) return null;
    var prefix = 0;
    while (prefix < prev.length &&
        prev.codeUnitAt(prefix) == next.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    final prevTail = prev.length - prefix;
    while (suffix < prevTail &&
        prev.codeUnitAt(prev.length - 1 - suffix) ==
            next.codeUnitAt(next.length - 1 - suffix)) {
      suffix++;
    }
    if (prefix + suffix != prev.length) return null;
    return next.substring(prefix, prefix + 1);
  }
}
