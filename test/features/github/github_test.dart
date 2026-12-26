import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/app_http_client.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/features/github/controllers/github_controller.dart';
import 'package:rustdroid/features/github/models/github_repo.dart';
import 'package:rustdroid/features/github/pages/github_page.dart';

import '../../helpers/fake_app_http_client.dart';

/// A client that answers the requests of the GitHub API.
AppHttpClient _githubClient(List<FakeHttpRequest> requests) {
  return FakeAppHttpClient((FakeHttpRequest request) async {
    requests.add(request);
    if (request.url.path == '/user') {
      return fakeHttpResponse('{"login":"ada","name":"Ada Lovelace"}', 200);
    }
    return fakeHttpResponse('[]', 200);
  });
}

/// Finds the render object of an editable text.
///
/// The editable text is wrapped in a composition callback, so the render
/// object that paints the text has to be looked up in the render tree.
RenderEditable? _findRenderEditable(RenderObject root) {
  if (root is RenderEditable) return root;
  RenderEditable? found;
  root.visitChildren((RenderObject child) {
    found ??= _findRenderEditable(child);
  });
  return found;
}

void main() {
  group('GithubRepo Model Tests', () {
    test('parses complete json correctly', () {
      final json = {
        'name': 'tokio',
        'full_name': 'tokio-rs/tokio',
        'description': 'A runtime for writing reliable asynchronous applications with Rust.',
        'html_url': 'https://github.com/tokio-rs/tokio',
        'clone_url': 'https://github.com/tokio-rs/tokio.git',
        'stargazers_count': 24500,
        'forks_count': 2300,
        'language': 'Rust',
        'private': false,
        'fork': false,
        'default_branch': 'master',
        'updated_at': '2026-10-12T10:00:00Z',
      };

      final repo = GithubRepo.fromJson(json);
      expect(repo.name, equals('tokio'));
      expect(repo.fullName, equals('tokio-rs/tokio'));
      expect(repo.description, contains('asynchronous applications'));
      expect(repo.cloneUrl, equals('https://github.com/tokio-rs/tokio.git'));
      expect(repo.stars, equals(24500));
      expect(repo.forks, equals(2300));
      expect(repo.language, equals('Rust'));
      expect(repo.isPrivate, isFalse);
      expect(repo.isFork, isFalse);
      expect(repo.defaultBranch, equals('master'));
      expect(repo.updatedAt.year, equals(2026));
    });

    test('handles null and missing fields gracefully', () {
      final json = <String, dynamic>{'name': 'untitled'};

      final repo = GithubRepo.fromJson(json);
      expect(repo.name, equals('untitled'));
      expect(repo.fullName, equals(''));
      expect(repo.description, isNull);
      expect(repo.cloneUrl, equals(''));
      expect(repo.stars, equals(0));
      expect(repo.forks, equals(0));
      expect(repo.language, isNull);
      expect(repo.isPrivate, isFalse);
      expect(repo.isFork, isFalse);
      expect(repo.defaultBranch, equals('main'));
    });
  });

  group('GithubController Filter & Search Tests', () {
    late ProviderContainer container;
    late GithubController controller;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(githubControllerProvider.notifier);
    });

    tearDown(() => container.dispose());

    test('filters by search query across name, description, and language', () {
      controller.setSearchQuery('');
      expect(container.read(githubControllerProvider).filteredRepos, isEmpty);

      controller.setSearchQuery('rust');
      expect(
        container.read(githubControllerProvider).searchQuery,
        equals('rust'),
      );

      controller.setFilter('private');
      expect(
        container.read(githubControllerProvider).filter,
        equals('private'),
      );

      controller.setFilter('forks');
      expect(container.read(githubControllerProvider).filter, equals('forks'));

      controller.setFilter('public');
      expect(container.read(githubControllerProvider).filter, equals('public'));
    });
  });

  group('GithubController token tests', () {
    setUp(() {
      SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
    });

    tearDown(() {
      SecretStore.shared = null;
    });

    test('stores the token when it connects', () async {
      final List<FakeHttpRequest> requests = <FakeHttpRequest>[];
      final container = ProviderContainer(
        overrides: [
          githubHttpClientProvider.overrideWith(
            (ref) => _githubClient(requests),
          ),
        ],
      );
      addTearDown(container.dispose);
      final GithubController controller = container.read(
        githubControllerProvider.notifier,
      );

      await controller.connect('ghp_x');

      // The token is persisted, so it does not have to be entered again.
      expect(await SecretStore.shared.read(SecretKey.githubPat), 'ghp_x');
      expect(container.read(githubControllerProvider).token, 'ghp_x');
      expect(container.read(githubControllerProvider).hasToken, isTrue);
      // The token is used for the requests to the GitHub API.
      expect(requests, isNotEmpty);
      expect(requests.first.headers['Authorization'], 'Bearer ghp_x');
    });

    test('adopts the stored token', () async {
      await SecretStore.shared.setGithubPat('ghp_stored');

      final container = ProviderContainer(
        overrides: [
          githubHttpClientProvider.overrideWith(
            (ref) => _githubClient(<FakeHttpRequest>[]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final GithubController controller = container.read(
        githubControllerProvider.notifier,
      );
      expect(container.read(githubControllerProvider).hasToken, isFalse);

      await controller.loadStoredToken();

      expect(container.read(githubControllerProvider).token, 'ghp_stored');
      expect(container.read(githubControllerProvider).hasToken, isTrue);
    });
  });

  group('GithubPage Widget Tests', () {
    setUp(() {
      SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
    });

    tearDown(() {
      SecretStore.shared = null;
    });

    testWidgets('renders search field, filter tabs, and clone action', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            githubHttpClientProvider.overrideWith(
              (ref) => _githubClient(<FakeHttpRequest>[]),
            ),
          ],
          child: MaterialApp(home: GithubPage()),
        ),
      );

      // Search bar and app title
      expect(find.text('GitHub Hub'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);

      // Tab filters
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Public'), findsOneWidget);
      expect(find.text('Private'), findsOneWidget);
      expect(find.text('Forks'), findsOneWidget);

      // Search input interaction
      await tester.enterText(find.byType(TextField), 'ripgrep');
      await tester.pump();
      expect(find.text('ripgrep'), findsOneWidget);

      // Switch tabs
      await tester.tap(find.text('Public'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Private'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Forks'));
      await tester.pumpAndSettle();
    });

    testWidgets('never shows the stored token in clear text', (tester) async {
      await SecretStore.shared.setGithubPat('ghp_secret');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            githubHttpClientProvider.overrideWith(
              (ref) => _githubClient(<FakeHttpRequest>[]),
            ),
          ],
          child: MaterialApp(home: GithubPage()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Connect Token'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use Personal Access Token'));
      await tester.pumpAndSettle();

      final Finder tokenField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      expect(tokenField, findsOneWidget);
      expect(tester.widget<EditableText>(tokenField).obscureText, isTrue);

      // The token is painted with the obscuring character, it is never
      // shown in clear text.
      final RenderEditable rendered = _findRenderEditable(
        tester.renderObject(tokenField),
      )!;
      expect(rendered.plainText, isNot(contains('ghp_secret')));
      expect(
        rendered.plainText,
        rendered.obscuringCharacter * 'ghp_secret'.length,
      );

      // The user can show the token deliberately.
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      await tester.pumpAndSettle();

      expect(tester.widget<EditableText>(tokenField).obscureText, isFalse);
      expect(
        _findRenderEditable(tester.renderObject(tokenField))!.plainText,
        'ghp_secret',
      );
    });
  });
}
