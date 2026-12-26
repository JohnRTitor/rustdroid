import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/providers.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_paths_service.dart';
import '../../../core/services/secret_store.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/services/storage_permissions_bridge.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../src/rust/api/lsp.dart' as lsp_api;
import '../../../src/rust/api/settings.dart' as settings_model;
import '../../toolchain/controllers/toolchain_controller.dart';
import '../../toolchain/models/toolchain_release.dart';
import '../../toolchain/services/toolchain_release_service.dart';

part 'settings_providers.g.dart';

final Logger _log = appLogger('settings.providers');

const Object _unset = Object();

/// Optional startup error message shown on the Settings hub when persisted
/// settings could not be read and defaults are active.
@Riverpod(keepAlive: true)
String? settingsLoadError(Ref ref) => null;

/// Factory seam for creating [ToolchainReleaseService] instances.
@Riverpod(keepAlive: true)
ToolchainReleaseService Function(String repository, String? token)
toolchainReleaseServiceFactory(Ref ref) =>
    (String repository, String? token) =>
        ToolchainReleaseService(repository: repository, token: token);

// ---------------------------------------------------------------------------
// Appearance settings
// ---------------------------------------------------------------------------

class AppearanceSettingsState {
  const AppearanceSettingsState({
    required this.themeId,
    required this.fontFamily,
    required this.editorFontSize,
  });

  final String themeId;
  final String fontFamily;
  final double editorFontSize;

  AppearanceSettingsState copyWith({
    String? themeId,
    String? fontFamily,
    double? editorFontSize,
  }) => AppearanceSettingsState(
    themeId: themeId ?? this.themeId,
    fontFamily: fontFamily ?? this.fontFamily,
    editorFontSize: editorFontSize ?? this.editorFontSize,
  );
}

@Riverpod(keepAlive: true)
class AppearanceSettings extends _$AppearanceSettings {
  static const List<String> allowedFontFamilies = <String>[
    'monospace',
    'jetBrainsMono',
  ];

  @override
  AppearanceSettingsState build() {
    final store = ref.watch(settingsStoreProvider);
    final customThemes = ref.read(customThemesProvider);
    final family = allowedFontFamilies.contains(store.fontFamily)
        ? store.fontFamily
        : SettingsStore.defaultFontFamily;
    return AppearanceSettingsState(
      themeId: AppThemes.getTheme(store.themeId, customThemes: customThemes).id,
      fontFamily: family,
      editorFontSize: store.editorFontSize,
    );
  }

  void setTheme(String themeId) {
    state = state.copyWith(themeId: themeId);
    ref.read(themeIdProvider.notifier).select(themeId);
    unawaited(
      ref.read(settingsStoreProvider).setThemeId(themeId).catchError((
        Object error,
      ) {
        _log.warning('Could not persist theme id: $error');
      }),
    );
  }

  void setFontFamily(String family) {
    final resolved = allowedFontFamilies.contains(family)
        ? family
        : SettingsStore.defaultFontFamily;
    state = state.copyWith(fontFamily: resolved);
    unawaited(
      ref.read(settingsStoreProvider).setFontFamily(resolved).catchError((
        Object error,
      ) {
        _log.warning('Could not persist font family: $error');
      }),
    );
  }

  void setEditorFontSize(double size) {
    state = state.copyWith(editorFontSize: size);
    unawaited(
      ref.read(settingsStoreProvider).setEditorFontSize(size).catchError((
        Object error,
      ) {
        _log.warning('Could not persist editor font size: $error');
      }),
    );
  }

  void addCustomTheme(ThemePalette palette) {
    ref.read(customThemesProvider.notifier).add(palette);
    setTheme(palette.id);
  }
}

// ---------------------------------------------------------------------------
// Mobile layout, sizing, handedness, and bar settings
// ---------------------------------------------------------------------------

class LayoutSettingsState {
  const LayoutSettingsState({
    required this.uiSize,
    required this.editorBarLayout,
    required this.editorBarHeight,
    required this.terminalKeysLayout,
    required this.terminalBarHeight,
    required this.handedness,
    required this.statusFooterMode,
    required this.footerShowDiagnostics,
    required this.footerShowCursor,
    required this.footerShowEncoding,
    required this.footerShowLsp,
    required this.footerShowLanguage,
  });

  final AppUiSize uiSize;
  final EditorBarLayout editorBarLayout;
  final double editorBarHeight;
  final TerminalKeysLayout terminalKeysLayout;
  final double terminalBarHeight;
  final AppHandedness handedness;
  final StatusFooterMode statusFooterMode;
  final bool footerShowDiagnostics;
  final bool footerShowCursor;
  final bool footerShowEncoding;
  final bool footerShowLsp;
  final bool footerShowLanguage;

  AppUiMetrics toMetrics() => AppUiMetrics.fromSettings(
    uiSize: uiSize,
    editorBarLayout: editorBarLayout,
    editorBarHeightOverride: editorBarHeight,
    terminalKeysLayout: terminalKeysLayout,
    terminalBarHeightOverride: terminalBarHeight,
    handedness: handedness,
    statusFooterMode: statusFooterMode,
    footerShowDiagnostics: footerShowDiagnostics,
    footerShowCursor: footerShowCursor,
    footerShowEncoding: footerShowEncoding,
    footerShowLsp: footerShowLsp,
    footerShowLanguage: footerShowLanguage,
  );

  String get summary =>
      '${uiSize.label} · ${handedness.isLeft ? 'Left' : 'Right'} · ${_shortEditorLayout(editorBarLayout)}';

  static String _shortEditorLayout(EditorBarLayout layout) => switch (layout) {
    EditorBarLayout.unified => 'Unified',
    EditorBarLayout.splitActionsTop => 'Split',
    EditorBarLayout.splitSymbolsTop => 'Split',
    EditorBarLayout.thumbDock => 'Dock',
  };

  LayoutSettingsState copyWith({
    AppUiSize? uiSize,
    EditorBarLayout? editorBarLayout,
    double? editorBarHeight,
    TerminalKeysLayout? terminalKeysLayout,
    double? terminalBarHeight,
    AppHandedness? handedness,
    StatusFooterMode? statusFooterMode,
    bool? footerShowDiagnostics,
    bool? footerShowCursor,
    bool? footerShowEncoding,
    bool? footerShowLsp,
    bool? footerShowLanguage,
  }) => LayoutSettingsState(
    uiSize: uiSize ?? this.uiSize,
    editorBarLayout: editorBarLayout ?? this.editorBarLayout,
    editorBarHeight: editorBarHeight ?? this.editorBarHeight,
    terminalKeysLayout: terminalKeysLayout ?? this.terminalKeysLayout,
    terminalBarHeight: terminalBarHeight ?? this.terminalBarHeight,
    handedness: handedness ?? this.handedness,
    statusFooterMode: statusFooterMode ?? this.statusFooterMode,
    footerShowDiagnostics: footerShowDiagnostics ?? this.footerShowDiagnostics,
    footerShowCursor: footerShowCursor ?? this.footerShowCursor,
    footerShowEncoding: footerShowEncoding ?? this.footerShowEncoding,
    footerShowLsp: footerShowLsp ?? this.footerShowLsp,
    footerShowLanguage: footerShowLanguage ?? this.footerShowLanguage,
  );
}

