import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';
import 'package:rustdroid/features/editor/controllers/editor_controller.dart';
import 'package:rustdroid/features/editor/models/diagnostic_item.dart';
import 'package:rustdroid/features/editor/models/editor_tab.dart';
import 'package:rustdroid/features/editor/models/lsp_status.dart';
import 'package:rustdroid/features/editor/widgets/diagnostics/editor_status_footer.dart';
import 'package:rustdroid/features/editor/widgets/navigation/opened_tabs_bar.dart';
import 'package:rustdroid/features/editor/widgets/navigation/symbol_bar.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

class _SeededEditorController extends EditorController {
  _SeededEditorController(this._initial);

  final EditorState _initial;
  int toggledMarkdown = 0;

  @override
  EditorState build(String projectRoot) => _initial;

  @override
  void switchTab(int index) {
    state = state.copyWith(activeTabIndex: index);
  }

  @override
  void closeTab(int index) {
    final next = [...state.openTabs]..removeAt(index);
    state = state.copyWith(
      openTabs: next,
      activeTabIndex: next.isEmpty ? -1 : index.clamp(0, next.length - 1),
    );
  }

  @override
  void toggleMarkdownPreview() {
    toggledMarkdown++;
    state = state.copyWith(
      isMarkdownPreviewActive: !state.isMarkdownPreviewActive,
    );
  }
}

class _FixedToolchain extends ToolchainController {
  _FixedToolchain(this._initial);

  final ToolchainState _initial;

  @override
  ToolchainState build() => _initial;

  @override
  Future<void> loadToolchainInfo({
    String? customPath,
    bool force = false,
  }) async {}
}

