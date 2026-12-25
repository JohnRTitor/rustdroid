// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'template_hub_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The HTTP client the remote template index is downloaded with.
///
/// The tests override it with a mock client.

@ProviderFor(templateHubHttpClient)
final templateHubHttpClientProvider = TemplateHubHttpClientProvider._();

/// The HTTP client the remote template index is downloaded with.
///
/// The tests override it with a mock client.

final class TemplateHubHttpClientProvider
    extends $FunctionalProvider<http.Client, http.Client, http.Client>
    with $Provider<http.Client> {
  /// The HTTP client the remote template index is downloaded with.
  ///
  /// The tests override it with a mock client.
  TemplateHubHttpClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'templateHubHttpClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$templateHubHttpClientHash();

  @$internal
  @override
  $ProviderElement<http.Client> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  http.Client create(Ref ref) {
    return templateHubHttpClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(http.Client value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<http.Client>(value),
    );
  }
}

String _$templateHubHttpClientHash() =>
    r'2738fc232af73ea6b9a1e3c428efccca8a7e213a';

/// The URL the remote template index is read from.

@ProviderFor(templateIndexUrl)
final templateIndexUrlProvider = TemplateIndexUrlProvider._();

/// The URL the remote template index is read from.

final class TemplateIndexUrlProvider
    extends $FunctionalProvider<String, String, String>
    with $Provider<String> {
  /// The URL the remote template index is read from.
  TemplateIndexUrlProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'templateIndexUrlProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$templateIndexUrlHash();

  @$internal
  @override
  $ProviderElement<String> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  String create(Ref ref) {
    return templateIndexUrl(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(String value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<String>(value),
    );
  }
}

String _$templateIndexUrlHash() => r'907597c31ff4a1603434344949c5b17c4d6d7cb7';

/// Loads the project templates of the Template Hub.
///
/// The controller holds the builtin catalog of the native backend, merges the
/// templates of the remote community index into it and filters the result by
/// a category and by a free text search.

@ProviderFor(TemplateHubController)
final templateHubControllerProvider = TemplateHubControllerProvider._();

/// Loads the project templates of the Template Hub.
///
/// The controller holds the builtin catalog of the native backend, merges the
/// templates of the remote community index into it and filters the result by
/// a category and by a free text search.
final class TemplateHubControllerProvider
    extends $NotifierProvider<TemplateHubController, TemplateHubState> {
  /// Loads the project templates of the Template Hub.
  ///
  /// The controller holds the builtin catalog of the native backend, merges the
  /// templates of the remote community index into it and filters the result by
  /// a category and by a free text search.
  TemplateHubControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'templateHubControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$templateHubControllerHash();

  @$internal
  @override
  TemplateHubController create() => TemplateHubController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TemplateHubState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TemplateHubState>(value),
    );
  }
}

String _$templateHubControllerHash() =>
    r'37604646e0c235477b26cf6209275b8545eb68d0';

/// Loads the project templates of the Template Hub.
///
/// The controller holds the builtin catalog of the native backend, merges the
/// templates of the remote community index into it and filters the result by
/// a category and by a free text search.

abstract class _$TemplateHubController extends $Notifier<TemplateHubState> {
  TemplateHubState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TemplateHubState, TemplateHubState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TemplateHubState, TemplateHubState>,
              TemplateHubState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
