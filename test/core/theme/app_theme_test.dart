import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';

void main() {
  group('AppThemes.buildTheme guard', () {
    for (final palette in AppThemes.predefinedThemes) {
      test('${palette.id} builds complete ColorScheme and semantics', () {
        final theme = AppThemes.buildTheme(palette);
        final scheme = theme.colorScheme;
        final semantics = theme.extension<AppSemanticColors>();

        expect(
          scheme.brightness,
          palette.isDark ? Brightness.dark : Brightness.light,
        );
        expect(scheme.primary, palette.primary);
        expect(scheme.secondary, palette.accent);

        // Four surface planes
        expect(scheme.surfaceContainerLowest, palette.background);
        expect(scheme.surfaceContainerLow, palette.surface);
        expect(scheme.surfaceContainer, palette.surface);
        expect(scheme.surfaceContainerHigh, palette.card);
        expect(scheme.surfaceContainerHighest, palette.card);
        expect(scheme.surface, palette.surface);
        expect(scheme.onSurface, palette.text);
        expect(scheme.onSurfaceVariant, palette.textDark);
        expect(scheme.outline, palette.textDark);
        expect(scheme.outlineVariant, palette.border);

        // Derived from ColorScheme.fromSeed: container & inverse roles are populated.
        expect(scheme.primaryContainer, isNotNull);
        expect(scheme.onPrimaryContainer, isNotNull);
        expect(scheme.secondaryContainer, isNotNull);
        expect(scheme.onSecondaryContainer, isNotNull);
        expect(scheme.tertiaryContainer, isNotNull);
        expect(scheme.inverseSurface, isNotNull);
        expect(scheme.onInverseSurface, isNotNull);
        expect(scheme.inversePrimary, isNotNull);

        // onPrimary contrasts with primary brightness.
        final expectedOnPrimaryBrightness =
            ThemeData.estimateBrightnessForColor(palette.primary) ==
                Brightness.dark
            ? Brightness.light
            : Brightness.dark;
        expect(
          ThemeData.estimateBrightnessForColor(scheme.onPrimary),
          expectedOnPrimaryBrightness,
        );

        expect(semantics, isNotNull);
        expect(semantics!.modified, isNotNull);
        expect(semantics.added, isNotNull);
        expect(semantics.deleted, isNotNull);
        expect(semantics.info, palette.primary);
      });
    }

    test(
      'light-mode semantics use darker accessible variants than dark mode',
      () {
        final dark = AppSemanticColors.fromPalette(AppThemes.githubDark);
        final light = AppSemanticColors.fromPalette(AppThemes.githubLight);

        expect(light.success, isNot(dark.success));
        expect(light.warning, isNot(dark.warning));
        expect(light.error, isNot(dark.error));
        expect(light.pin, isNot(dark.pin));
        expect(light.purple, isNot(dark.purple));
        expect(light.modified, isNot(dark.modified));
        expect(light.added, isNot(dark.added));
        expect(light.deleted, isNot(dark.deleted));

        expect(
          light.success.computeLuminance(),
          lessThan(dark.success.computeLuminance()),
        );
        expect(
          light.warning.computeLuminance(),
          lessThan(dark.warning.computeLuminance()),
        );
        expect(
          light.error.computeLuminance(),
          lessThan(dark.error.computeLuminance()),
        );
      },
    );

    test('AppSemanticColors copyWith and lerp include git diff roles', () {
      final dark = AppSemanticColors.fromPalette(AppThemes.githubDark);
      final light = AppSemanticColors.fromPalette(AppThemes.githubLight);

      final copied = dark.copyWith(
        modified: Colors.orange,
        added: Colors.teal,
        deleted: Colors.pink,
      );
      expect(copied.modified, Colors.orange);
      expect(copied.added, Colors.teal);
      expect(copied.deleted, Colors.pink);
      expect(copied.success, dark.success);

      final mid = dark.lerp(light, 0.5);
      expect(mid.modified, Color.lerp(dark.modified, light.modified, 0.5));
      expect(mid.added, Color.lerp(dark.added, light.added, 0.5));
      expect(mid.deleted, Color.lerp(dark.deleted, light.deleted, 0.5));
    });
  });

  group('customThemesProvider', () {
    test('loads from settingsStore and updates themeProvider reactively', () {
      const custom = ThemePalette(
        id: 'custom_ocean',
        name: 'Custom Ocean',
        isDark: true,
        background: Color(0xFF001122),
        surface: Color(0xFF002233),
        card: Color(0xFF003344),
        primary: Color(0xFF00AAFF),
        accent: Color(0xFF00FFCC),
        text: Color(0xFFFFFFFF),
        textDark: Color(0xFF99AABB),
        border: Color(0xFF114466),
      );
      final store = SettingsStore(InMemorySettingsBackend());
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      expect(container.read(customThemesProvider), isEmpty);

      container.read(customThemesProvider.notifier).add(custom);
      container.read(themeIdProvider.notifier).select(custom.id);

      expect(container.read(customThemesProvider), contains(custom));
      expect(
        container.read(allThemesProvider).map((t) => t.id),
        contains(custom.id),
      );
      expect(container.read(themeProvider).id, custom.id);
      expect(store.customThemes.map((t) => t.id), contains(custom.id));
    });

    test('supports retroPhosphor lookup and accent override helper', () {
      expect(
        AppThemes.getTheme(AppThemes.retroPhosphor.id),
        AppThemes.retroPhosphor,
      );
      final overridden = AppThemes.withAccent(
        AppThemes.midnightOcean,
        const Color(0xFFFF6B4A),
      );
      expect(overridden.id, AppThemes.midnightOcean.id);
      expect(overridden.primary, const Color(0xFFFF6B4A));
      expect(overridden.background, AppThemes.midnightOcean.background);
    });
  });
}
