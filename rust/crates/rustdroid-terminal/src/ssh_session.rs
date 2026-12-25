//! SSH terminal sessions.
//!
//! The SSH connection is asynchronous (`russh` on tokio) and it runs as a task
//! on the Tokio runtime of the app: the output is queued like the PTY output,
//! and the writes, resizes and the close are sent to the task through a
//! channel. The rest of the app sees the same [`TerminalSession`] as a local
//! shell.

use std::{
    mem::DropGuard,
    path::{Path, PathBuf},
    sync::{
        Arc,
        atomic::{AtomicBool, Ordering},
    },
    time::Duration,
};

use {
    anyhow::{Context, Result, anyhow},
    parking_lot::Mutex,
    russh::{
        ChannelMsg, Disconnect, client,
        keys::{
            PrivateKeyWithHashAlg,
            known_hosts::{check_known_hosts_path, known_host_keys_path, learn_known_hosts_path},
            load_secret_key,
        },
    },
    tokio::sync::{
        Mutex as AsyncMutex,
        mpsc::{Receiver, UnboundedReceiver, UnboundedSender, channel, unbounded_channel},
    },
    tokio_util::sync::CancellationToken,
};

use super::session::{OutputFuture, TerminalSession};

/// A command sent to the SSH connection task.
enum SshCommand {
    /// Bytes of the user.
    Data(Vec<u8>),
    /// The new size of the terminal.
    Resize(u16, u16),
    /// The tab was closed.
    Close,
}

/// The handler of the SSH client: it validates the host key.
struct ClientHandler {
    host: String,
    port: u16,
    known_hosts: PathBuf,
    /// The reason the host key was refused, shown instead of the generic
    /// connection error.
    failure: Arc<Mutex<Option<String>>>,
}

impl client::Handler for ClientHandler {
    type Error = russh::Error;

    async fn check_server_key(
        &mut self,
        server_public_key: &russh::keys::PublicKeyOrCertificate,
    ) -> Result<bool, Self::Error> {
        let key = server_public_key.public_key();
        let host = self.host.clone();
        let port = self.port;
        let known_hosts = self.known_hosts.clone();
        let failure = Arc::clone(&self.failure);

        // The known-hosts check reads the file: it runs on the blocking pool
        // so that it never blocks a Tokio worker thread.
        let trusted = tokio::task::spawn_blocking(move || {
            match verify_host_key(&host, port, &key, &known_hosts) {
                Ok(()) => true,
                Err(message) => {
                    tracing::error!("{message}");
                    *failure.lock() = Some(message);
                    false
                }
            }
        })
        .await
        .unwrap_or_else(|error| {
            tracing::error!("The host key check task failed: {error}");
            false
        });

        Ok(trusted)
    }
}

/// Checks the host key of `host` against `known_hosts`.
///
/// A matching key is accepted, an unknown host records its key (trust on
/// first use) and everything else is refused: a changed key, a host that is
/// recorded with another key algorithm, an unreadable file or a failed write.
fn verify_host_key(
    host: &str,
    port: u16,
    key: &russh::keys::PublicKey,
    known_hosts: &Path,
) -> Result<(), String> {
    // A file that exists but cannot be opened would look like a first
    // connection to the known-hosts check: fail closed instead.
    match std::fs::File::open(known_hosts) {
        Ok(_) => {}
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(error) => {
            return Err(format!("The host keys of {host} cannot be read: {error}"));
        }
    }

    match check_known_hosts_path(host, port, key, known_hosts) {
        // The host is known and the key matches.
        Ok(true) => Ok(()),
        // The host is unknown - or it is known with another key algorithm,
        // which the check reports the same way. Only a host with no entry at
        // all is allowed to learn its key.
        Ok(false) => match known_host_keys_path(host, port, known_hosts) {
            Ok(recorded) if recorded.is_empty() => {
                learn_known_hosts_path(host, port, key, known_hosts).map_err(|error| {
                    format!("The host key of {host} could not be recorded: {error}")
                })
            }
            Ok(_) => Err(format!(
                "The host key of {host} does not match the recorded one"
            )),
            Err(error) => Err(format!("The host keys of {host} cannot be read: {error}")),
        },
        Err(error) => Err(format!("The host key of {host} is not trusted: {error}")),
    }
}

