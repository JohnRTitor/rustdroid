import 'package:code_forge/code_forge.dart';
import 'package:flutter/services.dart';
import 'package:re_highlight/re_highlight.dart';

import '../../../core/services/app_logger.dart';
import '../utils/editor_languages.dart';

final Logger _log = appLogger('editor.tab');

/// Represents an opened file tab inside the CodeForge native code editor.
class EditorTab {
  final String path;
  final String filename;
  final String language;
  String _initialContent;
  CodeForgeController? _controller;
  UndoRedoController? _undoRedoController;
  FindController? _findController;
  String originalContent;
  bool isDirty;
  int cursorLine;
  int cursorCol;

  EditorTab({
    required this.path,
    required this.filename,
    required String content,
    required this.language,
    this.isDirty = false,
    this.cursorLine = 1,
    this.cursorCol = 1,
    LspConfig? lspConfig,
    this._controller,
    this._undoRedoController,
    this._findController,
  }) : originalContent = content,
       _initialContent = content {
    if (_controller == null) {
      try {
        final ctrl = CodeForgeController(lspConfig: lspConfig);
        ctrl.text = content;
        // `code_forge` puts the caret at EOF when `text` is assigned; reset to
        // start so the first keystroke matches the Ln 1, Col 1 status bar.
        ctrl.selection = const TextSelection.collapsed(offset: 0);
        _controller = ctrl;
      } catch (_) {
        // Native flutter_rust_bridge not initialized in headless unit test
      }
    }
    _undoRedoController ??= UndoRedoController();
    if (_findController == null && _controller != null) {
      try {
        _findController = FindController(_controller!);
      } catch (_) {}
    }
  }

  CodeForgeController get controller {
    if (_controller == null) {
      try {
        final ctrl = CodeForgeController();
        ctrl.text = _initialContent;
        ctrl.selection = const TextSelection.collapsed(offset: 0);
        _controller = ctrl;
      } catch (e) {
        throw StateError(
          'CodeForgeController cannot be initialized: $e. Ensure RustLib.init() has completed.',
        );
      }
    }
    return _controller!;
  }

  bool get hasController => _controller != null;

  UndoRedoController get undoRedoController =>
      _undoRedoController ??= UndoRedoController();

  FindController? get findController {
    if (_findController == null && _controller != null) {
      try {
        _findController = FindController(_controller!);
      } catch (_) {}
    }
    return _findController;
  }

  String get content =>
      _controller != null ? _controller!.text : _initialContent;

  set content(String text) {
    _initialContent = text;
    if (_controller != null) {
      try {
        _controller!.text = text;
      } catch (_) {}
    }
  }

  Mode get languageMode =>
      EditorLanguages.getLanguageMode(filename: filename, language: language);

  List<CustomCodeSnippet> get customSnippets =>
      EditorLanguages.getSnippetsForFile(filename);

  bool get isMarkdown =>
      filename.toLowerCase().endsWith('.md') ||
      language.toLowerCase() == 'markdown';

  bool get isRust =>
      filename.toLowerCase().endsWith('.rs') ||
      language.toLowerCase() == 'rust';

  bool get isToml =>
      filename.toLowerCase().endsWith('.toml') ||
      language.toLowerCase() == 'toml';

  void dispose() {
    try {
      _findController?.dispose();
      _undoRedoController?.dispose();
      _controller?.dispose();
    } catch (e) {
      _log.warning('Error disposing EditorTab: $e');
    }
  }
}
