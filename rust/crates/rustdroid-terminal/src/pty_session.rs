use {
    anyhow::{Result, anyhow},
    parking_lot::{Condvar, Mutex},
    pty_process::{OwnedWritePty, Size},
    rustdroid_runtime::{
        env::{
            ANDROID_LINKER, PROC_SELF_EXE_ENV, default_ld_library_path_env, default_path_env,
            needs_android_linker,
        },
        paths,
    },
    std::{
        collections::HashMap,
        io::ErrorKind,
        mem::DropGuard,
        path::Path,
        sync::{
            Arc,
            atomic::{AtomicBool, Ordering},
        },
        time::Duration,
    },
    tokio::{
        io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt},
        runtime::{Handle, RuntimeFlavor},
        sync::{
            Mutex as AsyncMutex,
            mpsc::{Receiver, Sender, UnboundedReceiver, UnboundedSender, channel, unbounded_channel},
            watch,
        },
        task::JoinHandle,
    },
    tokio_util::sync::CancellationToken,
};

use super::session::{OutputFuture, TerminalSession};

/// How long a write to the master PTY may wait without making progress.
///
/// The deadline resets whenever bytes are accepted, so a large paste that
/// keeps making progress is never truncated; only a write that stops making
/// progress for the whole timeout fails.
const WRITE_TIMEOUT: Duration = Duration::from_secs(5);

/// How long `wait_for_child` / `Drop` wait to reap a killed child process.
const REAP_TIMEOUT: Duration = Duration::from_secs(2);

/// How long the reader waits for more output after the child has exited while
/// a background job keeps the slave PTY open.
const EXIT_DRAIN_IDLE: Duration = Duration::from_millis(50);

/// Upper bound on post-exit draining if a background job keeps writing to the
/// PTY after the shell itself has exited.
const EXIT_DRAIN_TIMEOUT: Duration = Duration::from_millis(150);

/// The `EIO` error number returned when a PTY slave side is closed.
#[cfg(unix)]
const EIO: i32 = libc::EIO;

#[cfg(not(unix))]
const EIO: i32 = 5;

/// Restores default signal dispositions and clears the signal mask in a newly
/// forked PTY child process.
///
/// Android's ART runtime blocks and intercepts several signals; `portable-pty`
/// reset them in `pre_exec`, whereas `pty-process` only calls `setsid` and
/// `TIOCSCTTY`.
#[cfg(unix)]
fn reset_child_signals() {
    // SAFETY: `signal`, `sigemptyset`, and `sigprocmask` are async-signal-safe
    // POSIX calls operating solely on signal constants and a stack `sigset_t`.
    unsafe {
        for signo in [
            libc::SIGCHLD,
            libc::SIGHUP,
            libc::SIGINT,
            libc::SIGQUIT,
            libc::SIGTERM,
            libc::SIGALRM,
            libc::SIGPIPE,
            libc::SIGTSTP,
            libc::SIGTTIN,
            libc::SIGTTOU,
            libc::SIGWINCH,
        ] {
            libc::signal(signo, libc::SIG_DFL);
        }
        let mut empty_set = std::mem::MaybeUninit::<libc::sigset_t>::uninit();
        if libc::sigemptyset(empty_set.as_mut_ptr()) == 0 {
            let empty_set = empty_set.assume_init();
            libc::sigprocmask(
                libc::SIG_SETMASK,
                &raw const empty_set,
                std::ptr::null_mut(),
            );
        }
    }
}

/// Completion signal set when the child waiter task has finished reaping (or
/// exited for any reason).
struct ReapSignal {
    done: Mutex<bool>,
    condvar: Condvar,
}

impl ReapSignal {
    fn new() -> Self {
        Self {
            done: Mutex::new(false),
            condvar: Condvar::new(),
        }
    }

    fn mark_done(&self) {
        *self.done.lock() = true;
        self.condvar.notify_all();
    }

    fn wait_timeout(&self, timeout: Duration) -> bool {
        let mut done = self.done.lock();
        if *done {
            return true;
        }
        let result = self.condvar.wait_for(&mut done, timeout);
        *done || !result.timed_out()
    }
}

/// Write and resize operations required by [`write_pty_input`].
trait PtyWriter: AsyncWrite + Unpin {
    fn apply_resize(&self, size: Size) -> std::io::Result<()>;
}

impl PtyWriter for OwnedWritePty {
    fn apply_resize(&self, size: Size) -> std::io::Result<()> {
        self.resize(size)
            .map_err(|error| std::io::Error::other(error.to_string()))
    }
}

pub struct PtySession {
    pub id: u32,
    pub cwd: String,
    pub command: String,
    #[cfg_attr(
        not(test),
        allow(dead_code, reason = "inspected by unit tests to verify reaping")
    )]
    pid: Option<u32>,
    input_tx: UnboundedSender<Vec<u8>>,
    resize_tx: watch::Sender<Option<Size>>,
    output: AsyncMutex<Receiver<Vec<u8>>>,
    is_alive_flag: Arc<AtomicBool>,
    exit_code: Arc<Mutex<Option<i32>>>,
    stop: CancellationToken,
    reaped: Arc<ReapSignal>,
    reader_task: Mutex<Option<JoinHandle<()>>>,
    writer_task: Mutex<Option<JoinHandle<()>>>,
    child_task: Mutex<Option<JoinHandle<()>>>,
}

