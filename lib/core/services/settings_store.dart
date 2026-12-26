import 'dart:io';
import 'dart:isolate';

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../src/rust/api/settings.dart' as model;
import '../theme/app_theme.dart';
import 'app_logger.dart';
import 'app_paths_service.dart';
import 'settings_backend.dart';
import 'settings_keys.dart';

final Logger _log = appLogger('core.settings_store');

/// The name of the directory the toolchain release archives are downloaded to.
///
/// The toolchain downloader stores the downloaded archives in
/// `<temporary directory>/rustdroid_toolchain_release`. The temporary cache
/// clearing removes exactly this directory.
const String kToolchainDownloadDirectoryName = 'rustdroid_toolchain_release';

/// The name of the default directory the installed toolchain lives in.
///
/// The installed toolchain is a permanent installation. It lives in the
/// support directory of the app (`<support directory>/toolchain`) unless
/// another directory is configured in the advanced settings, and it is never
/// removed by the temporary cache clearing.
const String kToolchainInstallDirectoryName = 'toolchain';

/// Describes the outcome of a temporary cache clearing run.
class CacheClearReport {
  /// Creates the report of a cache clearing run.
  const CacheClearReport({
    this.removedPaths = const <String>[],
    this.errors = const <String>[],
  });

  /// The paths that were removed.
  final List<String> removedPaths;

  /// The errors that occurred while clearing. The messages never contain
  /// credentials.
  final List<String> errors;

  /// Whether the cache clearing ran without an error.
  bool get isSuccess => errors.isEmpty;

  /// Whether at least one entry was removed.
  bool get removedSomething => removedPaths.isNotEmpty;
}

/// Persisted IDE settings: appearance, editor and terminal preferences and the
/// Git configuration.
///
/// The store is a typed layer on top of a [SettingsBackend]. The app persists
/// the settings in `settings.toml` through the Rust core; the tests use an
/// in-memory backend. A read falls back to the documented default when the
/// value is missing or cannot be read and a write never throws: a failing
/// storage must not crash the IDE.
///
/// Secrets are not part of the settings: the GitHub token and the SSH
/// credentials live in the Keystore backed `SecretStore`.
class SettingsStore {
  /// Creates a store on top of the [backend].
  ///
  /// [temporaryDirectory], [cacheDirectory] and [supportDirectory] override
  /// the directories the cache clearing works on. They are only needed on
  /// platforms where the directories cannot be resolved and in tests.
  SettingsStore(
    this._backend, {
    this.temporaryDirectory,
    this.cacheDirectory,
    this.supportDirectory,
  });

  /// Reads the persisted settings from `settings.toml`.
  ///
  /// The returned future fails when the settings cannot be read at all. The
  /// caller decides how to recover from it.
  static Future<SettingsStore> load() async {
    return SettingsStore(await TomlSettingsBackend.load());
  }

  final SettingsBackend _backend;

  /// The backend the settings are persisted in.
  SettingsBackend get backend => _backend;

  /// The directory the temporary files of the app live in.
  ///
  /// The directory is resolved from the platform when it is null.
  final Directory? temporaryDirectory;

  /// The cache directory of the app.
  ///
  /// The directory is resolved from the platform when it is null.
  final Directory? cacheDirectory;

  /// The directory the app keeps its permanent data in.
  ///
  /// The installed toolchain lives in `<support directory>/toolchain` by
  /// default. The directory is resolved from the platform when it is null.
  final Directory? supportDirectory;

  String? _lastError;

  /// The last error that occurred while reading or writing a setting.
  ///
  /// The message never contains the GitHub token.
  String? get lastError => _lastError;

  // ---------------------------------------------------------------------------
  // Preference keys
  // ---------------------------------------------------------------------------

  /// The preference key of the selected theme id.
  static const String themeIdKey = SettingsKeys.themeId;

  /// The preference key of the "show welcome banner" toggle on Home.
  static const String showWelcomeBannerKey = SettingsKeys.showWelcomeBanner;

  /// The preference key of the editor font size.
  static const String editorFontSizeKey = SettingsKeys.editorFontSize;

  /// The preference key of the terminal font size.
  static const String terminalFontSizeKey = SettingsKeys.terminalFontSize;

  /// The preference key of the terminal color scheme.
  static const String terminalThemeKey = SettingsKeys.terminalTheme;

  /// The preference key of the monospace font family.
  static const String fontFamilyKey = SettingsKeys.fontFamily;

  /// The preference key of the "show line numbers" toggle.
  static const String lineNumbersKey = SettingsKeys.lineNumbers;

  /// The preference key of the "code folding" toggle.
  static const String codeFoldingKey = SettingsKeys.codeFolding;

  /// The preference key of the "indent guide lines" toggle.
  static const String indentGuidesKey = SettingsKeys.indentGuides;

  /// The preference key of the "highlight trailing whitespace" toggle.
  static const String highlightWhitespaceKey = SettingsKeys.highlightWhitespace;

  /// The preference key of the "highlight active line" toggle.
  static const String activeLineKey = SettingsKeys.activeLine;

  /// The preference key of the "bracket matching" toggle.
  static const String bracketMatchingKey = SettingsKeys.bracketMatching;

  /// The preference key of the "auto-close brackets and quotes" toggle.
  static const String autoCloseBracketsKey = SettingsKeys.autoCloseBrackets;

  /// The preference key of the "autocomplete" toggle.
  static const String autocompleteKey = SettingsKeys.autocomplete;

  /// The preference key of the "hide dotfiles" toggle of the file tree.
  static const String hideDotfilesKey = SettingsKeys.hideDotfiles;

  /// The preference key of the "word wrap" toggle.
  static const String wordWrapKey = SettingsKeys.wordWrap;

  /// The preference key of the "cursor blink" toggle.
  static const String cursorBlinkKey = SettingsKeys.cursorBlink;

  /// The preference key of the "show extra keys" toggle.
  static const String showExtraKeysKey = SettingsKeys.showExtraKeys;

  /// The preference key of the "show path strip" toggle.
  static const String showPathStripKey = SettingsKeys.showPathStrip;

  /// The preference key of the default starting working directory.
  static const String terminalDefaultCwdKey = SettingsKeys.terminalDefaultCwd;

  /// The preference key of the saved terminal working-directory presets.
  static const String terminalCwdPresetsKey = SettingsKeys.terminalCwdPresets;

  /// The preference key of the Git author name.
  static const String gitAuthorNameKey = SettingsKeys.gitAuthorName;

  /// The preference key of the Git author e-mail.
  static const String gitAuthorEmailKey = SettingsKeys.gitAuthorEmail;

  /// The preference key of the "use the shared storage for the projects"
  /// toggle.
  static const String useExternalProjectsRootKey =
      SettingsKeys.useExternalProjectsRoot;

  /// The preference key of the saved SSH profiles.
  static const String sshProfilesKey = SettingsKeys.sshProfiles;

  /// The preference key of the toolchain release repository override.
  static const String toolchainRepoKey = SettingsKeys.toolchainRepo;

