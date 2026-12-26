use {
    anyhow::Result, parking_lot::Mutex, std::mem::DropGuard, tokio_util::sync::CancellationToken,
};

pub use rustdroid_build::{
    models::{
        BuildCommand, BuildOutcome, BuildPhase, BuildProfile, BuildResult, CompilerLevel,
        CompilerMessage,
    },
    stream::BuildEvent,
    targets::{CargoProject, CargoTarget, CargoTargetKind},
};
use rustdroid_build::{runner::run_cargo_build, stream::stream_cargo_build};
use rustdroid_project::models::RustEdition;
use rustdroid_runtime::text::TextRange;

use crate::frb_generated::StreamSink;

#[flutter_rust_bridge::frb(mirror(BuildCommand))]
pub enum _BuildCommand {
    Check,
    Build,
    Run,
    Test,
    Clean,
}

#[flutter_rust_bridge::frb(mirror(BuildProfile))]
pub enum _BuildProfile {
    Debug,
    Release,
}

#[flutter_rust_bridge::frb(mirror(CompilerLevel))]
pub enum _CompilerLevel {
    Error,
    Warning,
    Note,
    Help,
    FailureNote,
    Ice,
}

#[flutter_rust_bridge::frb(mirror(CompilerMessage))]
pub struct _CompilerMessage {
    pub level: CompilerLevel,
    pub message: String,
    pub file_path: Option<String>,
    pub range: TextRange,
    pub rendered: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(BuildOutcome))]
pub struct _BuildOutcome {
    pub success: bool,
    pub exit_code: i32,
    pub duration_ms: u64,
}

#[flutter_rust_bridge::frb(mirror(BuildResult))]
pub struct _BuildResult {
    pub outcome: BuildOutcome,
    pub messages: Vec<CompilerMessage>,
    pub raw_output: String,
}

#[flutter_rust_bridge::frb(mirror(BuildPhase))]
pub enum _BuildPhase {
    Checking,
    ResolvingDependencies,
    Downloading,
    Compiling,
    Linking,
    Running,
    TestsPassed,
    Succeeded,
    Failed,
    Cancelled,
}

#[flutter_rust_bridge::frb(mirror(BuildEvent))]
pub enum _BuildEvent {
    Output {
        line: String,
    },
    Diagnostic {
        message: CompilerMessage,
    },
    Phase {
        phase: BuildPhase,
        detail: Option<String>,
        passed_count: Option<u32>,
    },
    ToolMissing {
        tool: String,
        message: String,
    },
    Finished {
        outcome: BuildOutcome,
    },
}

#[flutter_rust_bridge::frb(mirror(CargoTargetKind))]
pub enum _CargoTargetKind {
    Bin,
    Example,
    Lib,
    Test,
    Bench,
}

#[flutter_rust_bridge::frb(mirror(CargoTarget))]
pub struct _CargoTarget {
    pub name: String,
    pub kind: CargoTargetKind,
    pub src_path: String,
    pub required_features: Vec<String>,
    pub is_cdylib: bool,
}

#[flutter_rust_bridge::frb(mirror(CargoProject))]
pub struct _CargoProject {
    pub package_name: String,
    pub version: String,
    pub edition: RustEdition,
    pub manifest_dir: String,
    pub is_workspace: bool,
    pub targets: Vec<CargoTarget>,
    pub is_native_game: bool,
}

/// Execute a Cargo command (check, build, run, test, clean) on `project_path`.
///
/// # Errors
///
/// Returns an error when the project directory does not exist; a Cargo
/// start failure or a build failure is reported in `BuildResult.outcome.success`.
pub async fn build_project(
    project_path: String,
    command: BuildCommand,
    profile: BuildProfile,
    extra_args: Vec<String>,
) -> Result<BuildResult> {
    run_cargo_build(&project_path, command, profile, &extra_args).await
}

