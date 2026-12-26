// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'projects_controller.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Controller of the projects of the user.

@ProviderFor(ProjectsController)
final projectsControllerProvider = ProjectsControllerProvider._();

/// Controller of the projects of the user.
final class ProjectsControllerProvider
    extends $NotifierProvider<ProjectsController, ProjectsState> {
  /// Controller of the projects of the user.
  ProjectsControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'projectsControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$projectsControllerHash();

  @$internal
  @override
  ProjectsController create() => ProjectsController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProjectsState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProjectsState>(value),
    );
  }
}

String _$projectsControllerHash() =>
    r'7e21fb3bcec477a760bc1d87ba6e1a01dcd63583';

/// Controller of the projects of the user.

abstract class _$ProjectsController extends $Notifier<ProjectsState> {
  ProjectsState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ProjectsState, ProjectsState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ProjectsState, ProjectsState>,
              ProjectsState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
