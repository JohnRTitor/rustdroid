import 'package:code_forge/code_forge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:re_highlight/styles/all.dart';

import 'editor_languages.dart';

/// Theme resolver mapping RustDroid theme IDs to re_highlight syntax highlighting themes.
class EditorThemes {
  static const Map<String, String> _themeMap = {
    'github_dark': 'github-dark',
    'github_light': 'github',
    'vscode_dark': 'vs2015',
    'dracula': 'base16-dracula',
    'atomone': 'atom-one-dark',
    'nord': 'nord',
    'monokai': 'monokai',
    'sublime': 'monokai-sublime',
    'tokyo_night': 'tokyo-night-dark',
    'neon_rust': 'base16-horizon-dark',
    'midnight_ocean': 'base16-ocean',
    'paper_and_ink': 'base16-papercolor-light',
    'amethyst': 'base16-mellow-purple',
    'forest': 'base16-atelier-forest',
    'retro_phosphor': 'base16-green-screen',
  };

  /// Get syntax highlighting theme dictionary from re_highlight.
  ///
  /// When [trailingWhitespaceColor] is non-null, a span background style is
  /// registered for [EditorLanguages.trailingWhitespaceScope].
  static Map<String, TextStyle> getTheme(
    String themeId, {
    Color? trailingWhitespaceColor,
  }) {
    final mappedKey = _themeMap[themeId] ?? themeId;
    final base =
        builtinAllThemes[mappedKey] ??
        builtinAllThemes['github-dark'] ??
        const <String, TextStyle>{};
    if (trailingWhitespaceColor == null) return base;
    return <String, TextStyle>{
      ...base,
      EditorLanguages.trailingWhitespaceScope: TextStyle(
        backgroundColor: trailingWhitespaceColor,
      ),
    };
  }

  /// Get editor background color associated with the theme.
  static Color getBackgroundColor(String themeId) {
    final theme = getTheme(themeId);
    return theme['root']?.backgroundColor ?? const Color(0xFF0D1117);
  }

  /// Whether the active editor theme uses a dark background.
  static bool isDarkTheme(String themeId) {
    return getBackgroundColor(themeId).computeLuminance() < 0.5;
  }

  /// Returns a theme-aware [BracketPairStyle] that softly tints matching
  /// brackets instead of falling back to `code_forge`'s solid `textColor` fill.
  static BracketPairStyle getBracketPairStyle(
    String themeId, {
    required Color accentColor,
  }) {
    final isDark = isDarkTheme(themeId);
    return BracketPairStyle(
      color: accentColor.withValues(alpha: isDark ? 0.24 : 0.16),
      style: PaintingStyle.fill,
    );
  }
}
