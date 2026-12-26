import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/platform/host_apis.g.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import '../../helpers/toast_test_helper.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/projects/dialogs/new_project_dialog.dart';
import 'package:rustdroid/features/projects/dialogs/import_project_dialog.dart';
import 'package:rustdroid/features/projects/pages/projects_list_page.dart';
import 'package:rustdroid/features/projects/services/saf_picker.dart';
import 'package:rustdroid/src/rust/api/project.dart';

/// The channel Pigeon generates for [method] of the import API.
String importChannelName(String method) =>
    'dev.flutter.pigeon.rustdroid.ImportApi.$method';

/// Installs a mock handler for every method of the import API.
///
/// [handler] receives the method name and returns the Pigeon reply list of
/// the method (`<result>` or `<code, message, details>`). A `null` reply
/// emulates a platform without an implementation.
void mockImportApi(Future<Object?> Function(String method) handler) {
  for (final method in <String>[
    'pickFolder',
    'pickZip',
    'discardStaging',
    'takeSharedFiles',
  ]) {
    final channel = BasicMessageChannel<Object?>(
      importChannelName(method),
      ImportApi.pigeonChannelCodec,
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(channel, (Object? message) {
          return handler(method);
        });
  }
}

/// A projects controller with a fixed list, so the widgets can be pumped
/// without the Rust core.
class MockProjectsController extends ProjectsController {
  MockProjectsController(this.mockList);

  final List<ProjectInfo> mockList;

  @override
  ProjectsState build() => ProjectsState(projects: mockList);

  @override
  Future<void> loadProjects() async {
    // No-op for mock
  }
}

void main() {
  group('ProjectsState Filter & Search Tests', () {
    late ProjectsState state;

    setUp(() {
      state = ProjectsState(
        projects: [
          const ProjectInfo(
            id: '1',
            path: '/path/alpha',
            metadata: ProjectMetadata(
              name: 'alpha_crate',
              language: 'Rust',
              projectType: ProjectType.binary,
              edition: RustEdition.e2021,
              createdAt: '2026-10-14T00:00:00Z',
              lastEditedAt: '2026-10-14T01:00:00Z',
              pin: 1,
            ),
            targetBinary: 'alpha_crate',
          ),
          const ProjectInfo(
            id: '2',
            path: '/path/beta',
            metadata: ProjectMetadata(
              name: 'beta_lib',
              language: 'Rust',
              projectType: ProjectType.library_,
              edition: RustEdition.e2024,
              createdAt: '2026-10-14T00:00:00Z',
              lastEditedAt: '2026-10-14T00:30:00Z',
            ),
          ),
          const ProjectInfo(
            id: '3',
            path: '/path/old',
            metadata: ProjectMetadata(
              name: 'old_archive',
              language: 'Rust',
              projectType: ProjectType.binary,
              edition: RustEdition.e2018,
              createdAt: '2026-10-01T00:00:00Z',
              lastEditedAt: '2026-10-01T00:00:00Z',
              archivedAt: '2026-10-02T00:00:00Z',
            ),
            targetBinary: 'old_archive',
          ),
        ],
      );
    });

    test('Filter All excludes archived projects', () {
      state = state.copyWith(filter: ProjectFilter.all);
      expect(state.filteredProjects.length, 2);
      expect(
        state.filteredProjects.map((p) => p.metadata.name),
        containsAll(['alpha_crate', 'beta_lib']),
      );
    });

    test('Filter Pinned returns only pinned non-archived projects', () {
      state = state.copyWith(filter: ProjectFilter.pinned);
      expect(state.filteredProjects.length, 1);
      expect(state.filteredProjects.first.metadata.name, 'alpha_crate');
    });

    test('Filter Archived returns archived projects', () {
      state = state.copyWith(filter: ProjectFilter.archived);
      expect(state.filteredProjects.length, 1);
      expect(state.filteredProjects.first.metadata.name, 'old_archive');
    });

    test('Search query matches project by name', () {
      state = state.copyWith(filter: ProjectFilter.all, searchQuery: 'beta');
      expect(state.filteredProjects.length, 1);
      expect(state.filteredProjects.first.metadata.name, 'beta_lib');
    });
  });

  group('Projects UI Widget Tests', () {
    testWidgets('ProjectsListPage renders filter chips and project cards', (
      tester,
    ) async {
      final controller = MockProjectsController([
        const ProjectInfo(
          id: '1',
          path: '/projects/test_engine',
          metadata: ProjectMetadata(
            name: 'test_engine',
            language: 'Rust',
            projectType: ProjectType.binary,
            edition: RustEdition.e2021,
            createdAt: '2026-10-14T00:00:00Z',
            lastEditedAt: '2026-10-14T01:00:00Z',
          ),
          targetBinary: 'test_engine',
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectsControllerProvider.overrideWith(() => controller),
          ],
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: ProjectsListPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('test_engine'), findsOneWidget);
      expect(find.textContaining('Rust 2021'), findsOneWidget);
      expect(find.byType(FilterChip), findsNWidgets(3));
    });

    testWidgets('NewProjectDialog validates input', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: Scaffold(body: NewProjectDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New Rust Project'), findsOneWidget);
      expect(find.text('Create Project'), findsOneWidget);
      expect(find.text('Author (Optional)'), findsNothing);

      // Attempt to submit empty form
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      expect(find.text('Project name is required'), findsOneWidget);
    });

    testWidgets(
      'NewProjectDialog fits mobile width with all editions and project types visible',
      (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () => NewProjectDialog.show(context),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Rust 2024 (Default)'), findsOneWidget);
        expect(find.text('2024'), findsOneWidget);
        expect(find.text('2021'), findsOneWidget);
        expect(find.text('2018'), findsOneWidget);
        expect(find.text('2015'), findsOneWidget);
        expect(find.text('Standard Hello World'), findsOneWidget);
        expect(find.text('Browse Templates…'), findsOneWidget);
        expect(find.text('Author (Optional)'), findsNothing);

        await tester.tap(find.text('2021'));
        await tester.pumpAndSettle();
        expect(find.text('Rust 2021'), findsOneWidget);

        await tester.tap(find.text('Workspace'));
        await tester.pumpAndSettle();
        expect(find.text('Workspace'), findsWidgets);
      },
    );

    testWidgets('ImportProjectDialog renders folder and zip options', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: Scaffold(body: ImportProjectDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('IMPORT RUST PROJECT'), findsOneWidget);
      expect(find.text('Import Folder'), findsOneWidget);
      expect(find.text('Import from ZIP'), findsOneWidget);
    });
  });

  group('ImportProjectDialog SAF Tests', () {
    const pickedFolder =
        '/data/user/0/dev.masum.rustdroid/files/imports/1758000000000/my_crate';
    const pickedZip =
        '/data/user/0/dev.masum.rustdroid/cache/imports/1758000000000.zip';

    Future<void> pumpImportDialog(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: Scaffold(body: ImportProjectDialog()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'ImportProjectDialog offers the SAF pickers instead of path fields',
      (tester) async {
        await pumpImportDialog(tester);

        // The folder mode offers the folder picker.
        await tester.tap(find.text('Import Folder'));
        await tester.pumpAndSettle();

        expect(find.text('Choose Folder…'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('Folder Path'), findsNothing);

        // The ZIP mode offers the archive picker.
        await tester.tap(find.text('Back'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import from ZIP'));
        await tester.pumpAndSettle();

        expect(find.text('Choose ZIP…'), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.text('ZIP File Path'), findsNothing);
      },
    );

    testWidgets('ImportProjectDialog picks a folder with the SAF channel', (
      tester,
    ) async {
      final calls = <String>[];
      mockImportApi((method) async {
        calls.add(method);
        return <Object?>[pickedFolder];
      });

      await pumpImportDialog(tester);
      await tester.tap(find.text('Import Folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose Folder…'));
      await tester.pumpAndSettle();

      expect(calls, ['pickFolder']);
      expect(find.text(pickedFolder), findsOneWidget);
      expect(find.text('No folder selected yet'), findsNothing);

      // The import can only start once a folder was picked.
      final importButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Import'),
      );
      expect(importButton.onPressed, isNotNull);
    });

    testWidgets(
      'ImportProjectDialog picks a ZIP archive with the SAF channel',
      (tester) async {
        final calls = <String>[];
        mockImportApi((method) async {
          calls.add(method);
          return <Object?>[pickedZip];
        });

        await pumpImportDialog(tester);
        await tester.tap(find.text('Import from ZIP'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose ZIP…'));
        await tester.pumpAndSettle();

        expect(calls, ['pickZip']);
        expect(find.text(pickedZip), findsOneWidget);
        expect(find.text('No ZIP archive selected yet'), findsNothing);
      },
    );

    testWidgets('ImportProjectDialog ignores a cancelled picker', (
      tester,
    ) async {
      mockImportApi((method) async => <Object?>[null]);

      await pumpImportDialog(tester);
      await tester.tap(find.text('Import Folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose Folder…'));
      await tester.pumpAndSettle();

      // Nothing was picked, so the dialog stays as it was and stays quiet.
      expect(find.text('No folder selected yet'), findsOneWidget);
      expect(
        find.textContaining('The system file picker is not available'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      // Without a folder there is nothing to import yet.
      final importButton = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Import'),
      );
      expect(importButton.onPressed, isNull);
    });

    testWidgets('ImportProjectDialog reports a missing platform picker', (
      tester,
    ) async {
      // Without a handler the Pigeon channel reports a connection error.
      mockImportApi((method) async => null);

      await pumpImportDialog(tester);
      await tester.tap(find.text('Import Folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose Folder…'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The system file picker is not available'),
        findsOneWidget,
      );
      expect(find.text('No folder selected yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      resetToasts();
    });
  });

  group('SafPicker Tests', () {
    testWidgets('SafPicker answers null when the picker is dismissed', (
      tester,
    ) async {
      mockImportApi((method) async => <Object?>[null]);

      const picker = SafPicker();
      expect(await picker.pickFolder(), isNull);
      expect(await picker.pickZip(), isNull);
    });

    testWidgets('SafPicker reports a missing plugin with a readable message', (
      tester,
    ) async {
      // Without a handler the Pigeon channel reports a connection error.
      mockImportApi((method) async => null);

      const picker = SafPicker();
      await expectLater(
        picker.pickFolder(),
        throwsA(
          isA<SafPickerException>().having(
            (error) => error.message,
            'message',
            contains('file picker'),
          ),
        ),
      );
    });

    testWidgets('SafPicker reports the message of a platform error', (
      tester,
    ) async {
      mockImportApi(
        (method) async => <Object?>[
          'copy_failed',
          'The selected folder cannot be read.',
          null,
        ],
      );

      const picker = SafPicker();
      await expectLater(
        picker.pickZip(),
        throwsA(
          isA<SafPickerException>().having(
            (error) => error.message,
            'message',
            'The selected folder cannot be read.',
          ),
        ),
      );
    });

    testWidgets('SafPicker takes the shared files from the platform', (
      tester,
    ) async {
      mockImportApi((method) async {
        expect(method, 'takeSharedFiles');
        return <Object?>[
          <String>[
            '/cache/imports/shared-1/main.rs',
            '/cache/imports/shared-1/lib.rs',
          ],
        ];
      });

      const picker = SafPicker();
      expect(await picker.takeSharedFiles(), <String>[
        '/cache/imports/shared-1/main.rs',
        '/cache/imports/shared-1/lib.rs',
      ]);
    });

    testWidgets('SafPicker answers an empty list without a platform', (
      tester,
    ) async {
      // Without a handler the Pigeon channel reports a connection error.
      mockImportApi((method) async => null);

      const picker = SafPicker();
      expect(await picker.takeSharedFiles(), isEmpty);
    });
  });
}
