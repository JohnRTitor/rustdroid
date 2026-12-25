import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/terminal/models/terminal_themes.dart';

void main() {
  group('Terminal themes', () {
    test('have unique ids', () {
      final ids = kTerminalThemePresets.map((preset) => preset.id).toList();

      expect(ids.toSet(), hasLength(ids.length));
    });

    test('resolve the default id to the default preset', () {
      expect(
        kTerminalThemePresets.first.id,
        SettingsStore.defaultTerminalThemeId,
      );
      expect(
        terminalThemePresetById(SettingsStore.defaultTerminalThemeId).id,
        SettingsStore.defaultTerminalThemeId,
      );
    });

    test('fall back to the default preset for an unknown id', () {
      expect(
        terminalThemePresetById('unknown').id,
        SettingsStore.defaultTerminalThemeId,
      );
    });
  });
}
