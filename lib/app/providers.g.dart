// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The persisted settings.
///
/// It is overridden at startup with the loaded store.

@ProviderFor(settingsStore)
final settingsStoreProvider = SettingsStoreProvider._();

/// The persisted settings.
///
/// It is overridden at startup with the loaded store.

final class SettingsStoreProvider
    extends $FunctionalProvider<SettingsStore, SettingsStore, SettingsStore>
    with $Provider<SettingsStore> {
  /// The persisted settings.
  ///
  /// It is overridden at startup with the loaded store.
  SettingsStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'settingsStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$settingsStoreHash();

  @$internal
  @override
  $ProviderElement<SettingsStore> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  SettingsStore create(Ref ref) {
    return settingsStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(SettingsStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<SettingsStore>(value),
    );
  }
}

String _$settingsStoreHash() => r'c403ec2f722b5574fc6c3e02046cdfaf9bdfccce';

/// Custom user-created themes loaded from [settingsStoreProvider].

@ProviderFor(CustomThemes)
final customThemesProvider = CustomThemesProvider._();

/// Custom user-created themes loaded from [settingsStoreProvider].
final class CustomThemesProvider
    extends $NotifierProvider<CustomThemes, List<ThemePalette>> {
  /// Custom user-created themes loaded from [settingsStoreProvider].
  CustomThemesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customThemesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customThemesHash();

  @$internal
  @override
  CustomThemes create() => CustomThemes();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ThemePalette> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ThemePalette>>(value),
    );
  }
}

String _$customThemesHash() => r'9da6a0870107938ad36e79f86ffbb11df345b04e';

/// Custom user-created themes loaded from [settingsStoreProvider].

abstract class _$CustomThemes extends $Notifier<List<ThemePalette>> {
  List<ThemePalette> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<ThemePalette>, List<ThemePalette>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<ThemePalette>, List<ThemePalette>>,
              List<ThemePalette>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// All available themes: predefined palettes followed by custom themes.

@ProviderFor(allThemes)
final allThemesProvider = AllThemesProvider._();

/// All available themes: predefined palettes followed by custom themes.

final class AllThemesProvider
    extends
        $FunctionalProvider<
          List<ThemePalette>,
          List<ThemePalette>,
          List<ThemePalette>
        >
    with $Provider<List<ThemePalette>> {
  /// All available themes: predefined palettes followed by custom themes.
  AllThemesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'allThemesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$allThemesHash();

  @$internal
  @override
  $ProviderElement<List<ThemePalette>> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  List<ThemePalette> create(Ref ref) {
    return allThemes(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<ThemePalette> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<ThemePalette>>(value),
    );
  }
}

String _$allThemesHash() => r'795c24d6b8e1f8b538478aa34bb5948df0ce4008';

/// The id of the selected theme.

@ProviderFor(ThemeId)
final themeIdProvider = ThemeIdProvider._();

/// The id of the selected theme.
final class ThemeIdProvider extends $NotifierProvider<ThemeId, String> {
  /// The id of the selected theme.
  ThemeIdProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeIdProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeIdHash();

  @$internal
  @override
  ThemeId create() => ThemeId();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$themeIdHash() => r'2f95be5a85ece1f0fc7e8c430cad4b19d7fede7f';

/// The id of the selected theme.

abstract class _$ThemeId extends $Notifier<String> {
  String build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String, String>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String, String>,
              String,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Optional user-selected accent color override (ARGB int) applied on top of
/// the active [ThemePalette] without creating a separate custom theme.

@ProviderFor(AccentColorOverride)
final accentColorOverrideProvider = AccentColorOverrideProvider._();

/// Optional user-selected accent color override (ARGB int) applied on top of
/// the active [ThemePalette] without creating a separate custom theme.
final class AccentColorOverrideProvider
    extends $NotifierProvider<AccentColorOverride, int?> {
  /// Optional user-selected accent color override (ARGB int) applied on top of
  /// the active [ThemePalette] without creating a separate custom theme.
  AccentColorOverrideProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'accentColorOverrideProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$accentColorOverrideHash();

  @$internal
  @override
  AccentColorOverride create() => AccentColorOverride();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int?>(value),
    );
  }
}

String _$accentColorOverrideHash() =>
    r'438c244e6527c70544ad2afedec1a60769f4a9b1';

/// Optional user-selected accent color override (ARGB int) applied on top of
/// the active [ThemePalette] without creating a separate custom theme.

abstract class _$AccentColorOverride extends $Notifier<int?> {
  int? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int?, int?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int?, int?>,
              int?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// Remembers the theme active before `:retro` phosphor mode was toggled on so
/// disabling it restores the user's previous theme cleanly.

@ProviderFor(RetroPreviousThemeId)
final retroPreviousThemeIdProvider = RetroPreviousThemeIdProvider._();

/// Remembers the theme active before `:retro` phosphor mode was toggled on so
/// disabling it restores the user's previous theme cleanly.
final class RetroPreviousThemeIdProvider
    extends $NotifierProvider<RetroPreviousThemeId, String?> {
  /// Remembers the theme active before `:retro` phosphor mode was toggled on so
  /// disabling it restores the user's previous theme cleanly.
  RetroPreviousThemeIdProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'retroPreviousThemeIdProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$retroPreviousThemeIdHash();

  @$internal
  @override
  RetroPreviousThemeId create() => RetroPreviousThemeId();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$retroPreviousThemeIdHash() =>
    r'9f88073641026e328af7eefa31993d2cd4a67439';

/// Remembers the theme active before `:retro` phosphor mode was toggled on so
/// disabling it restores the user's previous theme cleanly.

abstract class _$RetroPreviousThemeId extends $Notifier<String?> {
  String? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<String?, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<String?, String?>,
              String?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// The palette of the selected theme.

@ProviderFor(theme)
final themeProvider = ThemeProvider._();

/// The palette of the selected theme.

final class ThemeProvider
    extends $FunctionalProvider<ThemePalette, ThemePalette, ThemePalette>
    with $Provider<ThemePalette> {
  /// The palette of the selected theme.
  ThemeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'themeProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$themeHash();

  @$internal
  @override
  $ProviderElement<ThemePalette> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ThemePalette create(Ref ref) {
    return theme(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ThemePalette value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ThemePalette>(value),
    );
  }
}

String _$themeHash() => r'09dcfcfed03ca573180165c54552c1467e2b6aeb';

/// Whether the compact welcome banner is shown on the Home dashboard.

@ProviderFor(ShowWelcomeBanner)
final showWelcomeBannerProvider = ShowWelcomeBannerProvider._();

/// Whether the compact welcome banner is shown on the Home dashboard.
final class ShowWelcomeBannerProvider
    extends $NotifierProvider<ShowWelcomeBanner, bool> {
  /// Whether the compact welcome banner is shown on the Home dashboard.
  ShowWelcomeBannerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'showWelcomeBannerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$showWelcomeBannerHash();

  @$internal
  @override
  ShowWelcomeBanner create() => ShowWelcomeBanner();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$showWelcomeBannerHash() => r'2e4a8a291853114d29fad92c8d24c6156f9b256c';

/// Whether the compact welcome banner is shown on the Home dashboard.

abstract class _$ShowWelcomeBanner extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