/// The targets of a Cargo project.
///
/// The manifest is parsed the way Cargo reads it: the auto-discovered
/// binaries, examples, tests and benches are included, and a `cdylib` library
/// marks the project as a native game.
///
/// # Errors
///
/// Returns an error when the manifest cannot be read or parsed.
pub async fn inspect_cargo_project(manifest_path: String) -> Result<CargoProject> {
    // The manifest discovery walks the file system: it runs on the blocking
    // pool instead of occupying a bridge thread.
    Ok(tokio::task::spawn_blocking(move || {
        rustdroid_build::targets::inspect_manifest(std::path::Path::new(&manifest_path))
    })
    .await??)
}

/// The stop token of the running streaming build.
static BUILD_STOP: Mutex<Option<CancellationToken>> = Mutex::new(None);

/// Installs the stop token of a streaming build.
///
/// The returned guard clears the slot on every exit of the build call (also
/// when the future is dropped or the task panics): a stale token would
/// outlive its build. A newer build that replaced the slot keeps its own
/// token.
fn install_build_stop(
    stop: &CancellationToken,
) -> DropGuard<CancellationToken, impl FnOnce(CancellationToken)> {
    {
        let mut slot = BUILD_STOP.lock();
        *slot = Some(stop.clone());
    }
    DropGuard::new(stop.clone(), |stop| {
        let mut slot = BUILD_STOP.lock();
        if slot.as_ref().is_some_and(|current| *current == stop) {
            *slot = None;
        }
    })
}

/// Runs a Cargo command and streams its output and diagnostics while it runs.
///
/// The stream carries one event per output line and per compiler diagnostic,
/// and a final `Finished` event. Errors are delivered through the stream, and
/// the build can be cancelled with [`stop_cargo_build`].
///
/// # Errors
///
/// This function never returns an error: the build errors are delivered
/// through the stream.
pub async fn stream_cargo_build_events(
    project_path: String,
    command: BuildCommand,
    profile: BuildProfile,
    extra_args: Vec<String>,
    sink: StreamSink<BuildEvent>,
) -> Result<()> {
    let stop = CancellationToken::new();
    let _stop_guard = install_build_stop(&stop);

    let result = stream_cargo_build(
        &project_path,
        command,
        profile,
        extra_args,
        stop.clone(),
        &mut |event| {
            // The app may have cancelled the stream: the build continues,
            // only the reporting stops.
            let _ = sink.add(event);
        },
    )
    .await;

    match result {
        Ok(()) => Ok(()),
        Err(error) => {
            // The generated Dart returns the stream and ignores the result of
            // the call: the error has to travel through the stream.
            let _ = sink.add_error(error.to_string());
            Ok(())
        }
    }
}

/// Stops the running streaming build, if one runs.
#[flutter_rust_bridge::frb(sync)]
pub fn stop_cargo_build() {
    let slot = BUILD_STOP.lock();
    if let Some(stop) = slot.as_ref() {
        stop.cancel();
    }
}

/// The effective redirected `CARGO_TARGET_DIR` for `project_path`, or `None`
/// when Cargo uses the default `<project_path>/target` directory.
#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn cargo_target_dir(project_path: String) -> Option<String> {
    rustdroid_runtime::paths::cargo_target_dir_for(std::path::Path::new(&project_path))
        .map(|dir| dir.to_string_lossy().into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_the_build_stop_guard_clears_only_its_own_token() {
        let first = CancellationToken::new();
        let first_guard = install_build_stop(&first);
        assert!(
            BUILD_STOP
                .lock()
                .as_ref()
                .is_some_and(|current| *current == first)
        );
        drop(first_guard);
        assert!(BUILD_STOP.lock().is_none());

        // A newer build keeps its token when the guard of the older one drops.
        let older = CancellationToken::new();
        let older_guard = install_build_stop(&older);
        let newer = CancellationToken::new();
        let newer_guard = install_build_stop(&newer);
        drop(older_guard);
        assert!(
            BUILD_STOP
                .lock()
                .as_ref()
                .is_some_and(|current| *current == newer)
        );
        drop(newer_guard);
        assert!(BUILD_STOP.lock().is_none());
    }
}
