//! Streaming Cargo builds.
//!
//! `cargo build --message-format=json` is read line by line while it runs: the
//! compiler diagnostics and the output reach the editor live instead of after
//! the whole build. The build can be cancelled, the child process is killed
//! then.

use std::{process::Stdio, time::Instant};

use {
    anyhow::{Context, Result},
    tokio::{
        io::{AsyncBufReadExt, AsyncRead, BufReader},
        process::Command,
    },
    tokio_util::sync::CancellationToken,
};

use super::{
    models::{BuildCommand, BuildOutcome, BuildPhase, BuildProfile, CompilerMessage},
    parser::parse_cargo_json_line,
    phase::parse_cargo_phase_line,
    runner::{cargo_command, detect_cargo_binary, ensure_android_cargo_config_async},
};

/// A live event of a Cargo build.
#[derive(Debug, Clone)]
pub enum BuildEvent {
    /// A line of the human readable output.
    Output {
        /// The output line.
        line: String,
    },
    /// A parsed compiler diagnostic.
    Diagnostic {
        /// The compiler diagnostic.
        message: CompilerMessage,
    },
    /// A real phase transition parsed from Cargo's output.
    Phase {
        /// The active build phase.
        phase: BuildPhase,
        /// Optional crate, target, or short summary detail.
        detail: Option<String>,
        /// Optional parsed test pass count for [`BuildPhase::TestsPassed`].
        passed_count: Option<u32>,
    },
    /// A tool the build needs could not be started.
    ///
    /// It is its own event so the UI can offer the installer instead of
    /// parsing the error message of a failed build.
    ToolMissing {
        /// The tool that failed to start, e.g. `cargo`.
        tool: String,
        /// The underlying error.
        message: String,
    },
    /// The build finished.
    Finished {
        /// Whether it succeeded, its exit code and its duration.
        outcome: BuildOutcome,
    },
}

impl BuildEvent {
    /// An output line.
    fn output(line: String) -> Self {
        Self::Output { line }
    }

    /// A compiler diagnostic.
    fn diagnostic(message: CompilerMessage) -> Self {
        Self::Diagnostic { message }
    }

    /// A parsed Cargo phase transition.
    fn phase(phase: BuildPhase, detail: Option<String>, passed_count: Option<u32>) -> Self {
        Self::Phase {
            phase,
            detail,
            passed_count,
        }
    }

    /// A tool that could not be started.
    fn tool_missing(tool: &str, message: String) -> Self {
        Self::ToolMissing {
            tool: tool.to_string(),
            message,
        }
    }

    /// The final event of a build.
    fn finished(success: bool, exit_code: i32, duration_ms: u64) -> Self {
        Self::Finished {
            outcome: BuildOutcome {
                success,
                exit_code,
                duration_ms,
            },
        }
    }
}

