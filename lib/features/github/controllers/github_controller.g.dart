// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'github_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The client the GitHub API is talked to.
///
/// The tests override it with a mock client.

@ProviderFor(githubHttpClient)
final githubHttpClientProvider = GithubHttpClientProvider._();

/// The client the GitHub API is talked to.
///
/// The tests override it with a mock client.

final class GithubHttpClientProvider
    extends $FunctionalProvider<http.Client, http.Client, http.Client>
    with $Provider<http.Client> {
  /// The client the GitHub API is talked to.
  ///
  /// The tests override it with a mock client.
  GithubHttpClientProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'githubHttpClientProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$githubHttpClientHash();

  @$internal
  @override
  $ProviderElement<http.Client> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  http.Client create(Ref ref) {
    return githubHttpClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(http.Client value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<http.Client>(value),
    );
  }
}

String _$githubHttpClientHash() => r'e08a28b02a29fa0955ac743193adbacc950e2264';

/// Controller of the GitHub hub: the token, the repositories and the profile.

@ProviderFor(GithubController)
final githubControllerProvider = GithubControllerProvider._();

/// Controller of the GitHub hub: the token, the repositories and the profile.
final class GithubControllerProvider
    extends $NotifierProvider<GithubController, GithubState> {
  /// Controller of the GitHub hub: the token, the repositories and the profile.
  GithubControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'githubControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$githubControllerHash();

  @$internal
  @override
  GithubController create() => GithubController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GithubState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GithubState>(value),
    );
  }
}

String _$githubControllerHash() => r'7dd95905ad0e6ae95c77c9d9157256543d882df0';

/// Controller of the GitHub hub: the token, the repositories and the profile.

abstract class _$GithubController extends $Notifier<GithubState> {
  GithubState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<GithubState, GithubState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<GithubState, GithubState>,
              GithubState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