@Riverpod(keepAlive: true)
class LayoutSettings extends _$LayoutSettings {
  @override
  LayoutSettingsState build() {
    final store = ref.watch(settingsStoreProvider);
    return LayoutSettingsState(
      uiSize: AppUiSize.fromStorage(store.layoutUiSize),
      editorBarLayout: EditorBarLayout.fromStorage(store.layoutEditorBarLayout),
      editorBarHeight: store.layoutEditorBarHeight,
      terminalKeysLayout: TerminalKeysLayout.fromStorage(
        store.layoutTerminalKeysLayout,
      ),
      terminalBarHeight: store.layoutTerminalBarHeight,
      handedness: AppHandedness.fromStorage(store.layoutHandedness),
      statusFooterMode: StatusFooterMode.fromStorage(
        store.layoutStatusFooterMode,
      ),
      footerShowDiagnostics: store.layoutFooterShowDiagnostics,
      footerShowCursor: store.layoutFooterShowCursor,
      footerShowEncoding: store.layoutFooterShowEncoding,
      footerShowLsp: store.layoutFooterShowLsp,
      footerShowLanguage: store.layoutFooterShowLanguage,
    );
  }

  void _persist(Future<void> Function(SettingsStore store) action) {
    unawaited(
      action(ref.read(settingsStoreProvider)).catchError((Object error) {
        _log.warning('Could not persist layout setting: $error');
      }),
    );
  }

  void setUiSize(AppUiSize value) {
    state = state.copyWith(uiSize: value);
    _persist((s) => s.setLayoutUiSize(value.storageKey));
  }

  void setEditorBarLayout(EditorBarLayout value) {
    state = state.copyWith(editorBarLayout: value);
    _persist((s) => s.setLayoutEditorBarLayout(value.storageKey));
  }

  void setEditorBarHeight(double value) {
    final normalized = value <= 0
        ? 0.0
        : value.clamp(
            SettingsStore.minLayoutBarHeight,
            SettingsStore.maxLayoutBarHeight,
          );
    state = state.copyWith(editorBarHeight: normalized);
    _persist((s) => s.setLayoutEditorBarHeight(normalized));
  }

  void setTerminalKeysLayout(TerminalKeysLayout value) {
    state = state.copyWith(terminalKeysLayout: value);
    _persist((s) => s.setLayoutTerminalKeysLayout(value.storageKey));
  }

  void setTerminalBarHeight(double value) {
    final normalized = value <= 0
        ? 0.0
        : value.clamp(
            SettingsStore.minLayoutBarHeight,
            SettingsStore.maxLayoutBarHeight,
          );
    state = state.copyWith(terminalBarHeight: normalized);
    _persist((s) => s.setLayoutTerminalBarHeight(normalized));
  }

  void setHandedness(AppHandedness value) {
    state = state.copyWith(handedness: value);
    _persist((s) => s.setLayoutHandedness(value.storageKey));
  }

  void setStatusFooterMode(StatusFooterMode value) {
    state = state.copyWith(statusFooterMode: value);
    _persist((s) => s.setLayoutStatusFooterMode(value.storageKey));
  }

  void setFooterShowDiagnostics(bool value) {
    state = state.copyWith(footerShowDiagnostics: value);
    _persist((s) => s.setLayoutFooterShowDiagnostics(value));
  }

  void setFooterShowCursor(bool value) {
    state = state.copyWith(footerShowCursor: value);
    _persist((s) => s.setLayoutFooterShowCursor(value));
  }

  void setFooterShowEncoding(bool value) {
    state = state.copyWith(footerShowEncoding: value);
    _persist((s) => s.setLayoutFooterShowEncoding(value));
  }

  void setFooterShowLsp(bool value) {
    state = state.copyWith(footerShowLsp: value);
    _persist((s) => s.setLayoutFooterShowLsp(value));
  }

  void setFooterShowLanguage(bool value) {
    state = state.copyWith(footerShowLanguage: value);
    _persist((s) => s.setLayoutFooterShowLanguage(value));
  }

  void resetDefaults() {
    setUiSize(AppUiSize.comfortable);
    setEditorBarLayout(EditorBarLayout.splitSymbolsTop);
    setEditorBarHeight(0.0);
    setTerminalKeysLayout(TerminalKeysLayout.twoRow);
    setTerminalBarHeight(0.0);
    setHandedness(AppHandedness.right);
    setStatusFooterMode(StatusFooterMode.normal);
    setFooterShowDiagnostics(true);
    setFooterShowCursor(true);
    setFooterShowEncoding(true);
    setFooterShowLsp(true);
    setFooterShowLanguage(true);
  }
}

// ---------------------------------------------------------------------------
// Editor settings
// ---------------------------------------------------------------------------

class EditorSettingsState {
  static const int totalCount = 10;

  const EditorSettingsState({
    required this.lineNumbers,
    required this.codeFolding,
    this.indentGuides = SettingsStore.defaultIndentGuides,
    required this.bracketMatching,
    required this.highlightWhitespace,
    required this.wordWrap,
    required this.autocomplete,
    required this.hideDotfiles,
    required this.activeLine,
    required this.autoCloseBrackets,
  });

  final bool lineNumbers;
  final bool codeFolding;
  final bool indentGuides;
  final bool bracketMatching;
  final bool highlightWhitespace;
  final bool wordWrap;
  final bool autocomplete;
  final bool hideDotfiles;
  final bool activeLine;
  final bool autoCloseBrackets;

  int get enabledCount => [
    lineNumbers,
    codeFolding,
    indentGuides,
    bracketMatching,
    highlightWhitespace,
    autocomplete,
    hideDotfiles,
    wordWrap,
    activeLine,
    autoCloseBrackets,
  ].where((v) => v).length;

  EditorSettingsState copyWith({
    bool? lineNumbers,
    bool? codeFolding,
    bool? indentGuides,
    bool? bracketMatching,
    bool? highlightWhitespace,
    bool? wordWrap,
    bool? autocomplete,
    bool? hideDotfiles,
    bool? activeLine,
    bool? autoCloseBrackets,
  }) => EditorSettingsState(
    lineNumbers: lineNumbers ?? this.lineNumbers,
    codeFolding: codeFolding ?? this.codeFolding,
    indentGuides: indentGuides ?? this.indentGuides,
    bracketMatching: bracketMatching ?? this.bracketMatching,
    highlightWhitespace: highlightWhitespace ?? this.highlightWhitespace,
    wordWrap: wordWrap ?? this.wordWrap,
    autocomplete: autocomplete ?? this.autocomplete,
    hideDotfiles: hideDotfiles ?? this.hideDotfiles,
    activeLine: activeLine ?? this.activeLine,
    autoCloseBrackets: autoCloseBrackets ?? this.autoCloseBrackets,
  );
}

@Riverpod(keepAlive: true)
class EditorSettings extends _$EditorSettings {
  @override
  EditorSettingsState build() {
    final store = ref.watch(settingsStoreProvider);
    return EditorSettingsState(
      lineNumbers: store.lineNumbers,
      codeFolding: store.codeFolding,
      indentGuides: store.indentGuides,
      bracketMatching: store.bracketMatching,
      highlightWhitespace: store.highlightWhitespace,
      wordWrap: store.wordWrap,
      autocomplete: store.autocomplete,
      hideDotfiles: store.hideDotfiles,
      activeLine: store.activeLine,
      autoCloseBrackets: store.autoCloseBrackets,
    );
  }