impl PtySession {
    /// Spawns the shell of the session.
    ///
    /// The reader, writer and child waiter are async tasks: this function
    /// requires an active Tokio runtime context (it panics outside one, like
    /// `tokio::spawn`).
    ///
    /// # Errors
    ///
    /// Returns an error when the PTY cannot be opened or the command cannot be spawned.
    #[allow(
        clippy::too_many_lines,
        reason = "the setup of the PTY, the shell environment and the session tasks is one flow"
    )]
    pub fn spawn(
        id: u32,
        cwd: &str,
        command_override: Option<String>,
        env_vars: HashMap<String, String>,
        rows: u16,
        cols: u16,
    ) -> Result<Self> {
        let (pty, pts) = pty_process::open().map_err(|e| anyhow!("Failed to open PTY: {e}"))?;

        // Resize before spawning so the child starts with the requested size.
        pty.resize(Size::new(rows, cols))
            .map_err(|e| anyhow!("Failed to resize PTY: {e}"))?;

        // A command is run by the shell, so its arguments, quoting and pipes
        // behave like in a real terminal; without one the shell is started
        // interactively with `-i`. Prefer toolchain `bash` or `busybox` when
        // installed, wrapping app-data ELF64 binaries in Android's `linker64`.
        let shell = detect_shell_command();
        let mut cmd = pty_process::Command::new(&shell.program);
        for arg in &shell.args {
            cmd = cmd.arg(arg);
        }
        let interactive = command_override.is_none();
        let is_bash = is_bash_shell(&shell.display_path);
        let bash_rcfile = if interactive && is_bash {
            env_vars
                .get("HOME")
                .and_then(|home| ensure_rustdroid_bashrc(Path::new(home)))
        } else {
            None
        };
        let command = if let Some(command) = command_override {
            cmd = cmd.arg("-c").arg(&command);
            command
        } else {
            if let Some(rcfile) = &bash_rcfile {
                cmd = cmd.arg("--rcfile").arg(rcfile);
            }
            cmd = cmd.arg("-i");
            shell.display_path.clone()
        };

        let working_dir = if !cwd.is_empty() && cwd != "." && Path::new(cwd).is_dir() {
            cwd.to_string()
        } else if let Some(projects) = paths::paths().map(|p| p.projects_root.as_str())
            && Path::new(projects).is_dir()
        {
            projects.to_string()
        } else if let Some(home) = env_vars.get("HOME").map(String::as_str)
            && Path::new(home).is_dir()
        {
            home.to_string()
        } else if Path::new(cwd).is_dir() {
            cwd.to_string()
        } else {
            std::env::current_dir()
                .map_or_else(|_| ".".to_string(), |p| p.to_string_lossy().to_string())
        };
        // Canonicalize the working directory so symlinks like `/data/data` ->
        // `/data/user/0` on Android don't trigger `getcwd`/`PWD` mismatches
        // in GNU `bash` during `shell-init`.
        let working_dir = std::fs::canonicalize(&working_dir)
            .map_or(working_dir, |p| p.to_string_lossy().into_owned());
        cmd = cmd.current_dir(&working_dir);

        // Standard terminal environment
        cmd = cmd
            .env("TERM", "xterm-256color")
            .env("COLORTERM", "truecolor")
            .env("PATH", default_path_env(None))
            // The toolchain shared libraries (libLLVM.so, libc++_shared.so,
            // librustc_driver-*.so) live in the toolchain `lib` directory.
            .env("LD_LIBRARY_PATH", default_ld_library_path_env());
        if interactive && !env_vars.contains_key("PS1") {
            // Clean default prompt for ash/sh (bash overrides this with a
            // colored prompt inside `.rustdroid_bashrc`).
            cmd = cmd.env("PS1", r"\W $ ");
        }

        // A shell home and a writable temporary directory: Git and Cargo
        // need both. The home comes from the caller (the app storage).
        if let Some(home) = env_vars.get("HOME") {
            let home_path = Path::new(home);
            let tmp = home_path.join("tmp");
            let _ = std::fs::create_dir_all(&tmp);
            cmd = cmd.env("HOME", home.as_str());
            if !env_vars.contains_key("TMPDIR") {
                cmd = cmd.env("TMPDIR", tmp.to_string_lossy().to_string());
            }
            // Bootstrap the Git configuration for the terminal: every
            // repository is trusted (the app storage is not
            // owned by the shell user on Android), file modes are ignored and
            // new repositories default to `main`.
            let username = env_vars.get("GIT_AUTHOR_NAME").map(String::as_str);
            let email = env_vars.get("GIT_AUTHOR_EMAIL").map(String::as_str);
            let _ = rustdroid_git::config::ensure_default_gitconfig(home_path, username, email);
        }

        let has_cargo_target_dir = env_vars.contains_key("CARGO_TARGET_DIR");
        cmd = cmd.envs(env_vars);

        // The shim configuration is set after the caller's environment: a
        // project run configuration must not be able to redirect the
        // interposer or replace the preloaded library.
        let has_ld_preload = if let Some(preload) = paths::ld_preload_env() {
            cmd = cmd.env("LD_PRELOAD", preload);
            true
        } else {
            false
        };
        if let Some(bin) = paths::toolchain_bin_dir() {
            cmd = cmd.env("RUSTDROID_TOOLCHAIN_BIN", bin);
        }
        if let Some(proc_self_exe) = &shell.proc_self_exe {
            cmd = cmd.env(PROC_SELF_EXE_ENV, proc_self_exe);
        }
        cmd = cmd.env("PWD", &working_dir);
        // Redirect Cargo's build directory into app-private cache when a
        // project terminal runs on Android shared storage (`noexec`).
        if !has_cargo_target_dir
            && let Some(target_dir) = paths::cargo_target_dir_for(Path::new(&working_dir))
        {
            cmd = cmd.env("CARGO_TARGET_DIR", target_dir);
        }

        #[cfg(unix)]
        {
            // SAFETY: `reset_child_signals` only invokes async-signal-safe
            // signal reset functions with no allocations or locks.
            cmd = unsafe {
                cmd.pre_exec(|| {
                    reset_child_signals();
                    Ok(())
                })
            };
        }

        // A last-resort guard if the session is dropped on a current-thread
        // runtime or the reap timeout expires.
        cmd = cmd.kill_on_drop(true);

        let (reader, write_pty) = pty.into_split();

        let child = cmd
            .spawn(pts)
            .map_err(|e| anyhow!("Failed to spawn command in PTY: {e}"))?;
        let pid = child.id();
        tracing::info!(
            session_id = id,
            pid = ?pid,
            shell = %shell.display_path,
            program = %shell.program,
            cwd = %working_dir,
            interactive,
            has_ld_preload,
            rows,
            cols,
            "spawned PTY session"
        );

        // The output queue is bounded: a noisy shell waits for the reader
        // instead of growing the memory of the app without bound.
        let (output_tx, output_rx) = channel::<Vec<u8>>(256);
        let (input_tx, input_rx) = unbounded_channel::<Vec<u8>>();
        let (resize_tx, resize_rx) = watch::channel::<Option<Size>>(None);

        let is_alive_flag = Arc::new(AtomicBool::new(true));
        let exit_code = Arc::new(Mutex::new(None));
        let stop = CancellationToken::new();
        let child_exited = CancellationToken::new();
        let reader_done = CancellationToken::new();
        let reaped = Arc::new(ReapSignal::new());

        let reader_task = tokio::spawn(read_pty_output(
            reader,
            output_tx.clone(),
            stop.clone(),
            child_exited.clone(),
            reader_done.clone(),
        ));
        let writer_task = tokio::spawn(write_pty_input(
            write_pty,
            input_rx,
            resize_rx,
            stop.clone(),
        ));
        let child_task = tokio::spawn(wait_for_child(
            child,
            output_tx,
            stop.clone(),
            child_exited,
            reader_done,
            Arc::clone(&is_alive_flag),
            Arc::clone(&exit_code),
            Arc::clone(&reaped),
        ));

        Ok(Self {
            id,
            cwd: working_dir,
            command,
            pid,
            input_tx,
            resize_tx,
            output: AsyncMutex::new(output_rx),
            is_alive_flag,
            exit_code,
            stop,
            reaped,
            reader_task: Mutex::new(Some(reader_task)),
            writer_task: Mutex::new(Some(writer_task)),
            child_task: Mutex::new(Some(child_task)),
        })
    }

    /// # Errors
    ///
    /// Returns an error when the terminal session has ended.
    pub fn write_data(&self, data: &[u8]) -> Result<()> {
        if data.is_empty() {
            return Ok(());
        }
        self.input_tx
            .send(data.to_vec())
            .map_err(|_| anyhow!("Failed to write to terminal: the terminal session has ended"))
    }

    #[must_use]
    pub fn read_available(&self) -> Vec<u8> {
        let mut output = Vec::new();
        // The receiver is held by a waiting stream: nothing is queued for a
        // synchronous drain then.
        let Ok(mut receiver) = self.output.try_lock() else {
            return output;
        };
        while let Ok(chunk) = receiver.try_recv() {
            output.extend(chunk);
        }
        output
    }

    /// The next chunk of output, `None` when the shell closed its output.
    pub fn recv_output(&self) -> OutputFuture<'_> {
        Box::pin(async move { self.output.lock().await.recv().await })
    }

    /// The exit code of the shell, `None` while it still runs.
    #[must_use]
    pub fn exit_code(&self) -> Option<i32> {
        *self.exit_code.lock()
    }

    /// # Errors
    ///
    /// Returns an error when the terminal session has ended.
    pub fn resize(&self, rows: u16, cols: u16) -> Result<()> {
        self.resize_tx
            .send(Some(Size::new(rows, cols)))
            .map_err(|_| anyhow!("Failed to resize PTY: the terminal session has ended"))
    }

    /// Requests termination of the shell and stops the I/O tasks.
    ///
    /// The waiter task kills (if still running) and reaps the child
    /// asynchronously, and [`Drop`] waits briefly for reaping to finish so
    /// no zombie outlives the session.
    ///
    /// # Errors
    ///
    /// Always returns `Ok(())`; cancellation is idempotent.
    pub fn kill(&self) -> Result<()> {
        self.is_alive_flag.store(false, Ordering::SeqCst);
        self.stop.cancel();
        Ok(())
    }

    #[must_use]
    pub fn is_alive(&self) -> bool {
        self.is_alive_flag.load(Ordering::SeqCst)
    }
}

