use anyhow::Result;

pub use rustdroid_runtime::settings::{
    AdvancedSettings, AppearanceSettings, CustomTheme, EditorSettings, GitSettings, IdeSettings,
    LayoutSettings, RustAnalyzerSettings, RustCargoSettings, SettingsPatch, SshProfile,
    SshSettings, StorageSettings, TerminalCwdPreset, TerminalSettings,
};

use rustdroid_runtime::settings;

/// The Dart views of the settings types.
///
/// The types are defined in `rustdroid-runtime`, so `flutter_rust_bridge` would
/// treat them as opaque handles without the mirror declarations: every field
/// is listed here to keep the generated Dart classes plain data classes. A
/// field that is missing here is silently dropped from the Dart class.
#[flutter_rust_bridge::frb(mirror(AppearanceSettings))]
pub struct _AppearanceSettings {
    pub theme_id: String,
    pub font_family: String,
    pub locale: String,
    pub show_welcome_banner: bool,
}

#[flutter_rust_bridge::frb(mirror(LayoutSettings))]
pub struct _LayoutSettings {
    pub ui_size: String,
    pub editor_bar_layout: String,
    pub editor_bar_height: f64,
    pub terminal_keys_layout: String,
    pub terminal_bar_height: f64,
    pub handedness: String,
    pub status_footer_mode: String,
    pub footer_show_diagnostics: bool,
    pub footer_show_cursor: bool,
    pub footer_show_encoding: bool,
    pub footer_show_lsp: bool,
    pub footer_show_language: bool,
}

#[flutter_rust_bridge::frb(mirror(EditorSettings))]
pub struct _EditorSettings {
    pub font_size: f64,
    pub line_numbers: bool,
    pub code_folding: bool,
    pub indent_guides: bool,
    pub active_line: bool,
    pub bracket_matching: bool,
    pub auto_close_brackets: bool,
    pub highlight_whitespace: bool,
    pub autocomplete: bool,
    pub word_wrap: bool,
    pub hide_dotfiles: bool,
    pub auto_save_before_run: bool,
}

#[flutter_rust_bridge::frb(mirror(TerminalCwdPreset))]
pub struct _TerminalCwdPreset {
    pub id: String,
    pub label: String,
    pub path: String,
}

#[flutter_rust_bridge::frb(mirror(TerminalSettings))]
pub struct _TerminalSettings {
    pub theme_id: String,
    pub font_size: f64,
    pub show_extra_keys: bool,
    pub cursor_blink: bool,
    pub show_path_strip: bool,
    pub default_cwd: String,
    pub cwd_presets: Vec<TerminalCwdPreset>,
}

#[flutter_rust_bridge::frb(mirror(GitSettings))]
pub struct _GitSettings {
    pub author_name: String,
    pub author_email: String,
}

#[flutter_rust_bridge::frb(mirror(StorageSettings))]
pub struct _StorageSettings {
    pub use_external_projects_root: bool,
}

#[flutter_rust_bridge::frb(mirror(SshProfile))]
pub struct _SshProfile {
    pub id: String,
    pub label: String,
    pub host: String,
    pub port: u16,
    pub username: String,
    pub auth_method: String,
    pub private_key_path: String,
}

#[flutter_rust_bridge::frb(mirror(SshSettings))]
pub struct _SshSettings {
    pub profiles: Vec<SshProfile>,
}

#[flutter_rust_bridge::frb(mirror(AdvancedSettings))]
pub struct _AdvancedSettings {
    pub toolchain_repo: String,
    pub toolchain_release_tag: String,
    pub toolchain_install_dir: String,
    pub use_github_token_for_releases: bool,
    pub max_concurrent_downloads: u32,
    pub keep_downloaded_archives: bool,
}

#[flutter_rust_bridge::frb(mirror(RustCargoSettings))]
pub struct _RustCargoSettings {
    pub rustflags: String,
    pub cargo_jobs: u32,
    pub offline: bool,
    pub locked: bool,
    pub incremental: bool,
    pub check_command: String,
    pub term_color: String,
    pub term_verbose: bool,
    pub http_timeout_secs: u32,
    pub rustc_wrapper: String,
    pub rust_backtrace: String,
    pub extra_cargo_args: String,
    pub extra_env: String,
}

