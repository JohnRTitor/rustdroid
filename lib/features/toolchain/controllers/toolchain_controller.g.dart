// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'toolchain_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(toolchainConfig)
final toolchainConfigProvider = ToolchainConfigProvider._();

final class ToolchainConfigProvider
    extends
        $FunctionalProvider<ToolchainConfig, ToolchainConfig, ToolchainConfig>
    with $Provider<ToolchainConfig> {
  ToolchainConfigProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainConfigProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainConfigHash();

  @$internal
  @override
  $ProviderElement<ToolchainConfig> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  ToolchainConfig create(Ref ref) {
    return toolchainConfig(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainConfig value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainConfig>(value),
    );
  }
}

String _$toolchainConfigHash() => r'c5689e70ee33b8640691b4c5d0a60a187ac3db2f';

@ProviderFor(toolchainReleaseService)
final toolchainReleaseServiceProvider = ToolchainReleaseServiceProvider._();

final class ToolchainReleaseServiceProvider
    extends
        $FunctionalProvider<
          ToolchainReleaseService?,
          ToolchainReleaseService?,
          ToolchainReleaseService?
        >
    with $Provider<ToolchainReleaseService?> {
  ToolchainReleaseServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainReleaseServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainReleaseServiceHash();

  @$internal
  @override
  $ProviderElement<ToolchainReleaseService?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ToolchainReleaseService? create(Ref ref) {
    return toolchainReleaseService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainReleaseService? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainReleaseService?>(value),
    );
  }
}

String _$toolchainReleaseServiceHash() =>
    r'a3c02fb8b529c36643903063c31df9b964575ee3';

@ProviderFor(toolchainDownloadDirectory)
final toolchainDownloadDirectoryProvider =
    ToolchainDownloadDirectoryProvider._();

final class ToolchainDownloadDirectoryProvider
    extends $FunctionalProvider<Directory?, Directory?, Directory?>
    with $Provider<Directory?> {
  ToolchainDownloadDirectoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainDownloadDirectoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainDownloadDirectoryHash();

  @$internal
  @override
  $ProviderElement<Directory?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Directory? create(Ref ref) {
    return toolchainDownloadDirectory(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Directory? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Directory?>(value),
    );
  }
}

String _$toolchainDownloadDirectoryHash() =>
    r'ece41acb7aaabd84cde8e78d50164e4e974f56a5';

/// Persisted install-manifest and release-cache store.
///
/// Overridable in tests so each test gets an isolated temp directory.

@ProviderFor(toolchainInstallStore)
final toolchainInstallStoreProvider = ToolchainInstallStoreProvider._();

/// Persisted install-manifest and release-cache store.
///
/// Overridable in tests so each test gets an isolated temp directory.

final class ToolchainInstallStoreProvider
    extends
        $FunctionalProvider<
          ToolchainInstallStore,
          ToolchainInstallStore,
          ToolchainInstallStore
        >
    with $Provider<ToolchainInstallStore> {
  /// Persisted install-manifest and release-cache store.
  ///
  /// Overridable in tests so each test gets an isolated temp directory.
  ToolchainInstallStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainInstallStoreProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainInstallStoreHash();

  @$internal
  @override
  $ProviderElement<ToolchainInstallStore> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ToolchainInstallStore create(Ref ref) {
    return toolchainInstallStore(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainInstallStore value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainInstallStore>(value),
    );
  }
}

String _$toolchainInstallStoreHash() =>
    r'3583dc5da0a259684aefb6dda0d2fffcbd4cf4ba';

@ProviderFor(toolchainArchiveDownloader)
final toolchainArchiveDownloaderProvider =
    ToolchainArchiveDownloaderProvider._();

final class ToolchainArchiveDownloaderProvider
    extends
        $FunctionalProvider<
          ToolchainArchiveDownloader,
          ToolchainArchiveDownloader,
          ToolchainArchiveDownloader
        >
    with $Provider<ToolchainArchiveDownloader> {
  ToolchainArchiveDownloaderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainArchiveDownloaderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainArchiveDownloaderHash();

  @$internal
  @override
  $ProviderElement<ToolchainArchiveDownloader> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ToolchainArchiveDownloader create(Ref ref) {
    return toolchainArchiveDownloader(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainArchiveDownloader value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainArchiveDownloader>(value),
    );
  }
}

String _$toolchainArchiveDownloaderHash() =>
    r'cb78f0ce6296be748480152fa907a4273036cac0';

@ProviderFor(toolchainInfoLoader)
final toolchainInfoLoaderProvider = ToolchainInfoLoaderProvider._();

final class ToolchainInfoLoaderProvider
    extends
        $FunctionalProvider<
          ToolchainInfoLoader,
          ToolchainInfoLoader,
          ToolchainInfoLoader
        >
    with $Provider<ToolchainInfoLoader> {
  ToolchainInfoLoaderProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainInfoLoaderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainInfoLoaderHash();

  @$internal
  @override
  $ProviderElement<ToolchainInfoLoader> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ToolchainInfoLoader create(Ref ref) {
    return toolchainInfoLoader(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainInfoLoader value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainInfoLoader>(value),
    );
  }
}

String _$toolchainInfoLoaderHash() =>
    r'ed92064fb71548b07ef7dd765e46dbb3c2cfc676';

/// Maximum number of concurrent archive downloads.
///
/// Reads from [settingsStoreProvider], falling back to the default when the
/// store is not overridden (e.g. isolated unit tests).

@ProviderFor(toolchainMaxConcurrentDownloads)
final toolchainMaxConcurrentDownloadsProvider =
    ToolchainMaxConcurrentDownloadsProvider._();

/// Maximum number of concurrent archive downloads.
///
/// Reads from [settingsStoreProvider], falling back to the default when the
/// store is not overridden (e.g. isolated unit tests).

final class ToolchainMaxConcurrentDownloadsProvider
    extends $FunctionalProvider<int, int, int>
    with $Provider<int> {
  /// Maximum number of concurrent archive downloads.
  ///
  /// Reads from [settingsStoreProvider], falling back to the default when the
  /// store is not overridden (e.g. isolated unit tests).
  ToolchainMaxConcurrentDownloadsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainMaxConcurrentDownloadsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainMaxConcurrentDownloadsHash();

  @$internal
  @override
  $ProviderElement<int> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  int create(Ref ref) {
    return toolchainMaxConcurrentDownloads(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$toolchainMaxConcurrentDownloadsHash() =>
    r'05556ca7945a927fd0597c6dd6abc66bdccd2094';

/// Manages the toolchain release and the parallel download / serialized
/// extraction of its components.

@ProviderFor(ToolchainController)
final toolchainControllerProvider = ToolchainControllerProvider._();

/// Manages the toolchain release and the parallel download / serialized
/// extraction of its components.
final class ToolchainControllerProvider
    extends $NotifierProvider<ToolchainController, ToolchainState> {
  /// Manages the toolchain release and the parallel download / serialized
  /// extraction of its components.
  ToolchainControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'toolchainControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$toolchainControllerHash();

  @$internal
  @override
  ToolchainController create() => ToolchainController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ToolchainState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ToolchainState>(value),
    );
  }
}

String _$toolchainControllerHash() =>
    r'8378bdcc4b215b108d7e7dff03a645224c675cf2';

/// Manages the toolchain release and the parallel download / serialized
/// extraction of its components.

abstract class _$ToolchainController extends $Notifier<ToolchainState> {
  ToolchainState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ToolchainState, ToolchainState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ToolchainState, ToolchainState>,
              ToolchainState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
