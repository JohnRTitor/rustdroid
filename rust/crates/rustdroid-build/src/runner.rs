use {
    anyhow::{Result, anyhow},
    std::{
        path::Path,
        process::{Command, Stdio},
        time::Instant,
    },
};

use rustdroid_runtime::{
    env::{command_for_binary, default_ld_library_path_env, default_path_env},
    paths,
    settings::{RustCargoSettings, load as load_settings, parse_env_entries, split_shell_args},
};

use super::{
    models::{
        BuildCommand, BuildOutcome, BuildProfile, BuildResult, CompilerLevel, CompilerMessage,
    },
    parser::parse_cargo_json_line,
};

/// # Errors
///
/// Returns an error when the project directory does not exist; a Cargo
/// start failure or a build failure is reported in `BuildResult.outcome.success`.
pub async fn run_cargo_build(
    project_path: &str,
    command: BuildCommand,
    profile: BuildProfile,
    extra_args: &[String],
) -> Result<BuildResult> {
    if !Path::new(project_path).exists() {
        return Err(anyhow!("Project directory does not exist: {project_path}"));
    }

    let _ = ensure_android_cargo_config_async(Path::new(project_path)).await;

    let cargo_bin = detect_cargo_binary();
    let cmd = cargo_command(&cargo_bin, project_path, command, profile, extra_args);

    let start_time = Instant::now();
    // The build runs as a Tokio child process: the runtime thread is free
    // while Cargo compiles for minutes.
    let output = match tokio::process::Command::from(cmd).output().await {
        Ok(out) => out,
        Err(e) => {
            return Ok(BuildResult {
                outcome: BuildOutcome {
                    success: false,
                    exit_code: -1,
                    duration_ms: u64::try_from(start_time.elapsed().as_millis())
                        .unwrap_or(u64::MAX),
                },
                messages: vec![CompilerMessage {
                    level: CompilerLevel::Error,
                    message: format!("Failed to invoke cargo: {e}"),
                    file_path: None,
                    range: rustdroid_runtime::text::TextRange::new(
                        rustdroid_runtime::text::TextPosition::new(1, 1),
                        rustdroid_runtime::text::TextPosition::new(1, 1),
                    ),
                    rendered: Some(format!("Error: Failed to invoke cargo: {e}\n")),
                }],
                raw_output: format!("Failed to invoke cargo ({cargo_bin}): {e}"),
            });
        }
    };

    let duration_ms = u64::try_from(start_time.elapsed().as_millis()).unwrap_or(u64::MAX);
    let stdout_str = String::from_utf8_lossy(&output.stdout);
    let stderr_str = String::from_utf8_lossy(&output.stderr);

    let mut messages = Vec::new();
    let mut rendered_output = String::new();

    for line in stdout_str.lines() {
        if let Some(msg) = parse_cargo_json_line(line) {
            if let Some(rendered) = &msg.rendered {
                rendered_output.push_str(rendered);
            }
            messages.push(msg);
        } else if !line.starts_with('{') {
            rendered_output.push_str(line);
            rendered_output.push('\n');
        }
    }

    if !stderr_str.is_empty() {
        rendered_output.push_str(&stderr_str);
    }

    let exit_code = output
        .status
        .code()
        .unwrap_or(i32::from(!output.status.success()));

    Ok(BuildResult {
        outcome: BuildOutcome {
            success: output.status.success(),
            exit_code,
            duration_ms,
        },
        messages,
        raw_output: rendered_output,
    })
}

