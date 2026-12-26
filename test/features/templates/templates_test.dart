import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/app_http_client.dart';
import 'package:rustdroid/src/rust/http/rest.dart';

import '../../helpers/fake_app_http_client.dart';
import '../../helpers/toast_test_helper.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/projects/dialogs/new_project_dialog.dart';
import 'package:rustdroid/features/templates/controllers/template_hub_controller.dart';
import 'package:rustdroid/features/templates/models/template_catalog.dart';
import 'package:rustdroid/features/templates/pages/template_hub_page.dart';
import 'package:rustdroid/src/rust/frb_generated.dart';
import 'package:rustdroid/src/rust/api/project.dart';

/// The builtin catalog of the native backend.
const List<ProjectTemplateInfo> _builtinTemplates = <ProjectTemplateInfo>[
  ProjectTemplateInfo(
    id: 'cli_binary',
    name: 'CLI Binary (clap)',
    category: 'Console & Core',
    description: 'Command line application with clap argument parsing.',
    author: 'RustDroid',
    tags: <String>['cli', 'clap', 'console', 'binary'],
    projectType: ProjectType.binary,
    files: <String>['Cargo.toml', 'src/main.rs'],
  ),
  ProjectTemplateInfo(
    id: 'library',
    name: 'Library (with tests)',
    category: 'Architecture & OOP',
    description: 'Reusable library crate with a public API and unit tests.',
    author: 'RustDroid',
    tags: <String>['library', 'api', 'tests'],
    projectType: ProjectType.library_,
    files: <String>['Cargo.toml', 'src/lib.rs'],
  ),
  ProjectTemplateInfo(
    id: 'no_std',
    name: 'Embedded (no_std)',
    category: 'Embedded & Systems',
    description: 'Bare metal firmware skeleton without the standard library.',
    author: 'RustDroid',
    tags: <String>['no-std', 'embedded', 'firmware'],
    projectType: ProjectType.binary,
    files: <String>['Cargo.toml', 'src/main.rs', '.cargo/config.toml'],
  ),
];

/// A remote template of the community index.
const Map<String, dynamic> _remoteTemplate = <String, dynamic>{
  'id': 'axum_web',
  'name': 'Web Service (Axum)',
  'category': 'Console & Core',
  'description': 'Asynchronous HTTP service built on Axum.',
  'author': 'rustdroid-community',
  'tags': <String>['web', 'async', 'http'],
  'projectType': 'binary',
  'files': <String>['Cargo.toml', 'src/main.rs'],
};

/// A mock of the native API.
class _MockRustLibApi extends Mock implements RustLibApi {}

/// Creates a native API that serves the template catalog.
///
/// The catalog lists [templates], or fails with [error] when it is given.
RustLibApi _mockApi({
  List<ProjectTemplateInfo> templates = const <ProjectTemplateInfo>[],
  Object? error,
}) {
  final api = _MockRustLibApi();
  throwOnMissingStub(api);
  when(() => api.crateApiProjectListProjectTemplates()).thenAnswer((_) async {
    if (error != null) throw error;
    return templates;
  });
  return api;
}

/// Builds a client that serves the remote template index.
FakeAppHttpClient _indexClient({Object? body, int statusCode = 200}) {
  return FakeAppHttpClient((request) async {
    if (body is Exception) throw body;
    return fakeHttpResponse(
      body as String? ??
          jsonEncode(<String, dynamic>{
            'templates': <Map<String, dynamic>>[_remoteTemplate],
          }),
      statusCode,
    );
  });
}

/// Builds a client that is never asked for the remote template index.
FakeAppHttpClient _quietClient() {
  return FakeAppHttpClient((request) async => fakeHttpResponse('{}', 200));
}

/// A client that answers with a body that does not announce its length.
///
/// The oversized check is enforced by [FakeAppHttpClient] when
/// `rejectOversized: true`, mirroring Rust's `reqwest` streaming cap.
class _ChunkedClient extends FakeAppHttpClient {
  _ChunkedClient(this.chunks) : super((_) async => fakeHttpResponse('', 200));

