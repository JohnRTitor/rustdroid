// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'terminal_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
/// the I/O streaming and the virtual extra keys.
///
/// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
/// page watches its own instance, so the tabs have independent sessions and an
/// inactive tab keeps its session running while another tab is shown. The
/// provider is kept alive for the same reason; the page disposes the instance
/// of a tab explicitly when the tab is closed.
///
/// The home directory, the Git identity and the SSH secrets are not part of
/// the family key: they are not observable, they are only read when a session
/// is spawned and they are loaded asynchronously after the tab was created.
/// [configure] stores them right before [startSession] runs. The environment
/// of the run configuration, in contrast, is fixed for the lifetime of a tab
/// and is part of [TerminalArgs].

@ProviderFor(TerminalController)
final terminalControllerProvider = TerminalControllerFamily._();

/// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
/// the I/O streaming and the virtual extra keys.
///
/// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
/// page watches its own instance, so the tabs have independent sessions and an
/// inactive tab keeps its session running while another tab is shown. The
/// provider is kept alive for the same reason; the page disposes the instance
/// of a tab explicitly when the tab is closed.
///
/// The home directory, the Git identity and the SSH secrets are not part of
/// the family key: they are not observable, they are only read when a session
/// is spawned and they are loaded asynchronously after the tab was created.
/// [configure] stores them right before [startSession] runs. The environment
/// of the run configuration, in contrast, is fixed for the lifetime of a tab
/// and is part of [TerminalArgs].
final class TerminalControllerProvider
    extends $NotifierProvider<TerminalController, TerminalState> {
  /// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
  /// the I/O streaming and the virtual extra keys.
  ///
  /// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
  /// page watches its own instance, so the tabs have independent sessions and an
  /// inactive tab keeps its session running while another tab is shown. The
  /// provider is kept alive for the same reason; the page disposes the instance
  /// of a tab explicitly when the tab is closed.
  ///
  /// The home directory, the Git identity and the SSH secrets are not part of
  /// the family key: they are not observable, they are only read when a session
  /// is spawned and they are loaded asynchronously after the tab was created.
  /// [configure] stores them right before [startSession] runs. The environment
  /// of the run configuration, in contrast, is fixed for the lifetime of a tab
  /// and is part of [TerminalArgs].
  TerminalControllerProvider._({
    required TerminalControllerFamily super.from,
    required TerminalArgs super.argument,
  }) : super(
         retry: null,
         name: r'terminalControllerProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$terminalControllerHash();

  @override
  String toString() {
    return r'terminalControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  TerminalController create() => TerminalController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TerminalState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TerminalState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TerminalControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$terminalControllerHash() =>
    r'56930f064c7233e50d719cdfa6a983c8a72bd651';

/// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
/// the I/O streaming and the virtual extra keys.
///
/// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
/// page watches its own instance, so the tabs have independent sessions and an
/// inactive tab keeps its session running while another tab is shown. The
/// provider is kept alive for the same reason; the page disposes the instance
/// of a tab explicitly when the tab is closed.
///
/// The home directory, the Git identity and the SSH secrets are not part of
/// the family key: they are not observable, they are only read when a session
/// is spawned and they are loaded asynchronously after the tab was created.
/// [configure] stores them right before [startSession] runs. The environment
/// of the run configuration, in contrast, is fixed for the lifetime of a tab
/// and is part of [TerminalArgs].

final class TerminalControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          TerminalController,
          TerminalState,
          TerminalState,
          TerminalState,
          TerminalArgs
        > {
  TerminalControllerFamily._()
    : super(
        retry: null,
        name: r'terminalControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
  /// the I/O streaming and the virtual extra keys.
  ///
  /// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
  /// page watches its own instance, so the tabs have independent sessions and an
  /// inactive tab keeps its session running while another tab is shown. The
  /// provider is kept alive for the same reason; the page disposes the instance
  /// of a tab explicitly when the tab is closed.
  ///
  /// The home directory, the Git identity and the SSH secrets are not part of
  /// the family key: they are not observable, they are only read when a session
  /// is spawned and they are loaded asynchronously after the tab was created.
  /// [configure] stores them right before [startSession] runs. The environment
  /// of the run configuration, in contrast, is fixed for the lifetime of a tab
  /// and is part of [TerminalArgs].

  TerminalControllerProvider call(TerminalArgs args) =>
      TerminalControllerProvider._(argument: args, from: this);

  @override
  String toString() => r'terminalControllerProvider';
}

/// Controller of one terminal tab, local PTY or SSH: the session lifecycle,
/// the I/O streaming and the virtual extra keys.
///
/// The provider is a family keyed by [TerminalArgs]: every tab of a terminal
/// page watches its own instance, so the tabs have independent sessions and an
/// inactive tab keeps its session running while another tab is shown. The
/// provider is kept alive for the same reason; the page disposes the instance
/// of a tab explicitly when the tab is closed.
///
/// The home directory, the Git identity and the SSH secrets are not part of
/// the family key: they are not observable, they are only read when a session
/// is spawned and they are loaded asynchronously after the tab was created.
/// [configure] stores them right before [startSession] runs. The environment
/// of the run configuration, in contrast, is fixed for the lifetime of a tab
/// and is part of [TerminalArgs].

abstract class _$TerminalController extends $Notifier<TerminalState> {
  late final _$args = ref.$arg as TerminalArgs;
  TerminalArgs get args => _$args;

  TerminalState build(TerminalArgs args);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TerminalState, TerminalState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TerminalState, TerminalState>,
              TerminalState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