/// Runs a Cargo command and reports its output while it runs.
///
/// `on_event` is called from the async task: a slow callback slows the build
/// output down, a cheap one (a stream send) does not. The build stops when
/// `stop` is set, the child process is killed then.
///
/// # Errors
///
/// Returns an error when the project directory does not exist or the command
/// cannot be started.
pub async fn stream_cargo_build(
    project_path: &str,
    command: BuildCommand,
    profile: BuildProfile,
    extra_args: Vec<String>,
    stop: CancellationToken,
    on_event: &mut (dyn FnMut(BuildEvent) + Send),
) -> Result<()> {
    if !std::path::Path::new(project_path).exists() {
        anyhow::bail!("Project directory does not exist: {project_path}");
    }
    let _ = ensure_android_cargo_config_async(std::path::Path::new(project_path)).await;

    let cargo_bin = detect_cargo_binary();
    let std_command = cargo_command(&cargo_bin, project_path, command, profile, &extra_args);
    let mut command = Command::from(std_command);
    command
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .kill_on_drop(true);

    let started = Instant::now();
    let Some(mut child) = spawn_cargo(command, &cargo_bin, started, on_event)? else {
        return Ok(());
    };
    let stdout = child.stdout.take();
    let stderr = child.stderr.take();

    // The two pipes are read by their own tasks and forwarded through one
    // channel, so the events are consumed by a single callback.
    let (output_tx, mut output_rx) = tokio::sync::mpsc::unbounded_channel::<String>();
    let mut stdout_task = tokio::spawn(pump_lines(stdout, output_tx.clone(), stop.clone()));
    let mut stderr_task = tokio::spawn(pump_lines(stderr, output_tx.clone(), stop.clone()));
    drop(output_tx);

    let mut last_phase: Option<(BuildPhase, Option<String>, Option<u32>)> = None;
    let consuming = async {
        while let Some(line) = output_rx.recv().await {
            if let Some(message) = parse_cargo_json_line(&line) {
                on_event(BuildEvent::diagnostic(message));
            } else if !line.starts_with('{') {
                if let Some(parsed) = parse_cargo_phase_line(&line) {
                    let key = (parsed.phase, parsed.detail.clone(), parsed.passed_count);
                    if last_phase.as_ref() != Some(&key) {
                        last_phase = Some(key);
                        on_event(BuildEvent::phase(
                            parsed.phase,
                            parsed.detail,
                            parsed.passed_count,
                        ));
                    }
                }
                on_event(BuildEvent::output(line));
            }
        }
    };

    tokio::select! {
        // The cancellation is checked first: when both branches are ready
        // (the pumps already stopped after the cancellation), the child is
        // still killed.
        biased;
        () = stop.cancelled() => {
            // The app cancelled the build: the child is killed, the readers
            // are given a short window to drain and then aborted so a
            // lingering rustc subprocess holding a pipe cannot hang cancel.
            let _ = child.kill().await;
            let drain = tokio::time::timeout(
                std::time::Duration::from_millis(500),
                async {
                    let _ = tokio::join!(&mut stdout_task, &mut stderr_task);
                },
            )
            .await;
            if drain.is_err() {
                stdout_task.abort();
                stderr_task.abort();
            }
            while output_rx.try_recv().is_ok() {}
        }
        () = consuming => {}
    }

    let status = child.wait().await.context("Failed to wait for cargo")?;
    let cancelled = stop.is_cancelled();
    let success = status.success() && !cancelled;
    let terminal_phase = if cancelled {
        BuildPhase::Cancelled
    } else if success {
        BuildPhase::Succeeded
    } else {
        BuildPhase::Failed
    };
    on_event(BuildEvent::phase(terminal_phase, None, None));
    on_event(BuildEvent::finished(
        success,
        status.code().unwrap_or(-1),
        u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
    ));
    Ok(())
}

/// Starts the Cargo child, reporting a missing binary as events.
///
/// Returns `None` when Cargo could not be started because it is missing: the
/// events carry the reason and the caller stops the build. Any other spawn
/// error is returned.
fn spawn_cargo(
    mut command: Command,
    cargo_bin: &str,
    started: Instant,
    on_event: &mut (dyn FnMut(BuildEvent) + Send),
) -> Result<Option<tokio::process::Child>> {
    match command.spawn() {
        Ok(child) => Ok(Some(child)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            on_event(BuildEvent::tool_missing(
                "cargo",
                format!("Failed to invoke cargo ({cargo_bin}): {error}"),
            ));
            on_event(BuildEvent::finished(
                false,
                1,
                u64::try_from(started.elapsed().as_millis()).unwrap_or(u64::MAX),
            ));
            Ok(None)
        }
        Err(error) => Err(error).with_context(|| format!("Failed to invoke cargo ({cargo_bin})")),
    }
}