  void _persist(Future<void> Function(SettingsStore store) action) {
    unawaited(
      action(ref.read(settingsStoreProvider)).catchError((Object error) {
        _log.warning('Could not persist editor setting: $error');
      }),
    );
  }

  void setLineNumbers(bool value) {
    state = state.copyWith(lineNumbers: value);
    _persist((s) => s.setLineNumbers(value));
  }

  void setCodeFolding(bool value) {
    state = state.copyWith(codeFolding: value);
    _persist((s) => s.setCodeFolding(value));
  }

  void setIndentGuides(bool value) {
    state = state.copyWith(indentGuides: value);
    _persist((s) => s.setIndentGuides(value));
  }

  void setBracketMatching(bool value) {
    state = state.copyWith(bracketMatching: value);
    _persist((s) => s.setBracketMatching(value));
  }

  void setHighlightWhitespace(bool value) {
    state = state.copyWith(highlightWhitespace: value);
    _persist((s) => s.setHighlightWhitespace(value));
  }

  void setWordWrap(bool value) {
    state = state.copyWith(wordWrap: value);
    _persist((s) => s.setWordWrap(value));
  }

  void setAutocomplete(bool value) {
    state = state.copyWith(autocomplete: value);
    _persist((s) => s.setAutocomplete(value));
  }

  void setHideDotfiles(bool value) {
    state = state.copyWith(hideDotfiles: value);
    _persist((s) => s.setHideDotfiles(value));
  }

  void setActiveLine(bool value) {
    state = state.copyWith(activeLine: value);
    _persist((s) => s.setActiveLine(value));
  }

  void setAutoCloseBrackets(bool value) {
    state = state.copyWith(autoCloseBrackets: value);
    _persist((s) => s.setAutoCloseBrackets(value));
  }
}

// ---------------------------------------------------------------------------
// Terminal settings (shared by TerminalSettingsPage and TerminalSettingsDialog)
// ---------------------------------------------------------------------------

class TerminalSettingsState {
  const TerminalSettingsState({
    required this.fontSize,
    required this.themeId,
    required this.cursorBlink,
    required this.showExtraKeys,
    this.showPathStrip = SettingsStore.defaultShowPathStrip,
    this.defaultCwd = '',
    this.cwdPresets = const <settings_model.TerminalCwdPreset>[],
  });

  final double fontSize;
  final String themeId;
  final bool cursorBlink;
  final bool showExtraKeys;
  final bool showPathStrip;
  final String defaultCwd;
  final List<settings_model.TerminalCwdPreset> cwdPresets;

  TerminalSettingsState copyWith({
    double? fontSize,
    String? themeId,
    bool? cursorBlink,
    bool? showExtraKeys,
    bool? showPathStrip,
    String? defaultCwd,
    List<settings_model.TerminalCwdPreset>? cwdPresets,
  }) => TerminalSettingsState(
    fontSize: fontSize ?? this.fontSize,
    themeId: themeId ?? this.themeId,
    cursorBlink: cursorBlink ?? this.cursorBlink,
    showExtraKeys: showExtraKeys ?? this.showExtraKeys,
    showPathStrip: showPathStrip ?? this.showPathStrip,
    defaultCwd: defaultCwd ?? this.defaultCwd,
    cwdPresets: cwdPresets ?? this.cwdPresets,
  );
}

@Riverpod(keepAlive: true)
class TerminalSettings extends _$TerminalSettings {
  @override
  TerminalSettingsState build() {
    final store = ref.watch(settingsStoreProvider);
    return TerminalSettingsState(
      fontSize: store.terminalFontSize,
      themeId: store.terminalTheme,
      cursorBlink: store.cursorBlink,
      showExtraKeys: store.showExtraKeys,
      showPathStrip: store.showPathStrip,
      defaultCwd: store.terminalDefaultCwd,
      cwdPresets: store.terminalCwdPresets,
    );
  }

  void _persist(Future<void> Function(SettingsStore store) action) {
    unawaited(
      action(ref.read(settingsStoreProvider)).catchError((Object error) {
        _log.warning('Could not persist terminal setting: $error');
      }),
    );
  }

  void setFontSize(double size) {
    state = state.copyWith(fontSize: size);
    _persist((s) => s.setTerminalFontSize(size));
  }

  void setThemeId(String id) {
    state = state.copyWith(themeId: id);
    _persist((s) => s.setTerminalTheme(id));
  }

  void setCursorBlink(bool value) {
    state = state.copyWith(cursorBlink: value);
    _persist((s) => s.setCursorBlink(value));
  }

  void setShowExtraKeys(bool value) {
    state = state.copyWith(showExtraKeys: value);
    _persist((s) => s.setShowExtraKeys(value));
  }

  void setShowPathStrip(bool value) {
    state = state.copyWith(showPathStrip: value);
    _persist((s) => s.setShowPathStrip(value));
  }

  void setDefaultCwd(String cwd) {
    final trimmed = cwd.trim();
    state = state.copyWith(defaultCwd: trimmed);
    _persist((s) => s.setTerminalDefaultCwd(trimmed));
  }

  void addCwdPreset({required String label, required String path}) {
    final trimmedLabel = label.trim();
    final trimmedPath = path.trim();
    if (trimmedLabel.isEmpty || trimmedPath.isEmpty) return;
    final id = 'preset_${DateTime.now().microsecondsSinceEpoch}';
    final next = List<settings_model.TerminalCwdPreset>.unmodifiable([
      ...state.cwdPresets,
      settings_model.TerminalCwdPreset(
        id: id,
        label: trimmedLabel,
        path: trimmedPath,
      ),
    ]);
    state = state.copyWith(cwdPresets: next);
    _persist((s) => s.setTerminalCwdPresets(next));
  }

  void updateCwdPreset({
    required String id,
    required String label,
    required String path,
  }) {
    final trimmedLabel = label.trim();
    final trimmedPath = path.trim();
    if (trimmedLabel.isEmpty || trimmedPath.isEmpty) return;
    final next = List<settings_model.TerminalCwdPreset>.unmodifiable([
      for (final preset in state.cwdPresets)
        if (preset.id == id)
          settings_model.TerminalCwdPreset(
            id: id,
            label: trimmedLabel,
            path: trimmedPath,
          )
        else
          preset,
    ]);
    state = state.copyWith(cwdPresets: next);
    _persist((s) => s.setTerminalCwdPresets(next));
  }

  void removeCwdPreset(String id) {
    final next = List<settings_model.TerminalCwdPreset>.unmodifiable([
      for (final preset in state.cwdPresets)
        if (preset.id != id) preset,
    ]);
    state = state.copyWith(cwdPresets: next);
    _persist((s) => s.setTerminalCwdPresets(next));
  }

  void resetDefaults() {
    setFontSize(SettingsStore.defaultTerminalFontSize);
    setThemeId(SettingsStore.defaultTerminalThemeId);
    setCursorBlink(SettingsStore.defaultCursorBlink);
    setShowExtraKeys(SettingsStore.defaultShowExtraKeys);
    setShowPathStrip(SettingsStore.defaultShowPathStrip);
  }
}

// ---------------------------------------------------------------------------
// Git identity & GitHub token
// ---------------------------------------------------------------------------

