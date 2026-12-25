//! The IDE run configuration of a project (`.rustdroid/run.json`).
//!
//! It only holds what Cargo does not know: the profile, the chosen target,
//! the arguments and the environment of a run. The `[profile.*]` sections of
//! `Cargo.toml` are never duplicated - the configuration is merged into the
//! Cargo invocation instead.

use std::path::{Path, PathBuf};

use {
    serde::{Deserialize, Serialize},
    thiserror::Error,
};

use rustdroid_build::{models::BuildProfile, targets::CargoTargetKind};

/// The directory of the IDE configuration inside a project.
pub const RUN_CONFIG_DIR: &str = ".rustdroid";

/// The name of the run configuration file.
pub const RUN_CONFIG_FILE: &str = "run.json";

/// How a successful build is launched.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LaunchMode {
    /// Decide from the target: a terminal for a binary, the game host for a
    /// `cdylib`.
    #[default]
    Auto,
    /// Run the binary in a terminal tab.
    Terminal,
    /// Run the `cdylib` in the native game host.
    Game,
}

/// A Cargo build target.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunTarget {
    /// The kind of the target (`bin`, `example` or `lib`).
    pub kind: CargoTargetKind,
    /// The name of the target.
    pub name: String,
}

/// An environment variable of a run.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RunEnvVar {
    /// The name of the variable.
    pub name: String,
    /// The value of the variable.
    pub value: String,
}

/// The run configuration of a project.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RunConfig {
    /// The Cargo profile (`debug` or `release`).
    pub profile: BuildProfile,
    /// The target that is built, `None` for the default target of the package.
    pub target: Option<RunTarget>,
    /// The enabled features.
    pub features: Vec<String>,
    /// Whether every feature is enabled.
    pub all_features: bool,
    /// Whether the default features are disabled.
    pub no_default_features: bool,
    /// The arguments of the program.
    pub args: Vec<String>,
    /// The environment of the program.
    pub env: Vec<RunEnvVar>,
    /// How the program is launched.
    pub launch_mode: LaunchMode,
    /// Whether dirty files are saved before the build.
    pub auto_save_before_run: bool,
}

impl Default for RunConfig {
    fn default() -> Self {
        Self {
            profile: BuildProfile::Debug,
            target: None,
            features: Vec::new(),
            all_features: false,
            no_default_features: false,
            args: Vec::new(),
            env: Vec::new(),
            launch_mode: LaunchMode::Auto,
            auto_save_before_run: true,
        }
    }
}

impl RunConfig {
    /// The Cargo arguments that are derived from the configuration.
    ///
    /// They are appended to the `cargo build` invocation; the profile is
    /// expressed as `--release` instead of a copied `[profile.*]` section.
    /// Passing `include_profile = false` leaves the profile out for callers
    /// that already select the build profile themselves.
    #[must_use]
    pub fn cargo_args(&self, include_profile: bool) -> Vec<String> {
        let mut args = Vec::new();
        if include_profile && let Some(arg) = self.profile.as_cargo_arg() {
            args.push(arg.to_string());
        }
        if self.all_features {
            args.push("--all-features".to_string());
        }
        if self.no_default_features {
            args.push("--no-default-features".to_string());
        }
        if !self.features.is_empty() {
            args.push("--features".to_string());
            args.push(self.features.join(","));
        }
        if let Some(target) = &self.target {
            match target.kind {
                CargoTargetKind::Bin => {
                    args.push("--bin".to_string());
                    args.push(target.name.clone());
                }
                CargoTargetKind::Example => {
                    args.push("--example".to_string());
                    args.push(target.name.clone());
                }
                _ => {}
            }
        }
        args
    }

    /// Whether the launch mode selects the native game host for a `cdylib`.
    #[must_use]
    pub fn launches_game(&self, is_native_game: bool) -> bool {
        match self.launch_mode {
            LaunchMode::Auto => is_native_game,
            LaunchMode::Game => true,
            LaunchMode::Terminal => false,
        }
    }
}

