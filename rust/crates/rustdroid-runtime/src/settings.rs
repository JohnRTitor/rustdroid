//! The non-secret settings of the IDE.
//!
//! The settings live in `settings.toml` inside the config directory of the
//! app ([`crate::paths::AppRuntimePaths::config_dir`]). The Rust backend owns
//! the file: it reads and writes it directly and the Dart layer keeps a
//! snapshot for the user interface.
//!
//! Secrets (GitHub tokens, SSH credentials) are never stored here: they live
//! in the Android Keystore backed storage of the Dart layer.

use std::{
    fs,
    path::{Path, PathBuf},
};

use {
    parking_lot::Mutex,
    serde::{Deserialize, Serialize},
    thiserror::Error,
};

use crate::paths;

/// The name of the settings file inside the config directory.
pub const SETTINGS_FILE_NAME: &str = "settings.toml";

/// Errors of the settings storage.
#[derive(Debug, Error)]
pub enum SettingsError {
    /// The runtime paths were not installed, so the file cannot be located.
    #[error("The runtime paths were not initialized")]
    RuntimeNotInitialized,
    /// The settings file could not be read or written.
    #[error("The settings file could not be accessed: {0}")]
    Io(#[from] std::io::Error),
    /// The settings file is not valid TOML for the settings model.
    #[error("The settings file is malformed: {0}")]
    Parse(#[from] toml::de::Error),
    /// The settings could not be serialized.
    #[error("The settings could not be serialized: {0}")]
    Serialize(#[from] toml::ser::Error),
}

/// The appearance settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AppearanceSettings {
    /// The id of the selected theme.
    pub theme_id: String,
    /// The font family of the editor and the terminal.
    pub font_family: String,
    /// The locale of the user interface.
    pub locale: String,
    /// Whether the welcome banner is shown on the home dashboard.
    pub show_welcome_banner: bool,
}

impl Default for AppearanceSettings {
    fn default() -> Self {
        Self {
            theme_id: "github_dark".to_string(),
            font_family: "monospace".to_string(),
            locale: "en".to_string(),
            show_welcome_banner: true,
        }
    }
}

/// The editor settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "the flags mirror the persisted settings schema"
)]
pub struct EditorSettings {
    /// The font size in points.
    pub font_size: f64,
    /// Whether the line numbers are shown.
    pub line_numbers: bool,
    /// Whether code blocks can be folded.
    pub code_folding: bool,
    /// Whether indentation guide lines are shown.
    pub indent_guides: bool,
    /// Whether the active line is highlighted.
    pub active_line: bool,
    /// Whether matching brackets are highlighted.
    pub bracket_matching: bool,
    /// Whether opening brackets and quotes auto-insert matching closers.
    pub auto_close_brackets: bool,
    /// Whether trailing whitespace is highlighted.
    pub highlight_whitespace: bool,
    /// Whether completions are suggested.
    pub autocomplete: bool,
    /// Whether long lines are wrapped.
    pub word_wrap: bool,
    /// Whether dotfiles are hidden in the file tree.
    pub hide_dotfiles: bool,
    /// Whether dirty files are saved before a build or a run.
    pub auto_save_before_run: bool,
}

impl Default for EditorSettings {
    fn default() -> Self {
        Self {
            font_size: 14.0,
            line_numbers: true,
            code_folding: true,
            indent_guides: true,
            active_line: true,
            bracket_matching: true,
            auto_close_brackets: true,
            highlight_whitespace: true,
            autocomplete: true,
            word_wrap: false,
            hide_dotfiles: true,
            auto_save_before_run: true,
        }
    }
}

/// A saved terminal working-directory preset.
#[derive(Debug, Default, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct TerminalCwdPreset {
    /// Stable unique id of the preset.
    pub id: String,
    /// Human-readable label shown in the preset picker.
    pub label: String,
    /// Absolute directory path the preset jumps to.
    pub path: String,
}

/// The terminal settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct TerminalSettings {
    /// The id of the terminal color scheme.
    pub theme_id: String,
    /// The font size in points.
    pub font_size: f64,
    /// Whether the virtual extra keys bar is shown.
    pub show_extra_keys: bool,
    /// Whether the cursor blinks.
    pub cursor_blink: bool,
    /// Whether the slim path/shell strip is shown below the unified terminal bar (Option A vs Option B).
    pub show_path_strip: bool,
    /// Optional default starting working directory for generic terminal opens.
    ///
    /// Empty means use the app projects root.
    pub default_cwd: String,
    /// User-defined working-directory presets for quick jumping in the terminal.
    pub cwd_presets: Vec<TerminalCwdPreset>,
}

impl Default for TerminalSettings {
    fn default() -> Self {
        Self {
            theme_id: "rustdroid_dark".to_string(),
            font_size: 13.0,
            show_extra_keys: true,
            cursor_blink: true,
            show_path_strip: true,
            default_cwd: String::new(),
            cwd_presets: Vec::new(),
        }
    }
}

/// The Git settings.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct GitSettings {
    /// The author name of the commits.
    pub author_name: String,
    /// The author e-mail of the commits.
    pub author_email: String,
}

impl Default for GitSettings {
    fn default() -> Self {
        Self {
            author_name: "RustDroid User".to_string(),
            author_email: "user@rustdroid.local".to_string(),
        }
    }
}

/// The storage settings.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct StorageSettings {
    /// Whether the projects root on the shared storage is used.
    pub use_external_projects_root: bool,
}

/// A saved SSH connection.
///
/// The password and the key passphrase are not part of it: they live in the
/// Keystore backed secret storage of the app.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SshProfile {
    /// The unique id of the profile.
    pub id: String,
    /// The label shown in the picker.
    pub label: String,
    /// The host name or address.
    pub host: String,
    /// The SSH port.
    pub port: u16,
    /// The user name.
    pub username: String,
    /// The authentication method (`password` or `private_key`).
    pub auth_method: String,
    /// The private key file, for the `private_key` method.
    pub private_key_path: String,
}

impl Default for SshProfile {
    fn default() -> Self {
        Self {
            id: String::new(),
            label: String::new(),
            host: String::new(),
            port: 22,
            username: String::new(),
            auth_method: "password".to_string(),
            private_key_path: String::new(),
        }
    }
}