/// Forwards the output of [reader] into [tx] until the PTY closes, [stop] is
/// cancelled, or the child has exited and the post-exit drain completes.
///
/// The reader owns the read half of the PTY: the bounded channel applies
/// backpressure to a noisy shell. `reader_done` is always cancelled on exit
/// (including aborts and panics) so [`wait_for_child`] never stalls.
async fn read_pty_output(
    mut reader: impl AsyncRead + Unpin,
    tx: Sender<Vec<u8>>,
    stop: CancellationToken,
    child_exited: CancellationToken,
    reader_done: CancellationToken,
) {
    let _done_guard = DropGuard::new(reader_done, |token| token.cancel());

    let mut buf = [0u8; 4096];
    let mut drain_deadline: Option<tokio::time::Instant> = None;

    loop {
        let read = if let Some(deadline) = drain_deadline {
            let idle_deadline = tokio::time::Instant::now() + EXIT_DRAIN_IDLE;
            let next_deadline = deadline.min(idle_deadline);
            tokio::select! {
                biased;
                () = stop.cancelled() => break,
                () = tokio::time::sleep_until(next_deadline) => break,
                result = reader.read(&mut buf) => result,
            }
        } else {
            tokio::select! {
                biased;
                () = stop.cancelled() => break,
                () = child_exited.cancelled() => {
                    drain_deadline = Some(tokio::time::Instant::now() + EXIT_DRAIN_TIMEOUT);
                    continue;
                }
                result = reader.read(&mut buf) => result,
            }
        };

        match read {
            // A zero read is a clean end of the PTY.
            Ok(0) => break,
            Ok(n) => {
                let chunk = buf[..n].to_vec();
                // The cancellation is selected alongside the send: a full
                // bounded channel never stalls the close of the session.
                tokio::select! {
                    biased;
                    () = stop.cancelled() => break,
                    sent = tx.send(chunk) => {
                        if sent.is_err() {
                            break;
                        }
                    }
                }
            }
            Err(error) => {
                // On Linux/Android, closing the slave side of a PTY commonly
                // surfaces as `EIO` instead of a zero read. Any read error
                // still ends the output of the session.
                if !is_pty_eio(&error) {
                    tracing::warn!("terminal PTY read failed: {error}");
                }
                break;
            }
        }
    }
}

/// Drives asynchronous writes and coalesced resizes on the write half of the
/// PTY.
async fn write_pty_input(
    mut writer: impl PtyWriter,
    mut input_rx: UnboundedReceiver<Vec<u8>>,
    mut resize_rx: watch::Receiver<Option<Size>>,
    stop: CancellationToken,
) {
    loop {
        tokio::select! {
            biased;
            () = stop.cancelled() => break,
            changed = resize_rx.changed() => {
                if changed.is_err() {
                    break;
                }
                if let Some(size) = *resize_rx.borrow_and_update()
                    && let Err(error) = writer.apply_resize(size)
                {
                    tracing::warn!("terminal PTY resize failed: {error}");
                }
            }
            chunk = input_rx.recv() => {
                let Some(data) = chunk else {
                    break;
                };
                if let Err(error) = write_all_with_timeout(
                    &mut writer,
                    &mut resize_rx,
                    &data,
                    &stop,
                    WRITE_TIMEOUT,
                )
                .await
                {
                    tracing::warn!("terminal PTY write stopped: {error}");
                    break;
                }
            }
        }
    }
}