/// Assemble the cargo invocation used for a build.
///
/// The toolchain-aware `PATH` makes the installed `clang` linker (the one
/// referenced by `.cargo/config.toml`) resolvable, and the toolchain-aware
/// `LD_LIBRARY_PATH` lets the dynamic linker resolve the shared libraries
/// (`libLLVM.so`, `libc++_shared.so`, `librustc_driver-*.so`) that ship with
/// the toolchain.
pub(crate) fn cargo_command(
    cargo_bin: &str,
    project_path: &str,
    command: BuildCommand,
    profile: BuildProfile,
    extra_args: &[String],
) -> Command {
    let mut cmd = command_for_binary(cargo_bin);
    cmd.current_dir(project_path);
    cmd.arg(command.as_cargo_arg());
    // `cargo clean` does not accept `--message-format=json`.
    if command != BuildCommand::Clean {
        cmd.arg("--message-format=json");
    }

    if let Some(cert_path) = detect_ca_bundle() {
        cmd.env("CARGO_HTTP_CAINFO", cert_path);
    }

    // Ensure Cargo has a writable HOME and TMPDIR on Android. Skip fake/unwritable
    // paths (e.g. sample_paths() in unit tests).
    if let Some(runtime_paths) = paths::paths() {
        if std::env::var_os("HOME").is_none_or(|v| v.is_empty())
            && Path::new(&runtime_paths.support_dir).is_dir()
        {
            cmd.env("HOME", &runtime_paths.support_dir);
        }
        if std::env::var_os("TMPDIR").is_none_or(|v| v.is_empty())
            && std::fs::create_dir_all(&runtime_paths.tmp_dir).is_ok()
        {
            cmd.env("TMPDIR", &runtime_paths.tmp_dir);
        }
    }

    // The linker and the shared libraries live inside the on-device toolchain.
    cmd.env("PATH", default_path_env(None));
    cmd.env("LD_LIBRARY_PATH", default_ld_library_path_env());
    // The exec interposer rewrites the shebangs and the toolchain paths of
    // the build scripts and of the compiler.
    if let Some(preload) = paths::ld_preload_env() {
        cmd.env("LD_PRELOAD", preload);
    }
    if let Some(bin) = paths::toolchain_bin_dir() {
        cmd.env("RUSTDROID_TOOLCHAIN_BIN", bin);
    }
    // Redirect Cargo's build directory into app-private cache for projects on
    // Android shared storage (`noexec`), so build scripts, proc-macro `.so`
    // libraries, and compiled binaries can execute.
    if std::env::var_os("CARGO_TARGET_DIR").is_none()
        && let Some(target_dir) = paths::cargo_target_dir_for(Path::new(project_path))
    {
        cmd.env("CARGO_TARGET_DIR", target_dir);
    }

    if command != BuildCommand::Clean
        && let Some(arg) = profile.as_cargo_arg()
    {
        cmd.arg(arg);
    }

    let cargo_settings = load_settings().map_or_default(|settings| settings.rust_cargo);
    apply_rust_cargo_settings(&mut cmd, &cargo_settings, command, cfg!(target_os = "android"));

    for arg in extra_args {
        cmd.arg(arg);
    }

    cmd.stdout(Stdio::piped());
    cmd.stderr(Stdio::piped());
    cmd
}

/// Applies global [`RustCargoSettings`] to a Cargo [`Command`].
///
/// On Android, setting `CARGO_ENCODED_RUSTFLAGS` overrides `.cargo/config.toml`
/// rustflags, so `-C link-arg=-fuse-ld=lld` is merged automatically when global
/// flags are specified.
pub(crate) fn apply_rust_cargo_settings(
    cmd: &mut Command,
    settings: &RustCargoSettings,
    command: BuildCommand,
    is_android: bool,
) {
    let mut flags = split_shell_args(&settings.rustflags);
    if !flags.is_empty() {
        if is_android && !flags.iter().any(|f| f.contains("fuse-ld=lld")) {
            let mut merged = vec!["-C".to_string(), "link-arg=-fuse-ld=lld".to_string()];
            merged.append(&mut flags);
            flags = merged;
        }
        cmd.env("CARGO_ENCODED_RUSTFLAGS", flags.join("\x1f"));
    }

    if settings.cargo_jobs > 0 {
        cmd.env("CARGO_BUILD_JOBS", settings.cargo_jobs.to_string());
    }
    if settings.offline {
        cmd.env("CARGO_NET_OFFLINE", "true");
        if command != BuildCommand::Clean {
            cmd.arg("--offline");
        }
    }
    if settings.locked && command != BuildCommand::Clean {
        cmd.arg("--locked");
    }
    cmd.env("CARGO_INCREMENTAL", if settings.incremental { "1" } else { "0" });

    let color = settings.term_color.trim();
    if matches!(color, "auto" | "always" | "never") {
        cmd.env("CARGO_TERM_COLOR", color);
    }
    if settings.term_verbose {
        cmd.env("CARGO_TERM_VERBOSE", "true");
    }
    if settings.http_timeout_secs > 0 {
        cmd.env("CARGO_HTTP_TIMEOUT", settings.http_timeout_secs.to_string());
    }
    let wrapper = settings.rustc_wrapper.trim();
    if !wrapper.is_empty() {
        cmd.env("RUSTC_WRAPPER", wrapper);
    }
    if command != BuildCommand::Clean {
        for arg in split_shell_args(&settings.extra_cargo_args) {
            cmd.arg(arg);
        }
    }
    for (key, value) in parse_env_entries(&settings.extra_env) {
        cmd.env(key, value);
    }
}

