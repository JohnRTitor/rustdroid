use {anyhow::Result, std::collections::HashMap};

pub use rustdroid_terminal::models::{TerminalEvent, TerminalSessionInfo};

use crate::frb_generated::StreamSink;
use rustdroid_terminal::get_terminal_manager;

#[flutter_rust_bridge::frb(mirror(TerminalSessionInfo))]
pub struct _TerminalSessionInfo {
    pub id: u32,
    pub label: String,
    pub cwd: String,
    pub command: String,
    pub is_alive: bool,
}

#[flutter_rust_bridge::frb(mirror(TerminalEvent))]
pub enum _TerminalEvent {
    Output(Vec<u8>),
    Exited(i32),
    Error(String),
}

/// Spawn an interactive PTY session with the default shell or a specific command.
///
/// # Errors
///
/// Returns an error when the terminal cannot be spawned.
#[allow(
    clippy::unused_async,
    reason = "the spawn runs inside the Tokio runtime context, where the PTY reader task is started"
)]
pub async fn spawn_terminal(
    cwd: String,
    command: Option<String>,
    env_keys: Vec<String>,
    env_values: Vec<String>,
    rows: u16,
    cols: u16,
) -> Result<u32> {
    let mut env_map = HashMap::new();
    for (k, v) in env_keys.into_iter().zip(env_values) {
        env_map.insert(k, v);
    }
    get_terminal_manager().spawn_session(&cwd, command, env_map, rows, cols)
}

/// Open an SSH shell session on [`host`]:`port`.
///
/// The authentication is a password or a private key (with an optional
/// passphrase). The returned id is used like the one of [`spawn_terminal`]:
/// the output is read with [`stream_terminal_events`].
///
/// # Errors
///
/// Returns an error when no credentials are given or the session task cannot
/// be started; a connection failure is reported through the stream.
#[allow(clippy::too_many_arguments)]
#[allow(
    clippy::unused_async,
    reason = "the spawn runs inside the Tokio runtime context, where the SSH connection task is started"
)]
pub async fn spawn_ssh_terminal(
    host: String,
    port: u16,
    username: String,
    password: Option<String>,
    private_key_path: Option<String>,
    passphrase: Option<String>,
    rows: u16,
    cols: u16,
) -> Result<u32> {
    get_terminal_manager().spawn_ssh_session(
        &host,
        port,
        &username,
        password,
        private_key_path,
        passphrase,
        rows,
        cols,
    )
}

/// Write data (e.g. user keystrokes) to the specified terminal session PTY.
///
/// # Errors
///
/// Returns an error when the session is unknown or the data cannot be written.
pub fn write_terminal(session_id: u32, data: Vec<u8>) -> Result<()> {
    get_terminal_manager().write_data(session_id, &data)
}

/// Stream the output of the terminal session [`session_id`] until it exits.
///
/// The stream carries the output as it arrives, then the exit code. It ends
/// when the shell exits or when the caller cancels the subscription.
///
/// # Errors
///
/// The function never returns an error: a missing session is reported through
/// the stream.
pub async fn stream_terminal_events(
    session_id: u32,
    sink: StreamSink<TerminalEvent>,
) -> Result<()> {
    get_terminal_manager()
        .stream_session_to(session_id, |event| sink.add(event).is_ok())
        .await
}

/// Resize the terminal dimensions (rows, cols) when viewport changes.
///
/// # Errors
///
/// Returns an error when the session is unknown or cannot be resized.
pub fn resize_terminal(session_id: u32, rows: u16, cols: u16) -> Result<()> {
    get_terminal_manager().resize(session_id, rows, cols)
}

/// The sessions whose shell still runs.
///
/// Exited sessions are hidden without releasing their queued output.
#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn list_terminal_sessions() -> Vec<TerminalSessionInfo> {
    get_terminal_manager().list_sessions()
}

/// Whether the terminal session [`session_id`] still runs.
///
/// This is a read-only liveness check: a dead session is not evicted, so its
/// unread output remains available to the event stream.
#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn is_terminal_alive(session_id: u32) -> bool {
    get_terminal_manager().peek_alive(session_id)
}

/// Terminate and close the specified terminal session.
///
/// # Errors
///
/// Returns an error when the session cannot be killed; an unknown session is
/// ignored.
pub fn kill_terminal(session_id: u32) -> Result<()> {
    get_terminal_manager().kill(session_id)
}

/// Terminate every terminal session and return how many were released.
#[must_use]
pub fn kill_all_terminal_sessions() -> u32 {
    u32::try_from(get_terminal_manager().kill_all()).unwrap_or(u32::MAX)
}

