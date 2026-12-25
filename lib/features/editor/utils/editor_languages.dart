import 'package:code_forge/code_forge.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';

const String _cursorMarker = '__CURSOR__';

CustomCodeSnippet _snippet(String label, String template) {
  var value = template;
  final cursorLocations = <int>{};

  while (true) {
    final markerIndex = value.indexOf(_cursorMarker);
    if (markerIndex == -1) break;
    cursorLocations.add(markerIndex);
    value = value.replaceFirst(_cursorMarker, '');
  }

  if (cursorLocations.isEmpty) {
    cursorLocations.add(value.length);
  }

  return CustomCodeSnippet(
    label: label,
    value: value,
    cursorLocations: cursorLocations,
  );
}

/// Language and syntax highlighting resolver for CodeForge.
class EditorLanguages {
  static final Mode _plainText = Mode();

  /// Scope key used in [EditorThemes] for trailing spaces and tabs.
  static const String trailingWhitespaceScope = 'trailing-whitespace';

  static final Mode _trailingWhitespaceMode = Mode(
    scope: trailingWhitespaceScope,
    match: r'[ \t]+$',
    relevance: 0,
  );

  static final Expando<Mode> _wrappedModes = Expando<Mode>('trailing_ws');

  /// Returns a wrapper of [base] that marks trailing spaces and tabs with
  /// [trailingWhitespaceScope] without mutating the shared grammar.
  static Mode withTrailingWhitespace(Mode base) {
    final Mode? cached = _wrappedModes[base];
    if (cached != null) return cached;
    final dynamic existing = base.contains;
    final List<dynamic> contains = <dynamic>[
      if (existing is List) ...existing else if (existing != null) existing,
      _trailingWhitespaceMode,
    ];
    final Mode wrapped = base.copyWith(Mode(contains: contains));
    _wrappedModes[base] = wrapped;
    return wrapped;
  }

  /// Resolve re_highlight Mode based on filename and language identifier.
  static Mode getLanguageMode({
    required String filename,
    required String language,
  }) {
    final ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : language.toLowerCase();

    switch (ext) {
      case 'rs':
      case 'rust':
        return builtinAllLanguages['rust'] ?? _plainText;
      case 'toml':
      case 'ini':
        return builtinAllLanguages['ini'] ?? _plainText;
      case 'md':
      case 'markdown':
        return builtinAllLanguages['markdown'] ?? _plainText;
      case 'json':
        return builtinAllLanguages['json'] ?? _plainText;
      case 'c':
      case 'h':
        return builtinAllLanguages['c'] ?? _plainText;
      case 'cpp':
      case 'hpp':
      case 'cc':
      case 'cxx':
        return builtinAllLanguages['cpp'] ?? _plainText;
      case 'py':
      case 'python':
        return builtinAllLanguages['python'] ?? _plainText;
      case 'sh':
      case 'bash':
      case 'zsh':
        return builtinAllLanguages['bash'] ?? _plainText;
      case 'yaml':
      case 'yml':
        return builtinAllLanguages['yaml'] ?? _plainText;
      case 'xml':
      case 'html':
      case 'htm':
        return builtinAllLanguages['xml'] ?? _plainText;
      case 'dart':
        return builtinAllLanguages['dart'] ?? _plainText;
      default:
        return builtinAllLanguages[ext] ?? _plainText;
    }
  }

  /// Get custom snippets matching file type.
  static List<CustomCodeSnippet> getSnippetsForFile(String filename) {
    final ext = filename.contains('.')
        ? filename.split('.').last.toLowerCase()
        : '';

    if (ext == 'rs' || ext == 'rust') {
      return [
        _snippet('fn main', 'fn main() {\n    __CURSOR__\n}'),
        _snippet('fn', 'fn function_name(__CURSOR__) {\n    \n}'),
        _snippet('struct', 'struct Name {\n    __CURSOR__\n}'),
        _snippet('enum', 'enum Name {\n    __CURSOR__\n}'),
        _snippet('impl', 'impl Type {\n    __CURSOR__\n}'),
        _snippet('match', 'match value {\n    pattern => __CURSOR__,\n}'),
        _snippet('if', 'if condition {\n    __CURSOR__\n}'),
        _snippet(
          'if-else',
          'if condition {\n    __CURSOR__\n} else {\n    \n}',
        ),
        _snippet('for', 'for item in items {\n    __CURSOR__\n}'),
        _snippet('while', 'while condition {\n    __CURSOR__\n}'),
        _snippet('println!', 'println!("__CURSOR__");'),
        _snippet('eprintln!', 'eprintln!("__CURSOR__");'),
        _snippet('let', 'let variable = __CURSOR__;'),
        _snippet('let mut', 'let mut variable = __CURSOR__;'),
        _snippet('pub fn', 'pub fn function_name(__CURSOR__) {\n    \n}'),
        _snippet('use', 'use __CURSOR__;'),
      ];
    }

    if (ext == 'toml') {
      return [
        _snippet(
          'package',
          '[package]\nname = "__CURSOR__"\nversion = "0.1.0"\nedition = "2021"\n',
        ),
        _snippet('dependencies', '[dependencies]\n__CURSOR__\n'),
        _snippet('dev-dependencies', '[dev-dependencies]\n__CURSOR__\n'),
        _snippet('features', '[features]\ndefault = ["__CURSOR__"]\n'),
      ];
    }

    if (ext == 'md' || ext == 'markdown') {
      return [
        _snippet('h1', '# __CURSOR__'),
        _snippet('h2', '## __CURSOR__'),
        _snippet('h3', '### __CURSOR__'),
        _snippet('codeblock', '```rust\n__CURSOR__\n```'),
        _snippet('link', '[__CURSOR__](url)'),
        _snippet('image', '![alt](__CURSOR__)'),
        _snippet(
          'table',
          '| Column 1 | Column 2 |\n|---|---|\n| __CURSOR__ | value |',
        ),
      ];
    }

    return [
      _snippet('if', 'if (condition) {\n    __CURSOR__\n}'),
      _snippet(
        'if-else',
        'if (condition) {\n    __CURSOR__\n} else {\n    \n}',
      ),
      _snippet('for', 'for (i = 0; i < n; i++) {\n    __CURSOR__\n}'),
    ];
  }
}
