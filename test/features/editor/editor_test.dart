import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/build/controllers/build_controller.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/features/editor/models/diagnostic_item.dart';
import 'package:rustdroid/features/editor/models/editor_tab.dart';
import 'package:rustdroid/features/editor/models/lsp_status.dart';
import 'package:rustdroid/features/editor/pages/editor_page.dart';
import 'package:rustdroid/features/editor/widgets/diagnostics/diagnostics_sheet.dart';
import 'package:rustdroid/features/editor/widgets/diagnostics/editor_status_footer.dart';
import 'package:rustdroid/features/editor/widgets/navigation/opened_tabs_bar.dart';
import 'package:rustdroid/features/editor/widgets/navigation/symbol_bar.dart';
import 'package:rustdroid/features/editor/widgets/search/command_palette_dialog.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';
import 'package:rustdroid/src/rust/api/lsp.dart';
import 'package:rustdroid/src/rust/api/runtime.dart';

import '../../helpers/toast_test_helper.dart';

/// Creates a container with an editor session for [projectRoot].
ProviderContainer editorContainer([String projectRoot = '/test']) {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  // Create the session eagerly so the tests can read it right away.
  container.read(editorControllerProvider(projectRoot));
  return container;
}

void main() {
  group('Editor Tab & Diagnostic Models Test', () {
    test('EditorTab language helpers work correctly', () {
      final rustTab = EditorTab(
        path: '/workspace/src/main.rs',
        filename: 'main.rs',
        content: 'fn main() {}',
        language: 'rust',
      );
      expect(rustTab.isRust, isTrue);
      expect(rustTab.isMarkdown, isFalse);
      expect(rustTab.isToml, isFalse);
      expect(rustTab.isDirty, isFalse);

      final mdTab = EditorTab(
        path: '/workspace/README.md',
        filename: 'README.md',
        content: '# Title',
        language: 'markdown',
      );
      expect(mdTab.isMarkdown, isTrue);
      expect(mdTab.isRust, isFalse);

      final tomlTab = EditorTab(
        path: '/workspace/Cargo.toml',
        filename: 'Cargo.toml',
        content: '[package]',
        language: 'toml',
      );
      expect(tomlTab.isToml, isTrue);
    });

    test('DiagnosticItem serialization & deserialization', () {
      final diag = DiagnosticItem(
        fromLine: 10,
        toLine: 10,
        fromCol: 5,
        toCol: 12,
        severity: 'error',
        message: 'cannot find value `foo` in this scope',
      );

      expect(diag.isError, isTrue);
      expect(diag.isWarning, isFalse);

      final json = diag.toJson();
      expect(json['fromLine'], 10);
      expect(json['message'], contains('cannot find value'));

      final parsed = DiagnosticItem.fromJson(json);
      expect(parsed.fromLine, 10);
      expect(parsed.toCol, 12);
      expect(parsed.message, diag.message);
      expect(parsed.isError, isTrue);
    });
  });

  group('EditorController State Tests', () {
    test('expanded folders are part of the editor state', () {
      final container = editorContainer('/test/folders');
      final provider = editorControllerProvider('/test/folders');
      final controller = container.read(provider.notifier);

      controller.setFolderExpanded('/test/folders/src', true);
      expect(
        container.read(provider).expandedFolders,
        contains('/test/folders/src'),
      );

      controller.setFolderExpanded('/test/folders/src', false);
      expect(
        container.read(provider).expandedFolders,
        isNot(contains('/test/folders/src')),
      );
    });

    test('tabs and text editing state manipulation', () {
      final container = editorContainer('/test_project');
      final provider = editorControllerProvider('/test_project');
      final controller = container.read(provider.notifier);

      expect(container.read(provider).openTabs.isEmpty, isTrue);
      expect(container.read(provider).activeTabIndex, -1);
      expect(container.read(provider).activeTab, isNull);

      // Simulate onTextChanged when active tab exists
      controller.onCursorMoved(12, 4);
      expect(container.read(provider).cursorLine, 12);
      expect(container.read(provider).cursorCol, 4);

      // Undo/Redo
      controller.onUndoRedoStateChanged(true, false);
      expect(container.read(provider).canUndo, isTrue);
      expect(container.read(provider).canRedo, isFalse);

      // Features
      expect(container.read(provider).features['lineNumbers'], isTrue);
      controller.toggleFeature('lineNumbers', false);
      expect(container.read(provider).features['lineNumbers'], isFalse);

      // Markdown Preview
      expect(container.read(provider).isMarkdownPreviewActive, isFalse);
      controller.toggleMarkdownPreview();
      expect(container.read(provider).isMarkdownPreviewActive, isTrue);

      // Diagnostics
      controller.setDiagnostics([
        const DiagnosticItem(
          fromLine: 3,
          toLine: 3,
          fromCol: 1,
          toCol: 10,
          severity: 'warning',
          message: 'unused variable',
          filePath: '/test_project/src/main.rs',
        ),
      ]);
      expect(container.read(provider).diagnostics.length, 1);
      expect(container.read(provider).diagnostics.first.isWarning, isTrue);

      // Clearing a single file drops only its stale compiler diagnostics.
      controller.clearCompilerDiagnosticsForFile('/test_project/src/other.rs');
      expect(container.read(provider).diagnostics.length, 1);
      controller.clearCompilerDiagnosticsForFile('/test_project/src/main.rs');
      expect(container.read(provider).diagnostics, isEmpty);

      // A clean build replaces stale diagnostics with an empty list.
      controller.setDiagnostics([
        const DiagnosticItem(
          fromLine: 2,
          toLine: 2,
          fromCol: 5,
          toCol: 13,
          severity: 'error',
          message: 'cannot find macro `prfintln` in this scope',
          filePath: '/test_project/src/main.rs',
        ),
      ]);
      expect(container.read(provider).diagnostics.length, 1);
      controller.setDiagnostics(const []);
      expect(container.read(provider).diagnostics, isEmpty);
    });

    test('normalizes zero-width EOL syntax error ranges for code_forge', () {
      const diag = DiagnosticItem(
        fromLine: 2,
        toLine: 2,
        fromCol: 14,
        toCol: 14,
        severity: 'error',
        message: 'Syntax Error: expected SEMICOLON',
      );
      final lines = <String>['fn main() {', '    let x = 1', '}'];
      final range = EditorController.normalizeDiagnosticRangeForEditor(
        diag,
        lines,
      );
      expect(range['start'], equals(<String, int>{'line': 1, 'character': 12}));
      expect(range['end'], equals(<String, int>{'line': 1, 'character': 13}));
    });

    test('filters and cleans LSP completion items for popup insertion', () {
      final items = <LspCompletionItem>[
        const LspCompletionItem(
          label: 'println!(…)',
          kind: LspCompletionKind.function,
          detail: 'macro_rules! println',
          insertText: 'println!()',
        ),
        const LspCompletionItem(
          label: 'eprintln!(…)',
          kind: LspCompletionKind.function,
          detail: 'macro_rules! eprintln',
          insertText: 'eprintln!()',
        ),
        const LspCompletionItem(
          label: 'print!(…)',
          kind: LspCompletionKind.function,
          detail: 'macro_rules! print',
          insertText: 'print!()',
        ),
        const LspCompletionItem(
          label: 'self::',
          kind: LspCompletionKind.keyword,
        ),
        const LspCompletionItem(
          label: 'String',
          kind: LspCompletionKind.struct,
        ),
      ];

      final filtered = EditorController.buildCodeForgeCompletions(items, 'pr');
      expect(
        filtered.map((c) => c.label),
        equals(['print!(…)', 'println!(…)', 'eprintln!(…)']),
      );
      expect(
        filtered.map((c) => c.completionItem['insertText']),
        equals(['print!()', 'println!()', 'eprintln!()']),
      );
      expect(filtered[1].completionItem['detail'], 'macro_rules! println');

      final cleaned = EditorController.cleanCompletionInsertText(
        const LspCompletionItem(
          label: 'println!(…)',
          kind: LspCompletionKind.function,
        ),
      );
      expect(cleaned, 'println!()');
    });

    test('every project root gets its own editor session', () {
      final container = editorContainer('/project_a');
      final first = container.read(
        editorControllerProvider('/project_a').notifier,
      );
      final second = container.read(
        editorControllerProvider('/project_b').notifier,
      );
      expect(identical(first, second), isFalse);

      first.toggleMarkdownPreview();
      expect(
        container
            .read(editorControllerProvider('/project_a'))
            .isMarkdownPreviewActive,
        isTrue,
      );
      expect(
        container
            .read(editorControllerProvider('/project_b'))
            .isMarkdownPreviewActive,
        isFalse,
      );
    });
  });

  group('Editor UI Widgets Test', () {
    testWidgets('OpenedTabsBar renders tabs and handles selection', (
      tester,
    ) async {
      final container = editorContainer();

      // We can test empty state
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: OpenedTabsBar(projectRoot: '/test')),
          ),
        ),
      );

      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('SymbolBar renders action buttons and Rust symbols', (
      tester,
    ) async {
      final container = editorContainer();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: SymbolBar(projectRoot: '/test')),
          ),
        ),
      );

      expect(find.byIcon(Icons.undo_rounded), findsOneWidget);
      expect(find.byIcon(Icons.redo_rounded), findsOneWidget);
      expect(find.byIcon(Icons.format_align_left_rounded), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      expect(find.text('Tab'), findsOneWidget);
      expect(find.text('{'), findsOneWidget);
      expect(find.text('::'), findsOneWidget);
      expect(find.text('->'), findsOneWidget);
    });

    testWidgets('EditorStatusFooter renders coordinates and problem counter', (
      tester,
    ) async {
      final container = editorContainer();
      container
          .read(editorControllerProvider('/test').notifier)
          .onCursorMoved(42, 8);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: EditorStatusFooter(projectRoot: '/test')),
          ),
        ),
      );

      expect(find.text('0'), findsNWidgets(2)); // 0 errors, 0 warnings
      expect(find.text('UTF-8'), findsOneWidget);
    });

    testWidgets('DiagnosticsSheet displays problems list', (tester) async {
      final diags = [
        const DiagnosticItem(
          fromLine: 14,
          toLine: 14,
          fromCol: 5,
          toCol: 10,
          severity: 'error',
          message: 'mismatched types',
        ),
      ];

      DiagnosticItem? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiagnosticsSheet(
              diagnostics: diags,
              onSelectDiagnostic: (d) => selected = d,
            ),
          ),
        ),
      );

      expect(find.text('Problems (1)'), findsOneWidget);
      expect(find.text('mismatched types'), findsOneWidget);
      expect(find.text('Line 14, Col 5'), findsOneWidget);

      await tester.tap(find.text('mismatched types'));
      await tester.pumpAndSettle();
      expect(selected, isNotNull);
      expect(selected?.message, 'mismatched types');
    });
  });

  group('LSP Integration Tests', () {
    test('LSP models and completion conversion', () {
      const item = LspCompletionItem(
        label: 'println!',
        kind: LspCompletionKind.snippet,
        detail: 'Standard print macro',
        documentation: 'Prints to stdout',
        insertText: 'println!("{}");',
      );
      expect(item.label, 'println!');
      expect(item.kind, LspCompletionKind.snippet);
      expect(item.insertText, contains('println!'));

      const diag = LspDiagnostic(
        filePath: '/workspace/src/main.rs',
        range: TextRange(
          start: TextPosition(line: 2, column: 5),
          end: TextPosition(line: 2, column: 10),
        ),
        severity: LspDiagnosticSeverity.error,
        message: 'mismatched types',
      );
      expect(diag.filePath, '/workspace/src/main.rs');
      expect(diag.severity, LspDiagnosticSeverity.error);

      final diagItem = DiagnosticItem(
        fromLine: diag.range.start.line,
        toLine: diag.range.end.line,
        fromCol: diag.range.start.column,
        toCol: diag.range.end.column,
        severity: 'error',
        message: diag.message,
      );
      expect(diagItem.isError, isTrue);
    });

    test('EditorController exposes lspStatus', () {
      final container = editorContainer();
      expect(
        LspStatus.values,
        contains(container.read(editorControllerProvider('/test')).lspStatus),
      );
    });

    test(
      'EditorController restarts the language server without throwing',
      () async {
        final container = editorContainer();
        final provider = editorControllerProvider('/test');
        final controller = container.read(provider.notifier);

        expect(LspStatus.values, contains(container.read(provider).lspStatus));
        expect(container.read(provider).isRestartingLsp, isFalse);

        // The Rust library is not loaded in unit tests, so the restart has to
        // report the failure instead of throwing out of the controller.
        final restarted = await controller.restartLspServer();

        expect(restarted, isFalse);
        expect(container.read(provider).isRestartingLsp, isFalse);
        expect(container.read(provider).lspErrorMessage, isNotNull);
        expect(container.read(provider).lspStatus, isA<LspStatus>());
        expect(LspStatus.values, contains(container.read(provider).lspStatus));
      },
    );

    test(
      'EditorController stops the language server without throwing',
      () async {
        final container = editorContainer();
        final provider = editorControllerProvider('/test');
        final controller = container.read(provider.notifier);

        final stopped = await controller.stopLspServer();

        expect(stopped, isFalse);
        expect(container.read(provider).isRestartingLsp, isFalse);
        expect(container.read(provider).lspErrorMessage, contains('stop'));
        expect(LspStatus.values, contains(container.read(provider).lspStatus));
      },
    );

    test('EditorController flags a running restart', () async {
      final container = editorContainer();
      final provider = editorControllerProvider('/test');
      final controller = container.read(provider.notifier);
      var sawRestarting = false;
      container.listen(provider, (previous, next) {
        if (next.isRestartingLsp) sawRestarting = true;
      });

      await controller.restartLspServer();

      // The flag is raised while the restart runs and cleared afterwards.
      expect(sawRestarting, isTrue);
      expect(container.read(provider).isRestartingLsp, isFalse);
    });
  });

  group('Language Server Commands Test', () {
    testWidgets('command palette offers the language server commands', (
      tester,
    ) async {
      final container = editorContainer();
      final controller = container.read(
        editorControllerProvider('/test').notifier,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final actions = EditorPage.buildCommandPaletteActions(
                  context: context,
                  controller: controller,
                  buildController: container.read(
                    buildControllerProvider.notifier,
                  ),
                  projectPath: '/test',
                  projectName: 'demo',
                );

                // The action list exposes the language server commands.
                final restart = actions.firstWhere(
                  (a) => a.id == 'lsp_restart',
                );
                expect(restart.title, 'Restart Language Server');
                expect(restart.icon, Icons.restart_alt_rounded);
                expect(restart.shortcut, isNotNull);
                expect(restart.enabled, isTrue);

                final stop = actions.firstWhere((a) => a.id == 'lsp_stop');
                expect(stop.title, 'Stop Language Server');
                expect(stop.icon, Icons.stop_circle_outlined);
                // A fresh session has no running server: stopping it is a
                // no-op, so the command is disabled.
                expect(stop.enabled, isFalse);

                // The pre-existing commands are still offered.
                expect(actions.any((a) => a.id == 'cargo_build'), isTrue);
                expect(actions.any((a) => a.id == 'inspect_toolchain'), isTrue);
                expect(actions.any((a) => a.id == 'open_terminal'), isTrue);

                return CommandPaletteDialog(actions: actions);
              },
            ),
          ),
        ),
      );

      // The palette renders the new commands.
      await tester.enterText(find.byType(TextField), 'Language Server');
      await tester.pumpAndSettle();

      expect(find.text('Restart Language Server'), findsOneWidget);
      expect(find.text('Stop Language Server'), findsOneWidget);
    });

    testWidgets('footer badge opens the language server menu', (tester) async {
      final container = editorContainer();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: EditorStatusFooter(projectRoot: '/test')),
          ),
        ),
      );

      expect(find.text('LSP'), findsOneWidget);

      // Tapping the badge opens the language server actions.
      await tester.tap(find.text('LSP'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Status:'), findsOneWidget);
      expect(find.text('Restart Language Server'), findsOneWidget);
      expect(find.text('Stop Language Server'), findsOneWidget);

      // Running the restart reports the outcome to the user.
      await tester.tap(find.text('Restart Language Server'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Failed to restart the language server'),
        findsOneWidget,
      );
      resetToasts();
    });

    testWidgets(
      'cargo and language server commands are gated on the toolchain',
      (tester) async {
        final container = editorContainer();
        final controller = container.read(
          editorControllerProvider('/test').notifier,
        );

        // A probed toolchain without Cargo and without the language server.
        final missing = ToolchainState(
          toolchainInfo: ToolchainInfo(
            installPath: '/toolchain',
            diskUsageMb: BigInt.zero,
            rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
            cargo: const ToolInfo(available: false),
            rustAnalyzer: const ToolInfo(available: false),
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  final actions = EditorPage.buildCommandPaletteActions(
                    context: context,
                    controller: controller,
                    buildController: container.read(
                      buildControllerProvider.notifier,
                    ),
                    projectPath: '/test',
                    projectName: 'demo',
                    toolchainState: missing,
                  );

                  // Every Cargo action is disabled with a reason.
                  for (final id in <String>[
                    'cargo_build',
                    'run_project',
                    'cargo_release',
                    'cargo_check',
                    'cargo_test',
                    'cargo_clean',
                  ]) {
                    final action = actions.firstWhere((a) => a.id == id);
                    expect(action.enabled, isFalse, reason: id);
                    expect(
                      action.disabledReason,
                      contains('cargo'),
                      reason: id,
                    );
                  }

                  // Formatting and the language server need rust-analyzer.
                  final format = actions.firstWhere(
                    (a) => a.id == 'format_code',
                  );
                  expect(format.enabled, isFalse);
                  expect(format.disabledReason, contains('rust-analyzer'));

                  final restart = actions.firstWhere(
                    (a) => a.id == 'lsp_restart',
                  );
                  expect(restart.enabled, isFalse);
                  expect(restart.disabledReason, contains('rust-analyzer'));

                  // The commands that need no tool stay available.
                  expect(
                    actions.firstWhere((a) => a.id == 'git_status').enabled,
                    isTrue,
                  );
                  expect(
                    actions
                        .firstWhere((a) => a.id == 'inspect_toolchain')
                        .enabled,
                    isTrue,
                  );

                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        );
      },
    );
  });

  group('Run configuration helpers', () {
    test('quotes only the arguments the shell would split', () {
      expect(
        EditorPage.quoteShellArgument('/target/debug/app'),
        '/target/debug/app',
      );
      expect(EditorPage.quoteShellArgument('two words'), "'two words'");
      expect(EditorPage.quoteShellArgument("it's"), "'it'\\''s'");
      expect(EditorPage.quoteShellArgument(''), "''");
    });
  });
}
