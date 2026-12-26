import 'package:synchronized/synchronized.dart';

import '../../src/rust/api/settings.dart' as model;
import 'app_logger.dart';
import 'settings_keys.dart';

final Logger _log = appLogger('core.settings_backend');

/// The key-value view of the settings the `SettingsStore` works on.
///
/// The app persists the settings in `settings.toml` through the Rust core
/// ([TomlSettingsBackend]); the tests use an in-memory implementation.
abstract interface class SettingsBackend {
  /// The current value of [key], `null` when it was never set.
  Object? get(String key);

  /// Stores [value] under [key].
  Future<void> set(String key, Object? value);

  /// Resets every setting to its default.
  Future<void> clear();

  /// Reloads the persisted settings into memory.
  Future<void> reload() async {}

  /// The stored custom themes.
  List<model.CustomTheme> get customThemes;

  /// Replaces the stored custom themes.
  Future<void> setCustomThemes(List<model.CustomTheme> themes);
}

/// A settings backend that persists in `settings.toml` through the Rust core.
class TomlSettingsBackend implements SettingsBackend {
  TomlSettingsBackend._(this._settings) : _values = _flatten(_settings);

  /// Reads the settings from the Rust core.
  static Future<TomlSettingsBackend> load() async {
    return TomlSettingsBackend._(await model.loadSettings());
  }

  model.IdeSettings _settings;
  Map<String, Object?> _values;

  /// The lock of the writes.
  ///
  /// The writes are serialised, so two concurrent setters cannot interleave
  /// their read-modify-write cycles. The lock is FIFO, so the snapshot of a
  /// later write is never adopted before the snapshot of an earlier one: the
  /// stale-snapshot generation counters are not needed any more.
  final Lock _writeLock = Lock();

  void _adopt(model.IdeSettings settings) {
    _settings = settings;
    _values = _flatten(settings);
  }

  /// Runs [action] and adopts its result once the previous write finished.
  Future<void> _enqueue(Future<model.IdeSettings> Function() action) {
    return _writeLock.synchronized(() async {
      _adopt(await action());
    });
  }

  @override
  Object? get(String key) => _values[key];

  @override
  Future<void> set(String key, Object? value) {
    final model.SettingsPatch? patch = _patchFor(key, value);
    if (patch == null) {
      _log.warning('Unknown setting "$key" is ignored.');
      return Future<void>.value();
    }
    return _enqueue(() => model.updateSettings(patch: patch));
  }

  @override
  Future<void> clear() => _enqueue(model.resetSettings);

  @override
  Future<void> reload() => _enqueue(model.loadSettings);

  /// Replaces the persisted settings with [settings] and adopts the snapshot.
  Future<void> replaceAll(model.IdeSettings settings) {
    return _writeLock.synchronized(() async {
      await model.replaceSettings(settings: settings);
      _adopt(settings);
    });
  }

  @override
  List<model.CustomTheme> get customThemes => _settings.customThemes;

  @override
  Future<void> setCustomThemes(List<model.CustomTheme> themes) {
    return _enqueue(
      () => model.updateSettings(
        patch: model.SettingsPatch(customThemes: themes),
      ),
    );
  }
}

/// An in-memory settings backend.
///
/// It is the fallback when `settings.toml` cannot be read (the app then runs
/// with the defaults and reports the problem) and the backend of the tests.
class InMemorySettingsBackend implements SettingsBackend {
  /// Creates an empty backend, optionally with [values] and [customThemes].
  InMemorySettingsBackend({
    Map<String, Object?> values = const <String, Object?>{},
    List<model.CustomTheme> customThemes = const <model.CustomTheme>[],
    this.failWrites = false,
  }) : _values = <String, Object?>{...values},
       _customThemes = <model.CustomTheme>[...customThemes];

  final Map<String, Object?> _values;
  List<model.CustomTheme> _customThemes;

  /// When true every write fails, like a full disk.
  bool failWrites;