  /// The chunks the body of the answer consists of.
  final List<List<int>> chunks;

  /// Whether the client was asked for the index.
  bool wasCalled = false;

  @override
  Future<AppHttpResponse> send({
    required HttpMethod method,
    required Uri uri,
    Map<String, String> headers = const <String, String>{},
    String? body,
    bool followRedirects = true,
    Duration? timeout,
    int? maxResponseBytes,
    bool rejectOversized = false,
  }) async {
    wasCalled = true;
    final bytes = chunks.expand((c) => c).toList();
    if (rejectOversized &&
        maxResponseBytes != null &&
        bytes.length > maxResponseBytes) {
      throw AppHttpClientException(
        'Response exceeded maximum size of $maxResponseBytes bytes',
        uri,
      );
    }
    return fakeHttpResponse(utf8.decode(bytes), 200);
  }
}

/// A projects controller that records the calls of the project creation.
class _RecordingProjectsController extends ProjectsController {
  /// The template ids the projects were created from.
  final List<String?> customTemplateIds = <String?>[];

  /// The kinds of project the projects were created with.
  final List<ProjectType> projectTypes = <ProjectType>[];

  @override
  ProjectsState build() => const ProjectsState();

  @override
  Future<ProjectInfo?> createProject({
    required String name,
    required ProjectType projectType,
    required RustEdition edition,
    required bool initializeGit,
    String? author,
    String? customTemplateId,
  }) async {
    customTemplateIds.add(customTemplateId);
    projectTypes.add(projectType);
    return ProjectInfo(
      id: '1',
      path: '/projects/$name',
      metadata: ProjectMetadata(
        name: name,
        language: 'Rust',
        projectType: projectType,
        edition: edition,
        createdAt: '2026-10-22T00:00:00Z',
        lastEditedAt: '2026-10-22T00:00:00Z',
      ),
    );
  }
}

/// Opens the new project dialog of [dialog] in a route.
Future<void> _pumpNewProjectDialog(
  WidgetTester tester,
  NewProjectDialog dialog, {
  ProjectsController? projects,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (projects != null)
          projectsControllerProvider.overrideWith(() => projects),
      ],
      child: MaterialApp(
        theme: AppThemes.buildTheme(AppThemes.githubDark),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => dialog,
                ),
                child: const Text('Open the dialog'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open the dialog'));
  await tester.pumpAndSettle();
}

/// The container of the Template Hub of the running test.
ProviderContainer? _hubContainer;

/// Creates a Template Hub controller of a fresh container.
///
/// The container is disposed after the test and [_pumpHub] pumps the widgets
/// inside it, so the test and the widgets share one controller.
TemplateHubController _hubController({
  AppHttpClient? client,
  String? remoteIndexUrl,
}) {
  final container = ProviderContainer(
    overrides: [
      if (client != null)
        templateHubHttpClientProvider.overrideWith((ref) => client),
      if (remoteIndexUrl != null)
        templateIndexUrlProvider.overrideWith((ref) => remoteIndexUrl),
    ],
  );
  addTearDown(container.dispose);
  _hubContainer = container;
  return container.read(templateHubControllerProvider.notifier);
}

/// Pumps [app] inside the container of the last [_hubController].
Future<void> _pumpHub(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(container: _hubContainer!, child: app),
  );
}

