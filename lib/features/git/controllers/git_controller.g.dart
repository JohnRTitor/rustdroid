// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'git_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Controller managing full `git2` repository workflows.

@ProviderFor(GitController)
final gitControllerProvider = GitControllerProvider._();

/// Controller managing full `git2` repository workflows.
final class GitControllerProvider
    extends $NotifierProvider<GitController, GitState> {
  /// Controller managing full `git2` repository workflows.
  GitControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'gitControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$gitControllerHash();

  @$internal
  @override
  GitController create() => GitController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GitState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GitState>(value),
    );
  }
}

String _$gitControllerHash() => r'2efb5dda47012542f37f183d2c56435866d1042e';

/// Controller managing full `git2` repository workflows.

abstract class _$GitController extends $Notifier<GitState> {
  GitState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<GitState, GitState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<GitState, GitState>,
              GitState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
