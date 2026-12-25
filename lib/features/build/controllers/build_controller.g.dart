// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'build_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Controller managing Cargo compilation runs, compiler diagnostics, and
/// toolchain status.

@ProviderFor(BuildController)
final buildControllerProvider = BuildControllerProvider._();

/// Controller managing Cargo compilation runs, compiler diagnostics, and
/// toolchain status.
final class BuildControllerProvider
    extends $NotifierProvider<BuildController, BuildState> {
  /// Controller managing Cargo compilation runs, compiler diagnostics, and
  /// toolchain status.
  BuildControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'buildControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$buildControllerHash();

  @$internal
  @override
  BuildController create() => BuildController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(BuildState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<BuildState>(value),
    );
  }
}

String _$buildControllerHash() => r'd664d249cc811820ea76b5323ab9ec9e53f32b61';

/// Controller managing Cargo compilation runs, compiler diagnostics, and
/// toolchain status.

abstract class _$BuildController extends $Notifier<BuildState> {
  BuildState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<BuildState, BuildState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<BuildState, BuildState>,
              BuildState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