#[flutter_rust_bridge::frb(mirror(RustAnalyzerSettings))]
pub struct _RustAnalyzerSettings {
    pub memory_preset: String,
    pub lru_capacity: u32,
    pub num_threads: u32,
    pub cache_priming: bool,
    pub diagnostics_enable: bool,
    pub diagnostics_experimental: bool,
    pub diagnostics_disabled: String,
    pub live_diagnostics_pull: bool,
    pub check_on_save: bool,
    pub check_command: String,
    pub check_all_targets: bool,
    pub check_extra_args: String,
    pub build_scripts_enable: bool,
    pub proc_macro_enable: bool,
    pub cargo_all_features: bool,
    pub cargo_no_default_features: bool,
    pub cargo_features: String,
    pub cargo_target_override: String,
    pub completion_autoimport: bool,
    pub completion_postfix: bool,
    pub completion_callable_snippets: String,
    pub inlay_hints_enable: bool,
    pub inlay_type_hints: bool,
    pub inlay_parameter_hints: bool,
    pub inlay_chaining_hints: bool,
    pub inlay_binding_mode_hints: bool,
    pub semantic_tokens_enable: bool,
    pub rustfmt_extra_args: String,
    pub lens_enable: bool,
    pub log_level: String,
}

#[flutter_rust_bridge::frb(mirror(CustomTheme))]
pub struct _CustomTheme {
    pub id: String,
    pub name: String,
    pub is_dark: bool,
    pub background: String,
    pub surface: String,
    pub card: String,
    pub primary: String,
    pub accent: String,
    pub text: String,
    pub text_dark: String,
    pub border: String,
    pub error: String,
    pub warning: String,
    pub success: String,
}

#[flutter_rust_bridge::frb(mirror(IdeSettings))]
pub struct _IdeSettings {
    pub appearance: AppearanceSettings,
    pub layout: LayoutSettings,
    pub editor: EditorSettings,
    pub terminal: TerminalSettings,
    pub git: GitSettings,
    pub storage: StorageSettings,
    pub ssh: SshSettings,
    pub advanced: AdvancedSettings,
    pub rust_cargo: RustCargoSettings,
    pub rust_analyzer: RustAnalyzerSettings,
    pub custom_themes: Vec<CustomTheme>,
}

#[flutter_rust_bridge::frb(mirror(SettingsPatch))]
pub struct _SettingsPatch {
    pub theme_id: Option<String>,
    pub font_family: Option<String>,
    pub locale: Option<String>,
    pub show_welcome_banner: Option<bool>,
    pub ui_size: Option<String>,
    pub editor_bar_layout: Option<String>,
    pub editor_bar_height: Option<f64>,
    pub terminal_keys_layout: Option<String>,
    pub terminal_bar_height: Option<f64>,
    pub handedness: Option<String>,
    pub status_footer_mode: Option<String>,
    pub footer_show_diagnostics: Option<bool>,
    pub footer_show_cursor: Option<bool>,
    pub footer_show_encoding: Option<bool>,
    pub footer_show_lsp: Option<bool>,
    pub footer_show_language: Option<bool>,
    pub editor_font_size: Option<f64>,
    pub line_numbers: Option<bool>,
    pub code_folding: Option<bool>,
    pub indent_guides: Option<bool>,
    pub active_line: Option<bool>,
    pub bracket_matching: Option<bool>,
    pub auto_close_brackets: Option<bool>,
    pub highlight_whitespace: Option<bool>,
    pub autocomplete: Option<bool>,
    pub word_wrap: Option<bool>,
    pub hide_dotfiles: Option<bool>,
    pub auto_save_before_run: Option<bool>,
    pub terminal_theme_id: Option<String>,
    pub terminal_font_size: Option<f64>,
    pub show_extra_keys: Option<bool>,
    pub cursor_blink: Option<bool>,
    pub show_path_strip: Option<bool>,
    pub terminal_default_cwd: Option<String>,
    pub terminal_cwd_presets: Option<Vec<TerminalCwdPreset>>,
    pub git_author_name: Option<String>,
    pub git_author_email: Option<String>,
    pub use_external_projects_root: Option<bool>,
    pub ssh_profiles: Option<Vec<SshProfile>>,
    pub toolchain_repo: Option<String>,
    pub toolchain_release_tag: Option<String>,
    pub toolchain_install_dir: Option<String>,
    pub use_github_token_for_releases: Option<bool>,
    pub max_concurrent_downloads: Option<u32>,
    pub keep_downloaded_archives: Option<bool>,
    pub rustflags: Option<String>,
    pub cargo_jobs: Option<u32>,
    pub cargo_offline: Option<bool>,
    pub cargo_locked: Option<bool>,
    pub cargo_incremental: Option<bool>,
    pub cargo_check_command: Option<String>,
    pub cargo_term_color: Option<String>,
    pub cargo_term_verbose: Option<bool>,
    pub cargo_http_timeout_secs: Option<u32>,
    pub rustc_wrapper: Option<String>,
    pub rust_backtrace: Option<String>,
    pub extra_cargo_args: Option<String>,
    pub extra_env: Option<String>,
    pub ra_memory_preset: Option<String>,
    pub ra_lru_capacity: Option<u32>,
    pub ra_num_threads: Option<u32>,
    pub ra_cache_priming: Option<bool>,
    pub ra_diagnostics_enable: Option<bool>,
    pub ra_diagnostics_experimental: Option<bool>,
    pub ra_diagnostics_disabled: Option<String>,
    pub ra_live_diagnostics_pull: Option<bool>,
    pub ra_check_on_save: Option<bool>,
    pub ra_check_command: Option<String>,
    pub ra_check_all_targets: Option<bool>,
    pub ra_check_extra_args: Option<String>,
    pub ra_build_scripts_enable: Option<bool>,
    pub ra_proc_macro_enable: Option<bool>,
    pub ra_cargo_all_features: Option<bool>,
    pub ra_cargo_no_default_features: Option<bool>,
    pub ra_cargo_features: Option<String>,
    pub ra_cargo_target_override: Option<String>,
    pub ra_completion_autoimport: Option<bool>,
    pub ra_completion_postfix: Option<bool>,
    pub ra_completion_callable_snippets: Option<String>,
    pub ra_inlay_hints_enable: Option<bool>,
    pub ra_inlay_type_hints: Option<bool>,
    pub ra_inlay_parameter_hints: Option<bool>,
    pub ra_inlay_chaining_hints: Option<bool>,
    pub ra_inlay_binding_mode_hints: Option<bool>,
    pub ra_semantic_tokens_enable: Option<bool>,
    pub ra_rustfmt_extra_args: Option<String>,
    pub ra_lens_enable: Option<bool>,
    pub ra_log_level: Option<String>,
    pub custom_themes: Option<Vec<CustomTheme>>,
}