  /// The preference key of the pinned toolchain release tag.
  static const String toolchainReleaseTagKey = SettingsKeys.toolchainReleaseTag;

  /// The preference key of the toolchain install directory override.
  static const String toolchainInstallDirKey = SettingsKeys.toolchainInstallDir;

  /// The preference key of the "use the stored GitHub token for the release
  /// lookups" toggle.
  static const String useGithubTokenForReleasesKey =
      SettingsKeys.useGithubTokenForReleases;

  /// The preference key of the maximum concurrent toolchain downloads setting.
  static const String maxConcurrentDownloadsKey =
      SettingsKeys.maxConcurrentDownloads;

  /// The preference key of the "keep downloaded toolchain archives" toggle.
  static const String keepDownloadedArchivesKey =
      SettingsKeys.keepDownloadedArchives;

  /// Every non-secret preference key the store owns.
  static const List<String> allKeys = <String>[
    themeIdKey,
    showWelcomeBannerKey,
    SettingsKeys.layoutUiSize,
    SettingsKeys.layoutEditorBarLayout,
    SettingsKeys.layoutEditorBarHeight,
    SettingsKeys.layoutTerminalKeysLayout,
    SettingsKeys.layoutTerminalBarHeight,
    SettingsKeys.layoutHandedness,
    SettingsKeys.layoutStatusFooterMode,
    SettingsKeys.layoutFooterShowDiagnostics,
    SettingsKeys.layoutFooterShowCursor,
    SettingsKeys.layoutFooterShowEncoding,
    SettingsKeys.layoutFooterShowLsp,
    SettingsKeys.layoutFooterShowLanguage,
    editorFontSizeKey,
    terminalFontSizeKey,
    terminalThemeKey,
    fontFamilyKey,
    lineNumbersKey,
    codeFoldingKey,
    indentGuidesKey,
    highlightWhitespaceKey,
    activeLineKey,
    bracketMatchingKey,
    autoCloseBracketsKey,
    autocompleteKey,
    hideDotfilesKey,
    wordWrapKey,
    cursorBlinkKey,
    showExtraKeysKey,
    showPathStripKey,
    terminalDefaultCwdKey,
    terminalCwdPresetsKey,
    gitAuthorNameKey,
    gitAuthorEmailKey,
    useExternalProjectsRootKey,
    sshProfilesKey,
    toolchainRepoKey,
    toolchainReleaseTagKey,
    toolchainInstallDirKey,
    useGithubTokenForReleasesKey,
    maxConcurrentDownloadsKey,
    keepDownloadedArchivesKey,
    SettingsKeys.rustflags,
    SettingsKeys.cargoJobs,
    SettingsKeys.cargoOffline,
    SettingsKeys.cargoLocked,
    SettingsKeys.cargoIncremental,
    SettingsKeys.cargoCheckCommand,
    SettingsKeys.cargoTermColor,
    SettingsKeys.cargoTermVerbose,
    SettingsKeys.cargoHttpTimeoutSecs,
    SettingsKeys.rustcWrapper,
    SettingsKeys.rustBacktrace,
    SettingsKeys.extraCargoArgs,
    SettingsKeys.extraEnv,
    SettingsKeys.raMemoryPreset,
    SettingsKeys.raLruCapacity,
    SettingsKeys.raNumThreads,
    SettingsKeys.raCachePriming,
    SettingsKeys.raDiagnosticsEnable,
    SettingsKeys.raDiagnosticsExperimental,
    SettingsKeys.raDiagnosticsDisabled,
    SettingsKeys.raLiveDiagnosticsPull,
    SettingsKeys.raCheckOnSave,
    SettingsKeys.raCheckCommand,
    SettingsKeys.raCheckAllTargets,
    SettingsKeys.raCheckExtraArgs,
    SettingsKeys.raBuildScriptsEnable,
    SettingsKeys.raProcMacroEnable,
    SettingsKeys.raCargoAllFeatures,
    SettingsKeys.raCargoNoDefaultFeatures,
    SettingsKeys.raCargoFeatures,
    SettingsKeys.raCargoTargetOverride,
    SettingsKeys.raCompletionAutoimport,
    SettingsKeys.raCompletionPostfix,
    SettingsKeys.raCompletionCallableSnippets,
    SettingsKeys.raInlayHintsEnable,
    SettingsKeys.raInlayTypeHints,
    SettingsKeys.raInlayParameterHints,
    SettingsKeys.raInlayChainingHints,
    SettingsKeys.raInlayBindingModeHints,
    SettingsKeys.raSemanticTokensEnable,
    SettingsKeys.raRustfmtExtraArgs,
    SettingsKeys.raLensEnable,
    SettingsKeys.raLogLevel,
  ];

  // ---------------------------------------------------------------------------
  // Defaults
  // ---------------------------------------------------------------------------

  /// The theme that is used when no theme was selected yet.
  static const String defaultThemeId = 'github_dark';

  /// Whether the compact welcome banner is shown on Home by default.
  static const bool defaultShowWelcomeBanner = true;

  /// Default mobile UI size preset.
  static const String defaultLayoutUiSize = 'comfortable';

  /// Default editor accessory bar layout.
  static const String defaultLayoutEditorBarLayout = 'split_symbols_top';

  /// Default editor bar height override (`0` = auto from UI size preset).
  static const double defaultLayoutEditorBarHeight = 0.0;

  /// Default terminal extra-keys layout.
  static const String defaultLayoutTerminalKeysLayout = 'two_row';

  /// Default terminal bar height override (`0` = auto from UI size preset).
  static const double defaultLayoutTerminalBarHeight = 0.0;

  /// Default thumb-reach handedness bias.
  static const String defaultLayoutHandedness = 'right';

  /// Default status footer display mode.
  static const String defaultLayoutStatusFooterMode = 'normal';

  /// Minimum explicit bar height override (dp).
  static const double minLayoutBarHeight = 36.0;

  /// Maximum explicit bar height override (dp).
  static const double maxLayoutBarHeight = 72.0;

  /// The editor font size of a fresh installation.
  static const double defaultEditorFontSize = 14.0;

  /// The terminal font size of a fresh installation.
  static const double defaultTerminalFontSize = 13.0;

  /// The terminal color scheme of a fresh installation.
  static const String defaultTerminalThemeId = 'rustdroid_dark';

  /// The monospace font family of a fresh installation.
  static const String defaultFontFamily = 'monospace';

  /// Whether the line numbers are shown on a fresh installation.
  static const bool defaultLineNumbers = true;

  /// Whether the code folding is enabled on a fresh installation.
  static const bool defaultCodeFolding = true;

  /// Whether indentation guide lines are shown on a fresh installation.
  static const bool defaultIndentGuides = true;

  /// Whether trailing whitespace is highlighted on a fresh installation.
  static const bool defaultHighlightWhitespace = true;

  /// Whether the active line is highlighted on a fresh installation.
  static const bool defaultActiveLine = true;

  /// Whether matching brackets are highlighted on a fresh installation.
  static const bool defaultBracketMatching = true;

