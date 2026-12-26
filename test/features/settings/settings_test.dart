import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/secret_store.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/widgets/ui/ui.dart';
import 'package:rustdroid/features/settings/controllers/settings_providers.dart';
import 'package:rustdroid/features/settings/pages/settings_page.dart';
import 'package:rustdroid/features/toolchain/services/toolchain_release_service.dart';

import '../../helpers/fake_app_http_client.dart';
import '../../helpers/toast_test_helper.dart';

class _CacheStore extends SettingsStore {
  _CacheStore(super.backend, [this.report = const CacheClearReport()]);

  final CacheClearReport report;
  int clearCalls = 0;

  @override
  Future<CacheClearReport> clearCacheWithReport() async {
    clearCalls++;
    return report;
  }
}

class _GatedSecretStorage implements SecretStorage {
  _GatedSecretStorage(this.values);

  final Map<String, String> values;
  final Completer<void> _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<String?> read(String key) async {
    await _gate.future;
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll() async {
    values.clear();
  }
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  SettingsStore? store,
  String? loadError,
  ToolchainReleaseService Function(String repo, String? token)?
  releaseServiceFactory,
}) async {
  final effectiveStore = store ?? SettingsStore(InMemorySettingsBackend());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(effectiveStore),
        if (loadError != null)
          settingsLoadErrorProvider.overrideWithValue(loadError),
        if (releaseServiceFactory != null)
          toolchainReleaseServiceFactoryProvider.overrideWithValue(
            releaseServiceFactory,
          ),
      ],
      child: MaterialApp(
        theme: AppThemes.buildTheme(AppThemes.githubDark),
        home: const SettingsPage(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSection(WidgetTester tester, String title) async {
  final target = find.text(title);
  await tester.scrollUntilVisible(
    target,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _closeKeyboard(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

FakeAppHttpClient _releasesClient(
  List<Map<String, dynamic>> releases, {
  void Function(FakeHttpRequest request)? onRequest,
}) {
  return FakeAppHttpClient((request) async {
    onRequest?.call(request);
    return fakeHttpResponse(jsonEncode(releases), 200);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySettingsBackend backend;

  setUp(() {
    backend = InMemorySettingsBackend();
    SecretStore.shared = SecretStore(storage: InMemorySecretStorage());
  });

  tearDown(() {
    resetToasts();
    SecretStore.shared = null;
  });

  group('SettingsPage Hub & Sub-Pages', () {
    testWidgets('hub displays all 6 category rows cleanly on one screen', (
      tester,
    ) async {
      await _pumpSettings(tester, store: SettingsStore(backend));

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('Editor'), findsOneWidget);
      expect(find.text('Terminal'), findsOneWidget);
      expect(find.text('Rust Toolchain'), findsOneWidget);
      expect(find.text('Git & GitHub'), findsOneWidget);
      expect(find.text('Storage & Advanced'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('STABLE'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('STABLE'), findsOneWidget);
    });

    testWidgets('reports a store that cannot be read', (tester) async {
      await _pumpSettings(
        tester,
        loadError:
            'The saved settings could not be read. The defaults are used.',
      );

      expect(
        find.text(
          'The saved settings could not be read. The defaults are used.',
        ),
        findsOneWidget,
      );
      expect(find.text('Appearance'), findsOneWidget);
    });

    testWidgets('Appearance sub-page updates theme, font, size, and banner', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      final container = ProviderScope.containerOf(
        tester.element(find.text('Settings')),
      );

      await _openSection(tester, 'Appearance');
      expect(find.text('LIVE PREVIEW'), findsOneWidget);
      expect(find.text('Show welcome banner'), findsOneWidget);

      // Pick a theme from swatch bottom sheet
      await tester.tap(find.text('Color Theme'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dracula'));
      await tester.pumpAndSettle();
      expect(store.themeId, 'dracula');
      expect(container.read(themeIdProvider), 'dracula');

      // Switch font family via segmented button
      await tester.tap(find.text('JetBrains'));
      await tester.pumpAndSettle();
      expect(store.fontFamily, 'jetBrainsMono');

      // Toggle welcome banner off
      await tester.tap(find.text('Show welcome banner'));
      await tester.pumpAndSettle();
      expect(store.showWelcomeBanner, isFalse);

      // Drag editor font size slider
      final slider = find.byType(Slider);
      await tester.drag(slider, const Offset(100, 0));
      await tester.pumpAndSettle();
      expect(
        store.editorFontSize,
        greaterThan(SettingsStore.defaultEditorFontSize),
      );
    });

    testWidgets('Editor sub-page persists every toggle', (tester) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Editor');

      for (final title in [
        'Line Numbers',
        'Code Folding',
        'Bracket Matching',
        'Soft Word Wrap',
        'Autocomplete',
        'Hide Dotfiles',
      ]) {
        final target = find.text(title);
        await tester.scrollUntilVisible(
          target,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      expect(store.lineNumbers, isFalse);
      expect(store.codeFolding, isFalse);
      expect(store.bracketMatching, isFalse);
      expect(store.wordWrap, isTrue);
      expect(store.autocomplete, isFalse);
      expect(store.hideDotfiles, isFalse);
    });

    testWidgets('Terminal sub-page persists font size, cursor, extra keys', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Terminal');

      await tester.drag(find.byType(Slider), const Offset(100, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cursor Blinking'));
      await tester.tap(find.text('Show Extra Keys'));
      await tester.pumpAndSettle();

      expect(
        store.terminalFontSize,
        greaterThan(SettingsStore.defaultTerminalFontSize),
      );
      expect(store.cursorBlink, isFalse);
      expect(store.showExtraKeys, isFalse);
    });

    testWidgets('Git & GitHub sub-page saves identity and expandable PAT', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Git & GitHub');

      await tester.enterText(
        find.widgetWithText(TextField, 'Author name'),
        'Ada Lovelace',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Author email'),
        'ada@example.com',
      );
      await _closeKeyboard(tester);

      expect(store.gitAuthorName, 'Ada Lovelace');
      expect(store.gitAuthorEmail, 'ada@example.com');

      // Expand manual PAT section
      await tester.tap(find.text('Use personal access token'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Personal Access Token'),
        'ghp_test_token',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        await SecretStore.shared.read(SecretKey.githubPat),
        'ghp_test_token',
      );

      // Remove token button clears secret store
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(await SecretStore.shared.read(SecretKey.githubPat), isNull);
      resetToasts();
    });

    testWidgets(
      'empty token submit before stored token loads preserves stored token',
      (tester) async {
        final gated = _GatedSecretStorage(<String, String>{
          SecretKey.githubPat.storageKey: 'ghp_existing',
        });
        SecretStore.shared = SecretStore(storage: gated);

        final store = SettingsStore(backend);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [settingsStoreProvider.overrideWithValue(store)],
            child: MaterialApp(
              theme: AppThemes.buildTheme(AppThemes.githubDark),
              home: const SettingsPage(),
            ),
          ),
        );
        await tester.pump();
        await tester.tap(find.text('Git & GitHub'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Use personal access token'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(TextField, 'Personal Access Token'),
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        gated.release();
        await tester.pumpAndSettle();
        expect(gated.values[SecretKey.githubPat.storageKey], 'ghp_existing');
      },
    );

    testWidgets('Storage & Advanced clears cache and handles overrides', (
      tester,
    ) async {
      final store = _CacheStore(
        backend,
        const CacheClearReport(removedPaths: ['/tmp/cache']),
      );
      await _pumpSettings(
        tester,
        store: store,
        releaseServiceFactory: (repo, token) => ToolchainReleaseService(
          repository: repo,
          token: token,
          client: _releasesClient([
            {'tag_name': 'toolchain-v2.0.0', 'prerelease': false},
            {'tag_name': 'toolchain-v1.0.0', 'prerelease': false},
          ]),
        ),
      );

      await _openSection(tester, 'Storage & Advanced');
      await tester.tap(find.text('Clear Temporary Cache'));
      await pumpToast(tester);
      expect(store.clearCalls, 1);
      expect(find.text('Cache cleared.'), findsOneWidget);
      resetToasts();
      await tester.pump();

      // Expand toolchain overrides
      await tester.tap(find.text('Release & Path Overrides'));
      await tester.pumpAndSettle();
      expect(find.text('DEFAULT'), findsOneWidget);
      expect(find.text('Release repo'), findsOneWidget);

      // Rejects invalid repo slug
      await tester.enterText(
        find.widgetWithText(TextField, 'Release repo'),
        'not-a-slug',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('Expected the "owner/repo" form.'), findsOneWidget);

      // Restore valid repo and load releases
      await tester.enterText(
        find.widgetWithText(TextField, 'Release repo'),
        'JohnRTitor/rustdroid-toolchain',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byTooltip('Load releases'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Load releases'));
      await tester.pumpAndSettle();
      final dropdown = find.byType(DropdownButton<String>);
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      expect(find.text('Latest release (toolchain-v2.0.0)'), findsOneWidget);

      // Toggle GitHub token lookup & reset (dismiss toast / scroll into view)
      resetToasts();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Use GitHub token'));
      await tester.tap(find.text('Use GitHub token'));
      await tester.pumpAndSettle();
      expect(store.useGithubTokenForReleases, isTrue);

      await tester.ensureVisible(find.text('Reset to defaults'));
      await tester.tap(find.text('Reset to defaults'));
      await tester.pumpAndSettle();
      expect(store.useGithubTokenForReleases, isFalse);
      expect(store.toolchainReleaseTag, isEmpty);
      resetToasts();
    });

    testWidgets('sub-pages open with the persisted values', (tester) async {
      final store = SettingsStore(backend);
      await store.setThemeId('nord');
      await store.setEditorFontSize(20);
      await store.setFontFamily('jetBrainsMono');
      await store.setLineNumbers(false);
      await store.setTerminalFontSize(18);
      await store.setCursorBlink(false);
      await store.setShowExtraKeys(false);
      await store.setGitAuthorName('Ada Lovelace');
      await store.setGitAuthorEmail('ada@example.com');
      await store.setShowWelcomeBanner(false);
      await _pumpSettings(tester, store: store);

      // Hub summaries reflect the persisted values.
      expect(find.text('Nord · 20 pt'), findsOneWidget);
      expect(find.text('8 of 10 on'), findsOneWidget);
      expect(find.text('18 pt · Keys off'), findsOneWidget);

      await _openSection(tester, 'Appearance');
      expect(tester.widget<Slider>(find.byType(Slider)).value, 20);
      expect(
        tester
            .widget<AppSwitchRow>(
              find.widgetWithText(AppSwitchRow, 'Show welcome banner'),
            )
            .value,
        isFalse,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _openSection(tester, 'Editor');
      expect(
        tester
            .widget<AppSwitchRow>(
              find.widgetWithText(AppSwitchRow, 'Line Numbers'),
            )
            .value,
        isFalse,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _openSection(tester, 'Terminal');
      expect(tester.widget<Slider>(find.byType(Slider)).value, 18);
      expect(
        tester
            .widget<AppSwitchRow>(
              find.widgetWithText(AppSwitchRow, 'Cursor Blinking'),
            )
            .value,
        isFalse,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _openSection(tester, 'Git & GitHub');
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('ada@example.com'), findsOneWidget);
    });

    testWidgets('the stored GitHub token is shown in the PAT field', (
      tester,
    ) async {
      await SecretStore.shared.setGithubPat('ghp_seeded');
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);

      await _openSection(tester, 'Git & GitHub');
      await tester.tap(find.text('Use personal access token'));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Personal Access Token'),
      );
      expect(field.controller?.text, 'ghp_seeded');
    });

    testWidgets('identity edits are persisted when the hub is disposed', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Git & GitHub');

      await tester.enterText(
        find.widgetWithText(TextField, 'Author name'),
        'Grace Hopper',
      );
      // No unfocus/submit: the dispose-time write must persist the edit.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();

      expect(store.gitAuthorName, 'Grace Hopper');
    });

    testWidgets('hiding the banner on Home is reflected in Appearance', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);

      final container = ProviderScope.containerOf(
        tester.element(find.text('Settings')),
      );
      container.read(showWelcomeBannerProvider.notifier).setVisible(false);
      await tester.pumpAndSettle();

      await _openSection(tester, 'Appearance');
      expect(
        tester
            .widget<AppSwitchRow>(
              find.widgetWithText(AppSwitchRow, 'Show welcome banner'),
            )
            .value,
        isFalse,
      );
      await tester.tap(find.text('Show welcome banner'));
      await tester.pumpAndSettle();
      expect(store.showWelcomeBanner, isTrue);
    });

    testWidgets('granting storage access enables the shared storage row', (
      tester,
    ) async {
      var hasAccess = false;
      const codec = StandardMessageCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.rustdroid.RuntimeApi.hasAllFilesAccess',
        (message) async => codec.encodeMessage(<Object?>[hasAccess]),
      );
      messenger.setMockMessageHandler(
        'dev.flutter.pigeon.rustdroid.RuntimeApi.requestAllFilesAccess',
        (message) async {
          hasAccess = true;
          return codec.encodeMessage(<Object?>[null]);
        },
      );
      addTearDown(() {
        messenger.setMockMessageHandler(
          'dev.flutter.pigeon.rustdroid.RuntimeApi.hasAllFilesAccess',
          null,
        );
        messenger.setMockMessageHandler(
          'dev.flutter.pigeon.rustdroid.RuntimeApi.requestAllFilesAccess',
          null,
        );
      });

      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Storage & Advanced');

      expect(find.text('Grant access'), findsOneWidget);
      await tester.tap(find.text('Grant access'));
      await tester.pumpAndSettle();

      // The page must reflect the permission granted while it is open.
      expect(find.text('Grant access'), findsNothing);
      expect(
        tester
            .widget<AppSwitchRow>(
              find.widgetWithText(AppSwitchRow, 'Shared Project Storage'),
            )
            .subtitle,
        isNot('Requires all-files access permission'),
      );
    });

    testWidgets('install directory dialog validates and applies the path', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await _pumpSettings(tester, store: store);
      await _openSection(tester, 'Storage & Advanced');
      await tester.tap(find.text('Release & Path Overrides'));
      await tester.pumpAndSettle();

      Future<void> openDialog() async {
        await tester.dragUntilVisible(
          find.text('Install directory'),
          find.byType(ListView),
          const Offset(0, -150),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Install directory'));
        await tester.pumpAndSettle();
      }

      await openDialog();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'relative/path',
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(
        find.text('Choose an absolute directory inside the app storage.'),
        findsOneWidget,
      );
      expect(store.toolchainInstallDir, isEmpty);

      await openDialog();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '/data/user/0/dev.masum.rustdroid/files/toolchain-custom',
      );
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(
        store.toolchainInstallDir,
        '/data/user/0/dev.masum.rustdroid/files/toolchain-custom',
      );
    });

    testWidgets('release lookup uses the repo, the stored token and the tag', (
      tester,
    ) async {
      await SecretStore.shared.setGithubPat('ghp_release_token');
      final store = SettingsStore(backend);
      final requests = <FakeHttpRequest>[];
      await _pumpSettings(
        tester,
        store: store,
        releaseServiceFactory: (repo, token) => ToolchainReleaseService(
          repository: repo,
          token: token,
          client: _releasesClient([
            {'tag_name': 'toolchain-v2.0.0', 'prerelease': false},
            {'tag_name': 'toolchain-v1.0.0', 'prerelease': false},
          ], onRequest: requests.add),
        ),
      );

      await _openSection(tester, 'Storage & Advanced');
      await tester.ensureVisible(find.text('Release & Path Overrides'));
      await tester.tap(find.text('Release & Path Overrides'));
      await tester.pumpAndSettle();

      // Without the token switch no Authorization header is sent.
      await tester.ensureVisible(find.byTooltip('Load releases'));
      await tester.tap(find.byTooltip('Load releases'));
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(
        requests.single.url.path,
        endsWith('/repos/JohnRTitor/rustdroid-toolchain/releases'),
      );
      expect(requests.single.headers['Authorization'], isNull);

      // With the switch on, the stored token is sent.
      await tester.tap(find.text('Use GitHub token'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Load releases'));
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      expect(
        requests.last.headers['Authorization'],
        'Bearer ghp_release_token',
      );

      // Selecting a release persists it.
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('toolchain-v1.0.0').last);
      await tester.pumpAndSettle();
      expect(store.toolchainReleaseTag, 'toolchain-v1.0.0');

      // Reset clears every override again.
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset to defaults'));
      await tester.pumpAndSettle();
      expect(store.toolchainReleaseTag, isEmpty);
      expect(store.toolchainRepo, isEmpty);
      expect(store.toolchainInstallDir, isEmpty);
      expect(store.useGithubTokenForReleases, isFalse);
      resetToasts();
    });

    testWidgets('a stored release tag missing from the list stays selectable', (
      tester,
    ) async {
      final store = SettingsStore(backend);
      await store.setToolchainReleaseTag('toolchain-v9.9.9');
      await _pumpSettings(tester, store: store);

      await _openSection(tester, 'Storage & Advanced');
      await tester.tap(find.text('Release & Path Overrides'));
      await tester.pumpAndSettle();

      expect(find.text('toolchain-v9.9.9'), findsOneWidget);
    });

    testWidgets('a failed release lookup is reported', (tester) async {
      final store = SettingsStore(backend);
      await _pumpSettings(
        tester,
        store: store,
        releaseServiceFactory: (repo, token) => ToolchainReleaseService(
          repository: repo,
          token: token,
          client: FakeAppHttpClient((request) async => fakeHttpResponse('{}', 500)),
        ),
      );

      await _openSection(tester, 'Storage & Advanced');
      await tester.ensureVisible(find.text('Release & Path Overrides'));
      await tester.tap(find.text('Release & Path Overrides'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Load releases'));
      await tester.tap(find.byTooltip('Load releases'));
      await tester.pumpAndSettle();

      expect(find.textContaining('HTTP 500'), findsOneWidget);
    });
  });
}
