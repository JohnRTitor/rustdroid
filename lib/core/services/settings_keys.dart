/// The keys of the key-value view of the settings.
///
/// The `SettingsStore` exposes them as `SettingsStore.*Key` constants. The
/// keys are kept in one place so the store and the backend that persists them
/// can never drift apart.
abstract final class SettingsKeys {
  /// The key of the selected theme id.
  static const String themeId = 'rustdroid.settings.theme_id';

  /// The key of the "show welcome banner" toggle on the home dashboard.
  static const String showWelcomeBanner =
      'rustdroid.settings.show_welcome_banner';

  // --- Mobile layout, sizing, handedness, and bar settings ---
  static const String layoutUiSize = 'rustdroid.settings.layout.ui_size';
  static const String layoutEditorBarLayout =
      'rustdroid.settings.layout.editor_bar_layout';
  static const String layoutEditorBarHeight =
      'rustdroid.settings.layout.editor_bar_height';
  static const String layoutTerminalKeysLayout =
      'rustdroid.settings.layout.terminal_keys_layout';
  static const String layoutTerminalBarHeight =
      'rustdroid.settings.layout.terminal_bar_height';
  static const String layoutHandedness = 'rustdroid.settings.layout.handedness';
  static const String layoutStatusFooterMode =
      'rustdroid.settings.layout.status_footer_mode';
  static const String layoutFooterShowDiagnostics =
      'rustdroid.settings.layout.footer_show_diagnostics';
  static const String layoutFooterShowCursor =
      'rustdroid.settings.layout.footer_show_cursor';
  static const String layoutFooterShowEncoding =
      'rustdroid.settings.layout.footer_show_encoding';
  static const String layoutFooterShowLsp =
      'rustdroid.settings.layout.footer_show_lsp';
  static const String layoutFooterShowLanguage =
      'rustdroid.settings.layout.footer_show_language';

  /// The key of the editor font size.
  static const String editorFontSize = 'rustdroid.settings.editor_font_size';

  /// The key of the terminal font size.
  static const String terminalFontSize =
      'rustdroid.settings.terminal_font_size';

  /// The key of the terminal color scheme.
  static const String terminalTheme = 'rustdroid.settings.terminal_theme';

  /// The key of the monospace font family.
  static const String fontFamily = 'rustdroid.settings.font_family';

  /// The key of the "show line numbers" toggle.
  static const String lineNumbers = 'rustdroid.settings.line_numbers';

  /// The key of the "code folding" toggle.
  static const String codeFolding = 'rustdroid.settings.code_folding';

  /// The key of the "indent guide lines" toggle.
  static const String indentGuides = 'rustdroid.settings.indent_guides';

  /// The key of the "highlight trailing whitespace" toggle.
  static const String highlightWhitespace =
      'rustdroid.settings.highlight_whitespace';

  /// The key of the "highlight active line" toggle.
  static const String activeLine = 'rustdroid.settings.active_line';

  /// The key of the "bracket matching" toggle.
  static const String bracketMatching = 'rustdroid.settings.bracket_matching';

  /// The key of the "auto-close brackets and quotes" toggle.
  static const String autoCloseBrackets =
      'rustdroid.settings.auto_close_brackets';

  /// The key of the "autocomplete" toggle.
  static const String autocomplete = 'rustdroid.settings.autocomplete';

  /// The key of the "hide dotfiles" toggle of the file tree.
  static const String hideDotfiles = 'rustdroid.settings.hide_dotfiles';

  /// The key of the "word wrap" toggle.
  static const String wordWrap = 'rustdroid.settings.word_wrap';

  /// The key of the "cursor blink" toggle.
  static const String cursorBlink = 'rustdroid.settings.cursor_blink';

  /// The key of the "show extra keys" toggle.
  static const String showExtraKeys = 'rustdroid.settings.show_extra_keys';

  /// The key of the "show path strip" toggle (Option A vs Option B terminal header).
  static const String showPathStrip =
      'rustdroid.settings.terminal.show_path_strip';

  /// The key of the default starting working directory for generic terminal opens.
  static const String terminalDefaultCwd =
      'rustdroid.settings.terminal.default_cwd';

  /// The key of the saved terminal working-directory presets.
  static const String terminalCwdPresets =
      'rustdroid.settings.terminal.cwd_presets';

  /// The key of the Git author name.
  static const String gitAuthorName = 'rustdroid.settings.git_author_name';

  /// The key of the Git author e-mail.
  static const String gitAuthorEmail = 'rustdroid.settings.git_author_email';

  /// The key of the "use the shared storage for the projects" toggle.
  static const String useExternalProjectsRoot =
      'rustdroid.settings.use_external_projects_root';

  /// The key of the saved SSH profiles.
  static const String sshProfiles = 'rustdroid.settings.ssh_profiles';

  /// The key of the toolchain release repository override.
  static const String toolchainRepo =
      'rustdroid.settings.advanced.toolchain_repo';

  /// The key of the pinned toolchain release tag.
  static const String toolchainReleaseTag =
      'rustdroid.settings.advanced.toolchain_release_tag';

  /// The key of the toolchain install directory override.
  static const String toolchainInstallDir =
      'rustdroid.settings.advanced.toolchain_install_dir';