  /// Whether brackets and quotes are auto-closed on a fresh installation.
  static const bool defaultAutoCloseBrackets = true;

  /// Whether the editor suggests completions on a fresh installation.
  static const bool defaultAutocomplete = true;

  /// Whether dotfiles are hidden in the file tree on a fresh installation.
  static const bool defaultHideDotfiles = true;

  /// Whether the code is wrapped on a fresh installation.
  static const bool defaultWordWrap = false;

  /// Whether the cursor blinks on a fresh installation.
  static const bool defaultCursorBlink = true;

  /// Whether the virtual extra keys are shown on a fresh installation.
  static const bool defaultShowExtraKeys = true;

  /// Whether the slim path strip is shown below the terminal tab bar (Option A).
  static const bool defaultShowPathStrip = true;

  /// Whether downloaded toolchain archives are retained after install.
  static const bool defaultKeepDownloadedArchives = false;

  /// The Git author name of a fresh installation.
  static const String defaultGitAuthorName = 'RustDroid User';

  /// The Git author e-mail of a fresh installation.
  static const String defaultGitAuthorEmail = 'user@rustdroid.local';

  /// Whether the projects live on the shared storage on a fresh installation.
  static const bool defaultUseExternalProjectsRoot = false;

  /// Whether a fresh installation sends the stored GitHub token to the
  /// toolchain release lookups.
  static const bool defaultUseGithubTokenForReleases = false;

  /// Default number of toolchain archives downloaded concurrently.
  static const int defaultMaxConcurrentDownloads = 2;

  /// Minimum number of concurrent toolchain downloads.
  static const int minMaxConcurrentDownloads = 1;

  /// Maximum number of concurrent toolchain downloads.
  static const int maxMaxConcurrentDownloads = 6;

  /// The smallest editor font size the settings page offers.
  static const double minEditorFontSize = 10;

  /// The largest editor font size the settings page offers.
  static const double maxEditorFontSize = 24;

  /// The smallest terminal font size the settings page offers.
  static const double minTerminalFontSize = 10;

  /// The largest terminal font size the settings page offers.
  static const double maxTerminalFontSize = 20;

  // ---------------------------------------------------------------------------
  // Reading
  // ---------------------------------------------------------------------------

  /// The id of the selected theme.
  String get themeId => _readString(themeIdKey, defaultThemeId);

  /// The font size of the editor in points.
  double get editorFontSize => _readDouble(
    editorFontSizeKey,
    defaultEditorFontSize,
    min: minEditorFontSize,
    max: maxEditorFontSize,
  );

  /// The font size of the terminal in points.
  double get terminalFontSize => _readDouble(
    terminalFontSizeKey,
    defaultTerminalFontSize,
    min: minTerminalFontSize,
    max: maxTerminalFontSize,
  );

  /// The id of the selected terminal color scheme.
  String get terminalTheme =>
      _readString(terminalThemeKey, defaultTerminalThemeId);

  /// The monospace font family of the editor and the terminal.
  String get fontFamily => _readString(fontFamilyKey, defaultFontFamily);

  /// Whether the line numbers are shown in the editor gutter.
  bool get lineNumbers => _readBool(lineNumbersKey, defaultLineNumbers);

  /// Whether the editor folds functions, structs and code blocks.
  bool get codeFolding => _readBool(codeFoldingKey, defaultCodeFolding);

  /// Whether the editor displays indentation guide lines.
  bool get indentGuides => _readBool(indentGuidesKey, defaultIndentGuides);

  /// Whether the editor highlights trailing whitespace.
  bool get highlightWhitespace =>
      _readBool(highlightWhitespaceKey, defaultHighlightWhitespace);

  /// Whether the active line is highlighted.
  bool get activeLine => _readBool(activeLineKey, defaultActiveLine);

  /// Whether matching brackets are highlighted.
  bool get bracketMatching =>
      _readBool(bracketMatchingKey, defaultBracketMatching);

  /// Whether brackets and quotes are auto-closed while typing.
  bool get autoCloseBrackets =>
      _readBool(autoCloseBracketsKey, defaultAutoCloseBrackets);

  /// Whether the editor suggests completions.
  bool get autocomplete => _readBool(autocompleteKey, defaultAutocomplete);

  /// Whether dotfiles are hidden in the file tree.
  bool get hideDotfiles => _readBool(hideDotfilesKey, defaultHideDotfiles);

  /// Whether the editor wraps long lines.
  bool get wordWrap => _readBool(wordWrapKey, defaultWordWrap);

  /// Whether the editor cursor blinks.
  bool get cursorBlink => _readBool(cursorBlinkKey, defaultCursorBlink);

  /// Whether the terminal shows the virtual extra keys bar.
  bool get showExtraKeys => _readBool(showExtraKeysKey, defaultShowExtraKeys);

  /// Whether the terminal shows the slim path/shell strip (Option A vs Option B).
  bool get showPathStrip => _readBool(showPathStripKey, defaultShowPathStrip);

  /// The optional default starting working directory for generic terminal opens.
  String get terminalDefaultCwd => _readString(terminalDefaultCwdKey, '');

  /// The saved terminal working-directory presets.
  List<model.TerminalCwdPreset> get terminalCwdPresets {
    try {
      final Object? value = _backend.get(terminalCwdPresetsKey);
      return value is List<model.TerminalCwdPreset>
          ? List<model.TerminalCwdPreset>.unmodifiable(value)
          : const <model.TerminalCwdPreset>[];
    } catch (error) {
      _recordError('Could not read the terminal PWD presets: $error');
      return const <model.TerminalCwdPreset>[];
    }
  }

  /// Whether the compact welcome banner is shown on the home dashboard.
  bool get showWelcomeBanner =>
      _readBool(showWelcomeBannerKey, defaultShowWelcomeBanner);

  // --- Mobile layout, sizing, handedness, and bar getters ---
  String get layoutUiSize =>
      _readString(SettingsKeys.layoutUiSize, defaultLayoutUiSize);
  String get layoutEditorBarLayout => _readString(
    SettingsKeys.layoutEditorBarLayout,
    defaultLayoutEditorBarLayout,
  );
  double get layoutEditorBarHeight => _readBarHeight(
    SettingsKeys.layoutEditorBarHeight,
    defaultLayoutEditorBarHeight,
  );
  String get layoutTerminalKeysLayout => _readString(
    SettingsKeys.layoutTerminalKeysLayout,
    defaultLayoutTerminalKeysLayout,
  );
  double get layoutTerminalBarHeight => _readBarHeight(
    SettingsKeys.layoutTerminalBarHeight,
    defaultLayoutTerminalBarHeight,
  );
  String get layoutHandedness =>
      _readString(SettingsKeys.layoutHandedness, defaultLayoutHandedness);
  String get layoutStatusFooterMode => _readString(
    SettingsKeys.layoutStatusFooterMode,
    defaultLayoutStatusFooterMode,
  );
  bool get layoutFooterShowDiagnostics =>
      _readBool(SettingsKeys.layoutFooterShowDiagnostics, true);
  bool get layoutFooterShowCursor =>
      _readBool(SettingsKeys.layoutFooterShowCursor, true);
  bool get layoutFooterShowEncoding =>
      _readBool(SettingsKeys.layoutFooterShowEncoding, true);
  bool get layoutFooterShowLsp =>
      _readBool(SettingsKeys.layoutFooterShowLsp, true);
  bool get layoutFooterShowLanguage =>
      _readBool(SettingsKeys.layoutFooterShowLanguage, true);

