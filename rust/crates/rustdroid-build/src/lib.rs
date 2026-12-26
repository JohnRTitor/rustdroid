pub mod models;
pub mod parser;
pub mod phase;
pub mod runner;
pub mod stream;
pub mod targets;

#[cfg(test)]
mod tests {
    use {
        super::{
            models::{BuildCommand, BuildProfile},
            runner::{
                apply_rust_cargo_settings, cargo_command, ensure_android_cargo_config_async,
                run_cargo_build,
            },
        },
        rustdroid_runtime::{
            paths::{toolchain_bin_dirs, toolchain_lib_dirs},
            test_support::{ensure_paths, lock_env},
        },
        std::{collections::HashMap, process::Command},
    };

    /// Environment variables explicitly set on a cargo invocation.
    fn command_env(cmd: &Command) -> HashMap<String, String> {
        cmd.get_envs()
            .filter_map(|(key, value)| {
                value.map(|value| {
                    (
                        key.to_string_lossy().into_owned(),
                        value.to_string_lossy().into_owned(),
                    )
                })
            })
            .collect()
    }

    #[allow(
        clippy::await_holding_lock,
        reason = "the environment lock serialises the process-global PATH for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_cargo_check_current_crate() {
        // The environment is process global: keep the cargo invocation away
        // from the tests that temporarily modify it.
        let _env_guard = lock_env();

        let result = run_cargo_build(".", BuildCommand::Check, BuildProfile::Debug, &[])
            .await
            .expect("Build execution returned error");

        assert!(result.outcome.duration_ms > 0);
        // Current crate compiles cleanly so success should be true
        assert!(
            result.outcome.success,
            "Cargo check should succeed: {}",
            result.raw_output
        );
    }

    #[tokio::test]
    async fn test_the_android_cargo_config_is_written_once() {
        let dir = tempfile::tempdir().expect("a temporary directory");

        ensure_android_cargo_config_async(dir.path())
            .await
            .expect("the config is written");
        let config = dir.path().join(".cargo/config.toml");
        let written = std::fs::read_to_string(&config).expect("the config exists");
        assert!(written.contains("aarch64-linux-android"));
        assert!(written.contains("-fuse-ld=lld"));

        // An existing project configuration is never overwritten.
        std::fs::write(&config, "custom linker").expect("the config is replaced");
        ensure_android_cargo_config_async(dir.path())
            .await
            .expect("the second call is a no-op");
        assert_eq!(
            std::fs::read_to_string(&config).expect("the config exists"),
            "custom linker"
        );
    }

    #[tokio::test]
    async fn test_the_legacy_android_cargo_config_is_upgraded() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let cargo_dir = dir.path().join(".cargo");
        std::fs::create_dir_all(&cargo_dir).expect("the cargo dir is created");
        let config = cargo_dir.join("config.toml");
        std::fs::write(
            &config,
            "[target.aarch64-linux-android]\nlinker = \"clang\"\n\n[target.armv7-linux-androideabi]\nlinker = \"clang\"\n",
        )
        .expect("the legacy config is written");

        ensure_android_cargo_config_async(dir.path())
            .await
            .expect("the config is upgraded");
        let written = std::fs::read_to_string(&config).expect("the config exists");
        assert!(written.contains("-fuse-ld=lld"));
    }

    #[test]
    fn test_cargo_command_sets_toolchain_environment() {
        // The environment is process global: the cargo invocation reads the
        // inherited values, the read has to be serialised with the tests
        // that temporarily modify the environment.
        let _env_guard = lock_env();
        ensure_paths();

        let cmd = cargo_command("cargo", ".", BuildCommand::Check, BuildProfile::Debug, &[]);
        let env = command_env(&cmd);

        let path = env
            .get("PATH")
            .expect("cargo must run with an explicit PATH");
        for bin_dir in toolchain_bin_dirs() {
            assert!(
                path.split(':').any(|entry| entry == bin_dir),
                "PATH must contain the toolchain bin directory {bin_dir}: {path}"
            );
        }

        let ld_library_path = env
            .get("LD_LIBRARY_PATH")
            .expect("cargo must run with an explicit LD_LIBRARY_PATH");
        for lib_dir in toolchain_lib_dirs() {
            assert!(
                ld_library_path.split(':').any(|entry| entry == lib_dir),
                "LD_LIBRARY_PATH must contain the toolchain lib directory {lib_dir}: {ld_library_path}"
            );
        }
    }

    #[test]
    fn test_apply_rust_cargo_settings_merges_android_lld_flag() {
        let settings = rustdroid_runtime::settings::RustCargoSettings {
            rustflags: "-D warnings -C target-cpu=generic".to_string(),
            cargo_jobs: 2,
            offline: true,
            locked: true,
            incremental: false,
            term_color: "always".to_string(),
            term_verbose: true,
            http_timeout_secs: 45,
            rustc_wrapper: "sccache".to_string(),
            extra_cargo_args: "--no-default-features".to_string(),
            extra_env: "CUSTOM_KEY=hello\n# comment\n".to_string(),
            ..rustdroid_runtime::settings::RustCargoSettings::default()
        };

        let mut cmd = std::process::Command::new("cargo");
        cmd.arg("build");
        apply_rust_cargo_settings(&mut cmd, &settings, BuildCommand::Build, true);

        let env = command_env(&cmd);
        assert_eq!(
            env.get("CARGO_ENCODED_RUSTFLAGS").map(String::as_str),
            Some("-C\x1flink-arg=-fuse-ld=lld\x1f-D\x1fwarnings\x1f-C\x1ftarget-cpu=generic")
        );
        assert_eq!(env.get("CARGO_BUILD_JOBS").map(String::as_str), Some("2"));
        assert_eq!(env.get("CARGO_NET_OFFLINE").map(String::as_str), Some("true"));
        assert_eq!(env.get("CARGO_INCREMENTAL").map(String::as_str), Some("0"));
        assert_eq!(env.get("CARGO_TERM_COLOR").map(String::as_str), Some("always"));
        assert_eq!(env.get("CARGO_TERM_VERBOSE").map(String::as_str), Some("true"));
        assert_eq!(env.get("CARGO_HTTP_TIMEOUT").map(String::as_str), Some("45"));
        assert_eq!(env.get("RUSTC_WRAPPER").map(String::as_str), Some("sccache"));
        assert_eq!(env.get("CUSTOM_KEY").map(String::as_str), Some("hello"));
        let args: Vec<_> = cmd.get_args().map(|a| a.to_string_lossy().into_owned()).collect();
        assert!(args.iter().any(|a| a == "--offline"));
        assert!(args.iter().any(|a| a == "--locked"));
        assert!(args.iter().any(|a| a == "--no-default-features"));

        let mut clean_cmd = std::process::Command::new("cargo");
        clean_cmd.arg("clean");
        apply_rust_cargo_settings(&mut clean_cmd, &settings, BuildCommand::Clean, false);
        let clean_args: Vec<_> = clean_cmd
            .get_args()
            .map(|a| a.to_string_lossy().into_owned())
            .collect();
        assert!(!clean_args.iter().any(|a| a == "--offline"));
        assert!(!clean_args.iter().any(|a| a == "--locked"));
        assert!(!clean_args.iter().any(|a| a == "--no-default-features"));
        assert_eq!(
            command_env(&clean_cmd)
                .get("CARGO_ENCODED_RUSTFLAGS")
                .map(String::as_str),
            Some("-D\x1fwarnings\x1f-C\x1ftarget-cpu=generic")
        );
    }
}