#[must_use]
pub fn detect_cargo_binary() -> String {
    for bin_dir in paths::toolchain_bin_dirs() {
        let candidate = Path::new(&bin_dir).join("cargo");
        if candidate.exists() {
            return candidate.to_string_lossy().into_owned();
        }
    }
    "cargo".to_string()
}

#[must_use]
pub fn detect_ca_bundle() -> Option<String> {
    let mut candidates = Vec::new();
    if let Some(paths) = paths::paths() {
        candidates.push(paths.ca_bundle_path.clone());
    }
    // The bundled certificate is used during development, where the assets
    // are plain files; on Android it is extracted to the runtime path.
    candidates.push("assets/certificates/cacert.pem".to_string());
    candidates.push("/etc/ssl/certs/ca-certificates.crt".to_string());

    candidates
        .into_iter()
        .find(|candidate| Path::new(candidate).exists())
}

/// Auto-configure .cargo/config.toml for Android cross-compilation linker.
///
/// The file I/O runs through Tokio, so it never blocks a worker thread.
/// If an existing `.cargo/config.toml` exactly matches the previous
/// auto-generated configuration (which omitted `-fuse-ld=lld`), it is upgraded
/// in place; custom user configurations are never overwritten.
///
/// # Errors
///
/// Returns an error when the Cargo configuration cannot be written.
pub async fn ensure_android_cargo_config_async(project_path: &Path) -> Result<()> {
    let cargo_dir = project_path.join(".cargo");
    let config_file = cargo_dir.join("config.toml");
    if let Ok(existing) = tokio::fs::read_to_string(&config_file).await {
        if existing.trim() == LEGACY_ANDROID_CARGO_CONFIG.trim() {
            tokio::fs::write(&config_file, ANDROID_CARGO_CONFIG).await?;
        }
        return Ok(());
    }
    tokio::fs::create_dir_all(&cargo_dir).await?;
    tokio::fs::write(&config_file, ANDROID_CARGO_CONFIG).await?;
    Ok(())
}

/// Previous auto-generated linker configuration without `-fuse-ld=lld`.
const LEGACY_ANDROID_CARGO_CONFIG: &str = r#"[target.aarch64-linux-android]
linker = "clang"

[target.armv7-linux-androideabi]
linker = "clang"
"#;

/// The linker configuration written into a project without one.
///
/// The bundled Android Clang is built without a default linker override, so
/// `-fuse-ld=lld` is required to invoke `ld.lld` instead of GNU `ld`.
const ANDROID_CARGO_CONFIG: &str = r#"[target.aarch64-linux-android]
linker = "clang"
rustflags = ["-C", "link-arg=-fuse-ld=lld"]

[target.armv7-linux-androideabi]
linker = "clang"
rustflags = ["-C", "link-arg=-fuse-ld=lld"]
"#;