  double _readBarHeight(String key, double fallback) {
    final value = _readDouble(key, fallback, min: 0, max: maxLayoutBarHeight);
    if (value <= 0) return 0;
    return value.clamp(minLayoutBarHeight, maxLayoutBarHeight);
  }

  /// The default author name of the Git commits.
  String get gitAuthorName =>
      _readString(gitAuthorNameKey, defaultGitAuthorName);

  /// The default author e-mail of the Git commits.
  String get gitAuthorEmail =>
      _readString(gitAuthorEmailKey, defaultGitAuthorEmail);

  /// Whether the projects live on the shared storage.
  bool get useExternalProjectsRoot =>
      _readBool(useExternalProjectsRootKey, defaultUseExternalProjectsRoot);

  /// The saved SSH profiles.
  ///
  /// The secrets (password, key passphrase) are not part of a profile: they
  /// live in the Keystore backed `SecretStore`.
  List<model.SshProfile> get sshProfiles {
    try {
      final Object? value = _backend.get(sshProfilesKey);
      return value is List<model.SshProfile>
          ? List<model.SshProfile>.unmodifiable(value)
          : const <model.SshProfile>[];
    } catch (error) {
      _recordError('Could not read the SSH profiles: $error');
      return const <model.SshProfile>[];
    }
  }

  /// The toolchain release repository (`owner/repo`).
  ///
  /// An empty value means the built-in default of the toolchain feature.
  String get toolchainRepo => _readString(toolchainRepoKey, '');

  /// The pinned toolchain release tag.
  ///
  /// An empty value means the latest published release.
  String get toolchainReleaseTag => _readString(toolchainReleaseTagKey, '');

  /// The directory the toolchain is installed into.
  ///
  /// An empty value means the default directory
  /// (`<support directory>/toolchain`).
  String get toolchainInstallDir => _readString(toolchainInstallDirKey, '');

  /// Whether the stored GitHub token is sent to the release lookups.
  bool get useGithubTokenForReleases =>
      _readBool(useGithubTokenForReleasesKey, defaultUseGithubTokenForReleases);

  /// Maximum number of toolchain archives downloaded concurrently (`1..=6`).
  int get maxConcurrentDownloads => _readInt(
    maxConcurrentDownloadsKey,
    defaultMaxConcurrentDownloads,
    min: minMaxConcurrentDownloads,
    max: maxMaxConcurrentDownloads,
  );

  /// Whether downloaded toolchain archives are retained for offline repair/restore.
  bool get keepDownloadedArchives =>
      _readBool(keepDownloadedArchivesKey, defaultKeepDownloadedArchives);

  // --- Rust & Cargo global settings ---
  String get rustflags => _readString(SettingsKeys.rustflags, '');
  int get cargoJobs => _readInt(SettingsKeys.cargoJobs, 0, min: 0, max: 16);
  bool get cargoOffline => _readBool(SettingsKeys.cargoOffline, false);
  bool get cargoLocked => _readBool(SettingsKeys.cargoLocked, false);
  bool get cargoIncremental => _readBool(SettingsKeys.cargoIncremental, true);
  String get cargoCheckCommand =>
      _readString(SettingsKeys.cargoCheckCommand, 'check');
  String get cargoTermColor => _readString(SettingsKeys.cargoTermColor, 'auto');
  bool get cargoTermVerbose => _readBool(SettingsKeys.cargoTermVerbose, false);
  int get cargoHttpTimeoutSecs =>
      _readInt(SettingsKeys.cargoHttpTimeoutSecs, 30, min: 5, max: 300);
  String get rustcWrapper => _readString(SettingsKeys.rustcWrapper, '');
  String get rustBacktrace => _readString(SettingsKeys.rustBacktrace, '1');
  String get extraCargoArgs => _readString(SettingsKeys.extraCargoArgs, '');
  String get extraEnv => _readString(SettingsKeys.extraEnv, '');

  // --- rust-analyzer settings ---
  String get raMemoryPreset =>
      _readString(SettingsKeys.raMemoryPreset, 'balanced');
  int get raLruCapacity =>
      _readInt(SettingsKeys.raLruCapacity, 64, min: 0, max: 512);
  int get raNumThreads =>
      _readInt(SettingsKeys.raNumThreads, 2, min: 0, max: 16);
  bool get raCachePriming => _readBool(SettingsKeys.raCachePriming, false);
  bool get raDiagnosticsEnable =>
      _readBool(SettingsKeys.raDiagnosticsEnable, true);
  bool get raDiagnosticsExperimental =>
      _readBool(SettingsKeys.raDiagnosticsExperimental, true);
  String get raDiagnosticsDisabled =>
      _readString(SettingsKeys.raDiagnosticsDisabled, '');
  bool get raLiveDiagnosticsPull =>
      _readBool(SettingsKeys.raLiveDiagnosticsPull, true);
  bool get raCheckOnSave => _readBool(SettingsKeys.raCheckOnSave, true);
  String get raCheckCommand =>
      _readString(SettingsKeys.raCheckCommand, 'check');
  bool get raCheckAllTargets => _readBool(SettingsKeys.raCheckAllTargets, true);
  String get raCheckExtraArgs => _readString(SettingsKeys.raCheckExtraArgs, '');
  bool get raBuildScriptsEnable =>
      _readBool(SettingsKeys.raBuildScriptsEnable, true);
  bool get raProcMacroEnable => _readBool(SettingsKeys.raProcMacroEnable, true);
  bool get raCargoAllFeatures =>
      _readBool(SettingsKeys.raCargoAllFeatures, false);
  bool get raCargoNoDefaultFeatures =>
      _readBool(SettingsKeys.raCargoNoDefaultFeatures, false);
  String get raCargoFeatures => _readString(SettingsKeys.raCargoFeatures, '');
  String get raCargoTargetOverride =>
      _readString(SettingsKeys.raCargoTargetOverride, '');
  bool get raCompletionAutoimport =>
      _readBool(SettingsKeys.raCompletionAutoimport, true);
  bool get raCompletionPostfix =>
      _readBool(SettingsKeys.raCompletionPostfix, true);
  String get raCompletionCallableSnippets =>
      _readString(SettingsKeys.raCompletionCallableSnippets, 'add_parentheses');
  bool get raInlayHintsEnable =>
      _readBool(SettingsKeys.raInlayHintsEnable, false);
  bool get raInlayTypeHints => _readBool(SettingsKeys.raInlayTypeHints, true);
  bool get raInlayParameterHints =>
      _readBool(SettingsKeys.raInlayParameterHints, true);
  bool get raInlayChainingHints =>
      _readBool(SettingsKeys.raInlayChainingHints, true);
  bool get raInlayBindingModeHints =>
      _readBool(SettingsKeys.raInlayBindingModeHints, false);
  bool get raSemanticTokensEnable =>
      _readBool(SettingsKeys.raSemanticTokensEnable, false);
  String get raRustfmtExtraArgs =>
      _readString(SettingsKeys.raRustfmtExtraArgs, '');
  bool get raLensEnable => _readBool(SettingsKeys.raLensEnable, false);
  String get raLogLevel => _readString(SettingsKeys.raLogLevel, 'warn');