  /// The values that are stored, for the assertions of the tests.
  Map<String, Object?> get values => Map<String, Object?>.unmodifiable(_values);

  @override
  Object? get(String key) => _values[key];

  @override
  Future<void> set(String key, Object? value) async {
    if (failWrites) {
      throw StateError('the settings could not be written: $value');
    }
    _values[key] = value;
  }

  @override
  Future<void> clear() async {
    if (failWrites) {
      throw StateError('the settings could not be reset');
    }
    _values.clear();
    _customThemes = <model.CustomTheme>[];
  }

  @override
  Future<void> reload() async {}

  @override
  List<model.CustomTheme> get customThemes =>
      List<model.CustomTheme>.unmodifiable(_customThemes);

  @override
  Future<void> setCustomThemes(List<model.CustomTheme> themes) async {
    if (failWrites) {
      throw StateError('the custom themes could not be written');
    }
    _customThemes = <model.CustomTheme>[...themes];
  }
}

/// The flat view of the typed settings, keyed like [SettingsKeys].
Map<String, Object?> _flatten(model.IdeSettings settings) {
  return <String, Object?>{
    SettingsKeys.themeId: settings.appearance.themeId,
    SettingsKeys.fontFamily: settings.appearance.fontFamily,
    SettingsKeys.showWelcomeBanner: settings.appearance.showWelcomeBanner,
    SettingsKeys.layoutUiSize: settings.layout.uiSize,
    SettingsKeys.layoutEditorBarLayout: settings.layout.editorBarLayout,
    SettingsKeys.layoutEditorBarHeight: settings.layout.editorBarHeight,
    SettingsKeys.layoutTerminalKeysLayout: settings.layout.terminalKeysLayout,
    SettingsKeys.layoutTerminalBarHeight: settings.layout.terminalBarHeight,
    SettingsKeys.layoutHandedness: settings.layout.handedness,
    SettingsKeys.layoutStatusFooterMode: settings.layout.statusFooterMode,
    SettingsKeys.layoutFooterShowDiagnostics:
        settings.layout.footerShowDiagnostics,
    SettingsKeys.layoutFooterShowCursor: settings.layout.footerShowCursor,
    SettingsKeys.layoutFooterShowEncoding: settings.layout.footerShowEncoding,
    SettingsKeys.layoutFooterShowLsp: settings.layout.footerShowLsp,
    SettingsKeys.layoutFooterShowLanguage: settings.layout.footerShowLanguage,
    SettingsKeys.editorFontSize: settings.editor.fontSize,
    SettingsKeys.lineNumbers: settings.editor.lineNumbers,
    SettingsKeys.codeFolding: settings.editor.codeFolding,
    SettingsKeys.indentGuides: settings.editor.indentGuides,
    SettingsKeys.highlightWhitespace: settings.editor.highlightWhitespace,
    SettingsKeys.activeLine: settings.editor.activeLine,
    SettingsKeys.bracketMatching: settings.editor.bracketMatching,
    SettingsKeys.autoCloseBrackets: settings.editor.autoCloseBrackets,
    SettingsKeys.autocomplete: settings.editor.autocomplete,
    SettingsKeys.wordWrap: settings.editor.wordWrap,
    SettingsKeys.hideDotfiles: settings.editor.hideDotfiles,
    SettingsKeys.terminalTheme: settings.terminal.themeId,
    SettingsKeys.terminalFontSize: settings.terminal.fontSize,
    SettingsKeys.showExtraKeys: settings.terminal.showExtraKeys,
    SettingsKeys.cursorBlink: settings.terminal.cursorBlink,
    SettingsKeys.showPathStrip: settings.terminal.showPathStrip,
    SettingsKeys.terminalDefaultCwd: settings.terminal.defaultCwd,
    SettingsKeys.terminalCwdPresets: settings.terminal.cwdPresets,
    SettingsKeys.gitAuthorName: settings.git.authorName,
    SettingsKeys.gitAuthorEmail: settings.git.authorEmail,
    SettingsKeys.useExternalProjectsRoot:
        settings.storage.useExternalProjectsRoot,
    SettingsKeys.sshProfiles: settings.ssh.profiles,
    SettingsKeys.toolchainRepo: settings.advanced.toolchainRepo,
    SettingsKeys.toolchainReleaseTag: settings.advanced.toolchainReleaseTag,
    SettingsKeys.toolchainInstallDir: settings.advanced.toolchainInstallDir,
    SettingsKeys.useGithubTokenForReleases:
        settings.advanced.useGithubTokenForReleases,
    SettingsKeys.maxConcurrentDownloads:
        settings.advanced.maxConcurrentDownloads,
    SettingsKeys.keepDownloadedArchives:
        settings.advanced.keepDownloadedArchives,
    SettingsKeys.rustflags: settings.rustCargo.rustflags,
    SettingsKeys.cargoJobs: settings.rustCargo.cargoJobs,
    SettingsKeys.cargoOffline: settings.rustCargo.offline,
    SettingsKeys.cargoLocked: settings.rustCargo.locked,
    SettingsKeys.cargoIncremental: settings.rustCargo.incremental,
    SettingsKeys.cargoCheckCommand: settings.rustCargo.checkCommand,
    SettingsKeys.cargoTermColor: settings.rustCargo.termColor,
    SettingsKeys.cargoTermVerbose: settings.rustCargo.termVerbose,
    SettingsKeys.cargoHttpTimeoutSecs: settings.rustCargo.httpTimeoutSecs,
    SettingsKeys.rustcWrapper: settings.rustCargo.rustcWrapper,
    SettingsKeys.rustBacktrace: settings.rustCargo.rustBacktrace,
    SettingsKeys.extraCargoArgs: settings.rustCargo.extraCargoArgs,
    SettingsKeys.extraEnv: settings.rustCargo.extraEnv,
    SettingsKeys.raMemoryPreset: settings.rustAnalyzer.memoryPreset,
    SettingsKeys.raLruCapacity: settings.rustAnalyzer.lruCapacity,
    SettingsKeys.raNumThreads: settings.rustAnalyzer.numThreads,
    SettingsKeys.raCachePriming: settings.rustAnalyzer.cachePriming,
    SettingsKeys.raDiagnosticsEnable: settings.rustAnalyzer.diagnosticsEnable,
    SettingsKeys.raDiagnosticsExperimental:
        settings.rustAnalyzer.diagnosticsExperimental,
    SettingsKeys.raDiagnosticsDisabled:
        settings.rustAnalyzer.diagnosticsDisabled,
    SettingsKeys.raLiveDiagnosticsPull:
        settings.rustAnalyzer.liveDiagnosticsPull,
    SettingsKeys.raCheckOnSave: settings.rustAnalyzer.checkOnSave,
    SettingsKeys.raCheckCommand: settings.rustAnalyzer.checkCommand,
    SettingsKeys.raCheckAllTargets: settings.rustAnalyzer.checkAllTargets,
    SettingsKeys.raCheckExtraArgs: settings.rustAnalyzer.checkExtraArgs,
    SettingsKeys.raBuildScriptsEnable:
        settings.rustAnalyzer.buildScriptsEnable,
    SettingsKeys.raProcMacroEnable: settings.rustAnalyzer.procMacroEnable,
    SettingsKeys.raCargoAllFeatures: settings.rustAnalyzer.cargoAllFeatures,
    SettingsKeys.raCargoNoDefaultFeatures:
        settings.rustAnalyzer.cargoNoDefaultFeatures,
    SettingsKeys.raCargoFeatures: settings.rustAnalyzer.cargoFeatures,
    SettingsKeys.raCargoTargetOverride:
        settings.rustAnalyzer.cargoTargetOverride,
    SettingsKeys.raCompletionAutoimport:
        settings.rustAnalyzer.completionAutoimport,
    SettingsKeys.raCompletionPostfix: settings.rustAnalyzer.completionPostfix,
    SettingsKeys.raCompletionCallableSnippets:
        settings.rustAnalyzer.completionCallableSnippets,
    SettingsKeys.raInlayHintsEnable: settings.rustAnalyzer.inlayHintsEnable,
    SettingsKeys.raInlayTypeHints: settings.rustAnalyzer.inlayTypeHints,
    SettingsKeys.raInlayParameterHints:
        settings.rustAnalyzer.inlayParameterHints,
    SettingsKeys.raInlayChainingHints: settings.rustAnalyzer.inlayChainingHints,
    SettingsKeys.raInlayBindingModeHints:
        settings.rustAnalyzer.inlayBindingModeHints,
    SettingsKeys.raSemanticTokensEnable:
        settings.rustAnalyzer.semanticTokensEnable,
    SettingsKeys.raRustfmtExtraArgs: settings.rustAnalyzer.rustfmtExtraArgs,
    SettingsKeys.raLensEnable: settings.rustAnalyzer.lensEnable,
    SettingsKeys.raLogLevel: settings.rustAnalyzer.logLevel,
  };
}

