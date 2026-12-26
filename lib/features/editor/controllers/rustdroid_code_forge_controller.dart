import 'package:code_forge/code_forge.dart';
import 'package:flutter/foundation.dart';

/// Custom [CodeForgeController] that routes [saveFile], [getCodeAction], and
/// [showCompletions] to RustDroid's controller callbacks instead of
/// `code_forge`'s direct `dart:io` writer.
///
/// Earlier workarounds (Gboard full-window Select All promotion,
/// `autoCloseBrackets` toggle, `insertText` completion acceptance, and
/// `loadDocument`) now live directly in `rustdroid-code_forge`.
class RustDroidCodeForgeController extends CodeForgeController {
  RustDroidCodeForgeController({
    super.lspConfig,
    bool autoCloseBrackets = true,
    this.onSaveRequested,
    this.onCodeActionRequested,
    this.onCompletionsRequested,
  }) {
    this.autoCloseBrackets = autoCloseBrackets;
  }

  /// Optional callback invoked when `code_forge` triggers [saveFile].
  VoidCallback? onSaveRequested;

  /// Optional callback invoked when `code_forge` triggers [getCodeAction].
  VoidCallback? onCodeActionRequested;

  /// Optional callback invoked when `code_forge` triggers [showCompletions].
  VoidCallback? onCompletionsRequested;

  @override
  Future<void> saveFile() async {
    final callback = onSaveRequested;
    if (callback != null) {
      callback();
      return;
    }
    await super.saveFile();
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
}