/// The non-secret settings of the IDE.
///
/// They are read from `settings.toml` in the config directory of the app. A
/// missing file yields the documented defaults. Secrets are never part of it:
/// they live in the Keystore backed storage of the Dart layer.
///
/// # Errors
///
/// Returns an error when the settings file cannot be read or parsed.
pub fn load_settings() -> Result<IdeSettings> {
    settings::load().map_err(Into::into)
}

/// Applies a change to the settings and returns the complete result.
///
/// Only the fields that are set in the patch are changed. The file is written
/// atomically, and the read-modify-write cycle is serialised.
///
/// # Errors
///
/// Returns an error when the patch cannot be applied or the settings cannot be written.
pub fn update_settings(patch: SettingsPatch) -> Result<IdeSettings> {
    settings::update(&patch).map_err(Into::into)
}

/// Replaces the settings with `settings`.
///
/// Used by the Settings Import / Restore flow.
///
/// # Errors
///
/// Returns an error when the settings cannot be written.
pub fn replace_settings(settings: IdeSettings) -> Result<()> {
    settings::replace(&settings).map_err(Into::into)
}

/// Serializes `settings` as TOML for the Settings Export flow.
///
/// # Errors
///
/// Returns an error when the settings cannot be serialized.
#[flutter_rust_bridge::frb(sync)]
pub fn settings_to_toml(settings: IdeSettings) -> Result<String> {
    settings::to_toml(&settings).map_err(Into::into)
}

/// Parses a TOML settings snapshot for the Settings Import flow.
///
/// Missing fields fall back to their documented defaults and unknown legacy
/// keys are ignored.
///
/// # Errors
///
/// Returns an error when the TOML is malformed.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_settings_toml(content: String) -> Result<IdeSettings> {
    settings::from_toml(&content).map_err(Into::into)
}

/// Resets the settings to the documented defaults.
///
/// # Errors
///
/// Returns an error when the defaults cannot be written.
pub fn reset_settings() -> Result<IdeSettings> {
    settings::reset().map_err(Into::into)
}

/// The path of the settings file, `None` when the runtime paths are unknown.
#[flutter_rust_bridge::frb(sync)]
pub fn settings_file_path() -> Option<String> {
    settings::settings_path()
        .ok()
        .map(|path| path.to_string_lossy().into_owned())
}