class GitIdentityState {
  const GitIdentityState({required this.authorName, required this.authorEmail});

  final String authorName;
  final String authorEmail;

  GitIdentityState copyWith({String? authorName, String? authorEmail}) =>
      GitIdentityState(
        authorName: authorName ?? this.authorName,
        authorEmail: authorEmail ?? this.authorEmail,
      );
}

@Riverpod(keepAlive: true)
class GitIdentity extends _$GitIdentity {
  @override
  GitIdentityState build() {
    final store = ref.watch(settingsStoreProvider);
    return GitIdentityState(
      authorName: store.gitAuthorName,
      authorEmail: store.gitAuthorEmail,
    );
  }

  void setAuthorName(String name) {
    state = state.copyWith(authorName: name);
    unawaited(
      ref.read(settingsStoreProvider).setGitAuthorName(name).catchError((
        Object error,
      ) {
        _log.warning('Could not persist git author name: $error');
      }),
    );
  }

  void setAuthorEmail(String email) {
    state = state.copyWith(authorEmail: email);
    unawaited(
      ref.read(settingsStoreProvider).setGitAuthorEmail(email).catchError((
        Object error,
      ) {
        _log.warning('Could not persist git author email: $error');
      }),
    );
  }
}

@Riverpod(keepAlive: true)
class GithubToken extends _$GithubToken {
  bool _loaded = false;

  @override
  Future<String?> build() async {
    _loaded = false;
    try {
      final token = await SecretStore.shared.readStrict(SecretKey.githubPat);
      _loaded = true;
      return token;
    } catch (error) {
      _log.warning(
        'Could not read the stored GitHub token (${error.runtimeType}).',
      );
      return null;
    }
  }

  /// Persists [rawToken] submitted by the user.
  ///
  /// An empty submission before the stored token finished loading is ignored
  /// so it cannot accidentally overwrite an existing secret.
  void saveSubmitted(String rawToken) {
    final token = rawToken.trim();
    if (!_loaded && token.isEmpty) return;
    if (_loaded && token == (state.value ?? '')) return;
    _loaded = true;
    state = AsyncData(token.isEmpty ? null : token);
    if (token.isEmpty) {
      unawaited(SecretStore.shared.clearGithubToken());
    } else {
      unawaited(SecretStore.shared.setGithubPat(token));
    }
  }

  /// Stores a freshly authenticated [token] from GitHub device flow.
  Future<void> setToken(String token) async {
    final trimmed = token.trim();
    _loaded = true;
    state = AsyncData(trimmed.isEmpty ? null : trimmed);
    if (trimmed.isEmpty) {
      await SecretStore.shared.clearGithubToken();
    } else {
      await SecretStore.shared.setGithubPat(trimmed);
    }
  }

  /// Clears any stored GitHub token.
  void clear() {
    _loaded = true;
    state = const AsyncData(null);
    unawaited(SecretStore.shared.clearGithubToken());
  }
}

// ---------------------------------------------------------------------------
// Toolchain overrides
// ---------------------------------------------------------------------------

class ToolchainOverridesState {
  const ToolchainOverridesState({
    required this.repo,
    required this.tag,
    required this.installDir,
    required this.useGithubToken,
    this.maxConcurrentDownloads = SettingsStore.defaultMaxConcurrentDownloads,
    this.keepDownloadedArchives = SettingsStore.defaultKeepDownloadedArchives,
    this.releases = const <ToolchainReleaseRef>[],
    this.loadedRepository,
    this.isLoading = false,
    this.error,
    this.repoError,
    this.installDirError,
  });

  final String repo;
  final String tag;
  final String installDir;
  final bool useGithubToken;
  final int maxConcurrentDownloads;
  final bool keepDownloadedArchives;
  final List<ToolchainReleaseRef> releases;
  final String? loadedRepository;
  final bool isLoading;
  final String? error;
  final String? repoError;
  final String? installDirError;

  String get effectiveRepo =>
      repo.trim().isEmpty ? kToolchainReleaseRepository : repo.trim();

  String? get latestReleaseTag {
    for (final release in releases) {
      if (!release.isPrerelease) return release.tag;
    }
    return null;
  }

  bool hasCustomOverrides(String? defaultInstallDir) {
    final trimmedRepo = repo.trim();
    final trimmedDir = installDir.trim();
    final isDefaultRepo =
        trimmedRepo.isEmpty || trimmedRepo == kToolchainReleaseRepository;
    final isDefaultDir =
        trimmedDir.isEmpty ||
        (defaultInstallDir != null &&
            p.equals(p.normalize(trimmedDir), p.normalize(defaultInstallDir)));
    return !isDefaultRepo || !isDefaultDir || tag.isNotEmpty || useGithubToken;
  }

  ToolchainOverridesState copyWith({
    String? repo,
    String? tag,
    String? installDir,
    bool? useGithubToken,
    int? maxConcurrentDownloads,
    bool? keepDownloadedArchives,
    List<ToolchainReleaseRef>? releases,
    Object? loadedRepository = _unset,
    bool? isLoading,
    Object? error = _unset,
    Object? repoError = _unset,
    Object? installDirError = _unset,
  }) => ToolchainOverridesState(
    repo: repo ?? this.repo,
    tag: tag ?? this.tag,
    installDir: installDir ?? this.installDir,
    useGithubToken: useGithubToken ?? this.useGithubToken,
    maxConcurrentDownloads:
        maxConcurrentDownloads ?? this.maxConcurrentDownloads,
    keepDownloadedArchives:
        keepDownloadedArchives ?? this.keepDownloadedArchives,
    releases: releases ?? this.releases,
    loadedRepository: identical(loadedRepository, _unset)
        ? this.loadedRepository
        : loadedRepository as String?,
    isLoading: isLoading ?? this.isLoading,
    error: identical(error, _unset) ? this.error : error as String?,
    repoError: identical(repoError, _unset)
        ? this.repoError
        : repoError as String?,
    installDirError: identical(installDirError, _unset)
        ? this.installDirError
        : installDirError as String?,
  );
}

@Riverpod(keepAlive: true)
class ToolchainOverrides extends _$ToolchainOverrides {
  int _releaseRequest = 0;

  @override
  ToolchainOverridesState build() {
    final store = ref.watch(settingsStoreProvider);
    final repo = store.toolchainRepo.trim();
    final installDir = store.toolchainInstallDir.trim();
    return ToolchainOverridesState(
      repo: repo.isEmpty ? kToolchainReleaseRepository : repo,
      tag: store.toolchainReleaseTag.trim(),
      installDir: installDir.isNotEmpty
          ? installDir
          : (AppPathsService.currentOrNull?.toolchainDir.path ?? ''),
      useGithubToken: store.useGithubTokenForReleases,
      maxConcurrentDownloads: store.maxConcurrentDownloads,
      keepDownloadedArchives: store.keepDownloadedArchives,
    );
  }

  String? get defaultInstallDir =>
      AppPathsService.currentOrNull?.defaultToolchainDir.path;

  void _persist(Future<void> Function(SettingsStore store) action) {
    unawaited(
      action(ref.read(settingsStoreProvider)).catchError((Object error) {
        _log.warning('Could not persist toolchain override: $error');
      }),
    );
  }

