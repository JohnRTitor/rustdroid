import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/utils/editor_themes.dart';

void main() {
  group('EditorThemes bracket pair styling', () {
    test('detects dark vs light editor themes accurately', () {
      expect(EditorThemes.isDarkTheme('github_dark'), isTrue);
      expect(EditorThemes.isDarkTheme('dracula'), isTrue);
      expect(EditorThemes.isDarkTheme('midnight_ocean'), isTrue);
      expect(EditorThemes.isDarkTheme('amethyst'), isTrue);
      expect(EditorThemes.isDarkTheme('forest'), isTrue);
      expect(EditorThemes.isDarkTheme('retro_phosphor'), isTrue);
      expect(EditorThemes.isDarkTheme('github_light'), isFalse);
      expect(EditorThemes.isDarkTheme('paper_and_ink'), isFalse);
    });

    test('maps tokyo_night, neon_rust, and curated themes distinctly', () {
      final githubDark = EditorThemes.getTheme('github_dark');
      for (final id in const [
        'tokyo_night',
        'neon_rust',
        'midnight_ocean',
        'paper_and_ink',
        'amethyst',
        'forest',
        'retro_phosphor',
      ]) {
        final theme = EditorThemes.getTheme(id);
        expect(theme, isNotEmpty, reason: '$id should map to a valid theme');
        expect(
          identical(theme, githubDark),
          isFalse,
          reason: '$id must not fall back to github_dark',
        );
      }
    });

    test('returns translucent accent fill instead of opaque white', () {
      const accent = Color(0xFF58A6FF);
      final darkStyle = EditorThemes.getBracketPairStyle(
        'github_dark',
        accentColor: accent,
      );
      final lightStyle = EditorThemes.getBracketPairStyle(
        'github_light',
        accentColor: accent,
      );

      expect(darkStyle.color, isNotNull);
      expect(darkStyle.color!.a, lessThan(0.5));
      expect(darkStyle.color!.a, greaterThan(0.1));
      expect(darkStyle.style, PaintingStyle.fill);

      expect(lightStyle.color, isNotNull);
      expect(lightStyle.color!.a, lessThan(darkStyle.color!.a));
    });
  });
}
