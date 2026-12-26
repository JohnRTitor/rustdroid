import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemorySettingsBackend backend;

  setUp(() {
    backend = InMemorySettingsBackend();
  });

  group('SettingsStore', () {
    test('uses the documented defaults for a fresh installation', () {
      final SettingsStore store = SettingsStore(backend);

      expect(store.themeId, SettingsStore.defaultThemeId);
      expect(store.editorFontSize, SettingsStore.defaultEditorFontSize);
      expect(store.terminalFontSize, SettingsStore.defaultTerminalFontSize);
      expect(store.terminalTheme, SettingsStore.defaultTerminalThemeId);
      expect(store.fontFamily, SettingsStore.defaultFontFamily);
      expect(store.lineNumbers, SettingsStore.defaultLineNumbers);
      expect(store.codeFolding, SettingsStore.defaultCodeFolding);
      expect(
        store.highlightWhitespace,
        SettingsStore.defaultHighlightWhitespace,
      );
      expect(store.wordWrap, SettingsStore.defaultWordWrap);
      expect(store.cursorBlink, SettingsStore.defaultCursorBlink);
      expect(store.showExtraKeys, SettingsStore.defaultShowExtraKeys);
      expect(store.gitAuthorName, SettingsStore.defaultGitAuthorName);
      expect(store.gitAuthorEmail, SettingsStore.defaultGitAuthorEmail);
      expect(store.toolchainRepo, '');
      expect(store.toolchainReleaseTag, '');
      expect(store.toolchainInstallDir, '');
      expect(
        store.useGithubTokenForReleases,
        SettingsStore.defaultUseGithubTokenForReleases,
      );
      expect(store.lastError, isNull);
    });

    test('round trips the advanced toolchain overrides', () async {
      final SettingsStore store = SettingsStore(backend);

      await store.setToolchainRepo('owner/repo');
      await store.setToolchainReleaseTag('toolchain-v1.0.0');
      await store.setToolchainInstallDir('/data/custom/toolchain');
      await store.setUseGithubTokenForReleases(true);

      final SettingsStore reloaded = SettingsStore(backend);

      expect(reloaded.toolchainRepo, 'owner/repo');
      expect(reloaded.toolchainReleaseTag, 'toolchain-v1.0.0');
      expect(reloaded.toolchainInstallDir, '/data/custom/toolchain');
      expect(reloaded.useGithubTokenForReleases, isTrue);
      expect(reloaded.lastError, isNull);
    });

    test('trims the advanced text values', () async {
      final SettingsStore store = SettingsStore(backend);

      await store.setToolchainRepo('  owner/repo  ');
      await store.setToolchainReleaseTag(' toolchain-v1.0.0 ');
      await store.setToolchainInstallDir(' /data/toolchain ');

      expect(store.toolchainRepo, 'owner/repo');
      expect(store.toolchainReleaseTag, 'toolchain-v1.0.0');
      expect(store.toolchainInstallDir, '/data/toolchain');
    });

    test('round trips every setting', () async {
      final SettingsStore store = SettingsStore(backend);

      await store.setThemeId('nord');
      await store.setEditorFontSize(18);
      await store.setTerminalFontSize(16);
      await store.setTerminalTheme('nord');
      await store.setFontFamily('jetBrainsMono');
      await store.setLineNumbers(false);
      await store.setCodeFolding(false);
      await store.setHighlightWhitespace(false);
      await store.setWordWrap(true);
      await store.setCursorBlink(false);
      await store.setShowExtraKeys(false);
      await store.setGitAuthorName('Ada Lovelace');
      await store.setGitAuthorEmail('ada@example.com');

      // A second store over the same backend behaves like a reload.
      final SettingsStore reloaded = SettingsStore(backend);

      expect(reloaded.themeId, 'nord');
      expect(reloaded.editorFontSize, 18);
      expect(reloaded.terminalFontSize, 16);
      expect(reloaded.terminalTheme, 'nord');
      expect(reloaded.fontFamily, 'jetBrainsMono');
      expect(reloaded.lineNumbers, isFalse);
      expect(reloaded.codeFolding, isFalse);
      expect(reloaded.highlightWhitespace, isFalse);
      expect(reloaded.wordWrap, isTrue);
      expect(reloaded.cursorBlink, isFalse);
      expect(reloaded.showExtraKeys, isFalse);
      expect(reloaded.gitAuthorName, 'Ada Lovelace');
      expect(reloaded.gitAuthorEmail, 'ada@example.com');
      expect(reloaded.lastError, isNull);
    });

    test('reads the values of the backend', () async {
      final InMemorySettingsBackend stored = InMemorySettingsBackend(
        values: <String, Object?>{
          SettingsStore.themeIdKey: 'monokai',
          SettingsStore.editorFontSizeKey: 20.0,
          SettingsStore.terminalFontSizeKey: 15.0,
          SettingsStore.lineNumbersKey: false,
          SettingsStore.wordWrapKey: true,
        },
      );

      final SettingsStore store = SettingsStore(stored);

      expect(store.themeId, 'monokai');
      expect(store.editorFontSize, 20);
      expect(store.terminalFontSize, 15);
      expect(store.lineNumbers, isFalse);
      expect(store.wordWrap, isTrue);
      // The values that were not stored keep their default.
      expect(store.codeFolding, SettingsStore.defaultCodeFolding);
      expect(store.gitAuthorName, SettingsStore.defaultGitAuthorName);
    });

    test('reads a font size that was stored as an integer', () async {
      final InMemorySettingsBackend stored = InMemorySettingsBackend(
        values: <String, Object?>{SettingsStore.editorFontSizeKey: 17},
      );

      final SettingsStore store = SettingsStore(stored);

      // A value that was stored as an integer is still a valid size.
      expect(store.editorFontSize, 17);
    });

    test('clear() resets every setting to its default', () async {
      final SettingsStore store = SettingsStore(backend);

      await store.setThemeId('nord');
      await store.setEditorFontSize(18);
      await store.setTerminalFontSize(16);
      await store.setFontFamily('hack');
      await store.setLineNumbers(false);
      await store.setCodeFolding(false);
      await store.setHighlightWhitespace(false);
      await store.setWordWrap(true);
      await store.setCursorBlink(false);
      await store.setShowExtraKeys(false);
      await store.setGitAuthorName('Ada Lovelace');
      await store.setGitAuthorEmail('ada@example.com');

      await store.clear();

      final SettingsStore reloaded = SettingsStore(backend);

      expect(reloaded.themeId, SettingsStore.defaultThemeId);
      expect(reloaded.editorFontSize, SettingsStore.defaultEditorFontSize);
      expect(reloaded.terminalFontSize, SettingsStore.defaultTerminalFontSize);
      expect(reloaded.fontFamily, SettingsStore.defaultFontFamily);
      expect(reloaded.lineNumbers, SettingsStore.defaultLineNumbers);
      expect(reloaded.codeFolding, SettingsStore.defaultCodeFolding);
      expect(
        reloaded.highlightWhitespace,
        SettingsStore.defaultHighlightWhitespace,
      );
      expect(reloaded.wordWrap, SettingsStore.defaultWordWrap);
      expect(reloaded.cursorBlink, SettingsStore.defaultCursorBlink);
      expect(reloaded.showExtraKeys, SettingsStore.defaultShowExtraKeys);
      expect(reloaded.gitAuthorName, SettingsStore.defaultGitAuthorName);
      expect(reloaded.gitAuthorEmail, SettingsStore.defaultGitAuthorEmail);
    });

    test('clamps the font sizes to the supported range', () async {
      final SettingsStore store = SettingsStore(backend);

      await store.setEditorFontSize(99);
      await store.setTerminalFontSize(1);

      expect(store.editorFontSize, SettingsStore.maxEditorFontSize);
      expect(store.terminalFontSize, SettingsStore.minTerminalFontSize);
    });

    test('reports a failing write without losing the old value', () async {
      final SettingsStore store = SettingsStore(backend);
      await store.setThemeId('nord');

      backend.failWrites = true;
      await store.setThemeId('dracula');

      expect(store.lastError, isNotNull);
      expect(store.lastError, contains(SettingsStore.themeIdKey));
      // The failed write did not change the stored value.
      expect(SettingsStore(backend).themeId, 'nord');
    });

    test('persists the custom themes as color hex strings', () async {
      final SettingsStore store = SettingsStore(backend);
      const ThemePalette palette = ThemePalette(
        id: 'custom_one',
        name: 'Custom One',
        isDark: true,
        background: Color(0xFF0D1117),
        surface: Color(0xFF161B22),
        card: Color(0xFF21262D),
        primary: Color(0xFF58A6FF),
        accent: Color(0xFF1F6FEB),
        text: Color(0xFFF0F6FC),
        textDark: Color(0xFF8B949E),
        border: Color(0xFF30363D),
      );

      await store.setCustomThemes(<ThemePalette>[palette]);

      final SettingsStore reloaded = SettingsStore(backend);
      expect(reloaded.customThemes, hasLength(1));
      final ThemePalette restored = reloaded.customThemes.single;
      expect(restored.id, 'custom_one');
      expect(restored.name, 'Custom One');
      expect(restored.isDark, isTrue);
      expect(restored.background, const Color(0xFF0D1117));
      expect(restored.primary, const Color(0xFF58A6FF));
      expect(restored.error, const Color(0xFFF85149));
    });
  });

  group('SettingsStore temporary cache clearing', () {
    late Directory temporary;
    late Directory cache;
    late Directory support;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp(
        'rustdroid_store_temporary',
      );
      cache = await Directory.systemTemp.createTemp('rustdroid_store_cache');
      support = await Directory.systemTemp.createTemp(
        'rustdroid_store_support',
      );
    });

    tearDown(() async {
      if (await temporary.exists()) {
        await temporary.delete(recursive: true);
      }
      if (await cache.exists()) {
        await cache.delete(recursive: true);
      }
      if (await support.exists()) {
        await support.delete(recursive: true);
      }
    });

    test(
      'removes the downloaded toolchain archives and the cache contents',
      () async {
        final Directory downloads = Directory(
          p.join(temporary.path, kToolchainDownloadDirectoryName),
        );
        await downloads.create(recursive: true);
        final File archive = File(
          p.join(downloads.path, 'clang_toolchain.zip'),
        );
        await archive.writeAsString('archive');

        final File cached = File(p.join(cache.path, 'build.tmp'));
        await cached.writeAsString('cache');

        final SettingsStore store = SettingsStore(
          backend,
          temporaryDirectory: temporary,
          cacheDirectory: cache,
          supportDirectory: support,
        );

        final CacheClearReport report = await store.clearCacheWithReport();

        expect(report.isSuccess, isTrue);
        expect(report.removedSomething, isTrue);
        expect(report.errors, isEmpty);
        expect(await archive.exists(), isFalse);
        expect(await cached.exists(), isFalse);
        // The cache directory itself is kept.
        expect(await cache.exists(), isTrue);
      },
    );

    test(
      'removes the cache only once when the directories are the same',
      () async {
        // On Android the temporary directory and the cache directory are the
        // same directory, so the tree must not be walked and deleted twice.
        final Directory shared = await Directory.systemTemp.createTemp(
          'rustdroid_store_shared',
        );
        addTearDown(() async {
          if (await shared.exists()) {
            await shared.delete(recursive: true);
          }
        });

        final Directory downloads = Directory(
          p.join(shared.path, kToolchainDownloadDirectoryName),
        );
        await downloads.create(recursive: true);
        final File archive = File(
          p.join(downloads.path, 'clang_toolchain.zip'),
        );
        await archive.writeAsString('archive');

        final File cached = File(p.join(shared.path, 'build.tmp'));
        await cached.writeAsString('cache');

        final SettingsStore store = SettingsStore(
          backend,
          temporaryDirectory: shared,
          cacheDirectory: shared,
          supportDirectory: support,
        );

        final CacheClearReport report = await store.clearCacheWithReport();

        expect(report.isSuccess, isTrue);
        expect(report.errors, isEmpty);
        expect(await archive.exists(), isFalse);
        expect(await cached.exists(), isFalse);
        // The download directory is reported exactly once.
        final Iterable<String> downloadsRemoved = report.removedPaths.where(
          (String path) => p.basename(path) == kToolchainDownloadDirectoryName,
        );
        expect(downloadsRemoved, hasLength(1));
        // Every removed path is reported exactly once.
        expect(
          report.removedPaths.toSet(),
          hasLength(report.removedPaths.length),
        );
      },
    );

    test('never removes the installed toolchain', () async {
      final Directory toolchain = Directory(
        p.join(support.path, kToolchainInstallDirectoryName),
      );
      await toolchain.create(recursive: true);
      final File binary = File(p.join(toolchain.path, 'rustc'));
      await binary.writeAsString('binary');

      final SettingsStore store = SettingsStore(
        backend,
        temporaryDirectory: temporary,
        cacheDirectory: cache,
        supportDirectory: support,
      );

      final CacheClearReport report = await store.clearCacheWithReport();

      expect(report.isSuccess, isTrue);
      expect(await binary.exists(), isTrue);
      // The toolchain lives in the toolchain directory of the support
      // directory.
      expect((await store.installDirectory()).path, toolchain.path);
    });

    test('never removes a toolchain inside the cache directory', () async {
      final Directory supportInCache = Directory(p.join(cache.path, 'files'));
      await supportInCache.create(recursive: true);
      final Directory toolchain = Directory(
        p.join(supportInCache.path, kToolchainInstallDirectoryName),
      );
      await toolchain.create(recursive: true);
      final File binary = File(p.join(toolchain.path, 'rustc'));
      await binary.writeAsString('binary');

      final File cached = File(p.join(cache.path, 'build.tmp'));
      await cached.writeAsString('cache');

      final SettingsStore store = SettingsStore(
        backend,
        temporaryDirectory: temporary,
        cacheDirectory: cache,
        supportDirectory: supportInCache,
      );

      final CacheClearReport report = await store.clearCacheWithReport();

      expect(report.isSuccess, isTrue);
      expect(report.errors, isEmpty);
      // The installed toolchain and the permanent data survive.
      expect(await binary.exists(), isTrue);
      expect(await supportInCache.exists(), isTrue);
      // The cache itself is still cleared.
      expect(await cached.exists(), isFalse);
    });

    test('never removes the configured install directory', () async {
      // The directory is nested so the cache target is its parent: deleting
      // the parent would delete the toolchain with it.
      final Directory parent = Directory(p.join(cache.path, 'nested'));
      final Directory toolchain = Directory(p.join(parent.path, 'toolchain'));
      await toolchain.create(recursive: true);
      final File binary = File(p.join(toolchain.path, 'rustc'));
      await binary.writeAsString('binary');

      final File cached = File(p.join(cache.path, 'build.tmp'));
      await cached.writeAsString('cache');

      final SettingsStore store = SettingsStore(
        backend,
        temporaryDirectory: temporary,
        cacheDirectory: cache,
        supportDirectory: support,
      );
      await store.setToolchainInstallDir(toolchain.path);

      final CacheClearReport report = await store.clearCacheWithReport();

      expect(report.isSuccess, isTrue);
      expect(report.errors, isEmpty);
      // The configured toolchain survives, the rest of the cache is cleared.
      expect(await binary.exists(), isTrue);
      expect(await cached.exists(), isFalse);
    });

    test('resolves the configured install directory', () async {
      final Directory custom = Directory(p.join(support.path, 'custom'));

      final SettingsStore store = SettingsStore(
        backend,
        supportDirectory: support,
      );
      await store.setToolchainInstallDir(custom.path);

      expect((await store.installDirectory()).path, p.normalize(custom.path));
    });

    test('ignores a relative install directory', () async {
      final SettingsStore store = SettingsStore(
        backend,
        supportDirectory: support,
      );
      await store.setToolchainInstallDir('relative/toolchain');

      expect(
        (await store.installDirectory()).path,
        p.join(support.path, kToolchainInstallDirectoryName),
      );
    });

    test('reports that there is nothing to clear', () async {
      final SettingsStore store = SettingsStore(
        backend,
        temporaryDirectory: temporary,
        cacheDirectory: cache,
        supportDirectory: support,
      );

      final CacheClearReport report = await store.clearCacheWithReport();

      expect(report.isSuccess, isTrue);
      expect(report.removedSomething, isFalse);
      expect(report.removedPaths, isEmpty);
      expect(report.errors, isEmpty);
    });
  });
}
