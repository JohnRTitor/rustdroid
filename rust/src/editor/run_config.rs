//! The IDE run configuration of a project stored in `project_state.redb`.
//!
//! It only holds what Cargo does not know: the profile, the chosen target,
//! the arguments and the environment of a run. The `[profile.*]` sections of
//! `Cargo.toml` are never duplicated - the configuration is merged into the
//! Cargo invocation instead.

use std::path::Path;

use {
    rustdroid_build::{models::BuildProfile, targets::CargoTargetKind},
    rustdroid_store::{self as store, StoreError, TABLE_RUN_CONFIG},
    serde::{Deserialize, Serialize},
    thiserror::Error,
};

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
    /// The central project state store could not be accessed.
    #[error("The run configuration store could not be accessed: {0}")]
    Store(#[from] StoreError),
    /// The stored configuration is malformed.
    #[error("The run configuration is malformed: {0}")]
    Parse(#[from] serde_json::Error),
}

/// Reads the run configuration of `project_root`.
///
/// A missing entry is not an error: the documented defaults are returned.
///
/// # Errors
///
/// Returns an error when the store cannot be read or the entry is malformed.
pub fn load(project_root: &Path) -> Result<RunConfig, RunConfigError> {
    let store = store::global_store()?;
    let key = store::normalize_project_key(project_root);
    match store.get_bytes(TABLE_RUN_CONFIG, &key)? {
        Some(bytes) => Ok(serde_json::from_slice(&bytes)?),
        None => Ok(RunConfig::default()),
    }
}

/// Persists the run configuration of `project_root` in the central `redb` store.
///
/// Identical payloads skip opening a write transaction.
///
/// # Errors
///
/// Returns an error when the configuration cannot be serialized or persisted.
pub fn save(project_root: &Path, config: &RunConfig) -> Result<(), RunConfigError> {
    let store = store::global_store()?;
    let key = store::normalize_project_key(project_root);
    let bytes = serde_json::to_vec(config)?;
    store.put_if_changed(TABLE_RUN_CONFIG, &key, &bytes)?;
    Ok(())
}

/// Removes the run configuration of `project_root` only.
///
/// Other projects' run configurations remain untouched.
///
/// # Errors
///
/// Returns an error when the store cannot be updated.
pub fn clear(project_root: &Path) -> Result<(), RunConfigError> {
    let store = store::global_store()?;
    let key = store::normalize_project_key(project_root);
    store.delete_if_present(TABLE_RUN_CONFIG, &key)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_env() -> (tempfile::TempDir, store::test_support::TestStoreGuard) {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let guard = store::test_support::override_db_path(dir.path().join("project_state.redb"));
        (dir, guard)
    }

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
    fn test_a_missing_entry_yields_the_defaults() {
        let (dir, _store) = test_env();

        assert_eq!(
            load(dir.path()).expect("the defaults"),
            RunConfig::default()
        );
    }

    #[test]
    fn test_the_config_round_trips_without_dot_rustdroid() {
        let (dir, _store) = test_env();
        let project = dir.path().join("proj");
        std::fs::create_dir_all(&project).expect("project dir");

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

        save(&project, &config).expect("the config is written");
        let reloaded = load(&project).expect("the config is read");

        assert_eq!(reloaded, config);
        assert!(!project.join(".rustdroid").exists());
    }

    #[test]
    fn test_a_partial_entry_keeps_the_defaults() {
        let (dir, _store) = test_env();
        let key = store::normalize_project_key(dir.path());
        store::global_store()
            .expect("store")
            .put_if_changed(
                TABLE_RUN_CONFIG,
                &key,
                br#"{"profile": "release", "args": ["--help"]}"#,
            )
            .expect("seed");

        let config = load(dir.path()).expect("the config");

        assert_eq!(config.profile, BuildProfile::Release);
        assert_eq!(config.args, vec!["--help".to_string()]);
        assert!(config.auto_save_before_run);
        assert_eq!(config.launch_mode, LaunchMode::Auto);
    }

    #[test]
    fn test_a_malformed_entry_is_an_error() {
        let (dir, _store) = test_env();
        let key = store::normalize_project_key(dir.path());
        store::global_store()
            .expect("store")
            .put_if_changed(TABLE_RUN_CONFIG, &key, b"{ not json")
            .expect("seed");

        assert!(matches!(load(dir.path()), Err(RunConfigError::Parse(_))));
    }

    #[test]
    fn test_clear_resets_only_the_target_project() {
        let (dir, _store) = test_env();
        let project_a = dir.path().join("project_a");
        let project_b = dir.path().join("project_b");
        std::fs::create_dir_all(&project_a).expect("dir a");
        std::fs::create_dir_all(&project_b).expect("dir b");

        let release_cfg = RunConfig {
            profile: BuildProfile::Release,
            args: vec!["--fast".to_string()],
            ..RunConfig::default()
        };
        save(&project_a, &release_cfg).expect("save a");
        save(&project_b, &release_cfg).expect("save b");

        clear(&project_a).expect("clear a");
        assert_eq!(load(&project_a).expect("load a"), RunConfig::default());
        assert_eq!(load(&project_b).expect("load b"), release_cfg);

        // Clearing again is a no-op.
        clear(&project_a).expect("clearing missing entry is fine");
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
