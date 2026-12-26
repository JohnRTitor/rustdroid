import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/projects/pages/projects_list_page.dart';
import 'package:rustdroid/src/rust/api/project.dart';

class _ControlledProjectsController extends ProjectsController {
  _ControlledProjectsController(this._projects);

  final List<ProjectInfo> _projects;
  int loadCalls = 0;
  ProjectInfo? lastPinned;
  ProjectInfo? lastArchived;

  @override
  Future<void> loadProjects() async {
    loadCalls++;
    state = state.copyWith(isLoading: false, projects: _projects);
  }

  @override
  Future<void> togglePin(ProjectInfo project) async {
    lastPinned = project;
  }

  @override
  Future<void> toggleArchive(ProjectInfo project) async {
    lastArchived = project;
  }
}

ProjectInfo _project(String name) => ProjectInfo(
  id: 'id-$name',
  path: '/tmp/projects/$name',
  metadata: ProjectMetadata(
    name: name,
    language: 'rust',
    projectType: ProjectType.binary,
    edition: RustEdition.e2024,
    createdAt: DateTime.utc(2026, 10, 1).toIso8601String(),
    lastEditedAt: DateTime.utc(2026, 10, 2).toIso8601String(),
  ),
);

void main() {
  group('ProjectsListPage extras', () {
    testWidgets('shows empty state when no projects exist', (tester) async {
      final ctrl = _ControlledProjectsController(const []);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [projectsControllerProvider.overrideWith(() => ctrl)],
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const ProjectsListPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No projects found'), findsOneWidget);
      expect(find.byType(RefreshIndicator), findsOneWidget);
    });

    testWidgets(
      'project menu offers Pin, Archive, Export ZIP, Delete and invokes Pin',
      (tester) async {
        final sample = _project('demo_app');
        final ctrl = _ControlledProjectsController([sample]);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [projectsControllerProvider.overrideWith(() => ctrl)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const ProjectsListPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('demo_app'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.more_vert_rounded));
        await tester.pumpAndSettle();

        expect(find.text('Pin'), findsOneWidget);
        expect(find.text('Archive'), findsOneWidget);
        expect(find.text('Export ZIP'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);

        await tester.tap(find.text('Pin'));
        await tester.pumpAndSettle();
        expect(ctrl.lastPinned?.metadata.name, 'demo_app');
      },
    );
  });
}
