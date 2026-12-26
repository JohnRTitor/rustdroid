// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'editor_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Injectable loader used by [EditorController.restoreWorkspace].

@ProviderFor(workspaceLoadFn)
final workspaceLoadFnProvider = WorkspaceLoadFnProvider._();

/// Injectable loader used by [EditorController.restoreWorkspace].

final class WorkspaceLoadFnProvider
    extends
        $FunctionalProvider<WorkspaceLoadFn, WorkspaceLoadFn, WorkspaceLoadFn>
    with $Provider<WorkspaceLoadFn> {
  /// Injectable loader used by [EditorController.restoreWorkspace].
  WorkspaceLoadFnProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workspaceLoadFnProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workspaceLoadFnHash();

  @$internal
  @override
  $ProviderElement<WorkspaceLoadFn> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WorkspaceLoadFn create(Ref ref) {
    return workspaceLoadFn(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorkspaceLoadFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorkspaceLoadFn>(value),
    );
  }
}

String _$workspaceLoadFnHash() => r'1d725378032455f27b23718c6eef88556b8b576b';

/// Injectable saver used by [EditorController.saveWorkspace].

@ProviderFor(workspaceSaveFn)
final workspaceSaveFnProvider = WorkspaceSaveFnProvider._();

/// Injectable saver used by [EditorController.saveWorkspace].

final class WorkspaceSaveFnProvider
    extends
        $FunctionalProvider<WorkspaceSaveFn, WorkspaceSaveFn, WorkspaceSaveFn>
    with $Provider<WorkspaceSaveFn> {
  /// Injectable saver used by [EditorController.saveWorkspace].
  WorkspaceSaveFnProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workspaceSaveFnProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workspaceSaveFnHash();

  @$internal
  @override
  $ProviderElement<WorkspaceSaveFn> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WorkspaceSaveFn create(Ref ref) {
    return workspaceSaveFn(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorkspaceSaveFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorkspaceSaveFn>(value),
    );
  }
}

String _$workspaceSaveFnHash() => r'f951bcc21d10bbaf8d843576fbc8ed3980a71c3e';

/// Injectable clearer used by [EditorController.resetWorkspace].

@ProviderFor(workspaceClearFn)
final workspaceClearFnProvider = WorkspaceClearFnProvider._();

/// Injectable clearer used by [EditorController.resetWorkspace].