void main() {
  const root = '/tmp/proj';

  group('OpenedTabsBar', () {
    testWidgets(
      'shows markdown toggle only for .md active tab and toggles it',
      (tester) async {
        final rsTab = EditorTab(
          path: '$root/src/main.rs',
          filename: 'main.rs',
          content: 'fn main() {}',
          language: 'rust',
          isDirty: true,
        );
        final mdTab = EditorTab(
          path: '$root/README.md',
          filename: 'README.md',
          content: '# Hi',
          language: 'markdown',
          isDirty: false,
        );
        final seeded = _SeededEditorController(
          EditorState(openTabs: [rsTab, mdTab], activeTabIndex: 0),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              editorControllerProvider(root).overrideWith(() => seeded),
            ],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const Scaffold(body: OpenedTabsBar(projectRoot: root)),
            ),
          ),
        );

        // Active .rs tab has no markdown preview button
        expect(find.byTooltip('Markdown Preview'), findsNothing);
        // Dirty active tab displays a dot icon
        expect(find.byIcon(Icons.circle), findsOneWidget);

        // Switch to README.md: markdown preview toggle appears
        await tester.tap(find.text('README.md'));
        await tester.pump();
        expect(find.byTooltip('Markdown Preview'), findsOneWidget);

        await tester.tap(find.byTooltip('Markdown Preview'));
        await tester.pump();
        expect(seeded.toggledMarkdown, 1);
        expect(find.byTooltip('Switch to Editor'), findsOneWidget);

        // Clean README.md shows close button and closes the tab
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pump();
        expect(find.text('README.md'), findsNothing);
      },
    );
  });

  group('EditorStatusFooter', () {
    testWidgets(
      'renders diagnostics counts, cursor, encoding, language, LSP menu',
      (tester) async {
        final rsTab = EditorTab(
          path: '$root/src/main.rs',
          filename: 'main.rs',
          content: 'fn main() {}',
          language: 'rust',
        );
        final seeded = _SeededEditorController(
          EditorState(
            openTabs: [rsTab],
            activeTabIndex: 0,
            cursorLine: 12,
            cursorCol: 4,
            lspStatus: LspStatus.ready,
            diagnostics: const [
              DiagnosticItem(
                message: 'boom',
                severity: 'error',
                fromLine: 1,
                toLine: 1,
                fromCol: 1,
                toCol: 5,
              ),
              DiagnosticItem(
                message: 'unused',
                severity: 'warning',
                fromLine: 2,
                toLine: 2,
                fromCol: 3,
                toCol: 8,
              ),
            ],
          ),
        );
        final readyToolchain = _FixedToolchain(
          ToolchainState(
            toolchainInfo: ToolchainInfo(
              installPath: '/tmp/toolchain',
              diskUsageMb: BigInt.from(200),
              rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
              cargo: const ToolInfo(available: true, version: 'cargo 1.85.0'),
              rustAnalyzer: const ToolInfo(
                available: true,
                version: 'rust-analyzer 0.3',
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              editorControllerProvider(root).overrideWith(() => seeded),
              toolchainControllerProvider.overrideWith(() => readyToolchain),
            ],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const Scaffold(body: EditorStatusFooter(projectRoot: root)),
            ),
          ),
        );

        expect(find.text('1'), findsNWidgets(2)); // 1 error, 1 warning
        expect(find.text('Ln 12, Col 4'), findsOneWidget);
        expect(find.text('UTF-8'), findsOneWidget);
        expect(find.text('Rust'), findsOneWidget);
        expect(find.text('LSP'), findsOneWidget);

        // Open LSP menu
        await tester.tap(find.text('LSP'));
        await tester.pumpAndSettle();
        expect(find.text('Status: ready'), findsOneWidget);
        expect(find.text('Restart Language Server'), findsOneWidget);
        expect(find.text('Stop Language Server'), findsOneWidget);
      },
    );

    testWidgets('LSP menu offers install when rust-analyzer is missing', (
      tester,
    ) async {
      final seeded = _SeededEditorController(const EditorState());
      final missingAnalyzer = _FixedToolchain(
        ToolchainState(
          toolchainInfo: ToolchainInfo(
            installPath: '/tmp/toolchain',
            diskUsageMb: BigInt.from(150),
            rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
            cargo: const ToolInfo(available: true, version: 'cargo 1.85.0'),
            rustAnalyzer: const ToolInfo(available: false),
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            editorControllerProvider(root).overrideWith(() => seeded),
            toolchainControllerProvider.overrideWith(() => missingAnalyzer),
          ],
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const Scaffold(body: EditorStatusFooter(projectRoot: root)),
          ),
        ),
      );

      await tester.tap(find.text('LSP'));
      await tester.pumpAndSettle();
      expect(find.text('rust-analyzer is not installed'), findsOneWidget);
      expect(find.text('Install rust-analyzer'), findsOneWidget);
    });

    testWidgets('hides completely when statusFooterMode is hidden', (
      tester,
    ) async {
      final seeded = _SeededEditorController(const EditorState());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            editorControllerProvider(root).overrideWith(() => seeded),
          ],
          child: MaterialApp(
            theme: AppThemes.buildTheme(
              AppThemes.githubDark,
              uiMetrics: AppUiMetrics.fromSettings(
                statusFooterMode: StatusFooterMode.hidden,
              ),
            ),
            home: const Scaffold(body: EditorStatusFooter(projectRoot: root)),
          ),
        ),
      );

      expect(find.text('UTF-8'), findsNothing);
      expect(find.text('LSP'), findsNothing);
    });

    testWidgets('respects individual status footer item toggles', (
      tester,
    ) async {
      final rsTab = EditorTab(
        path: '$root/src/main.rs',
        filename: 'main.rs',
        content: 'fn main() {}',
        language: 'rust',
      );
      final seeded = _SeededEditorController(
        EditorState(openTabs: [rsTab], activeTabIndex: 0),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            editorControllerProvider(root).overrideWith(() => seeded),
          ],
          child: MaterialApp(
            theme: AppThemes.buildTheme(
              AppThemes.githubDark,
              uiMetrics: AppUiMetrics.fromSettings(
                footerShowEncoding: false,
                footerShowLanguage: false,
              ),
            ),
            home: const Scaffold(body: EditorStatusFooter(projectRoot: root)),
          ),
        ),
      );

      expect(find.text('UTF-8'), findsNothing);
      expect(find.text('Rust'), findsNothing);
      expect(find.text('LSP'), findsOneWidget);
    });
  });

  group('SymbolBar layouts', () {
    for (final layout in EditorBarLayout.values) {
      testWidgets('renders ${layout.name} without overflow at 360dp', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final rsTab = EditorTab(
          path: '$root/src/main.rs',
          filename: 'main.rs',
          content: 'fn main() {}',
          language: 'rust',
        );
        final seeded = _SeededEditorController(
          EditorState(
            openTabs: [rsTab],
            activeTabIndex: 0,
            lspStatus: LspStatus.ready,
          ),
        );
        final readyToolchain = _FixedToolchain(
          ToolchainState(
            toolchainInfo: ToolchainInfo(
              installPath: '/tmp/toolchain',
              diskUsageMb: BigInt.from(200),
              rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
              cargo: const ToolInfo(available: true, version: 'cargo 1.85.0'),
              rustAnalyzer: const ToolInfo(
                available: true,
                version: 'rust-analyzer 0.3',
              ),
            ),
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              editorControllerProvider(root).overrideWith(() => seeded),
              toolchainControllerProvider.overrideWith(() => readyToolchain),
            ],
            child: MaterialApp(
              theme: AppThemes.buildTheme(
                AppThemes.githubDark,
                uiMetrics: AppUiMetrics.fromSettings(editorBarLayout: layout),
              ),
              home: const Scaffold(body: SymbolBar(projectRoot: root)),
            ),
          ),
        );

        expect(find.text('Tab'), findsOneWidget);
        if (layout == EditorBarLayout.thumbDock) {
          expect(find.text('Tools'), findsOneWidget);
          await tester.tap(find.text('Tools'));
          await tester.pumpAndSettle();
          expect(find.text('Format'), findsOneWidget);
          expect(find.text('Customize layout & size'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