/// Errors of the run configuration storage.
#[derive(Debug, Error)]
pub enum RunConfigError {
    /// The file could not be read or written.
    #[error("The run configuration could not be accessed: {0}")]
    Io(#[from] std::io::Error),
    /// The file is malformed.
    #[error("The run configuration is malformed: {0}")]
    Parse(#[from] serde_json::Error),
}

/// The path of the run configuration of `project_root`.
#[must_use]
pub fn run_config_path(project_root: &Path) -> PathBuf {
    project_root.join(RUN_CONFIG_DIR).join(RUN_CONFIG_FILE)
}

/// Reads the run configuration of `project_root`.
///
/// A missing file is not an error: the documented defaults are returned.
///
/// # Errors
///
/// Returns an error when the file cannot be read or is malformed.
pub fn load(project_root: &Path) -> Result<RunConfig, RunConfigError> {
    match std::fs::read_to_string(run_config_path(project_root)) {
        Ok(content) => Ok(serde_json::from_str(&content)?),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(RunConfig::default()),
        Err(error) => Err(RunConfigError::Io(error)),
    }
}

/// Writes the run configuration of `project_root` atomically.
///
/// # Errors
///
/// Returns an error when the directory cannot be created or the file cannot
/// be written.
pub fn save(project_root: &Path, config: &RunConfig) -> Result<(), RunConfigError> {
    let path = run_config_path(project_root);
    let content = serde_json::to_string_pretty(config)?;
    rustdroid_runtime::fs::atomic_write(&path, content.as_bytes())?;
    Ok(())
}

/// Removes the run configuration of `project_root`.
///
/// # Errors
///
/// Returns an error when the file exists but cannot be removed.
pub fn clear(project_root: &Path) -> Result<(), RunConfigError> {
    match std::fs::remove_file(run_config_path(project_root)) {
        Ok(()) => Ok(()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(RunConfigError::Io(error)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_the_defaults_follow_the_cargo_conventions() {
        let config = RunConfig::default();

        assert_eq!(config.profile, BuildProfile::Debug);
        assert!(config.target.is_none());
        assert!(config.features.is_empty());
        assert!(!config.all_features);
        assert!(!config.no_default_features);
        assert!(config.args.is_empty());
        assert!(config.env.is_empty());
        assert_eq!(config.launch_mode, LaunchMode::Auto);
        assert!(config.auto_save_before_run);
    }

    #[test]
    fn test_a_missing_file_yields_the_defaults() {
        let dir = tempfile::tempdir().expect("a temporary directory");

        assert_eq!(
            load(dir.path()).expect("the defaults"),
            RunConfig::default()
        );
    }

    #[test]
    fn test_the_config_round_trips_through_the_file() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let config = RunConfig {
            profile: BuildProfile::Release,
            target: Some(RunTarget {
                kind: CargoTargetKind::Bin,
                name: "my_app".to_string(),
            }),
            features: vec!["gpu".to_string()],
            args: vec!["--verbose".to_string()],
            env: vec![RunEnvVar {
                name: "RUST_LOG".to_string(),
                value: "debug".to_string(),
            }],
            launch_mode: LaunchMode::Terminal,
            ..RunConfig::default()
        };

        save(dir.path(), &config).expect("the config is written");
        let reloaded = load(dir.path()).expect("the config is read");

        assert_eq!(reloaded, config);
        // The file lives in .rustdroid/run.json.
        assert_eq!(
            run_config_path(dir.path()),
            dir.path().join(".rustdroid").join("run.json")
        );
        // No temporary file is left behind: the directory holds the config.
        let entries: Vec<_> = std::fs::read_dir(dir.path().join(".rustdroid"))
            .expect("the directory")
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.file_name())
            .collect();
        assert_eq!(entries, vec![std::ffi::OsString::from("run.json")]);
    }

    #[test]
    fn test_a_partial_file_keeps_the_defaults() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        std::fs::create_dir_all(dir.path().join(".rustdroid")).expect("the directory");
        std::fs::write(
            dir.path().join(".rustdroid/run.json"),
            r#"{"profile": "release", "args": ["--help"]}"#,
        )
        .expect("the file");

        let config = load(dir.path()).expect("the config");

        assert_eq!(config.profile, BuildProfile::Release);
        assert_eq!(config.args, vec!["--help".to_string()]);
        // The missing fields keep their default.
        assert!(config.auto_save_before_run);
        assert_eq!(config.launch_mode, LaunchMode::Auto);
    }

    #[test]
    fn test_a_malformed_file_is_an_error() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        std::fs::create_dir_all(dir.path().join(".rustdroid")).expect("the directory");
        std::fs::write(dir.path().join(".rustdroid/run.json"), "{ not json").expect("the file");

        assert!(matches!(load(dir.path()), Err(RunConfigError::Parse(_))));
    }

    #[test]
    fn test_clear_removes_the_file() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        save(dir.path(), &RunConfig::default()).expect("the config is written");

        clear(dir.path()).expect("the config is removed");
        assert!(!run_config_path(dir.path()).exists());

        // Clearing again is a no-op.
        clear(dir.path()).expect("the missing config is fine");
    }

    #[test]
    fn test_the_cargo_args_carry_the_profile_features_and_target() {
        let mut config = RunConfig::default();
        assert!(config.cargo_args(true).is_empty());

        config.profile = BuildProfile::Release;
        config.all_features = true;
        config.features = vec!["gpu".to_string(), "audio".to_string()];
        config.target = Some(RunTarget {
            kind: CargoTargetKind::Bin,
            name: "my_app".to_string(),
        });

        assert_eq!(
            config.cargo_args(true),
            vec![
                "--release",
                "--all-features",
                "--features",
                "gpu,audio",
                "--bin",
                "my_app",
            ]
        );
        // The launch path selects the profile itself.
        assert_eq!(
            config.cargo_args(false),
            vec![
                "--all-features",
                "--features",
                "gpu,audio",
                "--bin",
                "my_app",
            ]
        );
    }

    #[test]
    fn test_the_cargo_args_carry_no_default_features_and_an_example() {
        let config = RunConfig {
            no_default_features: true,
            target: Some(RunTarget {
                kind: CargoTargetKind::Example,
                name: "demo".to_string(),
            }),
            ..RunConfig::default()
        };

        assert_eq!(
            config.cargo_args(true),
            vec!["--no-default-features", "--example", "demo"]
        );
    }

    #[test]
    fn test_the_launch_mode_selects_the_game_host() {
        let mut config = RunConfig::default();

        // Auto follows the target.
        assert!(!config.launches_game(false));
        assert!(config.launches_game(true));

        config.launch_mode = LaunchMode::Terminal;
        assert!(!config.launches_game(true));

        config.launch_mode = LaunchMode::Game;
        assert!(config.launches_game(false));
    }
}
