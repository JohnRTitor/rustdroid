use serde::{Deserialize, Serialize};

/// A snapshot of one terminal session for the Active Sessions list.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TerminalSessionInfo {
    /// The id of the session in the manager.
    pub id: u32,
    /// Human-readable label (`user@host` for SSH, the working directory for
    /// local shells).
    pub label: String,
    /// The real working directory (`""` when unknown, e.g. SSH).
    pub cwd: String,
    /// The shell path or command that was started.
    pub command: String,
    /// Whether the shell still runs.
    pub is_alive: bool,
}

/// An event of a streaming terminal session.
///
/// The stream of a session carries the output as it arrives and ends with
/// either [`TerminalEvent::Exited`] or [`TerminalEvent::Error`].
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TerminalEvent {
    /// Output bytes the shell wrote.
    Output(Vec<u8>),
    /// The shell exited with this status code.
    Exited(i32),
    /// The session failed before the shell could exit.
    Error(String),
}
