use std::{
    collections::HashMap,
    sync::{
        Arc,
        atomic::{AtomicU32, Ordering},
    },
    time::Duration,
};

use {
    anyhow::{Result, anyhow},
    parking_lot::Mutex,
};

use super::{
    models::{TerminalEvent, TerminalSessionInfo},
    pty_session::PtySession,
    session::TerminalSession,
    ssh_session::SshSession,
};

fn session_info(session: &dyn TerminalSession) -> TerminalSessionInfo {
    TerminalSessionInfo {
        id: session.id(),
        label: session.label().to_string(),
        cwd: session.cwd().to_string(),
        command: session.command().to_string(),
        is_alive: session.is_alive(),
    }
}

/// How long the stream waits for output before it checks the shell.
///
/// A background job of the shell can keep the PTY open after the shell itself
/// exited, so the stream watches the process in addition to its output.
const LIVENESS_POLL: Duration = Duration::from_secs(1);

pub struct TerminalManager {
    sessions: Mutex<HashMap<u32, Arc<dyn TerminalSession>>>,
    next_id: AtomicU32,
}

impl Default for TerminalManager {
    fn default() -> Self {
        Self::new()
    }
}

impl TerminalManager {
    #[must_use]
    pub fn new() -> Self {
        Self {
            sessions: Mutex::new(HashMap::new()),
            next_id: AtomicU32::new(1),
        }
    }

    /// The next session id.
    fn next_id(&self) -> u32 {
        self.next_id.fetch_add(1, Ordering::SeqCst)
    }

    /// The session is spawned on the current Tokio runtime: this method must
    /// be called from within one (the PTY reader is an async task).
    ///
    /// # Errors
    ///
    /// Returns an error when the PTY cannot be spawned.
    pub fn spawn_session(
        &self,
        cwd: &str,
        command: Option<String>,
        env_vars: HashMap<String, String>,
        rows: u16,
        cols: u16,
    ) -> Result<u32> {
        let id = self.next_id();
        let session = PtySession::spawn(id, cwd, command, env_vars, rows, cols)?;

        self.sessions
            .lock()
            .insert(id, Arc::new(session) as Arc<dyn TerminalSession>);
        Ok(id)
    }

    /// Opens an SSH shell session.
    ///
    /// The connection is spawned on the current Tokio runtime: this method
    /// must be called from within one.
    ///
    /// # Errors
    ///
    /// Returns an error when no credentials are given; a connection failure is
    /// reported through the stream of the session.
    #[allow(clippy::too_many_arguments)]
    pub fn spawn_ssh_session(
        &self,
        host: &str,
        port: u16,
        username: &str,
        password: Option<String>,
        private_key_path: Option<String>,
        passphrase: Option<String>,
        rows: u16,
        cols: u16,
    ) -> Result<u32> {
        let id = self.next_id();
        let session = SshSession::spawn(
            id,
            host,
            port,
            username,
            password,
            private_key_path,
            passphrase,
            rows,
            cols,
        )?;

        self.sessions
            .lock()
            .insert(id, Arc::new(session) as Arc<dyn TerminalSession>);
        Ok(id)
    }

    /// The session with [id], kept alive while it is used outside the lock.
    fn session(&self, id: u32) -> Option<Arc<dyn TerminalSession>> {
        self.sessions.lock().get(&id).cloned()
    }

    /// # Errors
    ///
    /// Returns an error when the session is unknown or the write fails.
    pub fn write_data(&self, id: u32, data: &[u8]) -> Result<()> {
        let session = self
            .session(id)
            .ok_or_else(|| anyhow!("Session {id} not found"))?;
        session.write_data(data)
    }

    /// # Errors
    ///
    /// Returns an error when the session is unknown.
    pub fn read_data(&self, id: u32) -> Result<Vec<u8>> {
        let session = self
            .session(id)
            .ok_or_else(|| anyhow!("Session {id} not found"))?;
        Ok(session.read_available())
    }

    /// # Errors
    ///
    /// Returns an error when the session is unknown or the resize fails.
    pub fn resize(&self, id: u32, rows: u16, cols: u16) -> Result<()> {
        let session = self
            .session(id)
            .ok_or_else(|| anyhow!("Session {id} not found"))?;
        session.resize(rows, cols)
    }

    /// # Errors
    ///
    /// Returns an error when the session cannot be killed.
    pub fn kill(&self, id: u32) -> Result<()> {
        // The registry lock is released before the session is killed and
        // dropped: the teardown waits for the child process and must not
        // block the other terminal calls.
        let session = self.sessions.lock().remove(&id);
        if let Some(session) = session {
            session.kill()?;
        }
        Ok(())
    }