/// The SSH settings.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct SshSettings {
    /// The saved connections.
    pub profiles: Vec<SshProfile>,
}

/// The advanced settings that override the built-in toolchain defaults.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct AdvancedSettings {
    /// The `owner/repo` slug of the toolchain release repository.
    ///
    /// Empty for the built-in default of the app.
    pub toolchain_repo: String,
    /// The release tag to install from.
    ///
    /// Empty for the latest release.
    pub toolchain_release_tag: String,
    /// The directory the toolchain is installed into.
    ///
    /// Empty for the default directory.
    pub toolchain_install_dir: String,
    /// Whether the stored GitHub token is sent to the release API.
    pub use_github_token_for_releases: bool,
    /// Maximum number of toolchain archives downloaded in parallel (`1..=6`).
    pub max_concurrent_downloads: u32,
    /// Whether downloaded toolchain archives are kept on disk for offline repair/restore.
    pub keep_downloaded_archives: bool,
}

impl Default for AdvancedSettings {
    fn default() -> Self {
        Self {
            toolchain_repo: String::new(),
            toolchain_release_tag: String::new(),
            toolchain_install_dir: String::new(),
            use_github_token_for_releases: false,
            max_concurrent_downloads: 2,
            keep_downloaded_archives: false,
        }
    }
}

/// A theme the user built in the theme editor.
///
/// The colors are `#AARRGGBB` strings, so the file stays human readable and
/// editable.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct CustomTheme {
    /// The unique id of the theme.
    pub id: String,
    /// The display name of the theme.
    pub name: String,
    /// Whether the theme is dark.
    pub is_dark: bool,
    /// The background color.
    pub background: String,
    /// The surface color.
    pub surface: String,
    /// The card color.
    pub card: String,
    /// The primary color.
    pub primary: String,
    /// The accent color.
    pub accent: String,
    /// The text color.
    pub text: String,
    /// The muted text color.
    pub text_dark: String,
    /// The border color.
    pub border: String,
    /// The error color.
    pub error: String,
    /// The warning color.
    pub warning: String,
    /// The success color.
    pub success: String,
}

impl Default for CustomTheme {
    fn default() -> Self {
        Self {
            id: String::new(),
            name: String::new(),
            is_dark: true,
            background: "#FF0D1117".to_string(),
            surface: "#FF161B22".to_string(),
            card: "#FF21262D".to_string(),
            primary: "#FF58A6FF".to_string(),
            accent: "#FF1F6FEB".to_string(),
            text: "#FFF0F6FC".to_string(),
            text_dark: "#FF8B949E".to_string(),
            border: "#FF30363D".to_string(),
            error: "#FFF85149".to_string(),
            warning: "#FFD29922".to_string(),
            success: "#FF3FB950".to_string(),
        }
    }
}

/// Global Rust and Cargo build settings applied across projects.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "the flags mirror the persisted settings schema"
)]
pub struct RustCargoSettings {
    /// Global `RUSTFLAGS` merged into `CARGO_ENCODED_RUSTFLAGS`.
    pub rustflags: String,
    /// Parallel Cargo jobs (`0` = auto, `1..=16`).
    pub cargo_jobs: u32,
    /// Pass `--offline` / `CARGO_NET_OFFLINE=true`.
    pub offline: bool,
    /// Pass `--locked`.
    pub locked: bool,
    /// Enable incremental compilation (`CARGO_INCREMENTAL`).
    pub incremental: bool,
    /// Default check command (`"check"` or `"clippy"`).
    pub check_command: String,
    /// Cargo terminal color mode (`"auto"`, `"always"`, `"never"`).
    pub term_color: String,
    /// Enable verbose Cargo output (`CARGO_TERM_VERBOSE`).
    pub term_verbose: bool,
    /// Cargo HTTP timeout in seconds (`CARGO_HTTP_TIMEOUT`).
    pub http_timeout_secs: u32,
    /// Optional `RUSTC_WRAPPER` binary (for example `sccache`).
    pub rustc_wrapper: String,
    /// Default `RUST_BACKTRACE` for run terminals (`"0"`, `"1"`, `"full"`).
    pub rust_backtrace: String,
    /// Extra whitespace/quote-separated Cargo CLI arguments.
    pub extra_cargo_args: String,
    /// Extra `KEY=VALUE` lines passed to Cargo and `rust-analyzer`.
    pub extra_env: String,
}

impl Default for RustCargoSettings {
    fn default() -> Self {
        Self {
            rustflags: String::new(),
            cargo_jobs: 0,
            offline: false,
            locked: false,
            incremental: true,
            check_command: "check".to_string(),
            term_color: "auto".to_string(),
            term_verbose: false,
            http_timeout_secs: 30,
            rustc_wrapper: String::new(),
            rust_backtrace: "1".to_string(),
            extra_cargo_args: String::new(),
            extra_env: String::new(),
        }
    }
}