  /// The custom themes that were persisted in `settings.toml`.
  List<ThemePalette> get customThemes =>
      _backend.customThemes.map(_themeFromStored).toList();

  // ---------------------------------------------------------------------------
  // Writing
  // ---------------------------------------------------------------------------

  /// Stores the id of the selected theme.
  Future<void> setThemeId(String value) => _writeString(themeIdKey, value);

  /// Stores the font size of the editor.
  Future<void> setEditorFontSize(double value) => _writeDouble(
    editorFontSizeKey,
    value,
    min: minEditorFontSize,
    max: maxEditorFontSize,
  );

  /// Stores the font size of the terminal.
  Future<void> setTerminalFontSize(double value) => _writeDouble(
    terminalFontSizeKey,
    value,
    min: minTerminalFontSize,
    max: maxTerminalFontSize,
  );

  /// Stores the id of the terminal color scheme.
  Future<void> setTerminalTheme(String value) =>
      _writeString(terminalThemeKey, value);

  /// Stores the monospace font family.
  Future<void> setFontFamily(String value) =>
      _writeString(fontFamilyKey, value);

  /// Stores whether the line numbers are shown in the editor gutter.
  Future<void> setLineNumbers(bool value) => _writeBool(lineNumbersKey, value);

  /// Stores whether the editor folds code blocks.
  Future<void> setCodeFolding(bool value) => _writeBool(codeFoldingKey, value);

  /// Stores whether the editor shows indentation guide lines.
  Future<void> setIndentGuides(bool value) =>
      _writeBool(indentGuidesKey, value);

  /// Stores whether the editor highlights trailing whitespace.
  Future<void> setHighlightWhitespace(bool value) =>
      _writeBool(highlightWhitespaceKey, value);

  /// Stores whether the active line is highlighted.
  Future<void> setActiveLine(bool value) => _writeBool(activeLineKey, value);

  /// Stores whether matching brackets are highlighted.
  Future<void> setBracketMatching(bool value) =>
      _writeBool(bracketMatchingKey, value);

  /// Stores whether brackets and quotes are auto-closed while typing.
  Future<void> setAutoCloseBrackets(bool value) =>
      _writeBool(autoCloseBracketsKey, value);

  /// Stores whether the editor suggests completions.
  Future<void> setAutocomplete(bool value) =>
      _writeBool(autocompleteKey, value);

  /// Stores whether dotfiles are hidden in the file tree.
  Future<void> setHideDotfiles(bool value) =>
      _writeBool(hideDotfilesKey, value);

  /// Stores whether the editor wraps long lines.
  Future<void> setWordWrap(bool value) => _writeBool(wordWrapKey, value);

  /// Stores whether the editor cursor blinks.
  Future<void> setCursorBlink(bool value) => _writeBool(cursorBlinkKey, value);

  /// Stores whether the terminal shows the virtual extra keys bar.
  Future<void> setShowExtraKeys(bool value) =>
      _writeBool(showExtraKeysKey, value);

  /// Stores whether the terminal shows the slim path/shell strip.
  Future<void> setShowPathStrip(bool value) =>
      _writeBool(showPathStripKey, value);

  /// Stores the default starting working directory for generic terminal opens.
  Future<void> setTerminalDefaultCwd(String value) =>
      _writeString(terminalDefaultCwdKey, value.trim());

  /// Replaces the saved terminal working-directory presets.
  Future<void> setTerminalCwdPresets(
    List<model.TerminalCwdPreset> presets,
  ) async {
    try {
      await _backend.set(
        terminalCwdPresetsKey,
        List<model.TerminalCwdPreset>.unmodifiable(presets),
      );
    } catch (error) {
      _recordError('Could not persist the terminal PWD presets: $error');
    }
  }

  /// Stores whether the compact welcome banner is shown on the home dashboard.
  Future<void> setShowWelcomeBanner(bool value) =>
      _writeBool(showWelcomeBannerKey, value);

  // --- Mobile layout, sizing, handedness, and bar setters ---
  Future<void> setLayoutUiSize(String v) =>
      _writeString(SettingsKeys.layoutUiSize, v);
  Future<void> setLayoutEditorBarLayout(String v) =>
      _writeString(SettingsKeys.layoutEditorBarLayout, v);
  Future<void> setLayoutEditorBarHeight(double v) => _writeDouble(
    SettingsKeys.layoutEditorBarHeight,
    v <= 0 ? 0 : v.clamp(minLayoutBarHeight, maxLayoutBarHeight),
    min: 0,
    max: maxLayoutBarHeight,
  );
  Future<void> setLayoutTerminalKeysLayout(String v) =>
      _writeString(SettingsKeys.layoutTerminalKeysLayout, v);
  Future<void> setLayoutTerminalBarHeight(double v) => _writeDouble(
    SettingsKeys.layoutTerminalBarHeight,
    v <= 0 ? 0 : v.clamp(minLayoutBarHeight, maxLayoutBarHeight),
    min: 0,
    max: maxLayoutBarHeight,
  );
  Future<void> setLayoutHandedness(String v) =>
      _writeString(SettingsKeys.layoutHandedness, v);
  Future<void> setLayoutStatusFooterMode(String v) =>
      _writeString(SettingsKeys.layoutStatusFooterMode, v);
  Future<void> setLayoutFooterShowDiagnostics(bool v) =>
      _writeBool(SettingsKeys.layoutFooterShowDiagnostics, v);
  Future<void> setLayoutFooterShowCursor(bool v) =>
      _writeBool(SettingsKeys.layoutFooterShowCursor, v);
  Future<void> setLayoutFooterShowEncoding(bool v) =>
      _writeBool(SettingsKeys.layoutFooterShowEncoding, v);
  Future<void> setLayoutFooterShowLsp(bool v) =>
      _writeBool(SettingsKeys.layoutFooterShowLsp, v);
  Future<void> setLayoutFooterShowLanguage(bool v) =>
      _writeBool(SettingsKeys.layoutFooterShowLanguage, v);

  /// Stores the default author name of the Git commits.
  Future<void> setGitAuthorName(String value) =>
      _writeString(gitAuthorNameKey, value);

  /// Stores the default author e-mail of the Git commits.
  Future<void> setGitAuthorEmail(String value) =>
      _writeString(gitAuthorEmailKey, value);

  /// Stores whether the projects live on the shared storage.
  Future<void> setUseExternalProjectsRoot(bool value) =>
      _writeBool(useExternalProjectsRootKey, value);