/// Writes all of [data] to [writer], resetting [timeout] whenever progress is
/// made while continuing to honor cancellation and resizes.
async fn write_all_with_timeout(
    writer: &mut impl PtyWriter,
    resize_rx: &mut watch::Receiver<Option<Size>>,
    mut remaining: &[u8],
    stop: &CancellationToken,
    timeout: Duration,
) -> std::io::Result<()> {
    let sleep = tokio::time::sleep(timeout);
    tokio::pin!(sleep);

    while !remaining.is_empty() {
        let result = tokio::select! {
            biased;
            () = stop.cancelled() => return Ok(()),
            () = &mut sleep => {
                return Err(std::io::Error::new(
                    ErrorKind::TimedOut,
                    "the terminal stopped accepting input",
                ));
            }
            changed = resize_rx.changed() => {
                if changed.is_err() {
                    return Ok(());
                }
                if let Some(size) = *resize_rx.borrow_and_update()
                    && let Err(error) = writer.apply_resize(size)
                {
                    tracing::warn!("terminal PTY resize failed: {error}");
                }
                continue;
            }
            result = writer.write(remaining) => result,
        };

        match result {
            Ok(0) => {
                return Err(std::io::Error::new(
                    ErrorKind::WriteZero,
                    "the terminal accepted no data",
                ));
            }
            Ok(written) => {
                remaining = &remaining[written..];
                sleep.as_mut().reset(tokio::time::Instant::now() + timeout);
            }
            Err(error) => return Err(error),
        }
    }
    Ok(())
}

/// Waits for [child] to exit using Tokio's async `SIGCHLD` notification, or
/// kills and reaps it when [stop] is cancelled.
///
/// Holds a clone of the output sender until the exit code is recorded and
/// [`read_pty_output`] has finished draining, so consumers never observe EOF
/// with a missing exit code or lose tail bytes on `SIGCHLD` racing ahead of
/// the last read.
#[allow(clippy::too_many_arguments)]
async fn wait_for_child(
    mut child: tokio::process::Child,
    output_keepalive: Sender<Vec<u8>>,
    stop: CancellationToken,
    child_exited: CancellationToken,
    reader_done: CancellationToken,
    is_alive_flag: Arc<AtomicBool>,
    exit_code: Arc<Mutex<Option<i32>>>,
    reaped: Arc<ReapSignal>,
) {
    let _cleanup = DropGuard::new(
        (
            Arc::clone(&is_alive_flag),
            child_exited.clone(),
            Arc::clone(&reaped),
        ),
        |(alive, exited, reaped)| {
            exited.cancel();
            alive.store(false, Ordering::SeqCst);
            reaped.mark_done();
        },
    );

    let killed = tokio::select! {
        biased;
        () = stop.cancelled() => true,
        status = child.wait() => {
            if let Ok(status) = status {
                *exit_code.lock() = Some(exit_status_code(status));
            }
            false
        }
    };

    if killed {
        // An already exited child is only reaped: signalling its pid again
        // could reach a recycled process.
        match child.try_wait() {
            Ok(Some(status)) => {
                *exit_code.lock() = Some(exit_status_code(status));
            }
            Ok(None) => {
                let _ = child.start_kill();
                match tokio::time::timeout(REAP_TIMEOUT, child.wait()).await {
                    Ok(Ok(status)) => {
                        *exit_code.lock() = Some(exit_status_code(status));
                    }
                    Ok(Err(error)) => {
                        tracing::warn!("failed to reap killed PTY child: {error}");
                    }
                    Err(_) => {
                        tracing::warn!("timed out reaping killed PTY child process");
                    }
                }
            }
            Err(error) => {
                tracing::warn!("failed to check PTY child before kill: {error}");
            }
        }
    } else {
        // Tell the reader to switch to post-exit draining and wait for it to
        // finish before closing the output stream.
        child_exited.cancel();
        let drain_limit = EXIT_DRAIN_TIMEOUT + Duration::from_millis(50);
        tokio::select! {
            biased;
            () = stop.cancelled() => {}
            _ = tokio::time::timeout(drain_limit, reader_done.cancelled()) => {}
        }
    }

    is_alive_flag.store(false, Ordering::SeqCst);
    drop(output_keepalive);
}

/// Whether [error] is the normal end of a PTY's output on Linux/Android.
fn is_pty_eio(error: &std::io::Error) -> bool {
    error.raw_os_error() == Some(EIO)
}

/// Maps an exit status to the `i32` reported by the terminal stream.
///
/// A normal exit keeps its code; a child terminated by a signal is reported
/// like a shell does (`128 + signal`).
fn exit_status_code(status: std::process::ExitStatus) -> i32 {
    if let Some(code) = status.code() {
        return code;
    }
    #[cfg(unix)]
    {
        if let Some(signal) = std::os::unix::process::ExitStatusExt::signal(&status) {
            return 128 + signal;
        }
    }
    -1
}

impl Drop for PtySession {
    fn drop(&mut self) {
        self.is_alive_flag.store(false, Ordering::SeqCst);
        self.stop.cancel();

        if let Some(task) = self.writer_task.lock().take() {
            task.abort();
        }
        if let Some(task) = self.reader_task.lock().take() {
            task.abort();
        }

        let child_task = self.child_task.lock().take();
        if let Some(task) = child_task
            && !task.is_finished()
        {
            match Handle::try_current() {
                Ok(handle) if handle.runtime_flavor() == RuntimeFlavor::MultiThread => {
                    let reaped = Arc::clone(&self.reaped);
                    if !tokio::task::block_in_place(|| reaped.wait_timeout(REAP_TIMEOUT)) {
                        tracing::warn!("timed out waiting for PTY child reaper task");
                        task.abort();
                    }
                }
                Ok(_) => {
                    // Blocking inside a current-thread runtime would deadlock;
                    // abort and rely on `kill_on_drop(true)`.
                    task.abort();
                }
                Err(_) => {
                    // Outside a Tokio thread (e.g. an FRB worker thread), wait
                    // directly for the waiter task running on the runtime.
                    if !self.reaped.wait_timeout(REAP_TIMEOUT) {
                        tracing::warn!("timed out waiting for PTY child reaper task");
                        task.abort();
                    }
                }
            }
        }
    }
}