/// Settings controlling the `rust-analyzer` language server.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "the flags mirror the persisted settings schema"
)]
pub struct RustAnalyzerSettings {
    /// Preset name (`"low"`, `"balanced"`, `"full"`, `"custom"`).
    pub memory_preset: String,
    /// Salsa LRU query cache capacity (`0` = rust-analyzer default).
    pub lru_capacity: u32,
    /// Number of worker threads (`0` = auto).
    pub num_threads: u32,
    /// Whether cache priming runs after workspace load.
    pub cache_priming: bool,
    /// Whether native `rust-analyzer` diagnostics are enabled.
    pub diagnostics_enable: bool,
    /// Whether experimental `rust-analyzer` diagnostics are enabled.
    pub diagnostics_experimental: bool,
    /// Comma-separated diagnostic codes to suppress.
    pub diagnostics_disabled: String,
    /// Whether `textDocument/diagnostic` is pulled on open/change for live
    /// unsaved-buffer squigglies.
    pub live_diagnostics_pull: bool,
    /// Whether flycheck runs automatically on save.
    pub check_on_save: bool,
    /// Flycheck command (`"check"` or `"clippy"`).
    pub check_command: String,
    /// Whether flycheck passes `--all-targets`.
    pub check_all_targets: bool,
    /// Extra arguments passed to flycheck.
    pub check_extra_args: String,
    /// Whether `build.rs` build scripts are executed by `rust-analyzer`.
    pub build_scripts_enable: bool,
    /// Whether procedural macros are expanded by `rust-analyzer`.
    pub proc_macro_enable: bool,
    /// Whether Cargo loads all features (`--all-features`).
    pub cargo_all_features: bool,
    /// Whether Cargo disables default features (`--no-default-features`).
    pub cargo_no_default_features: bool,
    /// Comma-separated Cargo features to enable.
    pub cargo_features: String,
    /// Optional Cargo target triple override.
    pub cargo_target_override: String,
    /// Whether completion includes auto-import suggestions.
    pub completion_autoimport: bool,
    /// Whether completion includes postfix snippets.
    pub completion_postfix: bool,
    /// Callable snippet mode (`"fill_arguments"`, `"add_parentheses"`, `"none"`).
    pub completion_callable_snippets: String,
    /// Master toggle for inlay hints in the editor.
    pub inlay_hints_enable: bool,
    /// Show inferred type inlay hints.
    pub inlay_type_hints: bool,
    /// Show parameter name inlay hints.
    pub inlay_parameter_hints: bool,
    /// Show method chaining type inlay hints.
    pub inlay_chaining_hints: bool,
    /// Show binding mode (`ref`/`mut`) inlay hints.
    pub inlay_binding_mode_hints: bool,
    /// Whether semantic tokens highlighting is fetched from `rust-analyzer`.
    pub semantic_tokens_enable: bool,
    /// Extra arguments passed to `rustfmt`.
    pub rustfmt_extra_args: String,
    /// Whether code lenses are enabled.
    pub lens_enable: bool,
    /// `RA_LOG` filter level (`"error"`, `"warn"`, `"info"`, `"debug"`).
    pub log_level: String,
}

impl Default for RustAnalyzerSettings {
    fn default() -> Self {
        Self {
            memory_preset: "balanced".to_string(),
            lru_capacity: if cfg!(target_os = "android") { 64 } else { 128 },
            num_threads: 2,
            cache_priming: false,
            diagnostics_enable: true,
            diagnostics_experimental: true,
            diagnostics_disabled: String::new(),
            live_diagnostics_pull: true,
            check_on_save: true,
            check_command: "check".to_string(),
            check_all_targets: true,
            check_extra_args: String::new(),
            build_scripts_enable: true,
            proc_macro_enable: true,
            cargo_all_features: false,
            cargo_no_default_features: false,
            cargo_features: String::new(),
            cargo_target_override: String::new(),
            completion_autoimport: true,
            completion_postfix: true,
            completion_callable_snippets: "add_parentheses".to_string(),
            inlay_hints_enable: false,
            inlay_type_hints: true,
            inlay_parameter_hints: true,
            inlay_chaining_hints: true,
            inlay_binding_mode_hints: false,
            semantic_tokens_enable: false,
            rustfmt_extra_args: String::new(),
            lens_enable: false,
            log_level: "warn".to_string(),
        }
    }
}

/// Parses newline-separated `KEY=VALUE` environment entries, skipping blanks
/// and `#` comments.
#[must_use]
pub fn parse_env_entries(raw: &str) -> Vec<(String, String)> {
    raw.lines()
        .filter_map(|line| {
            let trimmed = line.trim();
            if trimmed.is_empty() || trimmed.starts_with('#') {
                return None;
            }
            let (key, value) = trimmed.split_once('=')?;
            let key = key.trim();
            if key.is_empty() {
                return None;
            }
            Some((key.to_string(), value.trim().to_string()))
        })
        .collect()
}

/// Splits a shell-style flag string into individual arguments, supporting
/// single quotes, double quotes, and backslash escapes.
#[must_use]
pub fn split_shell_args(raw: &str) -> Vec<String> {
    let mut args = Vec::new();
    let mut current = String::new();
    let mut chars = raw.chars().peekable();
    let mut quote: Option<char> = None;

    while let Some(ch) = chars.next() {
        match quote {
            Some(q) if ch == q => quote = None,
            Some('\'') => current.push(ch),
            Some(_) | None if ch == '\\' => {
                if let Some(next) = chars.next() {
                    current.push(next);
                }
            }
            None if ch.is_whitespace() => {
                if !current.is_empty() {
                    args.push(std::mem::take(&mut current));
                }
            }
            None if ch == '\'' || ch == '"' => quote = Some(ch),
            Some(_) | None => current.push(ch),
        }
    }
    if !current.is_empty() {
        args.push(current);
    }
    args
}

/// UI density, bar layouts, handedness, and mobile sizing preferences.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
#[expect(
    clippy::struct_excessive_bools,
    reason = "the flags mirror the persisted settings schema"
)]
pub struct LayoutSettings {
    /// Global UI size preset (`"compact"`, `"comfortable"`, `"large"`).
    pub ui_size: String,
    /// Editor accessory bar layout (`"unified"`, `"split_actions_top"`,
    /// `"split_symbols_top"`, `"thumb_dock"`).
    pub editor_bar_layout: String,
    /// Editor symbol/action bar row height in dp (`0.0` = auto from `ui_size`).
    pub editor_bar_height: f64,
    /// Terminal extra-keys layout (`"single_row"`, `"two_row"`).
    pub terminal_keys_layout: String,
    /// Terminal extra-keys row height in dp (`0.0` = auto from `ui_size`).
    pub terminal_bar_height: f64,
    /// Thumb reach bias (`"right"` or `"left"`).
    pub handedness: String,
    /// Status footer display mode (`"normal"`, `"compact"`, `"hidden"`).
    pub status_footer_mode: String,
    /// Show errors/warnings counter in the status footer.
    pub footer_show_diagnostics: bool,
    /// Show cursor line/column in the status footer.
    pub footer_show_cursor: bool,
    /// Show file encoding in the status footer.
    pub footer_show_encoding: bool,
    /// Show LSP status badge in the status footer.
    pub footer_show_lsp: bool,
    /// Show language mode badge in the status footer.
    pub footer_show_language: bool,
}