/// Forwards the lines of [reader] to [output] until the stream ends.
async fn pump_lines<R: AsyncRead + Unpin + Send + 'static>(
    reader: Option<R>,
    output: tokio::sync::mpsc::UnboundedSender<String>,
    stop: CancellationToken,
) {
    let Some(reader) = reader else {
        return;
    };
    let mut lines = BufReader::new(reader).lines();
    while let Ok(Some(line)) = lines.next_line().await {
        if stop.is_cancelled() {
            break;
        }
        if output.send(line).is_err() {
            break;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Creates a small Cargo project in a temporary directory.
    fn test_project(source: &str) -> tempfile::TempDir {
        let dir = tempfile::tempdir().expect("a temporary directory");
        std::fs::write(
            dir.path().join("Cargo.toml"),
            "[package]\nname = \"streamed_test\"\nversion = \"0.1.0\"\nedition = \"2021\"\n",
        )
        .expect("the manifest");
        std::fs::create_dir_all(dir.path().join("src")).expect("the source directory");
        std::fs::write(dir.path().join("src/main.rs"), source).expect("the source");
        dir
    }

    fn runtime() -> tokio::runtime::Runtime {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .expect("a runtime")
    }

    #[test]
    fn test_a_missing_cargo_is_reported_as_its_own_event() {
        // An absolute path that does not exist: the spawn fails with
        // `NotFound` whatever the PATH of the host is.
        let command = Command::new("/nonexistent/cargo-for-rustdroid-test");
        let mut events = Vec::new();

        let child = runtime()
            .block_on(async {
                spawn_cargo(command, "cargo", Instant::now(), &mut |event| {
                    events.push(event);
                })
            })
            .expect("a missing cargo is not an error");

        assert!(child.is_none(), "there is no child to wait for");
        assert!(
            matches!(&events[0], BuildEvent::ToolMissing { tool, .. } if tool == "cargo"),
            "the missing tool is its own event: {events:?}"
        );
        assert!(
            matches!(&events[1], BuildEvent::Finished { outcome } if !outcome.success),
            "the build reports its failure: {events:?}"
        );
    }

    #[test]
    fn test_streams_the_output_of_a_successful_build() {
        let dir = test_project("fn main() {}\n");
        let stop = CancellationToken::new();
        let mut events = Vec::new();

        runtime()
            .block_on(stream_cargo_build(
                &dir.path().to_string_lossy(),
                BuildCommand::Check,
                BuildProfile::Debug,
                Vec::new(),
                stop.clone(),
                &mut |event| events.push(event),
            ))
            .expect("the build");

        let finished = events
            .iter()
            .find_map(|event| match event {
                BuildEvent::Finished { outcome } => Some(outcome),
                _ => None,
            })
            .expect("the finished event");
        assert!(finished.success);
        assert_eq!(finished.exit_code, 0);
        // The human readable output of Cargo is streamed as lines.
        assert!(
            events
                .iter()
                .any(|event| matches!(event, BuildEvent::Output { .. }))
        );
        // The terminal build phase is emitted from Cargo's real status.
        assert!(events.iter().any(|event| matches!(
            event,
            BuildEvent::Phase {
                phase: BuildPhase::Succeeded,
                ..
            }
        )));
    }

    #[test]
    fn test_streams_a_compiler_diagnostic() {
        let dir = test_project("fn main() { let x: u32 = \"not a number\"; }\n");
        let stop = CancellationToken::new();
        let mut events = Vec::new();

        runtime()
            .block_on(stream_cargo_build(
                &dir.path().to_string_lossy(),
                BuildCommand::Check,
                BuildProfile::Debug,
                Vec::new(),
                stop.clone(),
                &mut |event| events.push(event),
            ))
            .expect("the build");

        let diagnostic = events
            .iter()
            .find_map(|event| match event {
                BuildEvent::Diagnostic { message } => Some(message),
                _ => None,
            })
            .expect("the compiler diagnostic");
        assert_eq!(diagnostic.level.as_str(), "error");
        assert!(
            diagnostic
                .file_path
                .as_deref()
                .unwrap_or("")
                .ends_with("main.rs")
        );
        assert!(matches!(
            events.last(),
            Some(BuildEvent::Finished { outcome }) if !outcome.success
        ));
    }

    #[test]
    fn test_a_cancelled_build_reports_a_failure() {
        let dir = test_project("fn main() {}\n");
        let stop = CancellationToken::new();
        stop.cancel();
        let mut events = Vec::new();

        runtime()
            .block_on(stream_cargo_build(
                &dir.path().to_string_lossy(),
                BuildCommand::Check,
                BuildProfile::Debug,
                Vec::new(),
                stop.clone(),
                &mut |event| events.push(event),
            ))
            .expect("the build");

        assert!(events.iter().any(|event| matches!(
            event,
            BuildEvent::Phase {
                phase: BuildPhase::Cancelled,
                ..
            }
        )));
        // The build was stopped: it is never reported as a success.
        let Some(BuildEvent::Finished { outcome }) = events.last() else {
            panic!("the final event is the finished event");
        };
        assert!(!outcome.success);
    }

    #[test]
    fn test_a_missing_project_is_an_error() {
        let stop = CancellationToken::new();

        let result = runtime().block_on(stream_cargo_build(
            "/definitely/not/here",
            BuildCommand::Check,
            BuildProfile::Debug,
            Vec::new(),
            stop,
            &mut |_| {},
        ));

        assert!(result.is_err());
    }
}
