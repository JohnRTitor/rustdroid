// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'router.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The router of the app.
///
/// Top-level destinations live inside the 4-tab [AppShell] (`Home`, `Projects`,
/// `Hub`, `Settings`). Focused workspaces (`Editor`, `Terminal`, `REST Tester`,
/// `Toolchain Manager`, `File Viewer`) push onto [_rootNavigatorKey] above the
/// shell so coding always has full screen height.

@ProviderFor(router)
final routerProvider = RouterProvider._();

/// The router of the app.
///
/// Top-level destinations live inside the 4-tab [AppShell] (`Home`, `Projects`,
/// `Hub`, `Settings`). Focused workspaces (`Editor`, `Terminal`, `REST Tester`,
/// `Toolchain Manager`, `File Viewer`) push onto [_rootNavigatorKey] above the
/// shell so coding always has full screen height.

final class RouterProvider
    extends $FunctionalProvider<GoRouter, GoRouter, GoRouter>
    with $Provider<GoRouter> {
  /// The router of the app.
  ///
  /// Top-level destinations live inside the 4-tab [AppShell] (`Home`, `Projects`,
  /// `Hub`, `Settings`). Focused workspaces (`Editor`, `Terminal`, `REST Tester`,
  /// `Toolchain Manager`, `File Viewer`) push onto [_rootNavigatorKey] above the
  /// shell so coding always has full screen height.
  RouterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'routerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$routerHash();

  @$internal
  @override
  $ProviderElement<GoRouter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GoRouter create(Ref ref) {
    return router(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GoRouter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GoRouter>(value),
    );
  }
}

String _$routerHash() => r'e94bbfb36931e9b01be063acf79658699652471b';