/// The patch that stores [value] under [key], `null` for an unknown key.
model.SettingsPatch? _patchFor(String key, Object? value) {
  switch (key) {
    case SettingsKeys.themeId:
      return model.SettingsPatch(themeId: value as String);
    case SettingsKeys.fontFamily:
      return model.SettingsPatch(fontFamily: value as String);
    case SettingsKeys.showWelcomeBanner:
      return model.SettingsPatch(showWelcomeBanner: value as bool);
    case SettingsKeys.layoutUiSize:
      return model.SettingsPatch(uiSize: value as String);
    case SettingsKeys.layoutEditorBarLayout:
      return model.SettingsPatch(editorBarLayout: value as String);
    case SettingsKeys.layoutEditorBarHeight:
      return model.SettingsPatch(editorBarHeight: value as double);
    case SettingsKeys.layoutTerminalKeysLayout:
      return model.SettingsPatch(terminalKeysLayout: value as String);
    case SettingsKeys.layoutTerminalBarHeight:
      return model.SettingsPatch(terminalBarHeight: value as double);
    case SettingsKeys.layoutHandedness:
      return model.SettingsPatch(handedness: value as String);
    case SettingsKeys.layoutStatusFooterMode:
      return model.SettingsPatch(statusFooterMode: value as String);
    case SettingsKeys.layoutFooterShowDiagnostics:
      return model.SettingsPatch(footerShowDiagnostics: value as bool);
    case SettingsKeys.layoutFooterShowCursor:
      return model.SettingsPatch(footerShowCursor: value as bool);
    case SettingsKeys.layoutFooterShowEncoding:
      return model.SettingsPatch(footerShowEncoding: value as bool);
    case SettingsKeys.layoutFooterShowLsp:
      return model.SettingsPatch(footerShowLsp: value as bool);
    case SettingsKeys.layoutFooterShowLanguage:
      return model.SettingsPatch(footerShowLanguage: value as bool);
    case SettingsKeys.editorFontSize:
      return model.SettingsPatch(editorFontSize: value as double);
    case SettingsKeys.lineNumbers:
      return model.SettingsPatch(lineNumbers: value as bool);
    case SettingsKeys.codeFolding:
      return model.SettingsPatch(codeFolding: value as bool);
    case SettingsKeys.indentGuides:
      return model.SettingsPatch(indentGuides: value as bool);
    case SettingsKeys.highlightWhitespace:
      return model.SettingsPatch(highlightWhitespace: value as bool);
    case SettingsKeys.activeLine:
      return model.SettingsPatch(activeLine: value as bool);
    case SettingsKeys.bracketMatching:
      return model.SettingsPatch(bracketMatching: value as bool);
    case SettingsKeys.autoCloseBrackets:
      return model.SettingsPatch(autoCloseBrackets: value as bool);
    case SettingsKeys.autocomplete:
      return model.SettingsPatch(autocomplete: value as bool);
    case SettingsKeys.wordWrap:
      return model.SettingsPatch(wordWrap: value as bool);
    case SettingsKeys.hideDotfiles:
      return model.SettingsPatch(hideDotfiles: value as bool);
    case SettingsKeys.terminalTheme:
      return model.SettingsPatch(terminalThemeId: value as String);
    case SettingsKeys.terminalFontSize:
      return model.SettingsPatch(terminalFontSize: value as double);
    case SettingsKeys.showExtraKeys:
      return model.SettingsPatch(showExtraKeys: value as bool);
    case SettingsKeys.cursorBlink:
      return model.SettingsPatch(cursorBlink: value as bool);
    case SettingsKeys.showPathStrip:
      return model.SettingsPatch(showPathStrip: value as bool);
    case SettingsKeys.terminalDefaultCwd:
      return model.SettingsPatch(terminalDefaultCwd: value as String);
    case SettingsKeys.terminalCwdPresets:
      return model.SettingsPatch(
        terminalCwdPresets: value as List<model.TerminalCwdPreset>,
      );
    case SettingsKeys.gitAuthorName:
      return model.SettingsPatch(gitAuthorName: value as String);
    case SettingsKeys.gitAuthorEmail:
      return model.SettingsPatch(gitAuthorEmail: value as String);
    case SettingsKeys.useExternalProjectsRoot:
      return model.SettingsPatch(useExternalProjectsRoot: value as bool);
    case SettingsKeys.sshProfiles:
      return model.SettingsPatch(sshProfiles: value as List<model.SshProfile>);
    case SettingsKeys.toolchainRepo:
      return model.SettingsPatch(toolchainRepo: value as String);
    case SettingsKeys.toolchainReleaseTag:
      return model.SettingsPatch(toolchainReleaseTag: value as String);
    case SettingsKeys.toolchainInstallDir:
      return model.SettingsPatch(toolchainInstallDir: value as String);
    case SettingsKeys.useGithubTokenForReleases:
      return model.SettingsPatch(useGithubTokenForReleases: value as bool);
    case SettingsKeys.maxConcurrentDownloads:
      return model.SettingsPatch(maxConcurrentDownloads: value as int);
    case SettingsKeys.keepDownloadedArchives:
      return model.SettingsPatch(keepDownloadedArchives: value as bool);
    case SettingsKeys.rustflags:
      return model.SettingsPatch(rustflags: value as String);
    case SettingsKeys.cargoJobs:
      return model.SettingsPatch(cargoJobs: value as int);
    case SettingsKeys.cargoOffline:
      return model.SettingsPatch(cargoOffline: value as bool);
    case SettingsKeys.cargoLocked:
      return model.SettingsPatch(cargoLocked: value as bool);
    case SettingsKeys.cargoIncremental:
      return model.SettingsPatch(cargoIncremental: value as bool);
    case SettingsKeys.cargoCheckCommand:
      return model.SettingsPatch(cargoCheckCommand: value as String);
    case SettingsKeys.cargoTermColor:
      return model.SettingsPatch(cargoTermColor: value as String);
    case SettingsKeys.cargoTermVerbose:
      return model.SettingsPatch(cargoTermVerbose: value as bool);
    case SettingsKeys.cargoHttpTimeoutSecs:
      return model.SettingsPatch(cargoHttpTimeoutSecs: value as int);
    case SettingsKeys.rustcWrapper:
      return model.SettingsPatch(rustcWrapper: value as String);
    case SettingsKeys.rustBacktrace:
      return model.SettingsPatch(rustBacktrace: value as String);
    case SettingsKeys.extraCargoArgs:
      return model.SettingsPatch(extraCargoArgs: value as String);
    case SettingsKeys.extraEnv:
      return model.SettingsPatch(extraEnv: value as String);
    case SettingsKeys.raMemoryPreset:
      return model.SettingsPatch(raMemoryPreset: value as String);
    case SettingsKeys.raLruCapacity:
      return model.SettingsPatch(raLruCapacity: value as int);
    case SettingsKeys.raNumThreads:
      return model.SettingsPatch(raNumThreads: value as int);
    case SettingsKeys.raCachePriming:
      return model.SettingsPatch(raCachePriming: value as bool);
    case SettingsKeys.raDiagnosticsEnable:
      return model.SettingsPatch(raDiagnosticsEnable: value as bool);
    case SettingsKeys.raDiagnosticsExperimental:
      return model.SettingsPatch(raDiagnosticsExperimental: value as bool);
    case SettingsKeys.raDiagnosticsDisabled:
      return model.SettingsPatch(raDiagnosticsDisabled: value as String);
    case SettingsKeys.raLiveDiagnosticsPull:
      return model.SettingsPatch(raLiveDiagnosticsPull: value as bool);
    case SettingsKeys.raCheckOnSave:
      return model.SettingsPatch(raCheckOnSave: value as bool);
    case SettingsKeys.raCheckCommand:
      return model.SettingsPatch(raCheckCommand: value as String);
    case SettingsKeys.raCheckAllTargets:
      return model.SettingsPatch(raCheckAllTargets: value as bool);
    case SettingsKeys.raCheckExtraArgs:
      return model.SettingsPatch(raCheckExtraArgs: value as String);
    case SettingsKeys.raBuildScriptsEnable:
      return model.SettingsPatch(raBuildScriptsEnable: value as bool);
    case SettingsKeys.raProcMacroEnable:
      return model.SettingsPatch(raProcMacroEnable: value as bool);
    case SettingsKeys.raCargoAllFeatures:
      return model.SettingsPatch(raCargoAllFeatures: value as bool);
    case SettingsKeys.raCargoNoDefaultFeatures:
      return model.SettingsPatch(raCargoNoDefaultFeatures: value as bool);
    case SettingsKeys.raCargoFeatures:
      return model.SettingsPatch(raCargoFeatures: value as String);
    case SettingsKeys.raCargoTargetOverride:
      return model.SettingsPatch(raCargoTargetOverride: value as String);
    case SettingsKeys.raCompletionAutoimport:
      return model.SettingsPatch(raCompletionAutoimport: value as bool);
    case SettingsKeys.raCompletionPostfix:
      return model.SettingsPatch(raCompletionPostfix: value as bool);
    case SettingsKeys.raCompletionCallableSnippets:
      return model.SettingsPatch(raCompletionCallableSnippets: value as String);
    case SettingsKeys.raInlayHintsEnable:
      return model.SettingsPatch(raInlayHintsEnable: value as bool);
    case SettingsKeys.raInlayTypeHints:
      return model.SettingsPatch(raInlayTypeHints: value as bool);
    case SettingsKeys.raInlayParameterHints:
      return model.SettingsPatch(raInlayParameterHints: value as bool);
    case SettingsKeys.raInlayChainingHints:
      return model.SettingsPatch(raInlayChainingHints: value as bool);
    case SettingsKeys.raInlayBindingModeHints:
      return model.SettingsPatch(raInlayBindingModeHints: value as bool);
    case SettingsKeys.raSemanticTokensEnable:
      return model.SettingsPatch(raSemanticTokensEnable: value as bool);
    case SettingsKeys.raRustfmtExtraArgs:
      return model.SettingsPatch(raRustfmtExtraArgs: value as String);
    case SettingsKeys.raLensEnable:
      return model.SettingsPatch(raLensEnable: value as bool);
    case SettingsKeys.raLogLevel:
      return model.SettingsPatch(raLogLevel: value as String);
    default:
      return null;
  }
}