final class WorkspaceClearFnProvider
    extends
        $FunctionalProvider<
          WorkspaceClearFn,
          WorkspaceClearFn,
          WorkspaceClearFn
        >
    with $Provider<WorkspaceClearFn> {
  /// Injectable clearer used by [EditorController.resetWorkspace].
  WorkspaceClearFnProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workspaceClearFnProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workspaceClearFnHash();

  @$internal
  @override
  $ProviderElement<WorkspaceClearFn> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  WorkspaceClearFn create(Ref ref) {
    return workspaceClearFn(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(WorkspaceClearFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<WorkspaceClearFn>(value),
    );
  }
}

String _$workspaceClearFnHash() => r'3d3a07f85626ba507116af1474e5d853f49752c0';

/// Injectable master clearer used by Storage & Advanced settings.

@ProviderFor(clearAllWorkspacesFn)
final clearAllWorkspacesFnProvider = ClearAllWorkspacesFnProvider._();

/// Injectable master clearer used by Storage & Advanced settings.

final class ClearAllWorkspacesFnProvider
    extends
        $FunctionalProvider<
          ClearAllWorkspacesFn,
          ClearAllWorkspacesFn,
          ClearAllWorkspacesFn
        >
    with $Provider<ClearAllWorkspacesFn> {
  /// Injectable master clearer used by Storage & Advanced settings.
  ClearAllWorkspacesFnProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'clearAllWorkspacesFnProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$clearAllWorkspacesFnHash();

  @$internal
  @override
  $ProviderElement<ClearAllWorkspacesFn> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ClearAllWorkspacesFn create(Ref ref) {
    return clearAllWorkspacesFn(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ClearAllWorkspacesFn value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ClearAllWorkspacesFn>(value),
    );
  }
}

String _$clearAllWorkspacesFnHash() =>
    r'c5541cae7741bd4a59d9e960761f656f38ed7c49';

/// Monotonic counter bumped whenever all persisted workspace state is cleared.
///
/// Live keep-alive [EditorController] instances listen to this counter to
/// cancel pending save timers and avoid immediately re-writing cleared state
/// on dispose without silently discarding unsaved edits in open buffers.

@ProviderFor(WorkspaceResetEpoch)
final workspaceResetEpochProvider = WorkspaceResetEpochProvider._();

/// Monotonic counter bumped whenever all persisted workspace state is cleared.
///
/// Live keep-alive [EditorController] instances listen to this counter to
/// cancel pending save timers and avoid immediately re-writing cleared state
/// on dispose without silently discarding unsaved edits in open buffers.
final class WorkspaceResetEpochProvider
    extends $NotifierProvider<WorkspaceResetEpoch, int> {
  /// Monotonic counter bumped whenever all persisted workspace state is cleared.
  ///
  /// Live keep-alive [EditorController] instances listen to this counter to
  /// cancel pending save timers and avoid immediately re-writing cleared state
  /// on dispose without silently discarding unsaved edits in open buffers.
  WorkspaceResetEpochProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'workspaceResetEpochProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$workspaceResetEpochHash();

  @$internal
  @override
  WorkspaceResetEpoch create() => WorkspaceResetEpoch();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$workspaceResetEpochHash() =>
    r'9fb29da3b58b12cb3296ac9e58a80762ca0f258a';

/// Monotonic counter bumped whenever all persisted workspace state is cleared.
///
/// Live keep-alive [EditorController] instances listen to this counter to
/// cancel pending save timers and avoid immediately re-writing cleared state
/// on dispose without silently discarding unsaved edits in open buffers.

abstract class _$WorkspaceResetEpoch extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

/// State and logic controller for the RustDroid CodeForge Code Editor
/// subsystem.
///
/// The provider is a family keyed by the project root: every opened project
/// has its own editor session (tabs, cursor, diagnostics). It is kept alive
/// across the editor pages of a project, so reopening the editor restores the
/// in-memory session; the workspace file persists it across app runs.
///
/// The language server is not started by [build]: starting it touches the
/// state, and the state must not be modified while a widget builds. The
/// editor page starts it from a post frame callback ([initLsp]).

@ProviderFor(EditorController)
final editorControllerProvider = EditorControllerFamily._();

/// State and logic controller for the RustDroid CodeForge Code Editor
/// subsystem.
///
/// The provider is a family keyed by the project root: every opened project
/// has its own editor session (tabs, cursor, diagnostics). It is kept alive
/// across the editor pages of a project, so reopening the editor restores the
/// in-memory session; the workspace file persists it across app runs.
///
/// The language server is not started by [build]: starting it touches the
/// state, and the state must not be modified while a widget builds. The
/// editor page starts it from a post frame callback ([initLsp]).
final class EditorControllerProvider
    extends $NotifierProvider<EditorController, EditorState> {
  /// State and logic controller for the RustDroid CodeForge Code Editor
  /// subsystem.
  ///
  /// The provider is a family keyed by the project root: every opened project
  /// has its own editor session (tabs, cursor, diagnostics). It is kept alive
  /// across the editor pages of a project, so reopening the editor restores the
  /// in-memory session; the workspace file persists it across app runs.
  ///
  /// The language server is not started by [build]: starting it touches the
  /// state, and the state must not be modified while a widget builds. The
  /// editor page starts it from a post frame callback ([initLsp]).
  EditorControllerProvider._({
    required EditorControllerFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'editorControllerProvider',
         isAutoDispose: false,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$editorControllerHash();

  @override
  String toString() {
    return r'editorControllerProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  EditorController create() => EditorController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EditorState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EditorState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EditorControllerProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$editorControllerHash() => r'17ccc93a9e76bf696a0a889a7d2b274d1b4b073d';

/// State and logic controller for the RustDroid CodeForge Code Editor
/// subsystem.
///
/// The provider is a family keyed by the project root: every opened project
/// has its own editor session (tabs, cursor, diagnostics). It is kept alive
/// across the editor pages of a project, so reopening the editor restores the
/// in-memory session; the workspace file persists it across app runs.
///
/// The language server is not started by [build]: starting it touches the
/// state, and the state must not be modified while a widget builds. The
/// editor page starts it from a post frame callback ([initLsp]).

final class EditorControllerFamily extends $Family
    with
        $ClassFamilyOverride<
          EditorController,
          EditorState,
          EditorState,
          EditorState,
          String
        > {
  EditorControllerFamily._()
    : super(
        retry: null,
        name: r'editorControllerProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: false,
      );

  /// State and logic controller for the RustDroid CodeForge Code Editor
  /// subsystem.
  ///
  /// The provider is a family keyed by the project root: every opened project
  /// has its own editor session (tabs, cursor, diagnostics). It is kept alive
  /// across the editor pages of a project, so reopening the editor restores the
  /// in-memory session; the workspace file persists it across app runs.
  ///
  /// The language server is not started by [build]: starting it touches the
  /// state, and the state must not be modified while a widget builds. The
  /// editor page starts it from a post frame callback ([initLsp]).

  EditorControllerProvider call(String projectRoot) =>
      EditorControllerProvider._(argument: projectRoot, from: this);

  @override
  String toString() => r'editorControllerProvider';
}

/// State and logic controller for the RustDroid CodeForge Code Editor
/// subsystem.
///
/// The provider is a family keyed by the project root: every opened project
/// has its own editor session (tabs, cursor, diagnostics). It is kept alive
/// across the editor pages of a project, so reopening the editor restores the
/// in-memory session; the workspace file persists it across app runs.
///
/// The language server is not started by [build]: starting it touches the
/// state, and the state must not be modified while a widget builds. The
/// editor page starts it from a post frame callback ([initLsp]).

abstract class _$EditorController extends $Notifier<EditorState> {
  late final _$args = ref.$arg as String;
  String get projectRoot => _$args;

  EditorState build(String projectRoot);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<EditorState, EditorState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<EditorState, EditorState>,
              EditorState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