  String? setRepo(String rawRepo) {
    final value = rawRepo.trim();
    if (value.isNotEmpty && !isValidToolchainRepositorySlug(value)) {
      const error = 'Expected the "owner/repo" form.';
      state = state.copyWith(repoError: error);
      return error;
    }

    final effective = value.isEmpty ? kToolchainReleaseRepository : value;
    final stored = value == kToolchainReleaseRepository ? '' : value;
    final repoChanged =
        state.loadedRepository != null && state.loadedRepository != effective;

    if (repoChanged) {
      _releaseRequest++;
    }

    state = state.copyWith(
      repo: effective,
      repoError: null,
      releases: repoChanged ? const <ToolchainReleaseRef>[] : state.releases,
      loadedRepository: repoChanged ? null : state.loadedRepository,
      error: repoChanged ? null : state.error,
      isLoading: repoChanged ? false : state.isLoading,
    );

    final store = ref.read(settingsStoreProvider);
    if (store.toolchainRepo != stored) {
      _persist((s) => s.setToolchainRepo(stored));
    }
    return null;
  }

  String? setInstallDir(String rawDir) {
    final value = rawDir.trim();
    if (value.isNotEmpty &&
        !AppPathsService.isUsableToolchainDirectory(value)) {
      const error = 'Choose an absolute directory inside the app storage.';
      state = state.copyWith(installDirError: error);
      return error;
    }

    final defaultPath = defaultInstallDir;
    final isDefault =
        value.isEmpty ||
        (defaultPath != null &&
            p.equals(p.normalize(value), p.normalize(defaultPath)));
    final stored = isDefault ? '' : value;
    final store = ref.read(settingsStoreProvider);
    final changed = store.toolchainInstallDir != stored;

    state = state.copyWith(
      installDir: isDefault ? (defaultPath ?? '') : value,
      installDirError: null,
    );
    unawaited(AppPathsService.applyToolchainDirectory(stored));
    if (changed) {
      ref
          .read(toolchainControllerProvider.notifier)
          .loadToolchainInfo(force: true);
      _persist((s) => s.setToolchainInstallDir(stored));
    }
    return null;
  }

  void setReleaseTag(String tag) {
    state = state.copyWith(tag: tag);
    _persist((s) => s.setToolchainReleaseTag(tag));
  }

  void setUseGithubToken(bool value) {
    state = state.copyWith(useGithubToken: value);
    _persist((s) => s.setUseGithubTokenForReleases(value));
  }

  void setMaxConcurrentDownloads(int value) {
    final clamped = value.clamp(
      SettingsStore.minMaxConcurrentDownloads,
      SettingsStore.maxMaxConcurrentDownloads,
    );
    state = state.copyWith(maxConcurrentDownloads: clamped);
    _persist((s) => s.setMaxConcurrentDownloads(clamped));
  }

  void setKeepDownloadedArchives(bool value) {
    state = state.copyWith(keepDownloadedArchives: value);
    _persist((s) => s.setKeepDownloadedArchives(value));
  }

  Future<String?> loadReleases({String? pendingRepo}) async {
    if (pendingRepo != null) {
      final repoErr = setRepo(pendingRepo);
      if (repoErr != null) {
        const error = 'Fix the repository first: expected "owner/repo".';
        state = state.copyWith(error: error);
        return error;
      }
    }
    final repository = state.effectiveRepo;
    if (!isValidToolchainRepositorySlug(repository)) {
      const error = 'Fix the repository first: expected "owner/repo".';
      state = state.copyWith(error: error);
      return error;
    }

    final request = ++_releaseRequest;
    state = state.copyWith(isLoading: true, error: null);

    String? token;
    if (state.useGithubToken) {
      try {
        token = await SecretStore.shared.githubToken();
      } catch (error) {
        _log.warning('Could not read the GitHub token: ${error.runtimeType}');
      }
    }

    final factory = ref.read(toolchainReleaseServiceFactoryProvider);
    final service = factory(repository, token);
    try {
      final releases = await service.fetchAvailableReleaseTags();
      if (request != _releaseRequest) return null;
      state = state.copyWith(
        releases: releases,
        loadedRepository: repository,
        isLoading: false,
        error: null,
      );
      return null;
    } on ToolchainReleaseException catch (error) {
      if (request != _releaseRequest) return error.message;
      state = state.copyWith(error: error.message, isLoading: false);
      return error.message;
    } catch (error) {
      final message = 'The releases could not be loaded: $error';
      if (request != _releaseRequest) return message;
      state = state.copyWith(error: message, isLoading: false);
      return message;
    } finally {
      service.close();
    }
  }