impl TerminalSession for PtySession {
    fn id(&self) -> u32 {
        self.id
    }

    fn label(&self) -> &str {
        &self.cwd
    }

    fn cwd(&self) -> &str {
        &self.cwd
    }

    fn command(&self) -> &str {
        &self.command
    }

    fn write_data(&self, data: &[u8]) -> Result<()> {
        PtySession::write_data(self, data)
    }

    fn read_available(&self) -> Vec<u8> {
        PtySession::read_available(self)
    }

    fn recv_output(&self) -> OutputFuture<'_> {
        PtySession::recv_output(self)
    }

    fn resize(&self, rows: u16, cols: u16) -> Result<()> {
        PtySession::resize(self, rows, cols)
    }

    fn kill(&self) -> Result<()> {
        PtySession::kill(self)
    }

    fn is_alive(&self) -> bool {
        PtySession::is_alive(self)
    }

    fn exit_code(&self) -> Option<i32> {
        PtySession::exit_code(self)
    }

    fn error(&self) -> Option<String> {
        None
    }
}

/// Resolved shell invocation for a PTY session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShellCommand {
    /// Human-readable path of the selected shell (e.g. `.../bin/bash`).
    pub display_path: String,
    /// Program passed to `execve` (Android's `linker64` for app-data binaries).
    pub program: String,
    /// Prefix arguments passed before `-i` or `-c <cmd>`.
    pub args: Vec<String>,
    /// Real binary path exported as `RUSTDROID_EXEC__PROC_SELF_EXE` when
    /// launched through Android's `linker64`.
    pub proc_self_exe: Option<String>,
}

impl ShellCommand {
    fn direct(path: impl Into<String>, extra_args: &[&str]) -> Self {
        let path = path.into();
        Self {
            display_path: path.clone(),
            program: path,
            args: extra_args.iter().map(|s| (*s).to_string()).collect(),
            proc_self_exe: None,
        }
    }

    fn maybe_wrapped(path: String, extra_args: &[&str], is_android: bool) -> Self {
        if is_android && needs_android_linker(&path) {
            if is_elf64_file(Path::new(&path)) {
                let mut args = Vec::with_capacity(1 + extra_args.len());
                args.push(path.clone());
                args.extend(extra_args.iter().map(|s| (*s).to_string()));
                Self {
                    display_path: path.clone(),
                    program: ANDROID_LINKER.to_string(),
                    args,
                    proc_self_exe: Some(path),
                }
            } else {
                // Non-ELF wrapper scripts under app-data storage cannot be
                // executed via `linker64`; invoke them through `/system/bin/sh`.
                let mut args = Vec::with_capacity(1 + extra_args.len());
                args.push(path.clone());
                args.extend(extra_args.iter().map(|s| (*s).to_string()));
                Self {
                    display_path: path,
                    program: "/system/bin/sh".to_string(),
                    args,
                    proc_self_exe: None,
                }
            }
        } else {
            Self::direct(path, extra_args)
        }
    }
}

/// Returns `true` when `path` begins with an ELF64 magic header.
fn is_elf64_file(path: &Path) -> bool {
    use std::io::Read;
    let Ok(mut file) = std::fs::File::open(path) else {
        return false;
    };
    let mut header = [0u8; 5];
    file.read_exact(&mut header).is_ok()
        && &header[..4] == b"\x7fELF"
        && header[4] == 2
}

/// Returns `true` when the resolved shell display path invokes `bash`.
fn is_bash_shell(display_path: &str) -> bool {
    Path::new(display_path)
        .file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| name.eq_ignore_ascii_case("bash"))
}

/// RustDroid-managed bash startup script contents.
///
/// Sources the user's `~/.bashrc` first (if present), neutralizes `BusyBox`
/// `ls`/`grep` `--color=auto` aliases that fail with `invalid option -- -`,
/// and sets a clean prompt without `username@hostname`.
const RUSTDROID_BASHRC_CONTENTS: &str = r#"# Managed by RustDroid — safe interactive defaults
shopt -s checkwinsize 2>/dev/null || true
export HISTFILE="${HOME}/.bash_history"
export HISTCONTROL=ignoreboth
export CLICOLOR=1

if [ -f "${HOME}/.bashrc" ] && [ -z "${RUSTDROID_BASHRC_SOURCED:-}" ]; then
  RUSTDROID_BASHRC_SOURCED=1
  . "${HOME}/.bashrc"
fi

if command ls -d --color=auto . >/dev/null 2>&1; then
  alias ls='ls --color=auto'
else
  unalias ls 2>/dev/null || true
fi

if command grep --color=auto "" </dev/null >/dev/null 2>&1; then
  alias grep='grep --color=auto'
else
  unalias grep 2>/dev/null || true
fi

if [ -z "${RUSTDROID_KEEP_PS1:-}" ]; then
  PS1='\[\e[36m\]\W\[\e[0m\] \[\e[32m\]\$\[\e[0m\] '
fi
"#;

/// Ensures `<home>/.rustdroid_bashrc` exists with up-to-date safe defaults.
fn ensure_rustdroid_bashrc(home_dir: &Path) -> Option<std::path::PathBuf> {
    if std::fs::create_dir_all(home_dir).is_err() {
        return None;
    }
    let rc_path = home_dir.join(".rustdroid_bashrc");
    let current = std::fs::read_to_string(&rc_path).ok();
    if current.as_deref() != Some(RUSTDROID_BASHRC_CONTENTS)
        && let Err(error) = std::fs::write(&rc_path, RUSTDROID_BASHRC_CONTENTS)
    {
        tracing::warn!(path = %rc_path.display(), "failed to write managed bashrc: {error}");
        return None;
    }
    Some(rc_path)
}

fn is_executable_file(path: &Path) -> bool {
    let Ok(metadata) = path.metadata() else {
        return false;
    };
    if !metadata.is_file() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        metadata.permissions().mode() & 0o111 != 0
    }
    #[cfg(not(unix))]
    {
        true
    }
}

/// Resolves the shell command to launch for a terminal session.
///
/// Prefers `bash` (checking toolchain `bin/`, toolchain `usr/bin/`, then
/// `PATH`), then `busybox` (invoked with `sh`), falling back to system shells.
#[must_use]
pub fn detect_shell_command() -> ShellCommand {
    let toolchain_bin = paths::toolchain_bin_dir();
    let search_path = default_path_env(None);
    detect_shell_command_with_path(
        toolchain_bin.as_deref().map(Path::new),
        &search_path,
        cfg!(target_os = "android"),
    )
}

