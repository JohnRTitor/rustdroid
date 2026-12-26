// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'terminal_workspace_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Keep-alive controller owning all open terminal tabs and the VS Code-style
/// bottom drawer state.
///
/// Leaving [TerminalPage] or collapsing the drawer never kills or disposes a
/// tab's [TerminalController]; only [closeAndKillTab] / [killAllTabs] stops
/// the underlying PTY session.

@ProviderFor(TerminalWorkspaceController)
final terminalWorkspaceControllerProvider =
    TerminalWorkspaceControllerProvider._();

/// Keep-alive controller owning all open terminal tabs and the VS Code-style
/// bottom drawer state.
///
/// Leaving [TerminalPage] or collapsing the drawer never kills or disposes a
/// tab's [TerminalController]; only [closeAndKillTab] / [killAllTabs] stops
/// the underlying PTY session.
final class TerminalWorkspaceControllerProvider
    extends
        $NotifierProvider<TerminalWorkspaceController, TerminalWorkspaceState> {
  /// Keep-alive controller owning all open terminal tabs and the VS Code-style
  /// bottom drawer state.
  ///
  /// Leaving [TerminalPage] or collapsing the drawer never kills or disposes a
  /// tab's [TerminalController]; only [closeAndKillTab] / [killAllTabs] stops
  /// the underlying PTY session.
  TerminalWorkspaceControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'terminalWorkspaceControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$terminalWorkspaceControllerHash();

  @$internal
  @override
  TerminalWorkspaceController create() => TerminalWorkspaceController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TerminalWorkspaceState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TerminalWorkspaceState>(value),
    );
  }
}

String _$terminalWorkspaceControllerHash() =>
    r'93ce4c23396e5d9e6a14f93b69b75fb7a5491133';

/// Keep-alive controller owning all open terminal tabs and the VS Code-style
/// bottom drawer state.
///
/// Leaving [TerminalPage] or collapsing the drawer never kills or disposes a
/// tab's [TerminalController]; only [closeAndKillTab] / [killAllTabs] stops
/// the underlying PTY session.

abstract class _$TerminalWorkspaceController
    extends $Notifier<TerminalWorkspaceState> {
  TerminalWorkspaceState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<TerminalWorkspaceState, TerminalWorkspaceState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TerminalWorkspaceState, TerminalWorkspaceState>,
              TerminalWorkspaceState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