    /// Kills every session and returns how many were released.
    pub fn kill_all(&self) -> usize {
        let sessions: Vec<Arc<dyn TerminalSession>> = {
            let mut map = self.sessions.lock();
            map.drain().map(|(_, session)| session).collect()
        };
        for session in &sessions {
            let _ = session.kill();
        }
        sessions.len()
    }

    pub fn is_alive(&self, id: u32) -> bool {
        let Some(session) = self.session(id) else {
            return false;
        };
        let alive = session.is_alive();
        if !alive {
            // The process is gone and the caller has just read the last
            // output of this session: the entry and its PTY are released.
            self.sessions.lock().remove(&id);
        }
        alive
    }

    /// Whether the session [id] still runs without releasing a dead entry.
    ///
    /// Unlike [`Self::is_alive`] this never removes the session: the unread
    /// output of a shell that just exited stays available until the stream
    /// consumes it.
    #[must_use]
    pub fn peek_alive(&self, id: u32) -> bool {
        self.session(id).is_some_and(|session| session.is_alive())
    }

    /// The metadata of the session [id], `None` when it is unknown.
    #[must_use]
    pub fn get_info(&self, id: u32) -> Option<TerminalSessionInfo> {
        let session = self.session(id)?;
        Some(session_info(&*session))
    }

    /// The metadata of the sessions whose shell still runs.
    ///
    /// Exited sessions are hidden but not removed: the output still queued
    /// for a stream stays available.
    #[must_use]
    pub fn list_sessions(&self) -> Vec<TerminalSessionInfo> {
        let sessions: Vec<Arc<dyn TerminalSession>> =
            self.sessions.lock().values().cloned().collect();
        let mut infos: Vec<TerminalSessionInfo> = sessions
            .iter()
            .filter(|session| session.is_alive())
            .map(|session| session_info(&**session))
            .collect();
        infos.sort_by_key(|info| info.id);
        infos
    }

    /// Whether a session is still registered, including one whose shell exited
    /// but whose death has not been observed yet.
    #[cfg(test)]
    pub(crate) fn is_registered(&self, id: u32) -> bool {
        self.sessions.lock().contains_key(&id)
    }

    /// The ids of the sessions whose shell still runs.
    #[cfg(test)]
    pub(crate) fn live_session_ids(&self) -> Vec<u32> {
        self.sessions
            .lock()
            .values()
            .filter(|session| session.is_alive())
            .map(|session| session.id())
            .collect()
    }