/// One SSH shell session.
pub struct SshSession {
    pub id: u32,
    label: String,
    command: String,
    output: AsyncMutex<Receiver<Vec<u8>>>,
    commands: UnboundedSender<SshCommand>,
    alive: Arc<AtomicBool>,
    exit_code: Arc<Mutex<Option<i32>>>,
    error: Arc<Mutex<Option<String>>>,
    stop: CancellationToken,
    task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

impl SshSession {
    /// Connects to [host] and opens an interactive shell.
    ///
    /// The authentication is a password or a private key (with an optional
    /// passphrase). The connection runs as a task on the current Tokio
    /// runtime; this call returns as soon as it is started, the failure is
    /// reported through the stream of the session. It must be called from
    /// within a Tokio runtime context (it panics outside one, like
    /// `tokio::spawn`).
    ///
    /// # Errors
    ///
    /// Returns an error when no credentials are given.
    #[allow(clippy::too_many_arguments)]
    pub fn spawn(
        id: u32,
        host: &str,
        port: u16,
        username: &str,
        password: Option<String>,
        private_key_path: Option<String>,
        passphrase: Option<String>,
        rows: u16,
        cols: u16,
    ) -> Result<Self> {
        if password.is_none() && private_key_path.is_none() {
            return Err(anyhow!(
                "The SSH connection needs a password or a private key"
            ));
        }

        // The output channel is bounded: noisy remote output never grows the
        // memory of the app without bound.
        let (output_tx, output_rx) = channel::<Vec<u8>>(256);
        let (command_tx, command_rx) = unbounded_channel::<SshCommand>();
        let alive = Arc::new(AtomicBool::new(true));
        let exit_code = Arc::new(Mutex::new(None));
        let error = Arc::new(Mutex::new(None));
        let stop = CancellationToken::new();

        let task_alive = Arc::clone(&alive);
        let task_alive_flag = Arc::clone(&alive);
        let task_exit = Arc::clone(&exit_code);
        let task_error = Arc::clone(&error);
        let task_stop = stop.clone();
        let task_host = host.to_string();
        let task_user = username.to_string();
        // The sender stays in the task: the stream must not observe the
        // closed output channel before the failure is stored.
        let task_output = output_tx.clone();

        let task = tokio::spawn(async move {
            // The flag is cleared on every exit of the task, also when it is
            // aborted or panics.
            let _alive_guard = DropGuard::new(task_alive, |flag| {
                flag.store(false, Ordering::SeqCst);
            });
            if let Err(error) = run(
                &task_host,
                port,
                &task_user,
                password,
                private_key_path,
                passphrase,
                rows,
                cols,
                output_tx,
                command_rx,
                task_exit,
                task_stop,
            )
            .await
            {
                *task_error.lock() = Some(error.to_string());
            }
            // The flag is cleared before the last sender is dropped: the
            // stream must never observe the closed channel while the session
            // still looks alive.
            task_alive_flag.store(false, Ordering::SeqCst);
            drop(task_output);
        });

        Ok(Self {
            id,
            label: format!("{username}@{host}"),
            command: format!("ssh {username}@{host}"),
            output: AsyncMutex::new(output_rx),
            commands: command_tx,
            alive,
            exit_code,
            error,
            stop,
            task: Mutex::new(Some(task)),
        })
    }