  void reset() {
    _releaseRequest++;
    state = ToolchainOverridesState(
      repo: kToolchainReleaseRepository,
      tag: '',
      installDir: defaultInstallDir ?? '',
      useGithubToken: SettingsStore.defaultUseGithubTokenForReleases,
    );
    unawaited(AppPathsService.applyToolchainDirectory(''));
    _persist((s) => s.setToolchainRepo(''));
    _persist((s) => s.setToolchainReleaseTag(''));
    _persist((s) => s.setToolchainInstallDir(''));
    _persist(
      (s) => s.setUseGithubTokenForReleases(
        SettingsStore.defaultUseGithubTokenForReleases,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Storage access
// ---------------------------------------------------------------------------

class StorageAccessState {
  const StorageAccessState({
    this.hasPermission,
    required this.useExternalProjectsRoot,
  });

  final bool? hasPermission;
  final bool useExternalProjectsRoot;

  StorageAccessState copyWith({
    Object? hasPermission = _unset,
    bool? useExternalProjectsRoot,
  }) => StorageAccessState(
    hasPermission: identical(hasPermission, _unset)
        ? this.hasPermission
        : hasPermission as bool?,
    useExternalProjectsRoot:
        useExternalProjectsRoot ?? this.useExternalProjectsRoot,
  );
}

@Riverpod(keepAlive: true)
class StorageAccess extends _$StorageAccess {
  @override
  StorageAccessState build() {
    final store = ref.watch(settingsStoreProvider);
    return StorageAccessState(
      useExternalProjectsRoot: store.useExternalProjectsRoot,
    );
  }

  Future<void> refresh() async {
    final granted = await StoragePermissionsBridge.hasAllFilesAccess();
    state = state.copyWith(hasPermission: granted);
  }

  Future<bool> requestPermission() async {
    await StoragePermissionsBridge.requestAllFilesAccess();
    await refresh();
    return state.hasPermission == true;
  }

  Future<bool> setUseExternalProjectsRoot(bool value) async {
    if (value && state.hasPermission != true) {
      final granted = await requestPermission();
      if (!granted) return false;
    }
    state = state.copyWith(useExternalProjectsRoot: value);
    unawaited(
      ref
          .read(settingsStoreProvider)
          .setUseExternalProjectsRoot(value)
          .catchError((Object error) {
            _log.warning('Could not persist shared storage flag: $error');
          }),
    );
    await AppPathsService.applyProjectsRoot(value);
    return true;
  }
}

// ---------------------------------------------------------------------------
// Rust & Cargo global settings
// ---------------------------------------------------------------------------

class RustCargoSettingsState {
  const RustCargoSettingsState({
    required this.rustflags,
    required this.cargoJobs,
    required this.offline,
    required this.locked,
    required this.incremental,
    required this.checkCommand,
    required this.termColor,
    required this.termVerbose,
    required this.httpTimeoutSecs,
    required this.rustcWrapper,
    required this.rustBacktrace,
    required this.extraCargoArgs,
    required this.extraEnv,
  });

  final String rustflags;
  final int cargoJobs;
  final bool offline;
  final bool locked;
  final bool incremental;
  final String checkCommand;
  final String termColor;
  final bool termVerbose;
  final int httpTimeoutSecs;
  final String rustcWrapper;
  final String rustBacktrace;
  final String extraCargoArgs;
  final String extraEnv;

  String get summary {
    final parts = <String>[
      if (rustflags.trim().isNotEmpty) 'RUSTFLAGS',
      if (cargoJobs > 0) '-j$cargoJobs',
      if (offline) 'Offline',
      if (checkCommand == 'clippy') 'Clippy',
    ];
    return parts.isEmpty ? 'Defaults' : parts.join(' · ');
  }

  RustCargoSettingsState copyWith({
    String? rustflags,
    int? cargoJobs,
    bool? offline,
    bool? locked,
    bool? incremental,
    String? checkCommand,
    String? termColor,
    bool? termVerbose,
    int? httpTimeoutSecs,
    String? rustcWrapper,
    String? rustBacktrace,
    String? extraCargoArgs,
    String? extraEnv,
  }) => RustCargoSettingsState(
    rustflags: rustflags ?? this.rustflags,
    cargoJobs: cargoJobs ?? this.cargoJobs,
    offline: offline ?? this.offline,
    locked: locked ?? this.locked,
    incremental: incremental ?? this.incremental,
    checkCommand: checkCommand ?? this.checkCommand,
    termColor: termColor ?? this.termColor,
    termVerbose: termVerbose ?? this.termVerbose,
    httpTimeoutSecs: httpTimeoutSecs ?? this.httpTimeoutSecs,
    rustcWrapper: rustcWrapper ?? this.rustcWrapper,
    rustBacktrace: rustBacktrace ?? this.rustBacktrace,
    extraCargoArgs: extraCargoArgs ?? this.extraCargoArgs,
    extraEnv: extraEnv ?? this.extraEnv,
  );
}

@Riverpod(keepAlive: true)
class RustCargoSettingsNotifier extends _$RustCargoSettingsNotifier {
  @override
  RustCargoSettingsState build() {
    final s = ref.watch(settingsStoreProvider);
    return RustCargoSettingsState(
      rustflags: s.rustflags,
      cargoJobs: s.cargoJobs,
      offline: s.cargoOffline,
      locked: s.cargoLocked,
      incremental: s.cargoIncremental,
      checkCommand: s.cargoCheckCommand,
      termColor: s.cargoTermColor,
      termVerbose: s.cargoTermVerbose,
      httpTimeoutSecs: s.cargoHttpTimeoutSecs,
      rustcWrapper: s.rustcWrapper,
      rustBacktrace: s.rustBacktrace,
      extraCargoArgs: s.extraCargoArgs,
      extraEnv: s.extraEnv,
    );
  }

  void _persist(Future<void> Function(SettingsStore s) action) {
    unawaited(
      action(ref.read(settingsStoreProvider))
          .then((_) {
            unawaited(lsp_api.lspReloadConfig().catchError((Object _) {}));
          })
          .catchError((Object error) {
            _log.warning('Could not persist rust/cargo setting: $error');
          }),
    );
  }

  void setRustflags(String v) {
    state = state.copyWith(rustflags: v);
    _persist((s) => s.setRustflags(v));
  }

  void setCargoJobs(int v) {
    final c = v.clamp(0, 16);
    state = state.copyWith(cargoJobs: c);
    _persist((s) => s.setCargoJobs(c));
  }

  void setOffline(bool v) {
    state = state.copyWith(offline: v);
    _persist((s) => s.setCargoOffline(v));
  }

  void setLocked(bool v) {
    state = state.copyWith(locked: v);
    _persist((s) => s.setCargoLocked(v));
  }

  void setIncremental(bool v) {
    state = state.copyWith(incremental: v);
    _persist((s) => s.setCargoIncremental(v));
  }

  void setCheckCommand(String v) {
    state = state.copyWith(checkCommand: v);
    _persist((s) => s.setCargoCheckCommand(v));
  }

  void setTermColor(String v) {
    state = state.copyWith(termColor: v);
    _persist((s) => s.setCargoTermColor(v));
  }

  void setTermVerbose(bool v) {
    state = state.copyWith(termVerbose: v);
    _persist((s) => s.setCargoTermVerbose(v));
  }

  void setHttpTimeoutSecs(int v) {
    final c = v.clamp(5, 300);
    state = state.copyWith(httpTimeoutSecs: c);
    _persist((s) => s.setCargoHttpTimeoutSecs(c));
  }

  void setRustcWrapper(String v) {
    state = state.copyWith(rustcWrapper: v);
    _persist((s) => s.setRustcWrapper(v));
  }

  void setRustBacktrace(String v) {
    state = state.copyWith(rustBacktrace: v);
    _persist((s) => s.setRustBacktrace(v));
  }

  void setExtraCargoArgs(String v) {
    state = state.copyWith(extraCargoArgs: v);
    _persist((s) => s.setExtraCargoArgs(v));
  }

  void setExtraEnv(String v) {
    state = state.copyWith(extraEnv: v);
    _persist((s) => s.setExtraEnv(v));
  }

  void resetDefaults() {
    setRustflags('');
    setCargoJobs(0);
    setOffline(false);
    setLocked(false);
    setIncremental(true);
    setCheckCommand('check');
    setTermColor('auto');
    setTermVerbose(false);
    setHttpTimeoutSecs(30);
    setRustcWrapper('');
    setRustBacktrace('1');
    setExtraCargoArgs('');
    setExtraEnv('');
  }
}

// ---------------------------------------------------------------------------
// rust-analyzer settings
// ---------------------------------------------------------------------------

class RustAnalyzerSettingsState {
  const RustAnalyzerSettingsState({
    required this.memoryPreset,
    required this.lruCapacity,
    required this.numThreads,
    required this.cachePriming,
    required this.diagnosticsEnable,
    required this.diagnosticsExperimental,
    required this.diagnosticsDisabled,
    required this.liveDiagnosticsPull,
    required this.checkOnSave,
    required this.checkCommand,
    required this.checkAllTargets,
    required this.checkExtraArgs,
    required this.buildScriptsEnable,
    required this.procMacroEnable,
    required this.cargoAllFeatures,
    required this.cargoNoDefaultFeatures,
    required this.cargoFeatures,
    required this.cargoTargetOverride,
    required this.completionAutoimport,
    required this.completionPostfix,
    required this.completionCallableSnippets,
    required this.inlayHintsEnable,
    required this.inlayTypeHints,
    required this.inlayParameterHints,
    required this.inlayChainingHints,
    required this.inlayBindingModeHints,
    required this.semanticTokensEnable,
    required this.rustfmtExtraArgs,
    required this.lensEnable,
    required this.logLevel,
    this.restartRequired = false,
  });

  final String memoryPreset;
  final int lruCapacity;
  final int numThreads;
  final bool cachePriming;
  final bool diagnosticsEnable;
  final bool diagnosticsExperimental;
  final String diagnosticsDisabled;
  final bool liveDiagnosticsPull;
  final bool checkOnSave;
  final String checkCommand;
  final bool checkAllTargets;
  final String checkExtraArgs;
  final bool buildScriptsEnable;
  final bool procMacroEnable;
  final bool cargoAllFeatures;
  final bool cargoNoDefaultFeatures;
  final String cargoFeatures;
  final String cargoTargetOverride;
  final bool completionAutoimport;
  final bool completionPostfix;
  final String completionCallableSnippets;
  final bool inlayHintsEnable;
  final bool inlayTypeHints;
  final bool inlayParameterHints;
  final bool inlayChainingHints;
  final bool inlayBindingModeHints;
  final bool semanticTokensEnable;
  final String rustfmtExtraArgs;
  final bool lensEnable;
  final String logLevel;
  final bool restartRequired;

  String get summary {
    final presetLabel = switch (memoryPreset) {
      'low' => 'Low RAM',
      'full' => 'Full',
      'custom' => 'Custom',
      _ => 'Balanced',
    };
    return liveDiagnosticsPull ? '$presetLabel · Live' : presetLabel;
  }

  RustAnalyzerSettingsState copyWith({
    String? memoryPreset,
    int? lruCapacity,
    int? numThreads,
    bool? cachePriming,
    bool? diagnosticsEnable,
    bool? diagnosticsExperimental,
    String? diagnosticsDisabled,
    bool? liveDiagnosticsPull,
    bool? checkOnSave,
    String? checkCommand,
    bool? checkAllTargets,
    String? checkExtraArgs,
    bool? buildScriptsEnable,
    bool? procMacroEnable,
    bool? cargoAllFeatures,
    bool? cargoNoDefaultFeatures,
    String? cargoFeatures,
    String? cargoTargetOverride,
    bool? completionAutoimport,
    bool? completionPostfix,
    String? completionCallableSnippets,
    bool? inlayHintsEnable,
    bool? inlayTypeHints,
    bool? inlayParameterHints,
    bool? inlayChainingHints,
    bool? inlayBindingModeHints,
    bool? semanticTokensEnable,
    String? rustfmtExtraArgs,
    bool? lensEnable,
    String? logLevel,
    bool? restartRequired,
  }) => RustAnalyzerSettingsState(
    memoryPreset: memoryPreset ?? this.memoryPreset,
    lruCapacity: lruCapacity ?? this.lruCapacity,
    numThreads: numThreads ?? this.numThreads,
    cachePriming: cachePriming ?? this.cachePriming,
    diagnosticsEnable: diagnosticsEnable ?? this.diagnosticsEnable,
    diagnosticsExperimental:
        diagnosticsExperimental ?? this.diagnosticsExperimental,
    diagnosticsDisabled: diagnosticsDisabled ?? this.diagnosticsDisabled,
    liveDiagnosticsPull: liveDiagnosticsPull ?? this.liveDiagnosticsPull,
    checkOnSave: checkOnSave ?? this.checkOnSave,
    checkCommand: checkCommand ?? this.checkCommand,
    checkAllTargets: checkAllTargets ?? this.checkAllTargets,
    checkExtraArgs: checkExtraArgs ?? this.checkExtraArgs,
    buildScriptsEnable: buildScriptsEnable ?? this.buildScriptsEnable,
    procMacroEnable: procMacroEnable ?? this.procMacroEnable,
    cargoAllFeatures: cargoAllFeatures ?? this.cargoAllFeatures,
    cargoNoDefaultFeatures:
        cargoNoDefaultFeatures ?? this.cargoNoDefaultFeatures,
    cargoFeatures: cargoFeatures ?? this.cargoFeatures,
    cargoTargetOverride: cargoTargetOverride ?? this.cargoTargetOverride,
    completionAutoimport: completionAutoimport ?? this.completionAutoimport,
    completionPostfix: completionPostfix ?? this.completionPostfix,
    completionCallableSnippets:
        completionCallableSnippets ?? this.completionCallableSnippets,
    inlayHintsEnable: inlayHintsEnable ?? this.inlayHintsEnable,
    inlayTypeHints: inlayTypeHints ?? this.inlayTypeHints,
    inlayParameterHints: inlayParameterHints ?? this.inlayParameterHints,
    inlayChainingHints: inlayChainingHints ?? this.inlayChainingHints,
    inlayBindingModeHints: inlayBindingModeHints ?? this.inlayBindingModeHints,
    semanticTokensEnable: semanticTokensEnable ?? this.semanticTokensEnable,
    rustfmtExtraArgs: rustfmtExtraArgs ?? this.rustfmtExtraArgs,
    lensEnable: lensEnable ?? this.lensEnable,
    logLevel: logLevel ?? this.logLevel,
    restartRequired: restartRequired ?? this.restartRequired,
  );
}

@Riverpod(keepAlive: true)
class RustAnalyzerSettingsNotifier extends _$RustAnalyzerSettingsNotifier {
  @override
  RustAnalyzerSettingsState build() {
    final s = ref.watch(settingsStoreProvider);
    return RustAnalyzerSettingsState(
      memoryPreset: s.raMemoryPreset,
      lruCapacity: s.raLruCapacity,
      numThreads: s.raNumThreads,
      cachePriming: s.raCachePriming,
      diagnosticsEnable: s.raDiagnosticsEnable,
      diagnosticsExperimental: s.raDiagnosticsExperimental,
      diagnosticsDisabled: s.raDiagnosticsDisabled,
      liveDiagnosticsPull: s.raLiveDiagnosticsPull,
      checkOnSave: s.raCheckOnSave,
      checkCommand: s.raCheckCommand,
      checkAllTargets: s.raCheckAllTargets,
      checkExtraArgs: s.raCheckExtraArgs,
      buildScriptsEnable: s.raBuildScriptsEnable,
      procMacroEnable: s.raProcMacroEnable,
      cargoAllFeatures: s.raCargoAllFeatures,
      cargoNoDefaultFeatures: s.raCargoNoDefaultFeatures,
      cargoFeatures: s.raCargoFeatures,
      cargoTargetOverride: s.raCargoTargetOverride,
      completionAutoimport: s.raCompletionAutoimport,
      completionPostfix: s.raCompletionPostfix,
      completionCallableSnippets: s.raCompletionCallableSnippets,
      inlayHintsEnable: s.raInlayHintsEnable,
      inlayTypeHints: s.raInlayTypeHints,
      inlayParameterHints: s.raInlayParameterHints,
      inlayChainingHints: s.raInlayChainingHints,
      inlayBindingModeHints: s.raInlayBindingModeHints,
      semanticTokensEnable: s.raSemanticTokensEnable,
      rustfmtExtraArgs: s.raRustfmtExtraArgs,
      lensEnable: s.raLensEnable,
      logLevel: s.raLogLevel,
    );
  }

  void _persist(Future<void> Function(SettingsStore s) action) {
    unawaited(
      action(ref.read(settingsStoreProvider))
          .then((_) {
            unawaited(lsp_api.lspReloadConfig().catchError((Object _) {}));
          })
          .catchError((Object error) {
            _log.warning('Could not persist rust-analyzer setting: $error');
          }),
    );
  }

  void applyMemoryPreset(String preset) {
    switch (preset) {
      case 'low':
        state = state.copyWith(
          memoryPreset: 'low',
          lruCapacity: 32,
          numThreads: 1,
          cachePriming: false,
          procMacroEnable: false,
          buildScriptsEnable: true,
          restartRequired: true,
        );
        _persist((s) async {
          await s.setRaMemoryPreset('low');
          await s.setRaLruCapacity(32);
          await s.setRaNumThreads(1);
          await s.setRaCachePriming(false);
          await s.setRaProcMacroEnable(false);
          await s.setRaBuildScriptsEnable(true);
        });
      case 'full':
        state = state.copyWith(
          memoryPreset: 'full',
          lruCapacity: 128,
          numThreads: 0,
          cachePriming: true,
          procMacroEnable: true,
          buildScriptsEnable: true,
          restartRequired: true,
        );
        _persist((s) async {
          await s.setRaMemoryPreset('full');
          await s.setRaLruCapacity(128);
          await s.setRaNumThreads(0);
          await s.setRaCachePriming(true);
          await s.setRaProcMacroEnable(true);
          await s.setRaBuildScriptsEnable(true);
        });
      default:
        state = state.copyWith(
          memoryPreset: 'balanced',
          lruCapacity: 64,
          numThreads: 2,
          cachePriming: false,
          procMacroEnable: true,
          buildScriptsEnable: true,
          restartRequired: true,
        );
        _persist((s) async {
          await s.setRaMemoryPreset('balanced');
          await s.setRaLruCapacity(64);
          await s.setRaNumThreads(2);
          await s.setRaCachePriming(false);
          await s.setRaProcMacroEnable(true);
          await s.setRaBuildScriptsEnable(true);
        });
    }
  }

  void setLruCapacity(int v) {
    final c = v.clamp(0, 512);
    state = state.copyWith(lruCapacity: c, memoryPreset: 'custom');
    _persist((s) async {
      await s.setRaMemoryPreset('custom');
      await s.setRaLruCapacity(c);
    });
  }

  void setNumThreads(int v) {
    final c = v.clamp(0, 16);
    state = state.copyWith(
      numThreads: c,
      memoryPreset: 'custom',
      restartRequired: true,
    );
    _persist((s) async {
      await s.setRaMemoryPreset('custom');
      await s.setRaNumThreads(c);
    });
  }

  void setCachePriming(bool v) {
    state = state.copyWith(cachePriming: v, memoryPreset: 'custom');
    _persist((s) async {
      await s.setRaMemoryPreset('custom');
      await s.setRaCachePriming(v);
    });
  }

  void setDiagnosticsEnable(bool v) {
    state = state.copyWith(diagnosticsEnable: v);
    _persist((s) => s.setRaDiagnosticsEnable(v));
  }

  void setDiagnosticsExperimental(bool v) {
    state = state.copyWith(diagnosticsExperimental: v);
    _persist((s) => s.setRaDiagnosticsExperimental(v));
  }

  void setDiagnosticsDisabled(String v) {
    state = state.copyWith(diagnosticsDisabled: v);
    _persist((s) => s.setRaDiagnosticsDisabled(v));
  }

  void setLiveDiagnosticsPull(bool v) {
    state = state.copyWith(liveDiagnosticsPull: v);
    _persist((s) => s.setRaLiveDiagnosticsPull(v));
  }

  void setCheckOnSave(bool v) {
    state = state.copyWith(checkOnSave: v);
    _persist((s) => s.setRaCheckOnSave(v));
  }

  void setCheckCommand(String v) {
    state = state.copyWith(checkCommand: v);
    _persist((s) => s.setRaCheckCommand(v));
  }

  void setCheckAllTargets(bool v) {
    state = state.copyWith(checkAllTargets: v);
    _persist((s) => s.setRaCheckAllTargets(v));
  }

  void setCheckExtraArgs(String v) {
    state = state.copyWith(checkExtraArgs: v);
    _persist((s) => s.setRaCheckExtraArgs(v));
  }

  void setBuildScriptsEnable(bool v) {
    state = state.copyWith(buildScriptsEnable: v, memoryPreset: 'custom');
    _persist((s) async {
      await s.setRaMemoryPreset('custom');
      await s.setRaBuildScriptsEnable(v);
    });
  }

  void setProcMacroEnable(bool v) {
    state = state.copyWith(procMacroEnable: v, memoryPreset: 'custom');
    _persist((s) async {
      await s.setRaMemoryPreset('custom');
      await s.setRaProcMacroEnable(v);
    });
  }

  void setCargoAllFeatures(bool v) {
    state = state.copyWith(cargoAllFeatures: v);
    _persist((s) => s.setRaCargoAllFeatures(v));
  }

  void setCargoNoDefaultFeatures(bool v) {
    state = state.copyWith(cargoNoDefaultFeatures: v);
    _persist((s) => s.setRaCargoNoDefaultFeatures(v));
  }

  void setCargoFeatures(String v) {
    state = state.copyWith(cargoFeatures: v);
    _persist((s) => s.setRaCargoFeatures(v));
  }

  void setCargoTargetOverride(String v) {
    state = state.copyWith(cargoTargetOverride: v, restartRequired: true);
    _persist((s) => s.setRaCargoTargetOverride(v));
  }

  void setCompletionAutoimport(bool v) {
    state = state.copyWith(completionAutoimport: v);
    _persist((s) => s.setRaCompletionAutoimport(v));
  }

  void setCompletionPostfix(bool v) {
    state = state.copyWith(completionPostfix: v);
    _persist((s) => s.setRaCompletionPostfix(v));
  }

  void setCompletionCallableSnippets(String v) {
    state = state.copyWith(completionCallableSnippets: v);
    _persist((s) => s.setRaCompletionCallableSnippets(v));
  }

  void setInlayHintsEnable(bool v) {
    state = state.copyWith(inlayHintsEnable: v);
    _persist((s) => s.setRaInlayHintsEnable(v));
  }

  void setInlayTypeHints(bool v) {
    state = state.copyWith(inlayTypeHints: v);
    _persist((s) => s.setRaInlayTypeHints(v));
  }

  void setInlayParameterHints(bool v) {
    state = state.copyWith(inlayParameterHints: v);
    _persist((s) => s.setRaInlayParameterHints(v));
  }

  void setInlayChainingHints(bool v) {
    state = state.copyWith(inlayChainingHints: v);
    _persist((s) => s.setRaInlayChainingHints(v));
  }

  void setInlayBindingModeHints(bool v) {
    state = state.copyWith(inlayBindingModeHints: v);
    _persist((s) => s.setRaInlayBindingModeHints(v));
  }

  void setSemanticTokensEnable(bool v) {
    state = state.copyWith(semanticTokensEnable: v);
    _persist((s) => s.setRaSemanticTokensEnable(v));
  }

  void setRustfmtExtraArgs(String v) {
    state = state.copyWith(rustfmtExtraArgs: v);
    _persist((s) => s.setRaRustfmtExtraArgs(v));
  }

  void setLensEnable(bool v) {
    state = state.copyWith(lensEnable: v);
    _persist((s) => s.setRaLensEnable(v));
  }

  void setLogLevel(String v) {
    state = state.copyWith(logLevel: v, restartRequired: true);
    _persist((s) => s.setRaLogLevel(v));
  }

  void clearRestartRequired() {
    state = state.copyWith(restartRequired: false);
  }
}