impl Default for LayoutSettings {
    fn default() -> Self {
        Self {
            ui_size: "comfortable".to_string(),
            editor_bar_layout: "split_symbols_top".to_string(),
            editor_bar_height: 0.0,
            terminal_keys_layout: "two_row".to_string(),
            terminal_bar_height: 0.0,
            handedness: "right".to_string(),
            status_footer_mode: "normal".to_string(),
            footer_show_diagnostics: true,
            footer_show_cursor: true,
            footer_show_encoding: true,
            footer_show_lsp: true,
            footer_show_language: true,
        }
    }
}

/// Everything `settings.toml` holds.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct IdeSettings {
    /// The appearance settings.
    pub appearance: AppearanceSettings,
    /// Mobile layout, sizing, handedness, and bar preferences.
    pub layout: LayoutSettings,
    /// The editor settings.
    pub editor: EditorSettings,
    /// The terminal settings.
    pub terminal: TerminalSettings,
    /// The Git settings.
    pub git: GitSettings,
    /// The storage settings.
    pub storage: StorageSettings,
    /// The SSH settings.
    pub ssh: SshSettings,
    /// The advanced settings that override the built-in toolchain defaults.
    pub advanced: AdvancedSettings,
    /// Global Rust and Cargo build settings.
    pub rust_cargo: RustCargoSettings,
    /// `rust-analyzer` language server settings.
    pub rust_analyzer: RustAnalyzerSettings,
    /// The themes the user built.
    pub custom_themes: Vec<CustomTheme>,
}

