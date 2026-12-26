// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'github_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The client the GitHub API is talked to (backed by Rust `reqwest`).
///
/// The tests override it with a fake [AppHttpClient].

@ProviderFor(githubHttpClient)
final githubHttpClientProvider = GithubHttpClientProvider._();

/// The client the GitHub API is talked to (backed by Rust `reqwest`).
///
/// The tests override it with a fake [AppHttpClient].

final class GithubHttpClientProvider
    extends $FunctionalProvider<AppHttpClient, AppHttpClient, AppHttpClient>
    with $Provider<AppHttpClient> {
  /// The client the GitHub API is talked to (backed by Rust `reqwest`).
  ///
  /// The tests override it with a fake [AppHttpClient].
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
  $ProviderElement<AppHttpClient> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  AppHttpClient create(Ref ref) {
    return githubHttpClient(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AppHttpClient value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AppHttpClient>(value),
    );
  }
}

String _$githubHttpClientHash() => r'b795b5b573d7b5023d3ea72404956e5f01e0921f';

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

String _$githubControllerHash() => r'32f782353e0ec6a9c2002181a82600d671882a0f';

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
