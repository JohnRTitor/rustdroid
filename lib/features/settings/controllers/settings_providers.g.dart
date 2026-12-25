// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'settings_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Optional startup error message shown on the Settings hub when persisted
/// settings could not be read and defaults are active.

@ProviderFor(settingsLoadError)
final settingsLoadErrorProvider = SettingsLoadErrorProvider._();

/// Optional startup error message shown on the Settings hub when persisted
/// settings could not be read and defaults are active.

final class SettingsLoadErrorProvider
    extends $FunctionalProvider<String?, String?, String?>
    with $Provider<String?> {
  /// Optional startup error message shown on the Settings hub when persisted
  /// settings could not be read and defaults are active.
  SettingsLoadErrorProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'settingsLoadErrorProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$settingsLoadErrorHash();

  @$internal
  @override
  $ProviderElement<String?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String? create(Ref ref) {
    return settingsLoadError(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String?>(value),
    );
  }
}

String _$settingsLoadErrorHash() => r'dcd30257d32face0b1755030689bc69a53de1c6c';

/// Factory seam for creating [ToolchainReleaseService] instances.

@ProviderFor(toolchainReleaseServiceFactory)
final toolchainReleaseServiceFactoryProvider =
    ToolchainReleaseServiceFactoryProvider._();

/// Factory seam for creating [ToolchainReleaseService] instances.

final class ToolchainReleaseServiceFactoryProvider
    extends
        $FunctionalProvider<
          ToolchainReleaseService Function(String repository, String? token),
          ToolchainReleaseService Function(String repository, String? token),
          ToolchainReleaseService Function(String repository, String? token)
        >
    with
        $Provider<
          ToolchainReleaseService Function(String repository, String? token)
        > {
  /// Factory seam for creating [ToolchainReleaseService] instances.
  ToolchainReleaseServiceFactoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainReleaseServiceFactoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainReleaseServiceFactoryHash();

  @$internal
  @override
  $ProviderElement<
    ToolchainReleaseService Function(String repository, String? token)
  >
  $createElement($ProviderPointer pointer) => $ProviderElement(pointer);

  @override
  ToolchainReleaseService Function(String repository, String? token) create(
    Ref ref,
  ) {
    return toolchainReleaseServiceFactory(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    ToolchainReleaseService Function(String repository, String? token) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<
            ToolchainReleaseService Function(String repository, String? token)
          >(value),
    );
  }
}

String _$toolchainReleaseServiceFactoryHash() =>
    r'4fbde0b1e4946194f9027eb749b4ae83b6535177';

@ProviderFor(AppearanceSettings)
final appearanceSettingsProvider = AppearanceSettingsProvider._();

final class AppearanceSettingsProvider
    extends $NotifierProvider<AppearanceSettings, AppearanceSettingsState> {
  AppearanceSettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appearanceSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appearanceSettingsHash();

  @$internal
  @override
  AppearanceSettings create() => AppearanceSettings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppearanceSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppearanceSettingsState>(value),
    );
  }
}

String _$appearanceSettingsHash() =>
    r'2271988569ca16bc830044ddf9ea481f09f38b1c';

abstract class _$AppearanceSettings extends $Notifier<AppearanceSettingsState> {
  AppearanceSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AppearanceSettingsState, AppearanceSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AppearanceSettingsState, AppearanceSettingsState>,
              AppearanceSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(LayoutSettings)
final layoutSettingsProvider = LayoutSettingsProvider._();

final class LayoutSettingsProvider
    extends $NotifierProvider<LayoutSettings, LayoutSettingsState> {
  LayoutSettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'layoutSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$layoutSettingsHash();

  @$internal
  @override
  LayoutSettings create() => LayoutSettings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LayoutSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LayoutSettingsState>(value),
    );
  }
}

String _$layoutSettingsHash() => r'1e905414849769ce0b8daa02d31b36af5b241f15';

abstract class _$LayoutSettings extends $Notifier<LayoutSettingsState> {
  LayoutSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<LayoutSettingsState, LayoutSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<LayoutSettingsState, LayoutSettingsState>,
              LayoutSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(EditorSettings)
final editorSettingsProvider = EditorSettingsProvider._();

final class EditorSettingsProvider
    extends $NotifierProvider<EditorSettings, EditorSettingsState> {
  EditorSettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'editorSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$editorSettingsHash();

  @$internal
  @override
  EditorSettings create() => EditorSettings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EditorSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EditorSettingsState>(value),
    );
  }
}

String _$editorSettingsHash() => r'f2cc2a4e264ad55a91befd254a1e78744ced319e';

abstract class _$EditorSettings extends $Notifier<EditorSettingsState> {
  EditorSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<EditorSettingsState, EditorSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EditorSettingsState, EditorSettingsState>,
              EditorSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(TerminalSettings)
final terminalSettingsProvider = TerminalSettingsProvider._();

final class TerminalSettingsProvider
    extends $NotifierProvider<TerminalSettings, TerminalSettingsState> {
  TerminalSettingsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'terminalSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$terminalSettingsHash();

  @$internal
  @override
  TerminalSettings create() => TerminalSettings();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TerminalSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TerminalSettingsState>(value),
    );
  }
}