/// Declares the fields of [`SettingsPatch`] once.
///
/// The struct, [`SettingsPatch::apply_to`] and the `patch_cases` test table are
/// all generated from the same list, so a new setting can never be added to
/// one of them only. A field is declared with its type, the dotted settings key
/// it changes, the path inside [`IdeSettings`] and a sample value that differs
/// from the default (the test asserts that exactly one setting changed).
macro_rules! define_settings_patch {
    (
        $(
            $(#[$field_doc:meta])*
            $field:ident: $ty:ty => $key:literal [ $target:ident $(. $sub:ident)* ] $sample:expr
        ),* $(,)?
    ) => {
        /// A change of one or more settings.
        ///
        /// Every field is optional: only the fields that are set are applied, the
        /// rest of the settings is left untouched. It is the write API of the Dart
        /// layer, which changes a single setting at a time.
        #[derive(Debug, Clone, Default, PartialEq)]
        pub struct SettingsPatch {
            $(
                $(#[$field_doc])*
                pub $field: Option<$ty>,
            )*
        }

        impl SettingsPatch {
            /// Applies the patch to `settings`.
            pub fn apply_to(&self, settings: &mut IdeSettings) {
                $(
                    if let Some(value) = &self.$field {
                        settings.$target$(.$sub)*.clone_from(value);
                    }
                )*
            }
        }

        /// One patch per [`SettingsPatch`] field, with the dotted path it changes.
        #[cfg(test)]
        fn patch_cases() -> Vec<(&'static str, SettingsPatch)> {
            vec![
                $(
                    (
                        $key,
                        SettingsPatch {
                            $field: Some($sample),
                            ..SettingsPatch::default()
                        },
                    ),
                )*
            ]
        }
    };
}

define_settings_patch! {
    /// A new theme id.
    theme_id: String => "appearance.theme_id" [appearance.theme_id] "dracula".to_string(),
    /// A new font family.
    font_family: String => "appearance.font_family" [appearance.font_family] "firaCode".to_string(),
    /// A new locale.
    locale: String => "appearance.locale" [appearance.locale] "de".to_string(),
    /// A new "show welcome banner" value.
    show_welcome_banner: bool => "appearance.show_welcome_banner" [appearance.show_welcome_banner] false,
    /// A new global UI size preset.
    ui_size: String => "layout.ui_size" [layout.ui_size] "large".to_string(),
    /// A new editor accessory bar layout.
    editor_bar_layout: String => "layout.editor_bar_layout" [layout.editor_bar_layout] "thumb_dock".to_string(),
    /// A new editor bar height override (`0.0` = auto).
    editor_bar_height: f64 => "layout.editor_bar_height" [layout.editor_bar_height] 52.0,
    /// A new terminal extra-keys layout.
    terminal_keys_layout: String => "layout.terminal_keys_layout" [layout.terminal_keys_layout] "single_row".to_string(),
    /// A new terminal extra-keys bar height override (`0.0` = auto).
    terminal_bar_height: f64 => "layout.terminal_bar_height" [layout.terminal_bar_height] 54.0,
    /// A new thumb-reach handedness bias.
    handedness: String => "layout.handedness" [layout.handedness] "left".to_string(),
    /// A new status footer mode.
    status_footer_mode: String => "layout.status_footer_mode" [layout.status_footer_mode] "compact".to_string(),
    /// Show diagnostics in status footer.
    footer_show_diagnostics: bool => "layout.footer_show_diagnostics" [layout.footer_show_diagnostics] false,
    /// Show cursor position in status footer.
    footer_show_cursor: bool => "layout.footer_show_cursor" [layout.footer_show_cursor] false,
    /// Show file encoding in status footer.
    footer_show_encoding: bool => "layout.footer_show_encoding" [layout.footer_show_encoding] false,
    /// Show LSP badge in status footer.
    footer_show_lsp: bool => "layout.footer_show_lsp" [layout.footer_show_lsp] false,
    /// Show language badge in status footer.
    footer_show_language: bool => "layout.footer_show_language" [layout.footer_show_language] false,
    /// A new editor font size.
    editor_font_size: f64 => "editor.font_size" [editor.font_size] 20.0,
    /// A new "line numbers" value.
    line_numbers: bool => "editor.line_numbers" [editor.line_numbers] false,
    /// A new "code folding" value.
    code_folding: bool => "editor.code_folding" [editor.code_folding] false,
    /// A new "indent guides" value.
    indent_guides: bool => "editor.indent_guides" [editor.indent_guides] false,
    /// A new "active line" value.
    active_line: bool => "editor.active_line" [editor.active_line] false,
    /// A new "bracket matching" value.
    bracket_matching: bool => "editor.bracket_matching" [editor.bracket_matching] false,
    /// A new "auto close brackets" value.
    auto_close_brackets: bool => "editor.auto_close_brackets" [editor.auto_close_brackets] false,
    /// A new "highlight whitespace" value.
    highlight_whitespace: bool => "editor.highlight_whitespace" [editor.highlight_whitespace] false,
    /// A new "autocomplete" value.
    autocomplete: bool => "editor.autocomplete" [editor.autocomplete] false,
    /// A new "word wrap" value.
    word_wrap: bool => "editor.word_wrap" [editor.word_wrap] true,
    /// A new "hide dotfiles" value.
    hide_dotfiles: bool => "editor.hide_dotfiles" [editor.hide_dotfiles] false,
    /// A new "auto save before run" value.
    auto_save_before_run: bool => "editor.auto_save_before_run" [editor.auto_save_before_run] false,
    /// A new terminal theme id.
    terminal_theme_id: String => "terminal.theme_id" [terminal.theme_id] "nord".to_string(),
    /// A new terminal font size.
    terminal_font_size: f64 => "terminal.font_size" [terminal.font_size] 18.0,
    /// A new "show extra keys" value.
    show_extra_keys: bool => "terminal.show_extra_keys" [terminal.show_extra_keys] false,
    /// A new "cursor blink" value.
    cursor_blink: bool => "terminal.cursor_blink" [terminal.cursor_blink] false,
    /// A new "show path strip" value (Option A vs Option B terminal header).
    show_path_strip: bool => "terminal.show_path_strip" [terminal.show_path_strip] false,
    /// A new default starting PWD for generic terminal opens.
    terminal_default_cwd: String => "terminal.default_cwd" [terminal.default_cwd] "/data/projects".to_string(),
    /// The saved terminal working-directory presets.
    terminal_cwd_presets: Vec<TerminalCwdPreset> => "terminal.cwd_presets" [terminal.cwd_presets] vec![TerminalCwdPreset { id: "preset".to_string(), label: "Docs".to_string(), path: "/data/docs".to_string() }],
    /// A new Git author name.
    git_author_name: String => "git.author_name" [git.author_name] "Ada".to_string(),
    /// A new Git author e-mail.
    git_author_email: String => "git.author_email" [git.author_email] "ada@example.com".to_string(),
    /// A new "use external projects root" value.
    use_external_projects_root: bool => "storage.use_external_projects_root" [storage.use_external_projects_root] true,
    /// The saved SSH profiles.
    ssh_profiles: Vec<SshProfile> => "ssh.profiles" [ssh.profiles] vec![SshProfile { id: "profile".to_string(), host: "example.com".to_string(), ..SshProfile::default() }],
    /// A new toolchain release repository.
    toolchain_repo: String => "advanced.toolchain_repo" [advanced.toolchain_repo] "owner/other".to_string(),
    /// A new toolchain release tag.
    toolchain_release_tag: String => "advanced.toolchain_release_tag" [advanced.toolchain_release_tag] "toolchain-v1.0.0".to_string(),
    /// A new toolchain install directory.
    toolchain_install_dir: String => "advanced.toolchain_install_dir" [advanced.toolchain_install_dir] "/data/toolchain".to_string(),
    /// A new "use GitHub token for release lookups" value.
    use_github_token_for_releases: bool => "advanced.use_github_token_for_releases" [advanced.use_github_token_for_releases] true,
    /// A new maximum concurrent toolchain downloads count.
    max_concurrent_downloads: u32 => "advanced.max_concurrent_downloads" [advanced.max_concurrent_downloads] 4,
    /// Whether downloaded toolchain archives are retained for offline repair/restore.
    keep_downloaded_archives: bool => "advanced.keep_downloaded_archives" [advanced.keep_downloaded_archives] true,
    /// Global RUSTFLAGS.
    rustflags: String => "rust_cargo.rustflags" [rust_cargo.rustflags] "-D warnings".to_string(),
    /// Global parallel Cargo jobs.
    cargo_jobs: u32 => "rust_cargo.cargo_jobs" [rust_cargo.cargo_jobs] 4,
    /// Global offline Cargo mode.
    cargo_offline: bool => "rust_cargo.offline" [rust_cargo.offline] true,
    /// Global locked Cargo mode.
    cargo_locked: bool => "rust_cargo.locked" [rust_cargo.locked] true,
    /// Global incremental compilation toggle.
    cargo_incremental: bool => "rust_cargo.incremental" [rust_cargo.incremental] false,
    /// Global default check command.
    cargo_check_command: String => "rust_cargo.check_command" [rust_cargo.check_command] "clippy".to_string(),
    /// Global Cargo term color.
    cargo_term_color: String => "rust_cargo.term_color" [rust_cargo.term_color] "always".to_string(),
    /// Global Cargo verbose mode.
    cargo_term_verbose: bool => "rust_cargo.term_verbose" [rust_cargo.term_verbose] true,
    /// Global Cargo HTTP timeout.
    cargo_http_timeout_secs: u32 => "rust_cargo.http_timeout_secs" [rust_cargo.http_timeout_secs] 60,
    /// Global `RUSTC_WRAPPER`.
    rustc_wrapper: String => "rust_cargo.rustc_wrapper" [rust_cargo.rustc_wrapper] "sccache".to_string(),
    /// Global `RUST_BACKTRACE`.
    rust_backtrace: String => "rust_cargo.rust_backtrace" [rust_cargo.rust_backtrace] "full".to_string(),
    /// Global extra Cargo args.
    extra_cargo_args: String => "rust_cargo.extra_cargo_args" [rust_cargo.extra_cargo_args] "--no-default-features".to_string(),
    /// Global extra env lines.
    extra_env: String => "rust_cargo.extra_env" [rust_cargo.extra_env] "FOO=bar".to_string(),
    /// rust-analyzer memory preset.
    ra_memory_preset: String => "rust_analyzer.memory_preset" [rust_analyzer.memory_preset] "low".to_string(),
    /// rust-analyzer LRU capacity.
    ra_lru_capacity: u32 => "rust_analyzer.lru_capacity" [rust_analyzer.lru_capacity] 32,
    /// rust-analyzer worker thread count.
    ra_num_threads: u32 => "rust_analyzer.num_threads" [rust_analyzer.num_threads] 1,
    /// rust-analyzer cache priming toggle.
    ra_cache_priming: bool => "rust_analyzer.cache_priming" [rust_analyzer.cache_priming] true,
    /// rust-analyzer diagnostics enable toggle.
    ra_diagnostics_enable: bool => "rust_analyzer.diagnostics_enable" [rust_analyzer.diagnostics_enable] false,
    /// rust-analyzer experimental diagnostics toggle.
    ra_diagnostics_experimental: bool => "rust_analyzer.diagnostics_experimental" [rust_analyzer.diagnostics_experimental] false,
    /// rust-analyzer disabled diagnostic codes.
    ra_diagnostics_disabled: String => "rust_analyzer.diagnostics_disabled" [rust_analyzer.diagnostics_disabled] "inactive-code".to_string(),
    /// rust-analyzer live pull diagnostics toggle.
    ra_live_diagnostics_pull: bool => "rust_analyzer.live_diagnostics_pull" [rust_analyzer.live_diagnostics_pull] false,
    /// rust-analyzer check-on-save toggle.
    ra_check_on_save: bool => "rust_analyzer.check_on_save" [rust_analyzer.check_on_save] false,
    /// rust-analyzer flycheck command.
    ra_check_command: String => "rust_analyzer.check_command" [rust_analyzer.check_command] "clippy".to_string(),
    /// rust-analyzer check all targets toggle.
    ra_check_all_targets: bool => "rust_analyzer.check_all_targets" [rust_analyzer.check_all_targets] false,
    /// rust-analyzer check extra args.
    ra_check_extra_args: String => "rust_analyzer.check_extra_args" [rust_analyzer.check_extra_args] "--tests".to_string(),
    /// rust-analyzer build scripts toggle.
    ra_build_scripts_enable: bool => "rust_analyzer.build_scripts_enable" [rust_analyzer.build_scripts_enable] false,
    /// rust-analyzer proc macros toggle.
    ra_proc_macro_enable: bool => "rust_analyzer.proc_macro_enable" [rust_analyzer.proc_macro_enable] false,
    /// rust-analyzer cargo all features toggle.
    ra_cargo_all_features: bool => "rust_analyzer.cargo_all_features" [rust_analyzer.cargo_all_features] true,
    /// rust-analyzer cargo no default features toggle.
    ra_cargo_no_default_features: bool => "rust_analyzer.cargo_no_default_features" [rust_analyzer.cargo_no_default_features] true,
    /// rust-analyzer cargo features list.
    ra_cargo_features: String => "rust_analyzer.cargo_features" [rust_analyzer.cargo_features] "serde".to_string(),
    /// rust-analyzer cargo target override.
    ra_cargo_target_override: String => "rust_analyzer.cargo_target_override" [rust_analyzer.cargo_target_override] "aarch64-linux-android".to_string(),
    /// rust-analyzer completion autoimport toggle.
    ra_completion_autoimport: bool => "rust_analyzer.completion_autoimport" [rust_analyzer.completion_autoimport] false,
    /// rust-analyzer completion postfix toggle.
    ra_completion_postfix: bool => "rust_analyzer.completion_postfix" [rust_analyzer.completion_postfix] false,
    /// rust-analyzer callable snippet mode.
    ra_completion_callable_snippets: String => "rust_analyzer.completion_callable_snippets" [rust_analyzer.completion_callable_snippets] "fill_arguments".to_string(),
    /// rust-analyzer inlay hints master toggle.
    ra_inlay_hints_enable: bool => "rust_analyzer.inlay_hints_enable" [rust_analyzer.inlay_hints_enable] true,
    /// rust-analyzer inlay type hints toggle.
    ra_inlay_type_hints: bool => "rust_analyzer.inlay_type_hints" [rust_analyzer.inlay_type_hints] false,
    /// rust-analyzer inlay parameter hints toggle.
    ra_inlay_parameter_hints: bool => "rust_analyzer.inlay_parameter_hints" [rust_analyzer.inlay_parameter_hints] false,
    /// rust-analyzer inlay chaining hints toggle.
    ra_inlay_chaining_hints: bool => "rust_analyzer.inlay_chaining_hints" [rust_analyzer.inlay_chaining_hints] false,
    /// rust-analyzer inlay binding mode hints toggle.
    ra_inlay_binding_mode_hints: bool => "rust_analyzer.inlay_binding_mode_hints" [rust_analyzer.inlay_binding_mode_hints] true,
    /// rust-analyzer semantic tokens toggle.
    ra_semantic_tokens_enable: bool => "rust_analyzer.semantic_tokens_enable" [rust_analyzer.semantic_tokens_enable] true,
    /// rust-analyzer rustfmt extra args.
    ra_rustfmt_extra_args: String => "rust_analyzer.rustfmt_extra_args" [rust_analyzer.rustfmt_extra_args] "--edition=2024".to_string(),
    /// rust-analyzer code lens toggle.
    ra_lens_enable: bool => "rust_analyzer.lens_enable" [rust_analyzer.lens_enable] true,
    /// rust-analyzer log level.
    ra_log_level: String => "rust_analyzer.log_level" [rust_analyzer.log_level] "debug".to_string(),
    /// The complete list of custom themes.
    custom_themes: Vec<CustomTheme> => "custom_themes" [custom_themes] vec![CustomTheme { id: "custom".to_string(), ..CustomTheme::default() }],
}

/// Serialises the read-modify-write cycles of the settings file.
static SETTINGS_LOCK: Mutex<()> = Mutex::new(());

/// The path of the settings file.
///
/// # Errors
///
/// Returns [`SettingsError::RuntimeNotInitialized`] when the runtime paths
/// were not installed yet.
pub fn settings_path() -> Result<PathBuf, SettingsError> {
    paths::paths()
        .map(|paths| Path::new(&paths.config_dir).join(SETTINGS_FILE_NAME))
        .ok_or(SettingsError::RuntimeNotInitialized)
}

/// The settings of the app.
///
/// A missing file is not an error: the documented defaults are returned.
///
/// # Errors
///
/// Returns an error when the runtime paths are unknown, when the file cannot
/// be read or when it is malformed.
pub fn load() -> Result<IdeSettings, SettingsError> {
    load_from(&settings_path()?)
}

/// Parses `content` as `settings.toml`.
///
/// Missing fields fall back to their documented defaults and unknown legacy
/// keys are ignored.
///
/// # Errors
///
/// Returns an error when the TOML is malformed.
pub fn from_toml(content: &str) -> Result<IdeSettings, SettingsError> {
    Ok(toml::from_str(content)?)
}

/// Serializes `settings` as pretty TOML.
///
/// # Errors
///
/// Returns an error when the settings cannot be serialized.
pub fn to_toml(settings: &IdeSettings) -> Result<String, SettingsError> {
    Ok(toml::to_string_pretty(settings)?)
}

/// Reads the settings from `path`.
///
/// A missing file yields the defaults.
///
/// # Errors
///
/// Returns an error when the file cannot be read or is malformed.
pub fn load_from(path: &Path) -> Result<IdeSettings, SettingsError> {
    match fs::read_to_string(path) {
        Ok(content) => from_toml(&content),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(IdeSettings::default()),
        Err(error) => Err(SettingsError::Io(error)),
    }
}

/// Writes the settings to `settings.toml`.
///
/// The file is written atomically: the content is written to a temporary file
/// next to it and renamed over it, so a crash never leaves a half written
/// settings file.
///
/// # Errors
///
/// Returns an error when the runtime paths are unknown, when the directory
/// cannot be created or when the file cannot be written.
pub fn save(settings: &IdeSettings) -> Result<(), SettingsError> {
    save_to(&settings_path()?, settings)
}

/// Writes the settings to `path` atomically.
///
/// # Errors
///
/// Returns an error when the directory cannot be created, when the content
/// cannot be serialized or when the file cannot be written.
pub fn save_to(path: &Path, settings: &IdeSettings) -> Result<(), SettingsError> {
    let content = toml::to_string_pretty(settings)?;
    crate::fs::atomic_write(path, content.as_bytes())?;
    Ok(())
}

/// Applies `patch` to the settings on disk and returns the result.
///
/// The read-modify-write cycle is serialised, so two concurrent patches can
/// not lose each other.
///
/// # Errors
///
/// Returns an error when the settings cannot be read or written.
pub fn update(patch: &SettingsPatch) -> Result<IdeSettings, SettingsError> {
    let _guard = SETTINGS_LOCK.lock();
    let settings_file = settings_path()?;
    let mut settings = load_from(&settings_file)?;
    patch.apply_to(&mut settings);
    save_to(&settings_file, &settings)?;
    Ok(settings)
}

/// Replaces the settings on disk with `settings`.
///
/// # Errors
///
/// Returns an error when the settings cannot be written.
pub fn replace(settings: &IdeSettings) -> Result<(), SettingsError> {
    let _guard = SETTINGS_LOCK.lock();
    save(settings)
}

/// Resets the settings to the documented defaults.
///
/// # Errors
///
/// Returns an error when the defaults cannot be written.
pub fn reset() -> Result<IdeSettings, SettingsError> {
    let defaults = IdeSettings::default();
    replace(&defaults)?;
    Ok(defaults)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temp_path() -> (tempfile::TempDir, PathBuf) {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let path = dir.path().join(SETTINGS_FILE_NAME);
        (dir, path)
    }

    #[test]
    fn test_a_missing_file_yields_the_defaults() {
        let (_dir, path) = temp_path();

        let settings = load_from(&path).expect("the defaults");

        assert_eq!(settings, IdeSettings::default());
        assert_eq!(settings.appearance.theme_id, "github_dark");
        assert_eq!(settings.editor.font_size, 14.0);
        assert!(settings.editor.line_numbers);
        assert!(!settings.editor.word_wrap);
        assert_eq!(settings.terminal.theme_id, "rustdroid_dark");
        assert_eq!(settings.terminal.font_size, 13.0);
        assert_eq!(settings.git.author_name, "RustDroid User");
        assert!(!settings.storage.use_external_projects_root);
        assert!(settings.advanced.toolchain_repo.is_empty());
        assert!(settings.advanced.toolchain_release_tag.is_empty());
        assert!(settings.advanced.toolchain_install_dir.is_empty());
        assert!(!settings.advanced.use_github_token_for_releases);
        assert_eq!(settings.advanced.max_concurrent_downloads, 2);
        assert!(settings.custom_themes.is_empty());
    }

    #[test]
    fn test_the_settings_round_trip_through_the_file() {
        let (_dir, path) = temp_path();
        let mut settings = IdeSettings::default();
        settings.appearance.theme_id = "nord".to_string();
        settings.editor.font_size = 18.0;
        settings.editor.word_wrap = true;
        settings.terminal.show_extra_keys = false;
        settings.git.author_email = "ada@example.com".to_string();
        settings.advanced.toolchain_repo = "owner/other".to_string();
        settings.advanced.toolchain_release_tag = "toolchain-v1.0.0".to_string();
        settings.advanced.toolchain_install_dir = "/data/custom/toolchain".to_string();
        settings.advanced.use_github_token_for_releases = true;
        settings.advanced.max_concurrent_downloads = 4;
        settings.custom_themes.push(CustomTheme {
            id: "my_theme".to_string(),
            name: "My Theme".to_string(),
            ..CustomTheme::default()
        });

        save_to(&path, &settings).expect("the settings are written");
        let reloaded = load_from(&path).expect("the settings are read");

        assert_eq!(reloaded, settings);
    }

    #[test]
    fn test_a_partial_file_keeps_the_defaults_of_the_missing_fields() {
        let (_dir, path) = temp_path();
        fs::write(&path, "[editor]\nfont_size = 20.0\n").expect("the file is written");

        let settings = load_from(&path).expect("the settings are read");

        assert_eq!(settings.editor.font_size, 20.0);
        // The other editor settings keep their default.
        assert!(settings.editor.line_numbers);
        // The other sections keep their default too.
        assert_eq!(settings.appearance.theme_id, "github_dark");
    }

    #[test]
    fn test_a_partial_advanced_section_keeps_the_other_defaults() {
        let (_dir, path) = temp_path();
        fs::write(&path, "[advanced]\ntoolchain_repo = \"owner/other\"\n")
            .expect("the file is written");

        let settings = load_from(&path).expect("the settings are read");

        assert_eq!(settings.advanced.toolchain_repo, "owner/other");
        assert!(settings.advanced.toolchain_release_tag.is_empty());
        assert!(settings.advanced.toolchain_install_dir.is_empty());
        assert!(!settings.advanced.use_github_token_for_releases);
    }

    #[test]
    fn test_a_malformed_file_is_reported() {
        let (_dir, path) = temp_path();
        fs::write(&path, "this is not toml [").expect("the file is written");

        assert!(matches!(load_from(&path), Err(SettingsError::Parse(_))));
    }

    #[test]
    fn test_a_patch_only_changes_the_set_fields() {
        let mut settings = IdeSettings::default();
        settings.editor.font_size = 11.0;

        let patch = SettingsPatch {
            theme_id: Some("dracula".to_string()),
            word_wrap: Some(true),
            ..SettingsPatch::default()
        };
        patch.apply_to(&mut settings);

        assert_eq!(settings.appearance.theme_id, "dracula");
        assert!(settings.editor.word_wrap);
        // The untouched setting keeps its previous value.
        assert_eq!(settings.editor.font_size, 11.0);
    }

    #[test]
    fn test_every_patch_field_changes_only_its_own_setting() {
        let defaults = IdeSettings::default();

        for (expected_key, patch) in patch_cases() {
            let mut settings = defaults.clone();
            patch.apply_to(&mut settings);
            assert_eq!(
                changed_keys(&defaults, &settings),
                vec![expected_key.to_string()],
                "the patch for {expected_key} must change exactly that setting"
            );
        }
    }

    /// The dotted paths of the values that differ between [before] and [after].
    fn changed_keys(before: &IdeSettings, after: &IdeSettings) -> Vec<String> {
        let before = toml::Value::try_from(before).expect("a TOML value");
        let after = toml::Value::try_from(after).expect("a TOML value");
        let mut keys = Vec::new();
        collect_changed("", &before, &after, &mut keys);
        keys.sort();
        keys
    }

    fn collect_changed(
        prefix: &str,
        before: &toml::Value,
        after: &toml::Value,
        keys: &mut Vec<String>,
    ) {
        match (before, after) {
            (toml::Value::Table(before), toml::Value::Table(after)) => {
                for (key, value) in before {
                    let path = if prefix.is_empty() {
                        key.clone()
                    } else {
                        format!("{prefix}.{key}")
                    };
                    match after.get(key) {
                        Some(other) => collect_changed(&path, value, other, keys),
                        None => keys.push(path),
                    }
                }
                for key in after.keys() {
                    if !before.contains_key(key) {
                        keys.push(if prefix.is_empty() {
                            key.clone()
                        } else {
                            format!("{prefix}.{key}")
                        });
                    }
                }
            }
            _ => {
                if before != after {
                    keys.push(prefix.to_string());
                }
            }
        }
    }

    #[test]
    fn test_a_patch_carries_the_complete_theme_list() {
        let mut settings = IdeSettings::default();
        let theme = CustomTheme {
            id: "custom".to_string(),
            ..CustomTheme::default()
        };

        let patch = SettingsPatch {
            custom_themes: Some(vec![theme.clone()]),
            ..SettingsPatch::default()
        };
        patch.apply_to(&mut settings);

        assert_eq!(settings.custom_themes, vec![theme]);
    }

    #[test]
    fn test_the_saved_file_is_human_readable_toml() {
        let (_dir, path) = temp_path();
        save_to(&path, &IdeSettings::default()).expect("the settings are written");

        let content = fs::read_to_string(&path).expect("the file is read");

        assert!(content.contains("[appearance]"));
        assert!(content.contains("theme_id = \"github_dark\""));
        assert!(content.contains("[editor]"));
        assert!(content.contains("[terminal]"));
        assert!(content.contains("[advanced]"));
        // The token switch is a boolean preference, not a secret.
        assert!(content.contains("use_github_token_for_releases = false"));
        // Secrets are never part of the file.
        assert!(!content.contains("github_pat"));
        assert!(!content.contains("pat ="));
        assert!(!content.contains("password"));
        assert!(!content.contains("ghp_"));
    }

    #[test]
    fn test_removed_editor_keys_are_ignored_when_loading_an_old_file() {
        let old = r"
[editor]
auto_closing_brackets = false
highlight_whitespace = false
word_wrap = true
";
        let settings: IdeSettings = toml::from_str(old).expect("the old file still loads");
        assert!(settings.editor.word_wrap);
        // `highlight_whitespace` is restored; `auto_closing_brackets` stays
        // removed because code_forge hardcodes it.
        assert!(!settings.editor.highlight_whitespace);

        let saved = toml::to_string_pretty(&settings).expect("the settings serialize");
        assert!(!saved.contains("auto_closing_brackets"));
        assert!(saved.contains("highlight_whitespace = false"));
    }

    #[test]
    fn test_the_save_is_atomic_and_leaves_no_temporary_file() {
        let (dir, path) = temp_path();

        save_to(&path, &IdeSettings::default()).expect("the settings are written");

        assert!(path.exists());
        let leftovers: Vec<_> = fs::read_dir(dir.path())
            .expect("the directory")
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.file_name())
            .filter(|name| name != SETTINGS_FILE_NAME)
            .collect();
        assert!(leftovers.is_empty(), "leftover files: {leftovers:?}");
    }

    #[test]
    fn test_the_patch_table_covers_every_setting() {
        // The macro generates one patch case per field: a setting added to
        // IdeSettings without a patch case would be silently unpatchable.
        let settings = toml::Value::try_from(IdeSettings::default()).expect("a TOML value");
        let mut leaves = Vec::new();
        collect_leaf_keys("", &settings, &mut leaves);
        leaves.sort();

        let mut patched: Vec<String> = patch_cases()
            .into_iter()
            .map(|(key, _patch)| key.to_string())
            .collect();
        patched.sort();

        assert_eq!(leaves, patched);
    }

    /// The dotted paths of the leaf values of [value].
    fn collect_leaf_keys(prefix: &str, value: &toml::Value, keys: &mut Vec<String>) {
        match value {
            toml::Value::Table(table) => {
                for (key, value) in table {
                    let path = if prefix.is_empty() {
                        key.clone()
                    } else {
                        format!("{prefix}.{key}")
                    };
                    collect_leaf_keys(&path, value, keys);
                }
            }
            _ => keys.push(prefix.to_string()),
        }
    }
}
