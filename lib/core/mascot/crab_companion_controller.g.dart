// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'crab_companion_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// App-wide controller driving RustDroid's crab companion state machine.
///
/// Updates from real Rust Cargo [BuildEvent] phase emissions, user actions
/// (save feedback, `:crab` dance, `:captain` outfit, 7x logo tap), and an
/// optional quiet coffee-break idle state.

@ProviderFor(CrabCompanionController)
final crabCompanionControllerProvider = CrabCompanionControllerProvider._();

/// App-wide controller driving RustDroid's crab companion state machine.
///
/// Updates from real Rust Cargo [BuildEvent] phase emissions, user actions
/// (save feedback, `:crab` dance, `:captain` outfit, 7x logo tap), and an
/// optional quiet coffee-break idle state.
final class CrabCompanionControllerProvider
    extends $NotifierProvider<CrabCompanionController, CrabSnapshot> {
  /// App-wide controller driving RustDroid's crab companion state machine.
  ///
  /// Updates from real Rust Cargo [BuildEvent] phase emissions, user actions
  /// (save feedback, `:crab` dance, `:captain` outfit, 7x logo tap), and an
  /// optional quiet coffee-break idle state.
  CrabCompanionControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'crabCompanionControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$crabCompanionControllerHash();

  @$internal
  @override
  CrabCompanionController create() => CrabCompanionController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CrabSnapshot value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CrabSnapshot>(value),
    );
  }
}

String _$crabCompanionControllerHash() =>
    r'44f4532703a75521858f66f2002ba0f9e532af22';

/// App-wide controller driving RustDroid's crab companion state machine.
///
/// Updates from real Rust Cargo [BuildEvent] phase emissions, user actions
/// (save feedback, `:crab` dance, `:captain` outfit, 7x logo tap), and an
/// optional quiet coffee-break idle state.

abstract class _$CrabCompanionController extends $Notifier<CrabSnapshot> {
  CrabSnapshot build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CrabSnapshot, CrabSnapshot>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CrabSnapshot, CrabSnapshot>,
              CrabSnapshot,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
