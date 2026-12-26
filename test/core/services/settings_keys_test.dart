import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/services/settings_keys.dart';

void main() {
  // Every key of SettingsKeys. A new key must be added here too: this list is
  // what makes the uniqueness invariant cover it.
  const List<String> allKeys = <String>[
    SettingsKeys.themeId,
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
    SettingsKeys.editorFontSize,
    SettingsKeys.terminalFontSize,
    SettingsKeys.terminalTheme,
    SettingsKeys.fontFamily,
    SettingsKeys.lineNumbers,
    SettingsKeys.codeFolding,
    SettingsKeys.indentGuides,
    SettingsKeys.highlightWhitespace,
    SettingsKeys.activeLine,
    SettingsKeys.bracketMatching,
    SettingsKeys.autoCloseBrackets,
    SettingsKeys.autocomplete,
    SettingsKeys.hideDotfiles,
    SettingsKeys.wordWrap,
    SettingsKeys.cursorBlink,
    SettingsKeys.showExtraKeys,
    SettingsKeys.gitAuthorName,
    SettingsKeys.gitAuthorEmail,
    SettingsKeys.useExternalProjectsRoot,
    SettingsKeys.sshProfiles,
    SettingsKeys.toolchainRepo,
    SettingsKeys.toolchainReleaseTag,
    SettingsKeys.toolchainInstallDir,
    SettingsKeys.useGithubTokenForReleases,
    SettingsKeys.maxConcurrentDownloads,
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

  test('no two settings share a key', () {
    // Two constants with the same value would silently share one stored
    // preference.
    expect(allKeys.toSet().length, allKeys.length);
  });

  test('every settings key is namespaced under rustdroid.settings', () {
    for (final String key in allKeys) {
      expect(key, startsWith('rustdroid.settings.'));
    }
  });
}