#[cfg(test)]
fn detect_shell_command_in(toolchain_bin: Option<&Path>, is_android: bool) -> ShellCommand {
    detect_shell_command_with_path(toolchain_bin, "", is_android)
}

fn detect_shell_command_with_path(
    toolchain_bin: Option<&Path>,
    search_path: &str,
    is_android: bool,
) -> ShellCommand {
    if let Some(bin_dir) = toolchain_bin {
        let bash = bin_dir.join("bash");
        if is_executable_file(&bash) {
            return ShellCommand::maybe_wrapped(bash.to_string_lossy().into_owned(), &[], is_android);
        }
        if bash.exists() {
            tracing::warn!(
                path = %bash.display(),
                "toolchain bash exists but is not executable; checking alternate locations"
            );
        }
        // Check `<toolchain>/usr/bin/bash` in case an archive retained `usr/`.
        if let Some(toolchain_root) = bin_dir.parent() {
            let usr_bash = toolchain_root.join("usr").join("bin").join("bash");
            if is_executable_file(&usr_bash) {
                return ShellCommand::maybe_wrapped(
                    usr_bash.to_string_lossy().into_owned(),
                    &[],
                    is_android,
                );
            }
        }
    }

    // Check every directory on PATH for an executable `bash` before falling
    // back to BusyBox `ash`.
    for dir in std::env::split_paths(search_path) {
        if dir.as_os_str().is_empty() {
            continue;
        }
        let candidate = dir.join("bash");
        if is_executable_file(&candidate) {
            return ShellCommand::maybe_wrapped(
                candidate.to_string_lossy().into_owned(),
                &[],
                is_android,
            );
        }
    }

    if let Some(bin_dir) = toolchain_bin {
        let busybox = bin_dir.join("busybox");
        if is_executable_file(&busybox) {
            tracing::info!(
                path = %busybox.display(),
                "bash not found; falling back to busybox sh"
            );
            return ShellCommand::maybe_wrapped(
                busybox.to_string_lossy().into_owned(),
                &["sh"],
                is_android,
            );
        }
    }

    let candidates: &[&str] = if is_android {
        &["/system/bin/sh", "/bin/bash", "/bin/sh"]
    } else {
        &[
            "/bin/bash",
            "/run/current-system/sw/bin/bash",
            "/system/bin/sh",
            "/bin/sh",
            "/run/current-system/sw/bin/sh",
        ]
    };
    for candidate in candidates {
        if Path::new(candidate).exists() {
            return ShellCommand::direct(*candidate, &[]);
        }
    }
    ShellCommand::direct("sh", &[])
}

#[must_use]
pub fn detect_default_shell() -> String {
    detect_shell_command().display_path
}

#[cfg(test)]
mod tests {
    use std::task::{Context, Poll};

    use tokio::time::Instant;

    use super::*;

