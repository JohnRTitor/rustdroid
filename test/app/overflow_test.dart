import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';
import 'package:rustdroid/features/git/pages/git_page.dart';
import 'package:rustdroid/features/github/pages/github_page.dart';
import 'package:rustdroid/features/home/pages/home_page.dart';
import 'package:rustdroid/features/hub/pages/hub_page.dart';
import 'package:rustdroid/features/projects/controllers/projects_controller.dart';
import 'package:rustdroid/features/projects/pages/projects_list_page.dart';
import 'package:rustdroid/features/rest_client/pages/rest_client_page.dart';
import 'package:rustdroid/features/settings/pages/appearance_settings_page.dart';
import 'package:rustdroid/features/settings/pages/editor_settings_page.dart';
import 'package:rustdroid/features/settings/pages/git_settings_page.dart';
import 'package:rustdroid/features/settings/pages/layout_settings_page.dart';
import 'package:rustdroid/features/settings/pages/settings_page.dart';
import 'package:rustdroid/features/settings/pages/storage_advanced_settings_page.dart';
import 'package:rustdroid/features/settings/pages/terminal_settings_page.dart';
import 'package:rustdroid/features/templates/controllers/template_hub_controller.dart';
import 'package:rustdroid/features/templates/pages/template_hub_page.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/features/toolchain/pages/toolchain_manager_page.dart';

class _StubProjectsController extends ProjectsController {
  @override
  Future<void> loadProjects() async {
    state = state.copyWith(isLoading: false);
  }
}

class _StubToolchainController extends ToolchainController {
  @override
  Future<void> loadToolchainInfo({
    String? customPath,
    bool force = false,
  }) async {}
}

class _StubTemplateHubController extends TemplateHubController {
  @override
  Future<void> loadTemplates({bool force = false}) async {
    state = state.copyWith(isLoading: false);
  }
}

Future<void> _pumpAt360x13(
  WidgetTester tester,
  Widget page, {
  ThemePalette palette = AppThemes.githubDark,
  AppUiSize uiSize = AppUiSize.comfortable,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final store = SettingsStore(InMemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(store),
        projectsControllerProvider.overrideWith(_StubProjectsController.new),
        toolchainControllerProvider.overrideWith(_StubToolchainController.new),
        templateHubControllerProvider.overrideWith(
          _StubTemplateHubController.new,
        ),
      ],
      child: MaterialApp(
        theme: AppThemes.buildTheme(
          palette,
          uiMetrics: AppUiMetrics.fromSettings(uiSize: uiSize),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  // Let one-shot entrance/shimmer animations complete before teardown.
  await tester.pump(const Duration(milliseconds: 1200));

  expect(tester.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
  });

  tearDown(() {
    SecretStore.shared = null;
  });

  group('360 dp / 1.3x overflow harness', () {
    final pages = <String, Widget>{
      'HomePage': const HomePage(),
      'ProjectsListPage': const ProjectsListPage(),
      'HubPage (Templates)': const HubPage(initialTab: HubTab.templates),
      'HubPage (GitHub)': const HubPage(initialTab: HubTab.github),
      'TemplateHubPage': const TemplateHubPage(),
      'GitPage': const GitPage(
        projectPath: '/tmp/overflow_git_repo',
        projectName: 'demo',
      ),
      'GithubPage': const GithubPage(),
      'RestClientPage': const RestClientPage(),
      'ToolchainManagerPage': const ToolchainManagerPage(),
      'SettingsPage': const SettingsPage(),
      'AppearanceSettingsPage': const AppearanceSettingsPage(),
      'LayoutSettingsPage': const LayoutSettingsPage(),
      'EditorSettingsPage': const EditorSettingsPage(),
      'TerminalSettingsPage': const TerminalSettingsPage(),
      'GitSettingsPage': const GitSettingsPage(),
      'StorageAdvancedSettingsPage': const StorageAdvancedSettingsPage(),
    };

    for (final entry in pages.entries) {
      testWidgets('${entry.key} has no overflow at 360dp / 1.3x', (
        tester,
      ) async {
        await _pumpAt360x13(tester, entry.value);
      });
    }

    for (final uiSize in AppUiSize.values) {
      testWidgets('HomePage ok at 360dp / 1.3x (${uiSize.name})', (
        tester,
      ) async {
        await _pumpAt360x13(tester, const HomePage(), uiSize: uiSize);
      });
      testWidgets('LayoutSettingsPage ok at 360dp / 1.3x (${uiSize.name})', (
        tester,
      ) async {
        await _pumpAt360x13(tester, const LayoutSettingsPage(), uiSize: uiSize);
      });
    }
  });
}