    /// Sends [command] to the connection task.
    fn send(&self, command: SshCommand) -> Result<()> {
        self.commands
            .send(command)
            .map_err(|_| anyhow!("the terminal session has ended"))
    }
}

/// Runs the SSH connection until the shell exits or the tab is closed.
#[allow(
    clippy::too_many_lines,
    reason = "the connection setup and the event loop are one protocol flow"
)]
#[allow(clippy::too_many_arguments)]
async fn run(
    host: &str,
    port: u16,
    username: &str,
    password: Option<String>,
    private_key_path: Option<String>,
    passphrase: Option<String>,
    rows: u16,
    cols: u16,
    output: tokio::sync::mpsc::Sender<Vec<u8>>,
    mut commands: UnboundedReceiver<SshCommand>,
    exit_code: Arc<Mutex<Option<i32>>>,
    stop: CancellationToken,
) -> Result<()> {
    let known_hosts = known_hosts_path()?;
    let host_key_failure: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
    let handler = ClientHandler {
        host: host.to_string(),
        port,
        known_hosts,
        failure: Arc::clone(&host_key_failure),
    };
    let mut config = client::Config::default();
    config.inactivity_timeout = Some(Duration::from_secs(600));
    config.keepalive_interval = Some(Duration::from_secs(30));
    let config = Arc::new(config);

    // The whole setup is raced against the cancellation: a connect or a
    // handshake that never answers must not outlive the closed tab.
    let setup = async {
        let mut session = client::connect(config, (host, port), handler)
            .await
            .map_err(|error| match host_key_failure.lock().take() {
                Some(message) => anyhow!("{message}"),
                None => anyhow!("Could not connect to {host}:{port}: {error}"),
            })?;

        let authenticated = if let Some(password) = password {
            session
                .authenticate_password(username, password)
                .await
                .context("The SSH password authentication failed")?
                .success()
        } else if let Some(key_path) = private_key_path {
            // Reading and decrypting the key is CPU and disk work: it runs on
            // the blocking pool.
            let key = tokio::task::spawn_blocking(move || {
                load_secret_key(Path::new(&key_path), passphrase.as_deref())
                    .with_context(|| format!("Could not read the SSH key {key_path}"))
            })
            .await
            .context("The SSH key loading task failed")??;
            let hash = session
                .best_supported_rsa_hash()
                .await
                .context("Could not negotiate the SSH key hash")?
                .flatten();
            session
                .authenticate_publickey(username, PrivateKeyWithHashAlg::new(Arc::new(key), hash))
                .await
                .context("The SSH key authentication failed")?
                .success()
        } else {
            return Err(anyhow!(
                "The SSH connection needs a password or a private key"
            ));
        };

        if !authenticated {
            return Err(anyhow!("The SSH authentication was rejected"));
        }

        let channel = session
            .channel_open_session()
            .await
            .context("Could not open an SSH session channel")?;
        channel
            .request_pty(
                false,
                "xterm-256color",
                u32::from(cols),
                u32::from(rows),
                0,
                0,
                &[],
            )
            .await
            .context("Could not request the remote PTY")?;
        channel
            .request_shell(true)
            .await
            .context("Could not start the remote shell")?;

        Ok::<_, anyhow::Error>((session, channel))
    };

    let (session, mut channel) = tokio::select! {
        biased;
        () = stop.cancelled() => return Ok(()),
        result = setup => result?,
    };

    loop {
        tokio::select! {
            biased;
            () = stop.cancelled() => {
                // The tab was closed: give the remote shell a moment to see
                // the end of the stream, but never stall the close.
                let _ = tokio::time::timeout(Duration::from_secs(1), async {
                    let _ = channel.eof().await;
                    let _ = channel.close().await;
                })
                .await;
                break;
            }
            command = commands.recv() => match command {
                Some(SshCommand::Data(data)) => {
                    // The write is raced against the close: a server that
                    // stops granting window space cannot pin the session.
                    tokio::select! {
                        biased;
                        () = stop.cancelled() => break,
                        result = channel.data_bytes(data) => {
                            result.context("Could not write to the SSH channel")?;
                        }
                    }
                }
                Some(SshCommand::Resize(rows, cols)) => {
                    tokio::select! {
                        biased;
                        () = stop.cancelled() => break,
                        _ = channel.window_change(u32::from(cols), u32::from(rows), 0, 0) => {}
                    }
                }
                Some(SshCommand::Close) | None => {
                    // The remote is given a moment to close, but the tab
                    // close never stalls on it.
                    let _ = tokio::time::timeout(Duration::from_secs(1), async {
                        let _ = channel.eof().await;
                        let _ = channel.close().await;
                    })
                    .await;
                    break;
                }
            },
            message = channel.wait() => match message {
                Some(ChannelMsg::Data { data } | ChannelMsg::ExtendedData { data, .. }) => {
                    // A full bounded channel never stalls the close of the
                    // session: the cancellation is selected alongside.
                    tokio::select! {
                        biased;
                        () = stop.cancelled() => break,
                        sent = output.send(data.to_vec()) => {
                            if sent.is_err() {
                                break;
                            }
                        }
                    }
                }
                Some(ChannelMsg::ExitStatus { exit_status }) => {
                    *exit_code.lock() =
                        Some(i32::try_from(exit_status).unwrap_or(i32::MAX));
                }
                Some(ChannelMsg::Eof | ChannelMsg::Close) | None => break,
                _ => {}
            },
        }
    }

    // The disconnect is best effort: the connection is already unusable when
    // the loop ended, and the tab close must not wait for a dead peer.
    let _ = tokio::time::timeout(Duration::from_secs(1), async {
        let _ = session
            .disconnect(Disconnect::ByApplication, "", "en")
            .await;
    })
    .await;
    Ok(())
}