    /// Whether a process with the given id is still known to the system.
    ///
    /// A process that was killed but not reaped is still known as a zombie,
    /// so the check tells the two apart.
    fn is_alive(pid: u32) -> bool {
        std::process::Command::new("sh")
            .arg("-c")
            .arg(format!("kill -0 {pid}"))
            .status()
            .is_ok_and(|status| status.success())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_drop_kills_and_reaps_the_shell() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let session = PtySession::spawn(
            1,
            &dir.path().to_string_lossy(),
            Some("sleep 30".to_string()),
            HashMap::new(),
            24,
            80,
        )
        .expect("the session starts");
        let pid = session.pid.expect("the shell has a process id");

        drop(session);

        assert!(!is_alive(pid), "the shell outlived its session");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_kill_then_drop_reaps_the_shell() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let session = PtySession::spawn(
            1,
            &dir.path().to_string_lossy(),
            Some("sleep 30".to_string()),
            HashMap::new(),
            24,
            80,
        )
        .expect("the session starts");
        let pid = session.pid.expect("the shell has a process id");

        session.kill().expect("the session is signalled");
        drop(session);

        assert!(!is_alive(pid), "the shell was not reaped after the kill");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_a_signalled_child_reports_128_plus_the_signal() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let session = PtySession::spawn(
            1,
            &dir.path().to_string_lossy(),
            Some("kill -TERM $$".to_string()),
            HashMap::new(),
            24,
            80,
        )
        .expect("the session starts");

        let deadline = Instant::now() + Duration::from_secs(10);
        let mut code = session.exit_code();
        while code.is_none() && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(10)).await;
            code = session.exit_code();
        }

        assert_eq!(code, Some(128 + 15), "SIGTERM is reported as 128 + 15");
    }

    /// A reader that yields one chunk and then ends with an error number or
    /// EOF.
    struct ScriptedReader {
        data: &'static [u8],
        error: Option<i32>,
        sent: bool,
    }

    impl AsyncRead for ScriptedReader {
        fn poll_read(
            mut self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
            buf: &mut tokio::io::ReadBuf<'_>,
        ) -> Poll<std::io::Result<()>> {
            if !self.sent {
                self.sent = true;
                buf.put_slice(self.data);
                return Poll::Ready(Ok(()));
            }
            if let Some(code) = self.error {
                return Poll::Ready(Err(std::io::Error::from_raw_os_error(code)));
            }
            Poll::Ready(Ok(()))
        }
    }

    async fn assert_reader_ends_with(error: Option<i32>) {
        let (tx, mut rx) = channel(4);
        let stop = CancellationToken::new();
        let child_exited = CancellationToken::new();
        let reader_done = CancellationToken::new();
        let reader = ScriptedReader {
            data: b"hello",
            error,
            sent: false,
        };

        let task = tokio::spawn(read_pty_output(
            reader,
            tx,
            stop,
            child_exited,
            reader_done.clone(),
        ));

        assert_eq!(rx.recv().await.as_deref(), Some(b"hello".as_slice()));
        assert!(rx.recv().await.is_none(), "the output closes");
        task.await.expect("the reader task completes");
        assert!(reader_done.is_cancelled(), "the reader signalled done");
    }

    #[tokio::test]
    async fn test_the_reader_treats_a_zero_read_as_end_of_output() {
        assert_reader_ends_with(None).await;
    }

    #[tokio::test]
    async fn test_the_reader_treats_eio_as_end_of_output() {
        assert_reader_ends_with(Some(EIO)).await;
    }

    /// A reader that never produces output.
    struct PendingReader;

    impl AsyncRead for PendingReader {
        fn poll_read(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
            _buf: &mut tokio::io::ReadBuf<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Pending
        }
    }

    #[tokio::test]
    async fn test_the_reader_stops_while_waiting_for_output() {
        let (tx, mut rx) = channel(4);
        let stop = CancellationToken::new();
        let child_exited = CancellationToken::new();
        let reader_done = CancellationToken::new();
        let task = tokio::spawn(read_pty_output(
            PendingReader,
            tx,
            stop.clone(),
            child_exited,
            reader_done.clone(),
        ));

        tokio::task::yield_now().await;
        stop.cancel();

        tokio::time::timeout(Duration::from_secs(1), task)
            .await
            .expect("the reader stops without waiting for output")
            .expect("the reader task completes");
        assert!(rx.recv().await.is_none(), "the output closes");
        assert!(reader_done.is_cancelled(), "the reader signalled done");
    }

    #[tokio::test]
    async fn test_the_reader_drains_and_stops_after_child_exit() {
        let (tx, mut rx) = channel(4);
        let stop = CancellationToken::new();
        let child_exited = CancellationToken::new();
        let reader_done = CancellationToken::new();
        let task = tokio::spawn(read_pty_output(
            PendingReader,
            tx,
            stop,
            child_exited.clone(),
            reader_done.clone(),
        ));

        tokio::task::yield_now().await;
        child_exited.cancel();

        tokio::time::timeout(Duration::from_secs(1), task)
            .await
            .expect("the reader exits after the post-exit drain window")
            .expect("the reader task completes");
        assert!(rx.recv().await.is_none(), "the output closes");
        assert!(reader_done.is_cancelled(), "the reader signalled done");
    }

    /// A mock async PTY writer that yields `Pending` a configured number of
    /// times and accepts at most `max_chunk` bytes per write.
    struct ScriptedWriter {
        pending_count: usize,
        max_chunk: usize,
        written: Vec<u8>,
        resizes: Arc<Mutex<Vec<Size>>>,
    }

    impl AsyncWrite for ScriptedWriter {
        fn poll_write(
            mut self: std::pin::Pin<&mut Self>,
            cx: &mut Context<'_>,
            buf: &[u8],
        ) -> Poll<std::io::Result<usize>> {
            if self.pending_count > 0 {
                self.pending_count -= 1;
                cx.waker().wake_by_ref();
                return Poll::Pending;
            }
            let take = buf.len().min(self.max_chunk);
            self.written.extend_from_slice(&buf[..take]);
            Poll::Ready(Ok(take))
        }

        fn poll_flush(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }

        fn poll_shutdown(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }
    }

    impl PtyWriter for ScriptedWriter {
        fn apply_resize(&self, size: Size) -> std::io::Result<()> {
            self.resizes.lock().push(size);
            Ok(())
        }
    }

    /// A mock async PTY writer that stays `Pending` indefinitely while still
    /// accepting resize requests.
    struct StuckWriter {
        resizes: Arc<Mutex<Vec<Size>>>,
    }

    impl AsyncWrite for StuckWriter {
        fn poll_write(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
            _buf: &[u8],
        ) -> Poll<std::io::Result<usize>> {
            Poll::Pending
        }

        fn poll_flush(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }

        fn poll_shutdown(
            self: std::pin::Pin<&mut Self>,
            _cx: &mut Context<'_>,
        ) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }
    }

    impl PtyWriter for StuckWriter {
        fn apply_resize(&self, size: Size) -> std::io::Result<()> {
            self.resizes.lock().push(size);
            Ok(())
        }
    }

    #[tokio::test]
    async fn test_async_write_retries_pending_and_partial_writes() {
        let resizes = Arc::new(Mutex::new(Vec::new()));
        let mut writer = ScriptedWriter {
            pending_count: 2,
            max_chunk: 2,
            written: Vec::new(),
            resizes,
        };
        let (_resize_tx, mut resize_rx) = watch::channel(None);
        let stop = CancellationToken::new();

        write_all_with_timeout(
            &mut writer,
            &mut resize_rx,
            b"hello",
            &stop,
            Duration::from_secs(1),
        )
        .await
        .expect("the write completes after pending and partial writes");

        assert_eq!(writer.written, b"hello");
    }

    #[tokio::test]
    async fn test_async_write_times_out_when_stalled() {
        let resizes = Arc::new(Mutex::new(Vec::new()));
        let mut writer = StuckWriter { resizes };
        let (_resize_tx, mut resize_rx) = watch::channel(None);
        let stop = CancellationToken::new();

        let error = write_all_with_timeout(
            &mut writer,
            &mut resize_rx,
            b"hello",
            &stop,
            Duration::from_millis(20),
        )
        .await
        .expect_err("the stalled write times out");

        assert_eq!(error.kind(), ErrorKind::TimedOut);
    }

    #[tokio::test]
    async fn test_async_write_stops_promptly_on_cancellation() {
        let resizes = Arc::new(Mutex::new(Vec::new()));
        let writer = StuckWriter { resizes };
        let (input_tx, input_rx) = unbounded_channel();
        let (_resize_tx, resize_rx) = watch::channel(None);
        let stop = CancellationToken::new();

        input_tx.send(b"hello".to_vec()).expect("input enqueued");
        let task = tokio::spawn(write_pty_input(writer, input_rx, resize_rx, stop.clone()));

        tokio::task::yield_now().await;
        stop.cancel();

        tokio::time::timeout(Duration::from_secs(1), task)
            .await
            .expect("the writer task stops on cancellation")
            .expect("the writer task completes");
    }

    #[tokio::test]
    async fn test_resize_applies_while_write_is_pending() {
        let resizes = Arc::new(Mutex::new(Vec::new()));
        let writer = StuckWriter {
            resizes: Arc::clone(&resizes),
        };
        let (input_tx, input_rx) = unbounded_channel();
        let (resize_tx, resize_rx) = watch::channel(None);
        let stop = CancellationToken::new();

        input_tx.send(b"hello".to_vec()).expect("input enqueued");
        let task = tokio::spawn(write_pty_input(writer, input_rx, resize_rx, stop.clone()));

        tokio::task::yield_now().await;
        resize_tx.send(Some(Size::new(40, 120))).expect("resize sent");

        let deadline = Instant::now() + Duration::from_secs(1);
        while resizes.lock().is_empty() && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        assert_eq!(resizes.lock().len(), 1, "resize ran during stalled write");

        stop.cancel();
        task.await.expect("the writer task completes");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_exit_is_observed_even_when_background_job_keeps_pty_open() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let session = PtySession::spawn(
            1,
            &dir.path().to_string_lossy(),
            Some("sleep 5 & echo done; exit 7".to_string()),
            HashMap::new(),
            24,
            80,
        )
        .expect("the session starts");

        let mut output = Vec::new();
        let closed = tokio::time::timeout(Duration::from_secs(2), async {
            while let Some(chunk) = session.recv_output().await {
                output.extend(chunk);
            }
        })
        .await;
        assert!(
            closed.is_ok(),
            "output closed promptly despite background job holding the PTY open"
        );
        assert!(
            String::from_utf8_lossy(&output).contains("done"),
            "tail output was preserved: {:?}",
            String::from_utf8_lossy(&output)
        );
        assert_eq!(session.exit_code(), Some(7));
        assert!(!session.is_alive());
    }

    #[cfg(unix)]
    fn write_exec_stub(path: &Path) {
        use std::os::unix::fs::PermissionsExt;
        std::fs::write(path, "#!/bin/sh\n").expect("stub written");
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o755))
            .expect("stub executable");
    }

    #[cfg(unix)]
    fn write_elf64_stub(path: &Path) {
        use std::os::unix::fs::PermissionsExt;
        std::fs::write(path, b"\x7fELF\x02\x01\x01\x00").expect("elf stub written");
        std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o755))
            .expect("elf stub executable");
    }

    #[test]
    #[cfg(unix)]
    fn test_detect_shell_prefers_toolchain_bash_over_busybox_and_system() {
        let dir = tempfile::tempdir().expect("tempdir");
        let bin = dir.path().join("bin");
        std::fs::create_dir_all(&bin).expect("bin dir");
        write_elf64_stub(&bin.join("busybox"));
        write_elf64_stub(&bin.join("bash"));

        let cmd = detect_shell_command_in(Some(&bin), false);
        assert_eq!(cmd.display_path, bin.join("bash").to_string_lossy());
        assert_eq!(cmd.program, cmd.display_path);
        assert!(cmd.args.is_empty());
        assert!(cmd.proc_self_exe.is_none());

        let android_cmd = detect_shell_command_in(Some(&bin), true);
        assert_eq!(android_cmd.program, ANDROID_LINKER);
        assert_eq!(
            android_cmd.args,
            vec![bin.join("bash").to_string_lossy().into_owned()]
        );
        assert_eq!(
            android_cmd.proc_self_exe.as_deref(),
            Some(bin.join("bash").to_string_lossy().as_ref())
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_detect_shell_wraps_script_bash_with_system_sh_on_android() {
        let dir = tempfile::tempdir().expect("tempdir");
        let bin = dir.path().join("bin");
        std::fs::create_dir_all(&bin).expect("bin dir");
        write_exec_stub(&bin.join("bash"));

        let android_cmd = detect_shell_command_in(Some(&bin), true);
        assert_eq!(android_cmd.program, "/system/bin/sh");
        assert_eq!(
            android_cmd.args,
            vec![bin.join("bash").to_string_lossy().into_owned()]
        );
        assert!(android_cmd.proc_self_exe.is_none());
    }

    #[test]
    #[cfg(unix)]
    fn test_detect_shell_finds_bash_in_usr_bin_and_path() {
        let dir = tempfile::tempdir().expect("tempdir");
        let bin = dir.path().join("bin");
        let usr_bin = dir.path().join("usr").join("bin");
        std::fs::create_dir_all(&bin).expect("bin dir");
        std::fs::create_dir_all(&usr_bin).expect("usr/bin dir");
        write_elf64_stub(&bin.join("busybox"));
        write_elf64_stub(&usr_bin.join("bash"));

        let cmd = detect_shell_command_with_path(Some(&bin), "", false);
        assert_eq!(cmd.display_path, usr_bin.join("bash").to_string_lossy());

        // Also finds bash on PATH when toolchain doesn't have it at all.
        let path_dir = tempfile::tempdir().expect("path tempdir");
        let empty_root = tempfile::tempdir().expect("empty root");
        write_elf64_stub(&path_dir.path().join("bash"));
        let empty_bin = empty_root.path().join("bin");
        std::fs::create_dir_all(&empty_bin).expect("empty bin");
        let cmd_from_path = detect_shell_command_with_path(
            Some(&empty_bin),
            &path_dir.path().to_string_lossy(),
            false,
        );
        assert_eq!(
            cmd_from_path.display_path,
            path_dir.path().join("bash").to_string_lossy()
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_rustdroid_bashrc_generation_and_ls_fix() {
        let dir = tempfile::tempdir().expect("home tempdir");
        let rc = ensure_rustdroid_bashrc(dir.path()).expect("bashrc created");
        let contents = std::fs::read_to_string(&rc).expect("bashrc readable");
        assert!(contents.contains("unalias ls"), "neutralizes broken ls alias");
        assert!(
            contents.contains("command ls -d --color=auto ."),
            "checks ls --color=auto safely"
        );
        assert!(
            !contents.contains(r"\u") && !contents.contains(r"\h"),
            "prompt omits username and hostname"
        );
        assert!(contents.contains(r"PS1='\[\e[36m\]\W"));
    }

    #[test]
    #[cfg(unix)]
    fn test_detect_shell_falls_back_to_busybox_sh_when_bash_missing() {
        let dir = tempfile::tempdir().expect("tempdir");
        let bin = dir.path().join("bin");
        std::fs::create_dir_all(&bin).expect("bin dir");
        write_elf64_stub(&bin.join("busybox"));
        // Even if `ash` exists, only `bash` and `busybox` are selected.
        write_elf64_stub(&bin.join("ash"));

        let cmd = detect_shell_command_in(Some(&bin), false);
        assert_eq!(cmd.display_path, bin.join("busybox").to_string_lossy());
        assert_eq!(cmd.args, vec!["sh".to_string()]);

        let android_cmd = detect_shell_command_in(Some(&bin), true);
        assert_eq!(android_cmd.program, ANDROID_LINKER);
        assert_eq!(
            android_cmd.args,
            vec![
                bin.join("busybox").to_string_lossy().into_owned(),
                "sh".to_string()
            ]
        );
    }
}