  /// Replaces the saved SSH profiles.
  Future<void> setSshProfiles(List<model.SshProfile> profiles) async {
    try {
      await _backend.set(
        sshProfilesKey,
        List<model.SshProfile>.unmodifiable(profiles),
      );
    } catch (error) {
      _recordError('Could not persist the SSH profiles: $error');
    }
  }

  /// Stores the toolchain release repository (`owner/repo`).
  ///
  /// An empty value restores the built-in default.
  Future<void> setToolchainRepo(String value) =>
      _writeString(toolchainRepoKey, value.trim());

  /// Stores the pinned toolchain release tag.
  ///
  /// An empty value restores "latest release".
  Future<void> setToolchainReleaseTag(String value) =>
      _writeString(toolchainReleaseTagKey, value.trim());

  /// Stores the toolchain install directory.
  ///
  /// An empty value restores the default directory.
  Future<void> setToolchainInstallDir(String value) =>
      _writeString(toolchainInstallDirKey, value.trim());

  /// Stores whether the stored GitHub token is sent to the release lookups.
  Future<void> setUseGithubTokenForReleases(bool value) =>
      _writeBool(useGithubTokenForReleasesKey, value);

  /// Stores the maximum number of concurrent toolchain downloads (`1..=6`).
  Future<void> setMaxConcurrentDownloads(int value) => _writeInt(
    maxConcurrentDownloadsKey,
    value,
    min: minMaxConcurrentDownloads,
    max: maxMaxConcurrentDownloads,
  );

  /// Stores whether downloaded toolchain archives are retained for offline repair/restore.
  Future<void> setKeepDownloadedArchives(bool value) =>
      _writeBool(keepDownloadedArchivesKey, value);

  // --- Rust & Cargo global setters ---
  Future<void> setRustflags(String v) =>
      _writeString(SettingsKeys.rustflags, v);
  Future<void> setCargoJobs(int v) =>
      _writeInt(SettingsKeys.cargoJobs, v, min: 0, max: 16);
  Future<void> setCargoOffline(bool v) =>
      _writeBool(SettingsKeys.cargoOffline, v);
  Future<void> setCargoLocked(bool v) =>
      _writeBool(SettingsKeys.cargoLocked, v);
  Future<void> setCargoIncremental(bool v) =>
      _writeBool(SettingsKeys.cargoIncremental, v);
  Future<void> setCargoCheckCommand(String v) =>
      _writeString(SettingsKeys.cargoCheckCommand, v);
  Future<void> setCargoTermColor(String v) =>
      _writeString(SettingsKeys.cargoTermColor, v);
  Future<void> setCargoTermVerbose(bool v) =>
      _writeBool(SettingsKeys.cargoTermVerbose, v);
  Future<void> setCargoHttpTimeoutSecs(int v) =>
      _writeInt(SettingsKeys.cargoHttpTimeoutSecs, v, min: 5, max: 300);
  Future<void> setRustcWrapper(String v) =>
      _writeString(SettingsKeys.rustcWrapper, v);
  Future<void> setRustBacktrace(String v) =>
      _writeString(SettingsKeys.rustBacktrace, v);
  Future<void> setExtraCargoArgs(String v) =>
      _writeString(SettingsKeys.extraCargoArgs, v);
  Future<void> setExtraEnv(String v) => _writeString(SettingsKeys.extraEnv, v);

  // --- rust-analyzer setters ---
  Future<void> setRaMemoryPreset(String v) =>
      _writeString(SettingsKeys.raMemoryPreset, v);
  Future<void> setRaLruCapacity(int v) =>
      _writeInt(SettingsKeys.raLruCapacity, v, min: 0, max: 512);
  Future<void> setRaNumThreads(int v) =>
      _writeInt(SettingsKeys.raNumThreads, v, min: 0, max: 16);
  Future<void> setRaCachePriming(bool v) =>
      _writeBool(SettingsKeys.raCachePriming, v);
  Future<void> setRaDiagnosticsEnable(bool v) =>
      _writeBool(SettingsKeys.raDiagnosticsEnable, v);
  Future<void> setRaDiagnosticsExperimental(bool v) =>
      _writeBool(SettingsKeys.raDiagnosticsExperimental, v);
  Future<void> setRaDiagnosticsDisabled(String v) =>
      _writeString(SettingsKeys.raDiagnosticsDisabled, v);
  Future<void> setRaLiveDiagnosticsPull(bool v) =>
      _writeBool(SettingsKeys.raLiveDiagnosticsPull, v);
  Future<void> setRaCheckOnSave(bool v) =>
      _writeBool(SettingsKeys.raCheckOnSave, v);
  Future<void> setRaCheckCommand(String v) =>
      _writeString(SettingsKeys.raCheckCommand, v);
  Future<void> setRaCheckAllTargets(bool v) =>
      _writeBool(SettingsKeys.raCheckAllTargets, v);
  Future<void> setRaCheckExtraArgs(String v) =>
      _writeString(SettingsKeys.raCheckExtraArgs, v);
  Future<void> setRaBuildScriptsEnable(bool v) =>
      _writeBool(SettingsKeys.raBuildScriptsEnable, v);
  Future<void> setRaProcMacroEnable(bool v) =>
      _writeBool(SettingsKeys.raProcMacroEnable, v);
  Future<void> setRaCargoAllFeatures(bool v) =>
      _writeBool(SettingsKeys.raCargoAllFeatures, v);
  Future<void> setRaCargoNoDefaultFeatures(bool v) =>
      _writeBool(SettingsKeys.raCargoNoDefaultFeatures, v);
  Future<void> setRaCargoFeatures(String v) =>
      _writeString(SettingsKeys.raCargoFeatures, v);
  Future<void> setRaCargoTargetOverride(String v) =>
      _writeString(SettingsKeys.raCargoTargetOverride, v);
  Future<void> setRaCompletionAutoimport(bool v) =>
      _writeBool(SettingsKeys.raCompletionAutoimport, v);
  Future<void> setRaCompletionPostfix(bool v) =>
      _writeBool(SettingsKeys.raCompletionPostfix, v);
  Future<void> setRaCompletionCallableSnippets(String v) =>
      _writeString(SettingsKeys.raCompletionCallableSnippets, v);
  Future<void> setRaInlayHintsEnable(bool v) =>
      _writeBool(SettingsKeys.raInlayHintsEnable, v);
  Future<void> setRaInlayTypeHints(bool v) =>
      _writeBool(SettingsKeys.raInlayTypeHints, v);
  Future<void> setRaInlayParameterHints(bool v) =>
      _writeBool(SettingsKeys.raInlayParameterHints, v);
  Future<void> setRaInlayChainingHints(bool v) =>
      _writeBool(SettingsKeys.raInlayChainingHints, v);
  Future<void> setRaInlayBindingModeHints(bool v) =>
      _writeBool(SettingsKeys.raInlayBindingModeHints, v);
  Future<void> setRaSemanticTokensEnable(bool v) =>
      _writeBool(SettingsKeys.raSemanticTokensEnable, v);
  Future<void> setRaRustfmtExtraArgs(String v) =>
      _writeString(SettingsKeys.raRustfmtExtraArgs, v);
  Future<void> setRaLensEnable(bool v) =>
      _writeBool(SettingsKeys.raLensEnable, v);
  Future<void> setRaLogLevel(String v) =>
      _writeString(SettingsKeys.raLogLevel, v);