void main() {
  // The native bridge is replaced by a fake, so the tests can observe the
  // catalog of the native backend without the Rust library.
  tearDown(() {
    // The mock bridge can only be installed once, it is removed again after
    // every test.
    RustLib.dispose();
  });

  group('ProjectTemplate Model Tests', () {
    test('converts the native catalog into the templates of the hub', () {
      final templates = ProjectTemplate.fromNative(_builtinTemplates);

      expect(templates, hasLength(3));
      expect(templates.first.id, 'cli_binary');
      expect(templates.first.name, 'CLI Binary (clap)');
      expect(templates.first.category, 'Console & Core');
      expect(templates.first.description, contains('clap'));
      expect(templates.first.author, 'RustDroid');
      expect(templates.first.tags, <String>[
        'cli',
        'clap',
        'console',
        'binary',
      ]);
      expect(templates.first.files, <String>['Cargo.toml', 'src/main.rs']);
      expect(templates.first.projectType, ProjectType.binary);
      expect(templates[1].projectType, ProjectType.library_);
      expect(templates[1].files, <String>['Cargo.toml', 'src/lib.rs']);
      expect(templates.last.id, 'no_std');
    });

    test('copies a template with copyWith', () {
      final template = ProjectTemplate(
        id: 'cli_binary',
        name: 'CLI Binary (clap)',
        category: 'Console & Core',
        description: 'A command line application.',
        author: 'RustDroid',
        tags: <String>['cli'],
        files: <String>['Cargo.toml'],
        projectType: ProjectType.binary,
      );

      final updated = template.copyWith(name: 'CLI Binary', isRemote: true);

      expect(updated.id, 'cli_binary');
      expect(updated.name, 'CLI Binary');
      expect(updated.category, 'Console & Core');
      expect(updated.isRemote, isTrue);
      expect(template.isRemote, isFalse);
    });

    test('keeps the known categories and adds the new ones', () {
      final categories = mergeTemplateCategories(<String>[
        'Console & Core',
        'Algorithms & CP',
      ]);

      expect(categories, containsAll(kTemplateCategories));
      expect(categories, contains('Algorithms & CP'));
      // A category is listed once, even when it is known already.
      expect(
        categories.where((category) => category == 'Console & Core').length,
        1,
      );
    });

    test('reads a template of the remote index', () {
      final template = ProjectTemplate.fromJson(_remoteTemplate);

      expect(template, isNotNull);
      expect(template!.id, 'axum_web');
      expect(template.name, 'Web Service (Axum)');
      expect(template.category, 'Console & Core');
      expect(template.author, 'rustdroid-community');
      expect(template.tags, <String>['web', 'async', 'http']);
      expect(template.files, <String>['Cargo.toml', 'src/main.rs']);
      expect(template.projectType, ProjectType.binary);
      expect(template.isRemote, isTrue);
    });

    test('ignores a malformed entry of the remote index', () {
      expect(ProjectTemplate.fromJson(<String, dynamic>{}), isNull);
      // An entry without a name is named after its id, so it can still update
      // a template the catalog knows.
      final nameless = ProjectTemplate.fromJson(<String, dynamic>{
        'id': 'broken',
      });
      expect(nameless, isNotNull);
      expect(nameless!.name, 'broken');
      expect(nameless.description, isEmpty);
    });

    test('matches the name, the description and the tags', () {
      final template = ProjectTemplate(
        id: 'cli_binary',
        name: 'CLI Binary (clap)',
        category: 'Console & Core',
        description: 'Command line application.',
        author: 'RustDroid',
        tags: <String>['cli', 'clap'],
        files: <String>['Cargo.toml'],
        projectType: ProjectType.binary,
      );

      expect(template.matchesQuery('cli'), isTrue);
      expect(template.matchesQuery('COMMAND'), isTrue);
      expect(template.matchesQuery('clap'), isTrue);
      expect(template.matchesQuery(''), isTrue);
      expect(template.matchesQuery('bevy'), isFalse);
    });

    test('folds the search key of a template once', () {
      final template = ProjectTemplate(
        id: 'cli_binary',
        name: 'CLI Binary (clap)',
        category: 'Console & Core',
        description: 'Command line application.',
        author: 'RustDroid',
        tags: <String>['cli', 'clap'],
        files: <String>['Cargo.toml'],
        projectType: ProjectType.binary,
      );

      // The key holds the name, the description and the tags in lower case.
      expect(template.searchKey, contains('cli binary (clap)'));
      expect(template.searchKey, contains('command line application'));
      expect(template.searchKey, contains('clap'));
      expect(template.searchKey, template.searchKey.toLowerCase());

      // A copy of the template searches with the key of its own text.
      final renamed = template.copyWith(name: 'Command Palette');
      expect(renamed.searchKey, contains('command palette'));
      expect(renamed.searchKey, isNot(contains('cli binary (clap)')));

      // The key of a merged template holds the merged text.
      final merged = template.mergedWith(
        ProjectTemplate.fromJson(<String, dynamic>{
          'id': 'cli_binary',
          'description': 'A command line application.',
        })!,
      );
      expect(merged.searchKey, contains('a command line application'));
    });
  });

  group('TemplateHubController Tests', () {
    test('loads the builtin catalog of the native backend', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(client: _quietClient());

      expect(controller.templates, isEmpty);
      expect(controller.errorMessage, isNull);

      await controller.loadTemplates();

      expect(controller.templates, hasLength(3));
      expect(
        controller.templates.map((template) => template.id),
        containsAll(<String>['cli_binary', 'library', 'no_std']),
      );
      expect(controller.errorMessage, isNull);
      expect(controller.isLoading, isFalse);
      expect(controller.visibleTemplates, hasLength(3));
      expect(
        controller.categories,
        containsAll(<String>[
          'Console & Core',
          'Architecture & OOP',
          'Build Systems',
          'Embedded & Systems',
        ]),
      );
    });

    test('filters the templates by a category', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(client: _quietClient());
      await controller.loadTemplates();

      controller.selectCategory('Architecture & OOP');

      expect(controller.visibleTemplates, hasLength(1));
      expect(controller.visibleTemplates.first.id, 'library');

      controller.selectCategory(null);

      expect(controller.visibleTemplates, hasLength(3));
    });

    test('filters the templates by a search query', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(client: _quietClient());
      await controller.loadTemplates();

      controller.setSearchQuery('firmware');

      expect(controller.visibleTemplates, hasLength(1));
      expect(controller.visibleTemplates.first.id, 'no_std');

      controller.setSearchQuery('crate');

      expect(controller.visibleTemplates, hasLength(1));
      expect(controller.visibleTemplates.first.id, 'library');

      controller.setSearchQuery('nothing matches this');

      expect(controller.visibleTemplates, isEmpty);
    });

    test('caches the visible templates until a filter changes', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(client: _quietClient());
      await controller.loadTemplates();

      // The list of the visible templates is not rebuilt on every read.
      final visible = controller.visibleTemplates;
      expect(identical(controller.visibleTemplates, visible), isTrue);

      // A query rebuilds it.
      controller.setSearchQuery('tests');
      expect(identical(controller.visibleTemplates, visible), isFalse);
      expect(controller.visibleTemplates, hasLength(1));
      expect(controller.visibleTemplates.first.id, 'library');

      // A category rebuilds it as well.
      final filtered = controller.visibleTemplates;
      controller.selectCategory('Console & Core');
      expect(identical(controller.visibleTemplates, filtered), isFalse);
      expect(controller.visibleTemplates, isEmpty);

      // The same query does not rebuild it again.
      final stable = controller.visibleTemplates;
      controller.setSearchQuery('tests');
      expect(identical(controller.visibleTemplates, stable), isTrue);
    });

    test('reports the missing native catalog without throwing', () async {
      // The native library is not available, the catalog cannot be read.
      final controller = _hubController(client: _quietClient());

      await controller.loadTemplates();

      expect(controller.errorMessage, isNotNull);
      expect(controller.errorMessage, kTemplateCatalogUnavailableMessage);
      expect(controller.templates, isEmpty);
      expect(controller.isLoading, isFalse);
    });

    test('reports a failing native catalog without throwing', () async {
      RustLib.initMock(
        api: _mockApi(error: StateError('the template catalog is broken')),
      );

      final controller = _hubController(client: _quietClient());

      await controller.loadTemplates();

      expect(controller.errorMessage, isNotNull);
      expect(controller.errorMessage, contains('could not be loaded'));
      expect(controller.templates, isEmpty);
    });

    test('merges the templates of the remote index', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(client: _indexClient());

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isTrue);
      expect(controller.syncErrorMessage, isNull);
      expect(controller.isSyncing, isFalse);
      // The builtin templates are kept and the remote one is added.
      expect(
        controller.templates.map((template) => template.id),
        containsAll(<String>['cli_binary', 'library', 'no_std', 'axum_web']),
      );

      final remote = controller.templateById('axum_web');
      expect(remote, isNotNull);
      expect(remote!.name, 'Web Service (Axum)');
      expect(remote.tags, <String>['web', 'async', 'http']);
      expect(remote.isRemote, isTrue);
    });

    test('merges a remote template into a known template', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(
          body: jsonEncode(<String, dynamic>{
            'templates': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'cli_binary',
                'description': 'Command line application, updated.',
              },
            ],
          }),
        ),
      );

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isTrue);
      expect(controller.templates, hasLength(3));

      final updated = controller.templateById('cli_binary');
      expect(updated, isNotNull);
      expect(updated!.description, 'Command line application, updated.');
      // The fields the index does not describe are kept.
      expect(updated.name, 'CLI Binary (clap)');
      expect(updated.tags, <String>['cli', 'clap', 'console', 'binary']);
    });

    test(
      'keeps the remote templates when the catalog is loaded again',
      () async {
        RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

        final controller = _hubController(client: _indexClient());

        await controller.syncRemoteTemplates();
        expect(controller.templates, hasLength(4));

        await controller.loadTemplates();

        // The builtin catalog is loaded again, the remote template is kept.
        expect(controller.templates, hasLength(4));
        expect(controller.templateById('axum_web'), isNotNull);
      },
    );

    test('degrades to no remote templates when the download fails', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(body: SocketException('no network')),
      );

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isFalse);
      expect(controller.syncErrorMessage, isNotNull);
      expect(controller.isSyncing, isFalse);
      // The builtin templates are kept.
      expect(controller.templates, hasLength(3));
    });

    test('degrades to no remote templates when the index is refused', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(body: 'not found', statusCode: 404),
      );

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isFalse);
      expect(controller.syncErrorMessage, contains('404'));
      expect(controller.templates, hasLength(3));
    });

    test(
      'degrades to no remote templates when the body is malformed',
      () async {
        RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

        final controller = _hubController(
          client: _indexClient(body: 'this is not a JSON document'),
        );

        final synced = await controller.syncRemoteTemplates();

        expect(synced, isFalse);
        expect(controller.syncErrorMessage, isNotNull);
        expect(controller.templates, hasLength(3));
      },
    );

    test(
      'degrades to no remote templates when the index has another shape',
      () async {
        RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

        final controller = _hubController(
          client: _indexClient(body: jsonEncode(<String, dynamic>{'a': 1})),
        );

        final synced = await controller.syncRemoteTemplates();

        expect(synced, isFalse);
        expect(controller.syncErrorMessage, isNotNull);
        expect(controller.templates, hasLength(3));
      },
    );

    test('reads an index that is a plain JSON array', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(
          body: jsonEncode(<Map<String, dynamic>>[_remoteTemplate]),
        ),
      );

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isTrue);
      expect(controller.syncErrorMessage, isNull);
      // The template of the array is merged into the catalog.
      expect(controller.templates, hasLength(4));
      final remote = controller.templateById('axum_web');
      expect(remote, isNotNull);
      expect(remote!.name, 'Web Service (Axum)');
      expect(remote.isRemote, isTrue);
    });

    test('imports the valid entry of an index with a broken one', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(
          body: jsonEncode(<String, dynamic>{
            'templates': <Object>[
              // An entry that is not a template at all.
              'this is not a template',
              // An entry without an id does not describe a template.
              <String, dynamic>{'name': 'Broken template'},
              _remoteTemplate,
            ],
          }),
        ),
      );

      final synced = await controller.syncRemoteTemplates();

      // The broken entries are ignored, the valid one is imported.
      expect(synced, isTrue);
      expect(controller.syncErrorMessage, isNull);
      expect(controller.templates, hasLength(4));
      expect(controller.templateById('axum_web'), isNotNull);
      expect(controller.templateById('Broken template'), isNull);
    });

    test('refuses a second sync while a sync is running', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final gate = Completer<void>();
      final controller = _hubController(
        client: FakeAppHttpClient((request) async {
          await gate.future;
          return fakeHttpResponse(
            jsonEncode(<String, dynamic>{
              'templates': <Map<String, dynamic>>[_remoteTemplate],
            }),
            200,
          );
        }),
      );

      final first = controller.syncRemoteTemplates();
      expect(controller.isSyncing, isTrue);

      // The second sync is refused while the first one is running.
      expect(await controller.syncRemoteTemplates(), isFalse);
      expect(controller.isSyncing, isTrue);

      gate.complete();
      expect(await first, isTrue);
      expect(controller.isSyncing, isFalse);
      expect(controller.templateById('axum_web'), isNotNull);
    });

    test('refuses an index that announces a body which is too big', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: _indexClient(body: 'x' * (kRemoteTemplateIndexMaxBytes + 1)),
      );

      final synced = await controller.syncRemoteTemplates();

      expect(synced, isFalse);
      expect(controller.syncErrorMessage, contains('too large'));
      // The builtin templates are kept, the huge index is not imported.
      expect(controller.templates, hasLength(3));
      expect(controller.templateById('axum_web'), isNull);
    });

    test('aborts an index that is too big without a known length', () async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      // The body does not announce its length, so the hub has to count the
      // bytes it read.
      final chunk = List<int>.filled(1024 * 1024, 0x61);
      final client = _ChunkedClient(<List<int>>[chunk, chunk, chunk]);

      final controller = _hubController(client: client);

      final synced = await controller.syncRemoteTemplates();

      expect(client.wasCalled, isTrue);
      expect(synced, isFalse);
      expect(controller.syncErrorMessage, contains('too large'));
      expect(controller.templates, hasLength(3));
      expect(controller.templateById('axum_web'), isNull);
    });
  });

  group('TemplateHubPage Widget Tests', () {
    testWidgets('renders the template cards and the category chips', (
      tester,
    ) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      _hubController(client: _quietClient());

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Template Hub'), findsOneWidget);
      // The cards of the catalog.
      expect(find.text('CLI Binary (clap)'), findsOneWidget);
      expect(find.text('Library (with tests)'), findsOneWidget);
      expect(find.text('Embedded (no_std)'), findsOneWidget);
      // The card itself is tappable (redundant card button removed).
      expect(find.text('Use Template'), findsNothing);
      // The chips of the categories: "All" and the four known categories.
      expect(find.byType(FilterChip), findsNWidgets(5));
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Build Systems'), findsOneWidget);
      // The search field.
      expect(find.byType(TextField), findsOneWidget);
      // The failure of the catalog is not reported.
      expect(find.textContaining('not available'), findsNothing);
    });

    testWidgets('filters the templates by a category', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      _hubController(client: _quietClient());

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, 'Console & Core'));
      await tester.pumpAndSettle();

      expect(find.text('CLI Binary (clap)'), findsOneWidget);
      expect(find.text('Library (with tests)'), findsNothing);
      expect(find.text('Embedded (no_std)'), findsNothing);
    });

    testWidgets('renders the error state of the catalog', (tester) async {
      // The native library is not available, the hub reports it.
      _hubController(client: _quietClient());

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(kTemplateCatalogUnavailableMessage), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      // The hub stays usable, it offers the empty state.
      expect(find.text('No matching templates'), findsOneWidget);
    });

    testWidgets('shows the details of a template', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      _hubController(client: _quietClient());

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('CLI Binary (clap)'));
      await tester.pumpAndSettle();

      // The sheet lists the files of the template.
      expect(find.text('FILES CREATED'), findsOneWidget);
      expect(find.text('src/main.rs'), findsOneWidget);
      // The template is handed over to the caller when the hub cannot create
      // the project itself.
      expect(find.text('Use Template'), findsWidgets);
    });

    testWidgets('shows a spinner while the remote templates are synced', (
      tester,
    ) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final controller = _hubController(
        client: FakeAppHttpClient((request) async {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          return fakeHttpResponse(
            jsonEncode(<String, dynamic>{
              'templates': <Map<String, dynamic>>[_remoteTemplate],
            }),
            200,
          );
        }),
      );

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Sync Remote Templates'));
      // The catalog is loaded first, the sync starts afterwards.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(CircularProgressIndicator), findsWidgets);

      await tester.pumpAndSettle();

      // The remote template was merged into the catalog.
      expect(controller.templates, hasLength(4));
      expect(controller.templateById('axum_web'), isNotNull);
      resetToasts();
    });

    testWidgets('offers the contribution dialog', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      _hubController(client: _quietClient());

      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Contribute a Template'));
      await tester.pumpAndSettle();

      expect(find.text('Contribute a Template'), findsOneWidget);
      expect(find.text(kTemplateContributionUrl), findsOneWidget);
      // The dialog does not navigate anywhere.
      expect(find.byType(NewProjectDialog), findsNothing);
    });

    testWidgets('creates a project from a template of the hub', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final projects = _RecordingProjectsController();
      _hubController(client: _quietClient());

      await tester.pumpWidget(
        ProviderScope(
          overrides: [projectsControllerProvider.overrideWith(() => projects)],
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: TemplateHubPage(onProjectCreated: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Library (with tests)'));
      await tester.pumpAndSettle();

      // The hub knows the projects, so the sheet offers to create a project.
      expect(find.text('Create Project'), findsOneWidget);

      await tester.tap(find.byKey(const Key('template-hub-primary-action')));
      await tester.pumpAndSettle();

      // The dialog of the new project is opened with the template.
      expect(find.byType(NewProjectDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(NewProjectDialog),
          matching: find.text('Library (with tests)'),
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_crate',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Create Project'));
      await tester.pumpAndSettle();

      // The project is created from the template of the hub.
      expect(projects.customTemplateIds, <String?>['library']);
      // The template writes a library, so the project is a library as well.
      expect(projects.projectTypes, <ProjectType>[ProjectType.library_]);
    });

    testWidgets('hands the template over when the hub cannot create it', (
      tester,
    ) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      _hubController(client: _quietClient());

      ProjectTemplate? selected;
      await _pumpHub(
        tester,
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: TemplateHubPage(
            onTemplateSelected: (template) => selected = template,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('CLI Binary (clap)'));
      await tester.pumpAndSettle();

      // Without the controller of the projects the sheet hands the template
      // over to the caller.
      expect(find.text('Create Project'), findsNothing);
      expect(find.text('Use Template'), findsWidgets);

      await tester.tap(find.byKey(const Key('template-hub-primary-action')));
      await tester.pumpAndSettle();

      expect(selected, isNotNull);
      expect(selected!.id, 'cli_binary');
      expect(selected!.projectType, ProjectType.binary);
    });
  });

  group('NewProjectDialog Template Tests', () {
    testWidgets('shows the preselected template and creates the project', (
      tester,
    ) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final projects = _RecordingProjectsController();
      await _pumpNewProjectDialog(
        tester,
        NewProjectDialog(initialTemplateId: 'library'),
        projects: projects,
      );

      // The template of the catalog is shown with its description.
      expect(find.text('Library (with tests)'), findsOneWidget);
      expect(
        find.text('Reusable library crate with a public API and unit tests.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_crate',
      );
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      // The project is created from the selected template.
      expect(projects.customTemplateIds, <String?>['library']);
      // The template writes a library, so the project is a library as well.
      expect(projects.projectTypes, <ProjectType>[ProjectType.library_]);
    });

    testWidgets('creates the kind of project the template describes', (
      tester,
    ) async {
      // The catalog declares the wasm32 template as a library, so the project
      // is created as a library and not as a binary.
      RustLib.initMock(
        api: _mockApi(
          templates: const <ProjectTemplateInfo>[
            ProjectTemplateInfo(
              id: 'wasm32',
              name: 'WebAssembly (wasm32-unknown-unknown)',
              category: 'Build Systems',
              description: 'WebAssembly library for the browser.',
              author: 'RustDroid',
              tags: <String>['wasm', 'webassembly'],
              projectType: ProjectType.library_,
              files: <String>['Cargo.toml', 'src/lib.rs'],
            ),
          ],
        ),
      );

      final projects = _RecordingProjectsController();
      await _pumpNewProjectDialog(
        tester,
        NewProjectDialog(initialTemplateId: 'wasm32'),
        projects: projects,
      );

      // The segmented control and template badge reflect the template type.
      expect(find.text('Library'), findsWidgets);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_wasm',
      );
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      expect(projects.customTemplateIds, <String?>['wasm32']);
      expect(projects.projectTypes, <ProjectType>[ProjectType.library_]);
    });

    testWidgets('uses the type of the template it was given', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      // A template of the hub carries the kind of project it creates, even
      // when the catalog does not know the template.
      final template = ProjectTemplate(
        id: 'remote_library',
        name: 'Remote Library',
        category: 'Architecture & OOP',
        description: 'A library of the community index.',
        author: 'rustdroid-community',
        tags: <String>['library'],
        files: <String>['Cargo.toml', 'src/lib.rs'],
        projectType: ProjectType.library_,
        isRemote: true,
      );

      final projects = _RecordingProjectsController();
      await _pumpNewProjectDialog(
        tester,
        NewProjectDialog(
          initialTemplateId: template.id,
          initialTemplate: template,
        ),
        projects: projects,
      );

      expect(find.text('Remote Library'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_crate',
      );
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      expect(projects.customTemplateIds, <String?>['remote_library']);
      expect(projects.projectTypes, <ProjectType>[ProjectType.library_]);
    });

    testWidgets('falls back to the default template without a catalog', (
      tester,
    ) async {
      // The native library is not available, the dialog keeps working.
      final projects = _RecordingProjectsController();
      await _pumpNewProjectDialog(
        tester,
        NewProjectDialog(),
        projects: projects,
      );

      expect(find.text('Standard Hello World'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_crate',
      );
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      // The plain Cargo scaffold is created, no template is passed on.
      expect(projects.customTemplateIds, <String?>[null]);
    });

    testWidgets('picks a template in the Template Hub', (tester) async {
      RustLib.initMock(api: _mockApi(templates: _builtinTemplates));

      final projects = _RecordingProjectsController();
      await _pumpNewProjectDialog(
        tester,
        NewProjectDialog(),
        projects: projects,
      );

      // The hub is opened as a picker.
      await tester.tap(find.text('Browse Templates…'));
      await tester.pumpAndSettle();

      expect(find.text('Template Hub'), findsOneWidget);

      await tester.tap(find.text('CLI Binary (clap)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('template-hub-primary-action')));
      await tester.pumpAndSettle();

      // The dialog shows the template that was picked in the hub.
      expect(find.text('CLI Binary (clap)'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Project Name'),
        'my_crate',
      );
      await tester.tap(find.text('Create Project'));
      await tester.pumpAndSettle();

      expect(projects.customTemplateIds, <String?>['cli_binary']);
    });
  });
}