    /// Streams the output of the session [id] until the shell exits.
    ///
    /// The last queued output is delivered before the final
    /// [`TerminalEvent::Exited`] (or [`TerminalEvent::Error`]), so no tail of
    /// the shell is lost. The events are handed to `emit`: a `false` return
    /// means that the consumer is gone and ends the stream.
    ///
    /// # Errors
    ///
    /// Never fails for a missing session: the error is delivered through the
    /// stream, which is already returned to the caller.
    pub async fn stream_session_to(
        &self,
        id: u32,
        mut emit: impl FnMut(TerminalEvent) -> bool,
    ) -> Result<()> {
        let Some(session) = self.session(id) else {
            let _ = emit(TerminalEvent::Error(format!("Session {id} not found")));
            return Ok(());
        };

        // No polling of the output: the next chunk wakes this task, so no
        // thread of the pool is held while the shell is quiet. The liveness
        // timer only covers a shell that exited while a background job keeps
        // its PTY open.
        loop {
            tokio::select! {
                output = session.recv_output() => match output {
                    Some(data) => {
                        if !emit(TerminalEvent::Output(data)) {
                            break;
                        }
                    }
                    None => break,
                },
                () = tokio::time::sleep(LIVENESS_POLL) => {
                    if !session.is_alive() {
                        break;
                    }
                }
            }
        }

        // The shell exited (or the stream was cancelled): the reader may have
        // queued the last output right before it stopped.
        loop {
            let tail = session.read_available();
            if tail.is_empty() {
                break;
            }
            if !emit(TerminalEvent::Output(tail)) {
                self.sessions.lock().remove(&id);
                return Ok(());
            }
        }
        if let Some(error) = session.error() {
            let _ = emit(TerminalEvent::Error(error));
        } else {
            let code = session.exit_code().unwrap_or(-1);
            let _ = emit(TerminalEvent::Exited(code));
        }

        // The stream is the last reader of the session: releasing the entry
        // lets the PTY (and an exited shell) go.
        self.sessions.lock().remove(&id);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use std::{
        thread,
        time::{Duration, Instant},
    };

    use super::*;

    /// Waits until no live session is listed any more.
    fn wait_until_exited(manager: &TerminalManager) {
        let deadline = Instant::now() + Duration::from_secs(10);
        while Instant::now() < deadline {
            if manager.live_session_ids().is_empty() {
                return;
            }
            thread::sleep(Duration::from_millis(20));
        }
        panic!("the shell did not exit in time");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_listing_keeps_the_unread_output_of_an_exited_shell() {
        let manager = TerminalManager::new();
        // The shell prints and exits immediately.
        let id = manager
            .spawn_session(
                "/",
                Some("echo last-words".to_string()),
                HashMap::new(),
                24,
                80,
            )
            .expect("the session starts");

        // The listing hides the exited session but must not drop it: its
        // output is still queued in the channel.
        wait_until_exited(&manager);

        let deadline = Instant::now() + Duration::from_secs(10);
        let mut output = String::new();
        while Instant::now() < deadline && !output.contains("last-words") {
            let chunk = manager
                .read_data(id)
                .expect("the exited session is still registered");
            output.push_str(&String::from_utf8_lossy(&chunk));
            thread::sleep(Duration::from_millis(20));
        }
        assert!(
            output.contains("last-words"),
            "the tail was lost: {output:?}"
        );

        // The observed death releases the session.
        assert!(!manager.is_alive(id));
        assert!(manager.read_data(id).is_err(), "the session is released");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_the_stream_primitives_keep_the_tail_and_the_exit_code() {
        let manager = TerminalManager::new();
        let id = manager
            .spawn_session(
                "/",
                Some("printf tail-marker; exit 3".to_string()),
                HashMap::new(),
                24,
                80,
            )
            .expect("the session starts");
        let session = manager.session(id).expect("the session is registered");

        // What the stream loop does: read until the output closes (the
        // reader is done then, so the tail cannot be missed), then take the
        // exit code.
        let mut output = Vec::new();
        loop {
            match tokio::time::timeout(Duration::from_secs(10), session.recv_output()).await {
                Ok(Some(chunk)) => output.extend(chunk),
                Ok(None) => break,
                Err(error) => panic!("the output did not close in time: {error}"),
            }
        }
        output.extend(session.read_available());

        assert!(
            String::from_utf8_lossy(&output).contains("tail-marker"),
            "the output of the shell is read: {:?}",
            String::from_utf8_lossy(&output)
        );
        let deadline = Instant::now() + Duration::from_secs(5);
        while session.exit_code().is_none() && Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        assert_eq!(session.exit_code(), Some(3));
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_the_stream_reports_the_output_the_tail_and_the_exit_code() {
        let manager = TerminalManager::new();
        let id = manager
            .spawn_session(
                "/",
                Some("printf tail-marker; exit 3".to_string()),
                HashMap::new(),
                24,
                80,
            )
            .expect("the session starts");

        let mut events = Vec::new();
        manager
            .stream_session_to(id, |event| {
                events.push(event);
                true
            })
            .await
            .expect("the stream ends cleanly");

        let output: Vec<u8> = events
            .iter()
            .filter_map(|event| match event {
                TerminalEvent::Output(data) => Some(data.clone()),
                _ => None,
            })
            .flatten()
            .collect();
        assert!(
            String::from_utf8_lossy(&output).contains("tail-marker"),
            "the tail is streamed: {events:?}"
        );
        assert!(
            events.contains(&TerminalEvent::Exited(3)),
            "the exit code is reported: {events:?}"
        );
        assert!(manager.session(id).is_none(), "the session is released");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_a_cancelled_stream_releases_the_session() {
        let manager = TerminalManager::new();
        let id = manager
            .spawn_session(
                "/",
                Some("echo first; sleep 30".to_string()),
                HashMap::new(),
                24,
                80,
            )
            .expect("the session starts");

        // The consumer refuses the first event: the stream must end and
        // release the session instead of leaking it.
        tokio::time::timeout(
            Duration::from_secs(10),
            manager.stream_session_to(id, |_| false),
        )
        .await
        .expect("the cancelled stream ends promptly")
        .expect("the cancellation is not an error");

        assert!(manager.session(id).is_none(), "the session is released");
    }

    #[tokio::test]
    async fn test_a_missing_session_is_reported_through_the_stream() {
        let manager = TerminalManager::new();
        let mut events = Vec::new();

        manager
            .stream_session_to(999, |event| {
                events.push(event);
                true
            })
            .await
            .expect("a missing session is not an error");

        assert_eq!(
            events,
            vec![TerminalEvent::Error("Session 999 not found".to_string())]
        );
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_kill_all_releases_every_session() {
        let manager = TerminalManager::new();
        for _ in 0..2 {
            manager
                .spawn_session("/", Some("sleep 30".to_string()), HashMap::new(), 24, 80)
                .expect("the session starts");
        }

        assert_eq!(manager.kill_all(), 2);
        assert!(manager.live_session_ids().is_empty());
    }
}
