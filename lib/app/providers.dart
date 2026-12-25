import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../core/services/settings_store.dart';
import '../core/theme/app_theme.dart';

part 'providers.g.dart';

/// The persisted settings.
///
/// It is overridden at startup with the loaded store.
@Riverpod(keepAlive: true)
SettingsStore settingsStore(Ref ref) =>
    throw StateError('settingsStore was not overridden');

/// Custom user-created themes loaded from [settingsStoreProvider].
@Riverpod(keepAlive: true)
class CustomThemes extends _$CustomThemes {
  @override
  List<ThemePalette> build() => List<ThemePalette>.unmodifiable(
    ref.watch(settingsStoreProvider).customThemes,
  );

  /// Adds or replaces [palette] by id and persists the updated list.
  void add(ThemePalette palette) {
    final next = [...state.where((t) => t.id != palette.id), palette];
    state = List<ThemePalette>.unmodifiable(next);
    ref.read(settingsStoreProvider).setCustomThemes(state);
  }
}

/// All available themes: predefined palettes followed by custom themes.
@Riverpod(keepAlive: true)
List<ThemePalette> allThemes(Ref ref) => [
  ...AppThemes.predefinedThemes,
  ...ref.watch(customThemesProvider),
];

/// The id of the selected theme.
@Riverpod(keepAlive: true)
class ThemeId extends _$ThemeId {
  @override
  String build() => ref.watch(settingsStoreProvider).themeId;

  /// Selects [themeId] for the UI.
  ///
  /// The caller persists the choice: the settings page writes it to the
  /// store, a route that only previews a theme does not.
  void select(String themeId) {
    state = themeId;
  }
}

/// The palette of the selected theme.
@Riverpod(keepAlive: true)
ThemePalette theme(Ref ref) => AppThemes.getTheme(
  ref.watch(themeIdProvider),
  customThemes: ref.watch(customThemesProvider),
);

/// Whether the compact welcome banner is shown on the Home dashboard.
@Riverpod(keepAlive: true)
class ShowWelcomeBanner extends _$ShowWelcomeBanner {
  @override
  bool build() => ref.watch(settingsStoreProvider).showWelcomeBanner;

  /// Updates the visibility state and persists it to `settings.toml`.
  void setVisible(bool visible) {
    state = visible;
    ref.read(settingsStoreProvider).setShowWelcomeBanner(visible);
  }
}
