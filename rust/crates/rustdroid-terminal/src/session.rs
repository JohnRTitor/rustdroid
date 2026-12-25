//! The common interface of the terminal sessions.
//!
//! A session is either a local PTY shell or an SSH shell on a remote host: the
//! manager and the streaming API work on the trait, so both kinds share the
//! same output stream, the same writes and the same lifecycle.

use std::{future::Future, pin::Pin};

use anyhow::Result;

/// The future of the next output chunk of a session.
///
/// The boxed future keeps [`TerminalSession`] object safe without an
/// `async-trait` dependency: only two implementors exist and both return a
/// future that borrows their output receiver.
pub type OutputFuture<'a> = Pin<Box<dyn Future<Output = Option<Vec<u8>>> + Send + 'a>>;

/// One interactive terminal session.
///
/// The output is queued by the session itself: [`Self::recv_output`] waits for
/// the next chunk and [`Self::read_available`] drains what is queued. The
/// methods are callable from several threads at once (`Send + Sync`).
pub trait TerminalSession: Send + Sync {
    /// The id of the session in the manager.
    fn id(&self) -> u32;

    /// Human-readable display label for tabs, session lists and notifications.
    fn label(&self) -> &str;

    /// The real working directory of the session (`""` when unknown, e.g. SSH).
    fn cwd(&self) -> &str;

    /// The command started for the session (shell path or command override).
    fn command(&self) -> &str;

    /// Writes user input to the shell.
    ///
    /// # Errors
    ///
    /// Returns an error when the session is gone or the write fails.
    fn write_data(&self, data: &[u8]) -> Result<()>;

    /// Drains the output that is queued right now.
    ///
    /// A stream that is waiting on [`Self::recv_output`] owns the output
    /// receiver: nothing can be drained while it waits, so this returns an
    /// empty chunk then.
    fn read_available(&self) -> Vec<u8>;

    /// The next chunk of output, `None` when the session closed its output.
    ///
    /// The future resolves as soon as a chunk arrives: no polling is needed.
    fn recv_output(&self) -> OutputFuture<'_>;

    /// Resizes the terminal of the shell.
    ///
    /// # Errors
    ///
    /// Returns an error when the session is gone or the resize fails.
    fn resize(&self, rows: u16, cols: u16) -> Result<()>;

    /// Kills the shell and releases the session.
    ///
    /// # Errors
    ///
    /// Returns an error when the kill fails.
    fn kill(&self) -> Result<()>;

    /// Whether the shell still runs.
    fn is_alive(&self) -> bool;

    /// The exit code of the shell, `None` while it runs or when it is unknown.
    fn exit_code(&self) -> Option<i32>;

    /// The failure that ended the session, `None` for a clean exit.
    fn error(&self) -> Option<String>;
}