  /// Stores the complete list of custom themes.
  Future<void> setCustomThemes(List<ThemePalette> themes) async {
    try {
      await _backend.setCustomThemes(themes.map(_themeToStored).toList());
    } catch (error) {
      _recordError('Could not persist the custom themes: $error');
    }
  }

  // ---------------------------------------------------------------------------
  // Maintenance
  // ---------------------------------------------------------------------------

  /// Resets every persisted setting to its default.
  Future<void> clear() async {
    try {
      await _backend.clear();
    } catch (error) {
      _recordError('Could not reset the settings: $error');
    }
  }

  /// Reloads the persisted settings into memory.
  Future<void> reload() async {
    try {
      await _backend.reload();
    } catch (error) {
      _recordError('Could not reload the settings: $error');
    }
  }

  /// Removes the temporary caches of the app.
  ///
  /// The downloaded toolchain archives and the contents of the app cache
  /// directory are deleted. The installed toolchain and the projects of the
  /// user are never touched.
  Future<void> clearCache() async {
    await clearCacheWithReport();
  }

  /// Removes the temporary caches of the app and reports what happened.
  ///
  /// The downloaded toolchain archives (`temporary directory` +
  /// `rustdroid_toolchain_release`) and the contents of the app cache
  /// directory are deleted. The installed toolchain (the support directory,
  /// the default toolchain directory or the configured install directory) and
  /// the projects of the user are never touched.
  ///
  /// The work runs in a background isolate, so the user interface stays
  /// responsive while a large cache is removed. The temporary directory and
  /// the cache directory are the same directory on Android: the tree is
  /// walked and deleted exactly once.
  Future<CacheClearReport> clearCacheWithReport() async {
    final List<String> errors = <String>[];

    // The permanent data of the app must survive the cache clearing, so the
    // directory it lives in has to be known before anything is removed.
    final Directory? support = await _resolveDirectory(
      () async => supportDirectory ?? await getApplicationSupportDirectory(),
      errors,
      'the support directory could not be resolved',
    );
    if (support == null) {
      return CacheClearReport(errors: errors);
    }

    final Directory? temporary = await _resolveDirectory(
      () async => temporaryDirectory ?? await getTemporaryDirectory(),
      errors,
      'the temporary directory could not be resolved',
    );
    final Directory? cache = await _resolveDirectory(
      () async => cacheDirectory ?? await getApplicationCacheDirectory(),
      errors,
      'the cache directory could not be resolved',
    );

    final _CacheClearJob job = _CacheClearJob(
      downloadDirectory: temporary == null
          ? null
          : p.join(temporary.path, kToolchainDownloadDirectoryName),
      cacheDirectory: cache?.path,
      supportDirectory: support.path,
      // A toolchain installed outside the support directory is permanent
      // data as well: it must survive the cache clearing.
      protectedDirectories: <String>[
        if (_installDirectoryOverride() case final String override) override,
      ],
    );

    final _CacheClearResult result = await Isolate.run(
      () => _removeCaches(job),
    );

    return CacheClearReport(
      removedPaths: result.removedPaths,
      errors: <String>[...errors, ...result.errors],
    );
  }

  /// The directory the installed toolchain lives in.
  ///
  /// The installed toolchain is a permanent installation: it lives in the
  /// configured install directory or, by default, in the support directory of
  /// the app. It is never removed by the temporary cache clearing.
  Future<Directory> installDirectory() async {
    final String? override = _installDirectoryOverride();
    if (override != null) return Directory(override);
    final Directory support =
        supportDirectory ?? await getApplicationSupportDirectory();
    return Directory(p.join(support.path, kToolchainInstallDirectoryName));
  }

  /// The configured install directory, `null` when it is unset or unusable.
  ///
  /// Only a directory inside the private storage of the app is honored: a
  /// relative path would silently install the toolchain below the working
  /// directory of the process, and shared storage cannot execute binaries.
  String? _installDirectoryOverride() {
    final String value = toolchainInstallDir.trim();
    if (value.isEmpty) return null;
    if (!AppPathsService.isUsableToolchainDirectory(value)) {
      _log.warning('Ignoring the toolchain install directory "$value".');
      return null;
    }
    return p.normalize(value);
  }

