import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/features/editor/widgets/navigation/file_tree_drawer.dart';
import 'package:rustdroid/features/editor/widgets/preview/diff_viewer_modal.dart';
import 'package:rustdroid/features/git/controllers/git_controller.dart';
import 'package:rustdroid/features/git/dialogs/git_clone_dialog.dart';
import 'package:rustdroid/features/git/dialogs/git_status_sheet.dart';
import 'package:rustdroid/features/git/pages/git_page.dart';
import 'package:rustdroid/features/git/widgets/git_file_tile.dart';
import 'package:rustdroid/src/rust/api/git.dart';

void main() {
  group('GitController Unit Tests', () {
    late ProviderContainer container;
    late GitController controller;

    setUp(() {
      container = ProviderContainer();
      controller = container.read(gitControllerProvider.notifier);
    });

    tearDown(() => container.dispose());

    GitState git() => container.read(gitControllerProvider);

    test('initial state is clean and idle', () {
      expect(git().status, isNull);
      expect(git().history, isEmpty);
      expect(git().branches, isEmpty);
      expect(git().tags, isEmpty);
      expect(git().remotes, isEmpty);
      expect(git().stashes, isEmpty);
      expect(git().currentDiff, isNull);
      expect(git().isLoading, isFalse);
      expect(git().errorMessage, isNull);
      expect(git().pullMode, GitPullMode.merge);
    });

    test('setPullMode updates pull mode', () {
      controller.setPullMode(GitPullMode.rebase);
      expect(git().pullMode, GitPullMode.rebase);
      controller.setPullMode(GitPullMode.fastForwardOnly);
      expect(git().pullMode, GitPullMode.fastForwardOnly);
    });

    test(
      'loadBranches reports an error without clobbering status error',
      () async {
        final branches = await controller.loadBranches('/tmp/not_a_git_repo');

        expect(branches, isEmpty);
        expect(git().branches, isEmpty);
        expect(git().branchesError, contains('Failed to load branches'));
        expect(git().statusError, isNull);
        expect(git().isLoadingBranches, isFalse);
      },
    );

    test('checkoutBranch reports a failure and returns false', () async {
      final checkedOut = await controller.checkoutBranch(
        '/tmp/not_a_git_repo',
        'feature/does-not-exist',
      );

      expect(checkedOut, isFalse);
      expect(git().errorMessage, contains('Failed to check out branch'));
      expect(git().isOperating, isFalse);
    });

    test('checkoutBranch rejects an empty branch name', () async {
      final checkedOut = await controller.checkoutBranch(
        '/tmp/not_a_git_repo',
        '   ',
      );

      expect(checkedOut, isFalse);
      expect(git().errorMessage, contains('branch name is empty'));
    });

    test('push returns null and reports an error when it fails', () async {
      final summary = await controller.push(
        '/tmp/not_a_git_repo',
        remote: 'origin',
      );

      expect(summary, isNull);
      expect(git().errorMessage, contains('Failed to push'));
      expect(git().isSyncing, isFalse);
    });

    test('pull returns null and reports an error when it fails', () async {
      final outcome = await controller.pull(
        '/tmp/not_a_git_repo',
        remote: 'origin',
      );

      expect(outcome, isNull);
      expect(git().errorMessage, contains('Failed to pull'));
      expect(git().isSyncing, isFalse);
    });

    test(
      'personal access token never leaks into error messages',
      () async {
        const pat = 'ghp_super_secret_token';

        final pushRes = await controller.push(
          '/tmp/not_a_git_repo',
          username: 'octocat',
          pat: pat,
        );
        expect(pushRes, isNull);
        expect(git().errorMessage, isNot(contains(pat)));

        final fetchRes = await controller.fetch(
          '/tmp/not_a_git_repo',
          pat: pat,
        );
        expect(fetchRes, isNull);
        expect(git().errorMessage, isNot(contains(pat)));

        final pullRes = await controller.pull(
          '/tmp/not_a_git_repo',
          pat: pat,
        );
        expect(pullRes, isNull);
        expect(git().errorMessage, isNot(contains(pat)));
      },
    );
  });

  group('GitCloneDialog Widget Tests', () {
    testWidgets('renders inputs and validates empty URL', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: GitCloneDialog())),
        ),
      );

      expect(find.text('Clone Git Repository'), findsOneWidget);
      expect(find.text('Repository URL *'), findsOneWidget);
      expect(find.text('Local Project Name *'), findsOneWidget);

      await tester.tap(find.text('Clone'));
      await tester.pump();

      expect(find.text('Repository URL is required'), findsOneWidget);
    });

    testWidgets('auto-derives project name from repo URL', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: GitCloneDialog())),
        ),
      );

      final urlField = find.widgetWithText(TextFormField, 'Repository URL *');
      await tester.enterText(
        urlField,
        'https://github.com/rust-lang/cargo.git',
      );
      await tester.pump();

      expect(find.text('cargo'), findsOneWidget);
    });
  });

  group('GitFileTile Widget Tests', () {
    testWidgets('untracked tile exposes Stage button and overflow actions', (
      tester,
    ) async {
      var staged = false;
      var ignored = false;
      var deleted = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GitFileTile(
              entry: const GitFileEntry(
                path: 'src/new_file.rs',
                kind: GitChangeKind.untracked,
                isDir: false,
              ),
              section: GitFileSection.untracked,
              onStage: () => staged = true,
              onIgnore: () => ignored = true,
              onDiscardAll: () => deleted = true,
            ),
          ),
        ),
      );

      expect(find.text('U'), findsOneWidget);
      expect(find.text('new_file.rs'), findsOneWidget);
      expect(find.text('src'), findsOneWidget);

      await tester.tap(find.byTooltip('Stage'));
      await tester.pump();
      expect(staged, isTrue);

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to .gitignore'));
      await tester.pumpAndSettle();
      expect(ignored, isTrue);

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete file'));
      await tester.pumpAndSettle();
      expect(deleted, isTrue);
    });

    testWidgets('conflicted tile exposes Ours and Theirs buttons', (
      tester,
    ) async {
      var ours = false;
      var theirs = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GitFileTile(
              entry: const GitFileEntry(
                path: 'main.rs',
                kind: GitChangeKind.conflicted,
                isDir: false,
              ),
              section: GitFileSection.conflicted,
              onResolveOurs: () => ours = true,
              onResolveTheirs: () => theirs = true,
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ours'));
      await tester.pump();
      expect(ours, isTrue);

      await tester.tap(find.text('Theirs'));
      await tester.pump();
      expect(theirs, isTrue);
    });
  });

  group('GitStatusSheet & GitPage Tests', () {
    setUp(() {
      SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
    });

    tearDown(() {
      SecretStore.shared = null;
    });

    testWidgets('renders quick sheet sync bar, expand button, and init state', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GitStatusSheet(repoPath: '/tmp/test_non_git'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byTooltip('Open full Git workspace'), findsOneWidget);
      expect(find.text('Fetch'), findsOneWidget);
      expect(find.text('Pull'), findsOneWidget);
      expect(find.text('Push'), findsOneWidget);
      expect(find.byTooltip('Pull mode'), findsOneWidget);
      expect(find.text('Not a Git repository yet'), findsOneWidget);
      expect(find.text('Initialize Git Repo'), findsOneWidget);
    });

    testWidgets('surfaces a failed push in a snack bar with PAT prompt', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: GitStatusSheet(repoPath: '/tmp/test_non_git'),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Push'));
      await tester.pumpAndSettle();

      expect(find.text('Personal Access Token (PAT)'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('git-pat-field')),
        'ghp_test_token',
      );
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to push'), findsOneWidget);
      expect(container.read(gitControllerProvider).errorMessage, isNotNull);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('uses stored PAT without prompting', (tester) async {
      await SecretStore.shared.setGithubPat('ghp_stored_token');

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GitStatusSheet(repoPath: '/tmp/test_non_git'),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Push'));
      await tester.pumpAndSettle();

      expect(find.text('Personal Access Token (PAT)'), findsNothing);
      expect(find.textContaining('Failed to push'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('GitPage renders all four tabs', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: GitPage(
              projectPath: '/tmp/test_non_git',
              projectName: 'demo',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Changes'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Branches'), findsOneWidget);
      expect(find.text('Manage'), findsOneWidget);

      await tester.tap(find.text('Manage'));
      await tester.pumpAndSettle();
      expect(find.textContaining('REMOTES'), findsOneWidget);
      expect(find.textContaining('STASHES'), findsOneWidget);
      expect(find.textContaining('TAGS'), findsOneWidget);
    });
  });

  group('FileTreeDrawer Git Section Tests', () {
    testWidgets('shows git actions and opens GitStatusSheet', (tester) async {
      final Directory project = Directory.systemTemp.createTempSync(
        'rustdroid_drawer_git',
      );
      addTearDown(() => project.deleteSync(recursive: true));
      Directory(p.join(project.path, '.git')).createSync();

      final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              key: scaffoldKey,
              drawer: FileTreeDrawer(
                projectRoot: project.path,
                projectName: 'demo',
              ),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      );

      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();

      expect(find.text('Git'), findsOneWidget);
      expect(find.text('Status & Commits'), findsOneWidget);
      expect(find.byTooltip('Open full Git workspace'), findsOneWidget);

      await tester.tap(find.text('Status & Commits'));
      await tester.pumpAndSettle();
      expect(find.byType(GitStatusSheet), findsOneWidget);
    });

    testWidgets('hides git actions for non-git project', (tester) async {
      final Directory project = Directory.systemTemp.createTempSync(
        'rustdroid_drawer_plain',
      );
      addTearDown(() => project.deleteSync(recursive: true));

      final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              key: scaffoldKey,
              drawer: FileTreeDrawer(
                projectRoot: project.path,
                projectName: 'demo',
              ),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      );

      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();

      expect(find.text('Status & Commits'), findsNothing);
    });

    testWidgets('exposes hidden files toggle and collapse all button', (
      tester,
    ) async {
      final Directory project = Directory.systemTemp.createTempSync(
        'rustdroid_drawer_controls',
      );
      addTearDown(() => project.deleteSync(recursive: true));

      final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              key: scaffoldKey,
              drawer: FileTreeDrawer(
                projectRoot: project.path,
                projectName: 'very_long_rust_workspace_name',
              ),
              body: const SizedBox.shrink(),
            ),
          ),
        ),
      );

      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();

      expect(find.byTooltip('Show hidden files'), findsOneWidget);
      expect(find.byTooltip('Collapse all folders'), findsOneWidget);

      await tester.tap(find.byTooltip('Show hidden files'));
      await tester.pump();
      expect(find.byTooltip('Hide hidden files'), findsOneWidget);
      expect(find.text('FILES · HIDDEN SHOWN'), findsOneWidget);
    });
  });

  group('DiffViewerModal Tests', () {
    testWidgets('renders patch lines with colored additions and deletions', (
      tester,
    ) async {
      const patch = '''
diff --git a/src/main.rs b/src/main.rs
index e69de29..49e294b 100644
--- a/src/main.rs
+++ b/src/main.rs
@@ -1 +1,3 @@
-fn main() {}
+fn main() {
+    println!("Hello, RustDroid!");
+}
''';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DiffViewerModal(
              filename: 'Diff - src/main.rs',
              patchContent: patch,
              startWithRawPatch: true,
            ),
          ),
        ),
      );

      expect(find.text('Diff - src/main.rs'), findsOneWidget);
      expect(find.text('-fn main() {}'), findsOneWidget);
      expect(find.text('+    println!("Hello, RustDroid!");'), findsOneWidget);
    });

    testWidgets('interactive hunk view invokes onHunkAction', (tester) async {
      int? actedHunk;
      GitHunkAction? actedType;

      const diffFile = GitDiffFile(
        path: 'src/main.rs',
        status: GitChangeKind.modified,
        added: 1,
        removed: 0,
        isBinary: false,
        hunks: [
          GitDiffHunk(
            header: '@@ -1,1 +1,2 @@',
            old: HunkRange(start: 1, lines: 1),
            new_: HunkRange(start: 1, lines: 2),
            lines: [
              GitDiffLine(
                kind: GitDiffLineKind.context,
                oldLineno: 1,
                newLineno: 1,
                content: 'fn main() {}',
                inlineSpans: [],
              ),
              GitDiffLine(
                kind: GitDiffLineKind.added,
                newLineno: 2,
                content: '// hi',
                inlineSpans: [],
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiffViewerModal(
              filename: 'src/main.rs',
              diffFile: diffFile,
              onHunkAction: (index, action) async {
                actedHunk = index;
                actedType = action;
                return false;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('@@ -1,1 +1,2 @@'), findsOneWidget);
      expect(find.text('Stage Hunk'), findsOneWidget);
      expect(find.text('Discard Hunk'), findsOneWidget);

      await tester.tap(find.text('Stage Hunk'));
      await tester.pump();

      expect(actedHunk, 0);
      expect(actedType, GitHunkAction.stage);
    });

    testWidgets('shows counters, navigates changes, and confirms discard', (
      tester,
    ) async {
      const patch = '''
diff --git a/src/main.rs b/src/main.rs
index e69de29..49e294b 100644
--- a/src/main.rs
+++ b/src/main.rs
@@ -1 +1,3 @@
-fn main() {}
+fn main() {
+    println!("Hello, RustDroid!");
+}
''';
      int discardCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  DiffViewerModal.showPatch(
                    context: context,
                    patchContent: patch,
                    title: 'Diff - src/main.rs',
                    onDiscard: () async {
                      discardCalls++;
                    },
                  );
                },
                child: const Text('Open Diff'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Diff'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('+3 −1'), findsOneWidget);

      await tester.tap(find.byTooltip('Next change'));
      await tester.pump();
      await tester.tap(find.byTooltip('Previous change'));
      await tester.pump();

      await tester.tap(find.text('Discard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(discardCalls, 0);

      await tester.tap(find.text('Discard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(discardCalls, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    });
  });
}