  /// The key of the "use the stored GitHub token for the release lookups"
  /// toggle.
  static const String useGithubTokenForReleases =
      'rustdroid.settings.advanced.use_github_token_for_releases';

  /// The key of the maximum concurrent toolchain downloads setting.
  static const String maxConcurrentDownloads =
      'rustdroid.settings.advanced.max_concurrent_downloads';

  /// The key of the "keep downloaded toolchain archives" toggle.
  static const String keepDownloadedArchives =
      'rustdroid.settings.advanced.keep_downloaded_archives';

  // --- Rust & Cargo global settings ---
  static const String rustflags = 'rustdroid.settings.rust_cargo.rustflags';
  static const String cargoJobs = 'rustdroid.settings.rust_cargo.cargo_jobs';
  static const String cargoOffline = 'rustdroid.settings.rust_cargo.offline';
  static const String cargoLocked = 'rustdroid.settings.rust_cargo.locked';
  static const String cargoIncremental =
      'rustdroid.settings.rust_cargo.incremental';
  static const String cargoCheckCommand =
      'rustdroid.settings.rust_cargo.check_command';
  static const String cargoTermColor =
      'rustdroid.settings.rust_cargo.term_color';
  static const String cargoTermVerbose =
      'rustdroid.settings.rust_cargo.term_verbose';
  static const String cargoHttpTimeoutSecs =
      'rustdroid.settings.rust_cargo.http_timeout_secs';
  static const String rustcWrapper =
      'rustdroid.settings.rust_cargo.rustc_wrapper';
  static const String rustBacktrace =
      'rustdroid.settings.rust_cargo.rust_backtrace';
  static const String extraCargoArgs =
      'rustdroid.settings.rust_cargo.extra_cargo_args';
  static const String extraEnv = 'rustdroid.settings.rust_cargo.extra_env';

  // --- rust-analyzer settings ---
  static const String raMemoryPreset =
      'rustdroid.settings.rust_analyzer.memory_preset';
  static const String raLruCapacity =
      'rustdroid.settings.rust_analyzer.lru_capacity';
  static const String raNumThreads =
      'rustdroid.settings.rust_analyzer.num_threads';
  static const String raCachePriming =
      'rustdroid.settings.rust_analyzer.cache_priming';
  static const String raDiagnosticsEnable =
      'rustdroid.settings.rust_analyzer.diagnostics_enable';
  static const String raDiagnosticsExperimental =
      'rustdroid.settings.rust_analyzer.diagnostics_experimental';
  static const String raDiagnosticsDisabled =
      'rustdroid.settings.rust_analyzer.diagnostics_disabled';
  static const String raLiveDiagnosticsPull =
      'rustdroid.settings.rust_analyzer.live_diagnostics_pull';
  static const String raCheckOnSave =
      'rustdroid.settings.rust_analyzer.check_on_save';
  static const String raCheckCommand =
      'rustdroid.settings.rust_analyzer.check_command';
  static const String raCheckAllTargets =
      'rustdroid.settings.rust_analyzer.check_all_targets';
  static const String raCheckExtraArgs =
      'rustdroid.settings.rust_analyzer.check_extra_args';
  static const String raBuildScriptsEnable =
      'rustdroid.settings.rust_analyzer.build_scripts_enable';
  static const String raProcMacroEnable =
      'rustdroid.settings.rust_analyzer.proc_macro_enable';
  static const String raCargoAllFeatures =
      'rustdroid.settings.rust_analyzer.cargo_all_features';
  static const String raCargoNoDefaultFeatures =
      'rustdroid.settings.rust_analyzer.cargo_no_default_features';
  static const String raCargoFeatures =
      'rustdroid.settings.rust_analyzer.cargo_features';
  static const String raCargoTargetOverride =
      'rustdroid.settings.rust_analyzer.cargo_target_override';
  static const String raCompletionAutoimport =
      'rustdroid.settings.rust_analyzer.completion_autoimport';
  static const String raCompletionPostfix =
      'rustdroid.settings.rust_analyzer.completion_postfix';
  static const String raCompletionCallableSnippets =
      'rustdroid.settings.rust_analyzer.completion_callable_snippets';
  static const String raInlayHintsEnable =
      'rustdroid.settings.rust_analyzer.inlay_hints_enable';
  static const String raInlayTypeHints =
      'rustdroid.settings.rust_analyzer.inlay_type_hints';
  static const String raInlayParameterHints =
      'rustdroid.settings.rust_analyzer.inlay_parameter_hints';
  static const String raInlayChainingHints =
      'rustdroid.settings.rust_analyzer.inlay_chaining_hints';
  static const String raInlayBindingModeHints =
      'rustdroid.settings.rust_analyzer.inlay_binding_mode_hints';
  static const String raSemanticTokensEnable =
      'rustdroid.settings.rust_analyzer.semantic_tokens_enable';
  static const String raRustfmtExtraArgs =
      'rustdroid.settings.rust_analyzer.rustfmt_extra_args';
  static const String raLensEnable =
      'rustdroid.settings.rust_analyzer.lens_enable';
  static const String raLogLevel = 'rustdroid.settings.rust_analyzer.log_level';
}