  /// Resolves a directory of the platform.
  ///
  /// The directory is `null` when the platform cannot provide it. The problem
  /// is recorded in [errors].
  Future<Directory?> _resolveDirectory(
    Future<Directory> Function() resolver,
    List<String> errors,
    String message,
  ) async {
    try {
      return await resolver();
    } catch (error) {
      errors.add('$message ($error)');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Storage helpers
  // ---------------------------------------------------------------------------

  String _readString(String key, String fallback) {
    try {
      final Object? value = _backend.get(key);
      return value is String ? value : fallback;
    } catch (error) {
      _recordError('Could not read the setting "$key": $error');
      return fallback;
    }
  }

  bool _readBool(String key, bool fallback) {
    try {
      final Object? value = _backend.get(key);
      return value is bool ? value : fallback;
    } catch (error) {
      _recordError('Could not read the setting "$key": $error');
      return fallback;
    }
  }

  double _readDouble(String key, double fallback, {double? min, double? max}) {
    double? value;
    try {
      final Object? stored = _backend.get(key);
      if (stored is double) {
        value = stored;
      } else if (stored is int) {
        // A value that was stored as an integer is still a valid size.
        value = stored.toDouble();
      }
    } catch (error) {
      _recordError('Could not read the setting "$key": $error');
      value = null;
    }
    if (value == null) return fallback;
    if (min != null && value < min) return min;
    if (max != null && value > max) return max;
    return value;
  }

  Future<void> _writeString(String key, String value) async {
    try {
      await _backend.set(key, value);
    } catch (error) {
      _recordError('Could not persist the setting "$key": $error');
    }
  }

  Future<void> _writeBool(String key, bool value) async {
    try {
      await _backend.set(key, value);
    } catch (error) {
      _recordError('Could not persist the setting "$key": $error');
    }
  }

  Future<void> _writeDouble(
    String key,
    double value, {
    double? min,
    double? max,
  }) async {
    double clamped = value;
    if (min != null && clamped < min) clamped = min;
    if (max != null && clamped > max) clamped = max;
    try {
      await _backend.set(key, clamped);
    } catch (error) {
      _recordError('Could not persist the setting "$key": $error');
    }
  }

  int _readInt(String key, int fallback, {int? min, int? max}) {
    int? value;
    try {
      final Object? stored = _backend.get(key);
      if (stored is int) {
        value = stored;
      } else if (stored is double) {
        value = stored.round();
      }
    } catch (error) {
      _recordError('Could not read the setting "$key": $error');
      value = null;
    }
    if (value == null) return fallback;
    if (min != null && value < min) return min;
    if (max != null && value > max) return max;
    return value;
  }

  Future<void> _writeInt(String key, int value, {int? min, int? max}) async {
    int clamped = value;
    if (min != null && clamped < min) clamped = min;
    if (max != null && clamped > max) clamped = max;
    try {
      await _backend.set(key, clamped);
    } catch (error) {
      _recordError('Could not persist the setting "$key": $error');
    }
  }

  void _recordError(String message) {
    _lastError = message;
    _log.warning(message);
  }
}

/// A stored custom theme as the theme palette of the app.
ThemePalette _themeFromStored(model.CustomTheme theme) {
  return ThemePalette(
    id: theme.id,
    name: theme.name,
    isDark: theme.isDark,
    background: _colorFromHex(theme.background),
    surface: _colorFromHex(theme.surface),
    card: _colorFromHex(theme.card),
    primary: _colorFromHex(theme.primary),
    accent: _colorFromHex(theme.accent),
    text: _colorFromHex(theme.text),
    textDark: _colorFromHex(theme.textDark),
    border: _colorFromHex(theme.border),
    error: _colorFromHex(theme.error),
    warning: _colorFromHex(theme.warning),
    success: _colorFromHex(theme.success),
  );
}

/// The persisted form of [theme].
model.CustomTheme _themeToStored(ThemePalette theme) {
  return model.CustomTheme(
    id: theme.id,
    name: theme.name,
    isDark: theme.isDark,
    background: _colorToHex(theme.background),
    surface: _colorToHex(theme.surface),
    card: _colorToHex(theme.card),
    primary: _colorToHex(theme.primary),
    accent: _colorToHex(theme.accent),
    text: _colorToHex(theme.text),
    textDark: _colorToHex(theme.textDark),
    border: _colorToHex(theme.border),
    error: _colorToHex(theme.error),
    warning: _colorToHex(theme.warning),
    success: _colorToHex(theme.success),
  );
}

/// Parses a `#AARRGGBB` (or `#RRGGBB`) color, falling back to opaque black.
Color _colorFromHex(String value) {
  final String hex = value.trim().replaceFirst('#', '');
  final int? parsed = int.tryParse(hex, radix: 16);
  if (parsed == null) return const Color(0xFF000000);
  if (hex.length <= 6) return Color(0xFF000000 | parsed);
  return Color(parsed);
}

/// Formats [color] as `#AARRGGBB`.
String _colorToHex(Color color) {
  final int value = color.toARGB32();
  return '#${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';
}

/// The directories the background isolate removes.
///
/// The job only carries plain strings, so it can be sent to another isolate.
class _CacheClearJob {
  const _CacheClearJob({
    this.downloadDirectory,
    this.cacheDirectory,
    required this.supportDirectory,
    this.protectedDirectories = const <String>[],
  });

  /// The directory the toolchain release archives are downloaded to.
  final String? downloadDirectory;

  /// The cache directory of the app.
  final String? cacheDirectory;

  /// The directory the permanent data of the app lives in.
  ///
  /// Nothing inside of it is ever removed.
  final String supportDirectory;

  /// Further directories that are never removed.
  ///
  /// The configured toolchain install directory is protected here, even when
  /// it points into a cache directory.
  final List<String> protectedDirectories;
}

/// The outcome of the cache clearing that runs in the background isolate.
class _CacheClearResult {
  const _CacheClearResult({
    this.removedPaths = const <String>[],
    this.errors = const <String>[],
  });

  /// The paths that were removed.
  final List<String> removedPaths;

  /// The errors that occurred while clearing.
  final List<String> errors;
}

/// Removes the temporary caches of the app.
///
/// The function runs in a background isolate, so it must not capture anything
/// that cannot be sent to another isolate.
///
/// The temporary directory and the cache directory are the same directory on
/// Android. A path that lies inside another path is therefore removed with
/// its parent, so the tree is walked and deleted exactly once.
_CacheClearResult _removeCaches(_CacheClearJob job) {
  final List<String> removed = <String>[];
  final List<String> errors = <String>[];

  // The paths that are removed.
  final Set<String> targets = <String>{};

  // The directory the toolchain release archives are downloaded to.
  final String? downloadDirectory = job.downloadDirectory;
  if (downloadDirectory != null) {
    final Directory downloads = Directory(downloadDirectory);
    if (downloads.existsSync()) {
      targets.add(p.normalize(downloads.path));
    }
  }

  // The contents of the app cache directory.
  final String? cacheDirectory = job.cacheDirectory;
  if (cacheDirectory != null) {
    final Directory cache = Directory(cacheDirectory);
    if (cache.existsSync()) {
      try {
        for (final FileSystemEntity entity in cache.listSync(
          followLinks: false,
        )) {
          targets.add(p.normalize(entity.path));
        }
      } catch (error) {
        errors.add('the cache directory could not be read ($error)');
      }
    }
  }

  final List<String> removable = <String>[];
  final String support = p.normalize(job.supportDirectory);
  final List<String> protectedDirectories = <String>[
    support,
    p.join(support, kToolchainInstallDirectoryName),
    ...job.protectedDirectories.map(p.normalize),
  ];
  for (final String target in targets) {
    // The permanent data of the app is not a cache: the installed toolchain
    // lives in the support directory (or in the configured install directory)
    // and it is never removed.
    if (protectedDirectories.any(
      (String directory) => _conflictsWithProtected(target, directory),
    )) {
      continue;
    }
    // A path inside another path is removed together with its parent.
    final bool nested = targets.any(
      (String other) => other != target && p.isWithin(other, target),
    );
    if (nested) continue;
    removable.add(target);
  }

  for (final String target in removable) {
    try {
      _deleteRecursively(target);
      removed.add(target);
    } catch (error) {
      errors.add('${p.basename(target)} could not be removed ($error)');
    }
  }

  return _CacheClearResult(removedPaths: removed, errors: errors);
}

/// Tells whether a path is the protected directory or lies inside it.
bool _isProtected(String path, String protectedDirectory) {
  final String protectedPath = p.normalize(protectedDirectory);
  if (p.equals(path, protectedPath)) return true;
  return p.isWithin(protectedPath, path);
}

/// Tells whether removing [path] would remove [protectedDirectory] or a part
/// of it.
///
/// The path itself can be protected, or it can contain the protected
/// directory: removing a cache directory must never take a permanent
/// directory nested inside it with it.
bool _conflictsWithProtected(String path, String protectedDirectory) {
  return _isProtected(path, protectedDirectory) ||
      _isProtected(protectedDirectory, path);
}

/// Removes a file, a link or a directory with everything it contains.
void _deleteRecursively(String path) {
  final FileSystemEntityType type = FileSystemEntity.typeSync(
    path,
    followLinks: false,
  );
  switch (type) {
    case FileSystemEntityType.file:
      File(path).deleteSync();
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    case FileSystemEntityType.link:
      Link(path).deleteSync();
    case FileSystemEntityType.pipe:
    case FileSystemEntityType.unixDomainSock:
      File(path).deleteSync();
    case FileSystemEntityType.notFound:
      break;
  }
}