/// The file the host keys are recorded in.
///
/// It lives in the private storage of the app: Android usually has no user
/// home with an `.ssh` directory. The call fails when the runtime paths are
/// not installed instead of falling back to a world-writable temporary file.
fn known_hosts_path() -> Result<PathBuf> {
    let paths = rustdroid_runtime::paths::paths()
        .ok_or_else(|| anyhow!("The runtime paths are not initialized"))?;
    Ok(Path::new(&paths.support_dir)
        .join("ssh")
        .join("known_hosts"))
}

impl TerminalSession for SshSession {
    fn id(&self) -> u32 {
        self.id
    }

    fn label(&self) -> &str {
        &self.label
    }

    #[allow(
        clippy::unnecessary_literal_bound,
        reason = "the trait returns &str borrowed from self"
    )]
    fn cwd(&self) -> &str {
        ""
    }

    fn command(&self) -> &str {
        &self.command
    }

    fn write_data(&self, data: &[u8]) -> Result<()> {
        self.send(SshCommand::Data(data.to_vec()))
    }

    fn read_available(&self) -> Vec<u8> {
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

    fn recv_output(&self) -> OutputFuture<'_> {
        Box::pin(async move { self.output.lock().await.recv().await })
    }

    fn resize(&self, rows: u16, cols: u16) -> Result<()> {
        self.send(SshCommand::Resize(rows, cols))
    }

    fn kill(&self) -> Result<()> {
        let _ = self.send(SshCommand::Close);
        self.stop.cancel();
        Ok(())
    }

    fn is_alive(&self) -> bool {
        self.alive.load(Ordering::SeqCst)
    }

    fn exit_code(&self) -> Option<i32> {
        *self.exit_code.lock()
    }

    fn error(&self) -> Option<String> {
        self.error.lock().clone()
    }
}

impl Drop for SshSession {
    fn drop(&mut self) {
        // The task is aborted if it is still running: the alive flag is
        // cleared by the guard of the task, and directly here for a task that
        // was aborted before it ever ran.
        self.stop.cancel();
        if let Some(task) = self.task.lock().take() {
            task.abort();
        }
        self.alive.store(false, Ordering::SeqCst);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_a_connection_without_credentials_is_refused() {
        let result = SshSession::spawn(1, "localhost", 22, "user", None, None, None, 24, 80);

        assert!(result.is_err());
    }

    #[test]
    fn test_writes_and_resizes_fail_after_the_session_ended() {
        let (commands, command_rx) = unbounded_channel();
        drop(command_rx);
        let (_output, output_rx) = channel(1);
        let session = SshSession {
            id: 1,
            label: "user@host".to_string(),
            command: "ssh user@host".to_string(),
            output: AsyncMutex::new(output_rx),
            commands,
            alive: Arc::new(AtomicBool::new(false)),
            exit_code: Arc::new(Mutex::new(None)),
            error: Arc::new(Mutex::new(None)),
            stop: CancellationToken::new(),
            task: Mutex::new(None),
        };

        assert!(session.write_data(b"x").is_err());
        assert!(session.resize(24, 80).is_err());
        // Kill stays best-effort, but still cancels the task token.
        session.kill().expect("kill is idempotent");
        assert!(session.stop.is_cancelled());
    }

    #[test]
    fn test_the_known_hosts_file_lives_in_the_app_storage() {
        rustdroid_runtime::test_support::ensure_paths();
        let path = known_hosts_path().expect("the runtime paths are installed");
        assert!(path.ends_with("known_hosts"));
    }

    /// A public key from its OpenSSH text.
    fn public_key(openssh: &str) -> russh::keys::PublicKey {
        russh::keys::PublicKey::from_openssh(openssh).expect("a valid public key")
    }

    /// An Ed25519 host key.
    const ED25519_KEY: &str =
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOyjPP62tcZ/KH4Ojg8FQvGyEt6WrcbybQFVcHG5MDVz";

    /// An RSA host key.
    const RSA_KEY: &str = "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCk3e2C07Q7bXzb31ZPLEFVggkmd4nvTusIMgLsjxKQZ/GIzzI68IAFNBdyg9gRvSvJVC05IDnXkHCWOyWRehvs+sAlP25ZxTKVAOWIJ/Xw0u1TaSRJfpFSNJndfP6b24qG97dtBIdSktBpox8JlSmBtQOTw2ER6NT9Ihjzpj+26bu/G3nlukCBtrNYTtoBvauh7jPl7L7z2BXp1tyJv9HZImuFbTk0Dw/04oHrKyF6Z5Ia/i4QJjVHbSU5o5+O3+wQI1jKPFQKZKsRo0Mnp/HixjIb4P5USpyRDe8mB2M/cwz0zXn9TBhpHDILN8eAI3asr/QS2Nr/+8lX755JrXnP";

    #[test]
    fn test_an_unknown_host_learns_its_key() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let known_hosts = dir.path().join("known_hosts");
        let key = public_key(ED25519_KEY);

        verify_host_key("example.com", 22, &key, &known_hosts).expect("the first key is learned");

        // The second connection matches the recorded key.
        verify_host_key("example.com", 22, &key, &known_hosts).expect("the recorded key matches");
    }