String _$terminalSettingsHash() => r'16415a8a88897a7b8fdf9cb0d94cf203b67a9618';

abstract class _$TerminalSettings extends $Notifier<TerminalSettingsState> {
  TerminalSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TerminalSettingsState, TerminalSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TerminalSettingsState, TerminalSettingsState>,
              TerminalSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(GitIdentity)
final gitIdentityProvider = GitIdentityProvider._();

final class GitIdentityProvider
    extends $NotifierProvider<GitIdentity, GitIdentityState> {
  GitIdentityProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'gitIdentityProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$gitIdentityHash();

  @$internal
  @override
  GitIdentity create() => GitIdentity();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GitIdentityState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GitIdentityState>(value),
    );
  }
}

String _$gitIdentityHash() => r'ce84d276c2eb479a395a76ed3d670e6a34843094';

abstract class _$GitIdentity extends $Notifier<GitIdentityState> {
  GitIdentityState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<GitIdentityState, GitIdentityState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<GitIdentityState, GitIdentityState>,
              GitIdentityState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(GithubToken)
final githubTokenProvider = GithubTokenProvider._();

final class GithubTokenProvider
    extends $AsyncNotifierProvider<GithubToken, String?> {
  GithubTokenProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'githubTokenProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$githubTokenHash();

  @$internal
  @override
  GithubToken create() => GithubToken();
}

String _$githubTokenHash() => r'27e980d337d1a0bb9515e8b4ef85b8d16cd3c872';

abstract class _$GithubToken extends $AsyncNotifier<String?> {
  FutureOr<String?> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<String?>, String?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<String?>, String?>,
              AsyncValue<String?>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(ToolchainOverrides)
final toolchainOverridesProvider = ToolchainOverridesProvider._();

final class ToolchainOverridesProvider
    extends $NotifierProvider<ToolchainOverrides, ToolchainOverridesState> {
  ToolchainOverridesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainOverridesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainOverridesHash();

  @$internal
  @override
  ToolchainOverrides create() => ToolchainOverrides();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainOverridesState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainOverridesState>(value),
    );
  }
}

String _$toolchainOverridesHash() =>
    r'4e6a9efd8044325fd44b52576f5cbeaa126c108a';

abstract class _$ToolchainOverrides extends $Notifier<ToolchainOverridesState> {
  ToolchainOverridesState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<ToolchainOverridesState, ToolchainOverridesState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ToolchainOverridesState, ToolchainOverridesState>,
              ToolchainOverridesState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(StorageAccess)
final storageAccessProvider = StorageAccessProvider._();

final class StorageAccessProvider
    extends $NotifierProvider<StorageAccess, StorageAccessState> {
  StorageAccessProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'storageAccessProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$storageAccessHash();

  @$internal
  @override
  StorageAccess create() => StorageAccess();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(StorageAccessState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<StorageAccessState>(value),
    );
  }
}

String _$storageAccessHash() => r'1d245e21718038ab8ddecd72ce79cb63561754a9';

abstract class _$StorageAccess extends $Notifier<StorageAccessState> {
  StorageAccessState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<StorageAccessState, StorageAccessState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<StorageAccessState, StorageAccessState>,
              StorageAccessState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(RustCargoSettingsNotifier)
final rustCargoSettingsProvider = RustCargoSettingsNotifierProvider._();

final class RustCargoSettingsNotifierProvider
    extends
        $NotifierProvider<RustCargoSettingsNotifier, RustCargoSettingsState> {
  RustCargoSettingsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'rustCargoSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$rustCargoSettingsNotifierHash();

  @$internal
  @override
  RustCargoSettingsNotifier create() => RustCargoSettingsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RustCargoSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RustCargoSettingsState>(value),
    );
  }
}

String _$rustCargoSettingsNotifierHash() =>
    r'89626f344088f973f3937981b4921aea832bf35f';

abstract class _$RustCargoSettingsNotifier
    extends $Notifier<RustCargoSettingsState> {
  RustCargoSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<RustCargoSettingsState, RustCargoSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<RustCargoSettingsState, RustCargoSettingsState>,
              RustCargoSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(RustAnalyzerSettingsNotifier)
final rustAnalyzerSettingsProvider = RustAnalyzerSettingsNotifierProvider._();

final class RustAnalyzerSettingsNotifierProvider
    extends
        $NotifierProvider<
          RustAnalyzerSettingsNotifier,
          RustAnalyzerSettingsState
        > {
  RustAnalyzerSettingsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'rustAnalyzerSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$rustAnalyzerSettingsNotifierHash();

  @$internal
  @override
  RustAnalyzerSettingsNotifier create() => RustAnalyzerSettingsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(RustAnalyzerSettingsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<RustAnalyzerSettingsState>(value),
    );
  }
}

String _$rustAnalyzerSettingsNotifierHash() =>
    r'd9729a431e67321fec70f17b2236efdce55added';

abstract class _$RustAnalyzerSettingsNotifier
    extends $Notifier<RustAnalyzerSettingsState> {
  RustAnalyzerSettingsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<RustAnalyzerSettingsState, RustAnalyzerSettingsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<RustAnalyzerSettingsState, RustAnalyzerSettingsState>,
              RustAnalyzerSettingsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
