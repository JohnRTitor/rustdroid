// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'editor_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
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

String _$editorControllerHash() => r'98019c0b12f7ec73efcc57d96260d4946990804a';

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