    #[test]
    fn test_a_host_key_with_another_algorithm_is_refused() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let known_hosts = dir.path().join("known_hosts");
        verify_host_key("example.com", 22, &public_key(ED25519_KEY), &known_hosts)
            .expect("the first key is learned");

        // A host that presents another key algorithm is not a new host: the
        // key must neither be accepted nor learned.
        let error = verify_host_key("example.com", 22, &public_key(RSA_KEY), &known_hosts)
            .expect_err("the changed algorithm is refused");
        assert!(error.contains("does not match"), "{error}");
        assert!(
            verify_host_key("example.com", 22, &public_key(RSA_KEY), &known_hosts).is_err(),
            "the refused key stays refused"
        );
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_a_refused_connection_reports_its_error_through_the_output() {
        let session = SshSession::spawn(
            1,
            "127.0.0.1",
            1,
            "user",
            Some("password".to_string()),
            None,
            None,
            24,
            80,
        )
        .expect("the session starts");

        // The output closes after the failed connection; the error must
        // already be visible then (the sender is kept until it is stored).
        let closed = tokio::time::timeout(Duration::from_secs(10), session.recv_output())
            .await
            .expect("the connection fails in time");
        assert!(closed.is_none(), "a failed connection has no output");
        assert!(session.error().is_some(), "the failure is reported");
        assert!(!session.is_alive(), "the failed session is not alive");
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_drop_stops_the_connection_task() {
        // The TEST-NET address is not routed: the connection stays pending
        // until it is cancelled, so the drop is what ends it.
        let session = SshSession::spawn(
            1,
            "192.0.2.1",
            22,
            "user",
            Some("password".to_string()),
            None,
            None,
            24,
            80,
        )
        .expect("the session starts");
        let alive = Arc::clone(&session.alive);

        drop(session);

        let deadline = tokio::time::Instant::now() + Duration::from_secs(5);
        while alive.load(Ordering::SeqCst) && tokio::time::Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        assert!(
            !alive.load(Ordering::SeqCst),
            "the task of the dropped session still runs"
        );
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn test_kill_cancels_a_pending_connection() {
        let session = SshSession::spawn(
            1,
            "192.0.2.1",
            22,
            "user",
            Some("password".to_string()),
            None,
            None,
            24,
            80,
        )
        .expect("the session starts");

        session.kill().expect("the kill is accepted");

        let closed = tokio::time::timeout(Duration::from_secs(10), session.recv_output())
            .await
            .expect("the killed session ends promptly");
        assert!(closed.is_none());
    }
}
