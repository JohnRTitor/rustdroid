use {
    anyhow::{Result, anyhow},
    bytes::BytesMut,
    lsp_types::{
        ClientCapabilities, CodeActionClientCapabilities, CodeActionKind,
        CodeActionKindLiteralSupport, CodeActionLiteralSupport, CompletionClientCapabilities,
        CompletionItemCapability, CompletionItemKind, CompletionParams, CompletionResponse,
        CompletionTextEdit, DiagnosticClientCapabilities, DiagnosticSeverity,
        DidChangeTextDocumentParams, DidCloseTextDocumentParams, DidOpenTextDocumentParams,
        DidSaveTextDocumentParams, DocumentFormattingClientCapabilities, DocumentFormattingParams,
        DocumentSymbolClientCapabilities, Documentation, FormattingOptions,
        HoverClientCapabilities, InitializeParams, InitializedParams, InlayHintClientCapabilities,
        MarkupKind, NumberOrString, Position, PublishDiagnosticsClientCapabilities,
        PublishDiagnosticsParams, SignatureHelpClientCapabilities, SignatureInformationSettings,
        TextDocumentClientCapabilities, TextDocumentIdentifier, TextDocumentItem,
        TextDocumentPositionParams, TextEdit, Uri, VersionedTextDocumentIdentifier,
        WorkspaceClientCapabilities, WorkspaceFolder, request::Request as _,
    },
    parking_lot::Mutex,
    serde_json::{Value, json},
    std::{
        collections::{HashMap, VecDeque},
        future::Future,
        mem::DropGuard,
        path::Path,
        process::Stdio,
        sync::{
            Arc,
            atomic::{AtomicBool, AtomicU64, Ordering},
        },
        time::Duration,
    },
    tokio::{
        io::{AsyncBufReadExt, AsyncReadExt, AsyncWrite, AsyncWriteExt, BufReader},
        process::{Child, Command},
        sync::{Mutex as AsyncMutex, oneshot},
    },
    tokio_util::codec::Decoder,
};

use {
    super::{
        diagnostics::DiagnosticsHub,
        models::{
            LspCodeAction, LspCompletionItem, LspCompletionKind, LspDiagnostic,
            LspDiagnosticSeverity, LspDocumentHighlight, LspDocumentSymbol, LspFileEdit,
            LspHoverInfo, LspInlayHint, LspLocation, LspSemanticTokenData, LspSemanticTokensResult,
            LspServerStatus, LspSignatureHelp, LspTextEdit,
        },
        transport::{LspMessageCodec, encode_lsp_message},
    },
    rustdroid_runtime::{
        env::{default_ld_library_path_env, default_path_env},
        paths,
        settings::{
            RustAnalyzerSettings, RustCargoSettings, load as load_settings, parse_env_entries,
            split_shell_args,
        },
        text::{TextPosition, TextRange},
    },
};

/// Async callback run before spawning `rust-analyzer`.
pub type PrepareWorkspaceHook =
    fn(std::path::PathBuf) -> std::pin::Pin<Box<dyn Future<Output = ()> + Send>>;

/// Optional host callbacks used while launching `rust-analyzer`.
///
/// Keeping these as injected hooks keeps `rustdroid-lsp-client` independent of
/// Android build-runner logic in `rustdroid_core`.
#[derive(Default, Clone)]
pub struct LspLaunchHooks {
    /// Returns the CA bundle path to expose via `CARGO_HTTP_CAINFO`.
    pub detect_ca_bundle: Option<fn() -> Option<String>>,
    /// Prepares `project_root` before spawning `rust-analyzer` (for example,
    /// ensuring `.cargo/config.toml` exists on Android).
    pub prepare_workspace: Option<PrepareWorkspaceHook>,
}

/// The time the language server has to answer the initialize request.
const INITIALIZE_TIMEOUT: Duration = Duration::from_secs(30);

/// The time the language server has to answer the shutdown request.
const SHUTDOWN_TIMEOUT: Duration = Duration::from_secs(1);

/// The time a message has to be accepted by the language server.
///
/// The wait for the writer lock is part of it: a server that stopped reading
/// its stdin fails the queued messages instead of growing the queue forever.
const WRITE_TIMEOUT: Duration = Duration::from_secs(10);

/// The time the language server has to answer a completion request.
const COMPLETION_TIMEOUT: Duration = Duration::from_secs(8);

/// The time the language server has to answer a formatting request.
const FORMATTING_TIMEOUT: Duration = Duration::from_secs(15);

/// Default timeout for interactive LSP requests (hover, definition, etc.).
const REQUEST_TIMEOUT: Duration = Duration::from_secs(10);

/// Timeout for pull diagnostics requests (`textDocument/diagnostic`).
const DIAGNOSTIC_PULL_TIMEOUT: Duration = Duration::from_secs(15);

/// Maximum number of stderr lines retained for crash diagnostics.
const MAX_STDERR_LINES: usize = 20;

#[derive(Debug, Clone)]
struct OpenDocument {
    text: String,
    version: i32,
}

#[derive(Debug, Clone, Default)]
struct SemanticTokensLegend {
    token_types: Vec<String>,
    token_modifiers: Vec<String>,
}

/// JSON-RPC error returned by the language server.
#[derive(Debug, Clone)]
struct RpcError {
    code: Option<i64>,
    message: String,
}

impl std::fmt::Display for RpcError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for RpcError {}

type PendingSender = oneshot::Sender<std::result::Result<Value, RpcError>>;
type PendingRequests = Arc<Mutex<HashMap<u64, PendingSender>>>;

/// Removes an unanswered request from `pending` when dropped and optionally
/// sends a best-effort `$/cancelRequest` notification to the language server.
struct PendingRequestGuard {
    id: u64,
    pending: PendingRequests,
    writer: Arc<AsyncMutex<Option<Box<dyn AsyncWrite + Send + Unpin>>>>,
    cancel_on_drop: bool,
    completed: bool,
}

impl PendingRequestGuard {
    fn disarm(&mut self) {
        self.cancel_on_drop = false;
    }

    fn complete(mut self) {
        self.completed = true;
    }
}

impl Drop for PendingRequestGuard {
    fn drop(&mut self) {
        if self.completed {
            return;
        }
        // Only send `$/cancelRequest` if we removed the entry ourselves: if a
        // response already arrived or the registry was cleared on stop, no
        // cancellation notification should be sent.
        let removed = self.pending.lock().remove(&self.id).is_some();
        if removed && self.cancel_on_drop {
            spawn_cancel_request(&self.writer, self.id);
        }
    }
}

pub struct LspClient {
    pub project_root: String,
    hooks: LspLaunchHooks,
    status: Arc<Mutex<LspServerStatus>>,
    stopping: Arc<AtomicBool>,
    live_diagnostics_pull: Arc<AtomicBool>,
    config_json: Arc<Mutex<Value>>,
    semantic_legend: Arc<Mutex<SemanticTokensLegend>>,
    diag_pull_seq: Arc<Mutex<HashMap<String, u64>>>,
    diag_result_ids: Arc<Mutex<HashMap<String, String>>>,
    last_stderr: Arc<Mutex<VecDeque<String>>>,
    writer: Arc<AsyncMutex<Option<Box<dyn AsyncWrite + Send + Unpin>>>>,
    child: Arc<AsyncMutex<Option<Child>>>,
    request_id: Arc<AtomicU64>,
    diagnostics: Arc<DiagnosticsHub>,
    open_documents: Arc<Mutex<HashMap<String, OpenDocument>>>,
    pending_requests: PendingRequests,
    reader_task: Mutex<Option<tokio::task::JoinHandle<()>>>,
    stderr_task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

impl LspClient {
    #[must_use]
    pub fn new(project_root: String) -> Self {
        Self::with_hooks(project_root, LspLaunchHooks::default())
    }

    #[must_use]
    pub fn with_hooks(project_root: String, hooks: LspLaunchHooks) -> Self {
        let ide_settings = load_settings().unwrap_or_default();
        let initial_config =
            build_rust_analyzer_config(&ide_settings.rust_analyzer, &ide_settings.rust_cargo);
        Self {
            project_root,
            hooks,
            status: Arc::new(Mutex::new(LspServerStatus::Stopped)),
            stopping: Arc::new(AtomicBool::new(false)),
            live_diagnostics_pull: Arc::new(AtomicBool::new(
                ide_settings.rust_analyzer.live_diagnostics_pull,
            )),
            config_json: Arc::new(Mutex::new(initial_config)),
            semantic_legend: Arc::new(Mutex::new(SemanticTokensLegend::default())),
            diag_pull_seq: Arc::new(Mutex::new(HashMap::new())),
            diag_result_ids: Arc::new(Mutex::new(HashMap::new())),
            last_stderr: Arc::new(Mutex::new(VecDeque::new())),
            writer: Arc::new(AsyncMutex::new(None)),
            child: Arc::new(AsyncMutex::new(None)),
            request_id: Arc::new(AtomicU64::new(1)),
            diagnostics: Arc::new(DiagnosticsHub::new()),
            open_documents: Arc::new(Mutex::new(HashMap::new())),
            pending_requests: Arc::new(Mutex::new(HashMap::new())),
            reader_task: Mutex::new(None),
            stderr_task: Mutex::new(None),
        }
    }

    pub fn status(&self) -> LspServerStatus {
        self.status.lock().clone()
    }

    /// Marks the client as `Starting` before it is published to the registry.
    pub fn mark_starting(&self) {
        self.stopping.store(false, Ordering::SeqCst);
        self.set_status(LspServerStatus::Starting);
    }

    /// Formats the most recent stderr output from `rust-analyzer`, if any.
    fn stderr_summary(&self) -> String {
        let lines = self.last_stderr.lock();
        if lines.is_empty() {
            return String::new();
        }
        let tail: Vec<&str> = lines
            .iter()
            .rev()
            .take(6)
            .rev()
            .map(String::as_str)
            .collect();
        format!(" (stderr: {})", tail.join(" | "))
    }

    /// Starts the language server of the client.
    ///
    /// A server that already runs for this client is stopped first: the new
    /// one must not orphan its process.
    ///
    /// # Errors
    ///
    /// Returns an error when rust-analyzer cannot be found, started or
    /// initialised. A failed start is reported as
    /// [`LspServerStatus::Crashed`] (unless the client was stopped
    /// concurrently) and leaves no server process behind.
    pub async fn start(&self) -> Result<()> {
        let _ = self.stop().await;

        let result = self.start_server().await;
        if result.is_err() {
            // Every failure releases the server: the server of a half-started
            // client must not stay behind. The crash status is recorded before
            // the release, because the reader guard of the release keeps it
            // (a deliberate stop already reported Stopped and keeps it).
            {
                let mut status = self.status.lock();
                if *status == LspServerStatus::Starting {
                    *status = LspServerStatus::Crashed;
                }
            }
            self.release_server().await;
        }
        result
    }

    /// The body of [`LspClient::start`]: spawns the server and handshakes.
    #[expect(
        clippy::too_many_lines,
        reason = "keeps spawn, stderr capture, reader task guards, and handshake in one lifecycle flow"
    )]
    async fn start_server(&self) -> Result<()> {
        self.stopping.store(false, Ordering::SeqCst);
        self.last_stderr.lock().clear();
        self.set_status(LspServerStatus::Starting);
        self.diagnostics.open();

        // Ensure host workspace preparation (e.g. Android linker config)
        // runs before rust-analyzer invokes `cargo metadata` or `cargo check`.
        let root_path = Path::new(&self.project_root);
        if root_path.is_dir()
            && let Some(prepare) = self.hooks.prepare_workspace
        {
            prepare(root_path.to_path_buf()).await;
        }

        // Without the language server there is no language support: the
        // status must not pretend to be ready.
        let Some(bin) = detect_rust_analyzer_binary() else {
            return Err(anyhow!(
                "rust-analyzer was not found in the toolchain: install it in the toolchain manager"
            ));
        };

        let ca_bundle = self.hooks.detect_ca_bundle.and_then(|f| f());
        let mut proc = rust_analyzer_command(&bin, Some(&self.project_root), ca_bundle.as_deref())
            .kill_on_drop(true)
            .spawn()
            .map_err(|error| anyhow!("Failed to start rust-analyzer {bin}: {error}"))?;
        let Some(stdin) = proc.stdin.take() else {
            let _ = proc.start_kill();
            let _ = proc.wait().await;
            return Err(anyhow!("rust-analyzer was started without a stdin"));
        };
        let Some(stdout) = proc.stdout.take() else {
            let _ = proc.start_kill();
            let _ = proc.wait().await;
            return Err(anyhow!("rust-analyzer was started without a stdout"));
        };
        let stderr = proc.stderr.take();

        *self.writer.lock().await = Some(Box::new(stdin));
        *self.child.lock().await = Some(proc);

        if let Some(stderr) = stderr {
            let stderr_buf = Arc::clone(&self.last_stderr);
            let task = tokio::spawn(async move {
                let mut lines = BufReader::new(stderr).lines();
                while let Ok(Some(line)) = lines.next_line().await {
                    tracing::warn!(target: "rust_analyzer", "{line}");
                    let mut buf = stderr_buf.lock();
                    if buf.len() >= MAX_STDERR_LINES {
                        buf.pop_front();
                    }
                    buf.push_back(line);
                }
            });
            *self.stderr_task.lock() = Some(task);
        }

        let status_clone = Arc::clone(&self.status);
        let status_for_refresh = Arc::clone(&self.status);
        let stopping_clone = Arc::clone(&self.stopping);
        let child_clone = Arc::clone(&self.child);
        let writer_clone = Arc::clone(&self.writer);
        let diagnostics_clone = Arc::clone(&self.diagnostics);
        let docs_clone = Arc::clone(&self.open_documents);
        let pending_clone = Arc::clone(&self.pending_requests);
        let req_id_clone = Arc::clone(&self.request_id);
        let config_clone = Arc::clone(&self.config_json);
        let pull_flag = Arc::clone(&self.live_diagnostics_pull);
        let pull_seq = Arc::clone(&self.diag_pull_seq);
        let result_ids_clone = Arc::clone(&self.diag_result_ids);

        // Background reader task.
        let task = tokio::spawn(async move {
            // The status is restored on every exit of the reader, also when
            // the message handling panics: a dead reader must never look
            // ready. An unexpected exit (without `stop()`) is reported as
            // `Crashed` instead of a silent `Stopped`.
            let _status_guard =
                DropGuard::new((status_clone, stopping_clone), |(status, stopping)| {
                    let mut status = status.lock();
                    if stopping.load(Ordering::SeqCst) {
                        *status = LspServerStatus::Stopped;
                    } else if *status != LspServerStatus::Stopped {
                        *status = LspServerStatus::Crashed;
                    }
                });

            // The child of a reader that ended is killed and reaped: a
            // crashed server must not stay behind as a zombie, and the global
            // registry keeps the client, so its Drop may never run. The guard
            // cannot await, so it drops the handle - `kill_on_drop` kills the
            // process and the Tokio reaper collects it. The guard is declared
            // after the status guard, so it runs first.
            let _child_guard = DropGuard::new(child_clone, |child| {
                if let Ok(mut child) = child.try_lock()
                    && let Some(child) = child.take()
                {
                    drop(child);
                }
            });

            // A reader that ends or panics ends the diagnostics streams: the
            // server cannot publish any more updates.
            let _diagnostics_guard =
                DropGuard::new(Arc::clone(&diagnostics_clone), |hub| hub.close());

            let mut reader = BufReader::new(stdout);
            let mut codec = LspMessageCodec;
            let mut buffer = BytesMut::new();
            let mut buf = [0u8; 8192];

            'reading: loop {
                let read = match reader.read(&mut buf).await {
                    Ok(0) => break,
                    Ok(n) => n,
                    Err(error) => {
                        tracing::warn!("LSP stdout read error: {error}");
                        break;
                    }
                };
                buffer.extend_from_slice(&buf[..read]);

                loop {
                    match codec.decode(&mut buffer) {
                        Ok(Some(raw_msg)) => {
                            let config_snapshot = config_clone.lock().clone();
                            // Isolate per-message panics (mirroring async-lsp's
                            // CatchUnwind) so one unexpected payload never
                            // tears down the language server session.
                            let Ok(outcome) =
                                std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                                    handle_incoming_lsp_message_with_extras(
                                        &raw_msg,
                                        &diagnostics_clone,
                                        &pending_clone,
                                        Some(&config_snapshot),
                                    )
                                }))
                            else {
                                tracing::error!(
                                    "Panic while handling incoming LSP message; continuing"
                                );
                                continue;
                            };
                            if let Some(reply) = outcome.reply {
                                // Send replies to server-initiated requests on a
                                // separate task so the reader never blocks or
                                // deadlocks on a full pipe.
                                let writer = Arc::clone(&writer_clone);
                                tokio::spawn(async move {
                                    let _ = with_write_timeout(async {
                                        let mut guard = writer.lock().await;
                                        write_payload(&mut guard, &reply).await
                                    })
                                    .await;
                                });
                            }
                            if outcome.refresh_diagnostics
                                && pull_flag.load(Ordering::SeqCst)
                                && *status_for_refresh.lock() == LspServerStatus::Ready
                            {
                                let files: Vec<String> = docs_clone
                                    .lock()
                                    .keys()
                                    .filter(|p| is_rust_file(p))
                                    .cloned()
                                    .collect();
                                for file in files {
                                    spawn_diagnostic_pull(
                                        &writer_clone,
                                        &pending_clone,
                                        &req_id_clone,
                                        &diagnostics_clone,
                                        &pull_seq,
                                        &result_ids_clone,
                                        file,
                                    );
                                }
                            }
                        }
                        // The message is not complete yet.
                        Ok(None) => break,
                        // The stream is not LSP framed any more: a broken frame
                        // would fail on every following byte.
                        Err(error) => {
                            tracing::warn!("LSP framing error: {error}");
                            break 'reading;
                        }
                    }
                }
            }
        });
        *self.reader_task.lock() = Some(task);

        // Send initialize request and wait for its response: the protocol
        // requires the initialized notification only after the server
        // answered, and the status is Ready only then.
        self.initialize().await?;

        // Send initialized notification
        let initialized_notif =
            notification_payload::<lsp_types::notification::Initialized>(&InitializedParams {})?;
        self.send_payload(&initialized_notif).await?;

        self.mark_ready();
        Ok(())
    }

    /// The `initialize` exchange of the protocol handshake.
    ///
    /// The request is sent and its answer is waited for: the protocol
    /// requires the `initialized` notification only after the server
    /// answered, and the status is `Ready` only then.
    ///
    /// # Errors
    ///
    /// Returns an error when the request cannot be sent, when the server
    /// refuses to initialize or when it does not answer in time.
    #[expect(
        clippy::too_many_lines,
        reason = "declares the full LSP client capability negotiation in one place"
    )]
    async fn initialize(&self) -> Result<()> {
        let init_id = self.next_id();
        let root_uri = file_uri_typed(&self.project_root)?;
        let workspace_name = Path::new(&self.project_root)
            .file_name()
            .and_then(|name| name.to_str())
            .filter(|name| !name.is_empty())
            .unwrap_or("workspace")
            .to_string();

        // `root_uri` is deprecated in favour of workspace folders, but it is
        // still the field every language server understands. Sending both
        // ensures rust-analyzer always resolves the workspace cleanly.
        let init_options = self.config_json.lock().clone();
        #[allow(deprecated)]
        let params = InitializeParams {
            process_id: Some(std::process::id()),
            root_uri: Some(root_uri.clone()),
            workspace_folders: Some(vec![WorkspaceFolder {
                uri: root_uri,
                name: workspace_name,
            }]),
            initialization_options: Some(init_options),
            capabilities: ClientCapabilities {
                workspace: Some(WorkspaceClientCapabilities {
                    configuration: Some(true),
                    did_change_configuration: Some(
                        lsp_types::DynamicRegistrationClientCapabilities {
                            dynamic_registration: Some(false),
                        },
                    ),
                    ..WorkspaceClientCapabilities::default()
                }),
                text_document: Some(TextDocumentClientCapabilities {
                    publish_diagnostics: Some(PublishDiagnosticsClientCapabilities {
                        related_information: Some(true),
                        ..PublishDiagnosticsClientCapabilities::default()
                    }),
                    diagnostic: Some(DiagnosticClientCapabilities {
                        dynamic_registration: Some(false),
                        related_document_support: Some(false),
                    }),
                    hover: Some(HoverClientCapabilities {
                        dynamic_registration: Some(false),
                        content_format: Some(vec![MarkupKind::Markdown, MarkupKind::PlainText]),
                    }),
                    code_action: Some(CodeActionClientCapabilities {
                        dynamic_registration: Some(false),
                        code_action_literal_support: Some(CodeActionLiteralSupport {
                            code_action_kind: CodeActionKindLiteralSupport {
                                value_set: vec![
                                    CodeActionKind::QUICKFIX.as_str().to_string(),
                                    CodeActionKind::REFACTOR.as_str().to_string(),
                                    CodeActionKind::SOURCE.as_str().to_string(),
                                ],
                            },
                        }),
                        ..CodeActionClientCapabilities::default()
                    }),
                    signature_help: Some(SignatureHelpClientCapabilities {
                        dynamic_registration: Some(false),
                        signature_information: Some(SignatureInformationSettings {
                            documentation_format: Some(vec![
                                MarkupKind::Markdown,
                                MarkupKind::PlainText,
                            ]),
                            parameter_information: None,
                            active_parameter_support: Some(true),
                        }),
                        context_support: Some(true),
                    }),
                    document_symbol: Some(DocumentSymbolClientCapabilities {
                        dynamic_registration: Some(false),
                        hierarchical_document_symbol_support: Some(true),
                        ..DocumentSymbolClientCapabilities::default()
                    }),
                    inlay_hint: Some(InlayHintClientCapabilities {
                        dynamic_registration: Some(false),
                        resolve_support: None,
                    }),
                    completion: Some(CompletionClientCapabilities {
                        completion_item: Some(CompletionItemCapability {
                            snippet_support: Some(false),
                            ..CompletionItemCapability::default()
                        }),
                        ..CompletionClientCapabilities::default()
                    }),
                    formatting: Some(DocumentFormattingClientCapabilities {
                        dynamic_registration: Some(false),
                    }),
                    ..TextDocumentClientCapabilities::default()
                }),
                ..ClientCapabilities::default()
            },
            ..InitializeParams::default()
        };
        let init_req = request_payload::<lsp_types::request::Initialize>(init_id, &params)?;

        let (init_tx, init_rx) = oneshot::channel();
        self.pending_requests.lock().insert(init_id, init_tx);
        // The entry is removed on every path, also when the request cannot be
        // sent or the caller drops this future.
        let mut guard = PendingRequestGuard {
            id: init_id,
            pending: Arc::clone(&self.pending_requests),
            writer: Arc::clone(&self.writer),
            cancel_on_drop: false,
            completed: false,
        };

        if let Err(error) = self.send_payload(&init_req).await {
            guard.disarm();
            return Err(error);
        }

        match tokio::time::timeout(INITIALIZE_TIMEOUT, init_rx).await {
            Ok(Ok(Ok(result))) => {
                guard.complete();
                if let Some(legend) = result
                    .get("capabilities")
                    .and_then(|c| c.get("semanticTokensProvider"))
                    .and_then(|p| p.get("legend"))
                {
                    let token_types = legend["tokenTypes"].as_array().map_or_default(|arr| {
                        arr.iter()
                            .filter_map(|v| v.as_str().map(ToString::to_string))
                            .collect()
                    });
                    let token_modifiers =
                        legend["tokenModifiers"].as_array().map_or_default(|arr| {
                            arr.iter()
                                .filter_map(|v| v.as_str().map(ToString::to_string))
                                .collect()
                        });
                    *self.semantic_legend.lock() = SemanticTokensLegend {
                        token_types,
                        token_modifiers,
                    };
                }
                Ok(())
            }
            Ok(Ok(Err(error))) => {
                guard.complete();
                self.set_status(LspServerStatus::Crashed);
                Err(anyhow!(
                    "rust-analyzer refused to initialize: {error}{}",
                    self.stderr_summary()
                ))
            }
            // A concurrent stop released the registry; an unexpected exit
            // leaves `stopping` false and reports the captured stderr.
            Ok(Err(_recv_error)) => {
                guard.complete();
                if self.stopping.load(Ordering::SeqCst) {
                    Err(anyhow!(
                        "the language server was stopped during initialization"
                    ))
                } else {
                    self.set_status(LspServerStatus::Crashed);
                    Err(anyhow!(
                        "rust-analyzer exited during initialization{}",
                        self.stderr_summary()
                    ))
                }
            }
            Err(_timeout) => {
                self.set_status(LspServerStatus::Crashed);
                Err(anyhow!(
                    "rust-analyzer did not answer the initialize request within {} seconds{}",
                    INITIALIZE_TIMEOUT.as_secs(),
                    self.stderr_summary()
                ))
            }
        }
    }

    /// Stores `value` as the status of the server.
    fn set_status(&self, value: LspServerStatus) {
        *self.status.lock() = value;
    }

    /// Reports the server as ready unless it stopped during the handshake.
    ///
    /// The reader task sets the status to `Stopped` or `Crashed` when the
    /// server dies: a late `Ready` must not overwrite that.
    pub fn mark_ready(&self) {
        let mut status = self.status.lock();
        if *status == LspServerStatus::Starting {
            *status = LspServerStatus::Ready;
        }
    }

    /// Releases the server process and the data that belongs to it.
    ///
    /// The child is killed and reaped, the writer is closed and the
    /// registries of the pending answers and of the diagnostics are replaced
    /// by empty maps (a `clear` would keep the capacity of their buckets).
    async fn release_server(&self) {
        // The child is killed and reaped first: the reader ends on the closed
        // stdout, so it cannot race for the handle.
        if let Some(mut child) = self.child.lock().await.take() {
            let _ = child.kill().await;
            // The process is reaped, so that it does not stay behind as a
            // zombie once it is gone.
            let _ = child.wait().await;
        }
        // The reader is stopped after the process: it holds clones of the
        // registries and of the child handle. It is awaited so that its
        // status guard cannot run later and overwrite a fresh status. The
        // handle is taken out of the lock first: the guard must not live
        // across the await.
        let reader_task = self.reader_task.lock().take();
        if let Some(task) = reader_task {
            task.abort();
            let _ = task.await;
        }
        let stderr_task = self.stderr_task.lock().take();
        if let Some(task) = stderr_task {
            task.abort();
            let _ = task.await;
        }
        *self.writer.lock().await = None;
        // The registries belong to the running server: a pending answer or
        // the diagnostics of a file would otherwise outlive it (the reader
        // task holds clones of them until it exits).
        self.diagnostics.close();
        *self.open_documents.lock() = HashMap::new();
        *self.pending_requests.lock() = HashMap::new();
        *self.diag_pull_seq.lock() = HashMap::new();
        *self.diag_result_ids.lock() = HashMap::new();
    }

    /// Sends a bounded `shutdown` request followed by `exit` when the server
    /// is currently ready, giving `rust-analyzer` a chance to terminate
    /// cleanly before escalating to `kill`.
    async fn graceful_shutdown(&self) {
        if self.status() != LspServerStatus::Ready {
            return;
        }
        let id = self.next_id();
        let (tx, rx) = oneshot::channel();
        let guard = PendingRequestGuard {
            id,
            pending: Arc::clone(&self.pending_requests),
            writer: Arc::clone(&self.writer),
            cancel_on_drop: false,
            completed: false,
        };
        self.pending_requests.lock().insert(id, tx);
        let shutdown_payload = json!({
            "jsonrpc": "2.0",
            "id": id,
            "method": "shutdown",
            "params": Value::Null,
        })
        .to_string();
        if with_write_timeout_for(SHUTDOWN_TIMEOUT, async {
            let mut writer_guard = self.writer.lock().await;
            write_payload(&mut writer_guard, &shutdown_payload).await
        })
        .await
        .is_ok()
        {
            if tokio::time::timeout(SHUTDOWN_TIMEOUT, rx).await.is_ok() {
                guard.complete();
            } else {
                drop(guard);
            }
        } else {
            drop(guard);
        }

        let exit_payload = json!({
            "jsonrpc": "2.0",
            "method": "exit",
            "params": Value::Null,
        })
        .to_string();
        let _ = with_write_timeout_for(SHUTDOWN_TIMEOUT, async {
            let mut writer_guard = self.writer.lock().await;
            write_payload(&mut writer_guard, &exit_payload).await
        })
        .await;
    }

    /// # Errors
    ///
    /// The current implementation always succeeds: the process and the writer are released without reporting their errors. The `Result` keeps the signature uniform with the other client operations.
    pub async fn stop(&self) -> Result<()> {
        self.stopping.store(true, Ordering::SeqCst);
        self.graceful_shutdown().await;
        self.release_server().await;
        *self.status.lock() = LspServerStatus::Stopped;
        Ok(())
    }

    /// # Errors
    ///
    /// Returns an error when the payload cannot be sent to the language server.
    pub async fn did_open(&self, file_path: &str, text: &str) -> Result<()> {
        let key = path_from_uri(&file_uri(file_path));
        with_write_timeout(async {
            let mut writer = self.writer.lock().await;
            let already_open = self.open_documents.lock().get(&key).cloned();
            if let Some(doc) = already_open {
                if doc.text == text {
                    return Ok(());
                }
                let next_version = doc.version.saturating_add(1);
                self.open_documents.lock().insert(
                    key,
                    OpenDocument {
                        text: text.to_string(),
                        version: next_version,
                    },
                );
                let params = DidChangeTextDocumentParams {
                    text_document: VersionedTextDocumentIdentifier {
                        uri: file_uri_typed(file_path)?,
                        version: next_version,
                    },
                    content_changes: vec![lsp_types::TextDocumentContentChangeEvent {
                        range: None,
                        range_length: None,
                        text: text.to_string(),
                    }],
                };
                let payload =
                    notification_payload::<lsp_types::notification::DidChangeTextDocument>(&params)?;
                return write_payload(&mut writer, &payload).await;
            }

            let language_id = lsp_language_id(file_path).to_string();
            let params = DidOpenTextDocumentParams {
                text_document: TextDocumentItem {
                    uri: file_uri_typed(file_path)?,
                    language_id,
                    version: 1,
                    text: text.to_string(),
                },
            };
            self.open_documents.lock().insert(
                key,
                OpenDocument {
                    text: text.to_string(),
                    version: 1,
                },
            );
            let payload =
                notification_payload::<lsp_types::notification::DidOpenTextDocument>(&params)?;
            write_payload(&mut writer, &payload).await
        })
        .await?;

        if is_rust_file(file_path)
            && self.status() == LspServerStatus::Ready
            && self.live_diagnostics_pull.load(Ordering::SeqCst)
        {
            spawn_diagnostic_pull(
                &self.writer,
                &self.pending_requests,
                &self.request_id,
                &self.diagnostics,
                &self.diag_pull_seq,
                &self.diag_result_ids,
                path_from_uri(&file_uri(file_path)),
            );
        }
        Ok(())
    }

    /// # Errors
    ///
    /// Returns an error when the payload cannot be sent to the language server.
    pub async fn did_change(&self, file_path: &str, text: &str) -> Result<()> {
        let key = path_from_uri(&file_uri(file_path));
        let key_for_pull = key.clone();
        with_write_timeout(async {
            // The version is assigned while the writer is locked: concurrent
            // changes are sent in version order, as the protocol requires.
            let mut writer = self.writer.lock().await;
            let next_version = {
                let mut docs = self.open_documents.lock();
                if let Some(doc) = docs.get_mut(&key) {
                    doc.text = text.to_string();
                    doc.version = doc.version.saturating_add(1);
                    Some(doc.version)
                } else {
                    docs.insert(
                        key,
                        OpenDocument {
                            text: text.to_string(),
                            version: 1,
                        },
                    );
                    None
                }
            };
            let payload = if let Some(version) = next_version {
                let params = DidChangeTextDocumentParams {
                    text_document: VersionedTextDocumentIdentifier {
                        uri: file_uri_typed(file_path)?,
                        version,
                    },
                    content_changes: vec![lsp_types::TextDocumentContentChangeEvent {
                        range: None,
                        range_length: None,
                        text: text.to_string(),
                    }],
                };
                notification_payload::<lsp_types::notification::DidChangeTextDocument>(&params)?
            } else {
                // The document was never opened on this server (for example,
                // opened before startup finished): send didOpen first.
                let params = DidOpenTextDocumentParams {
                    text_document: TextDocumentItem {
                        uri: file_uri_typed(file_path)?,
                        language_id: lsp_language_id(file_path).to_string(),
                        version: 1,
                        text: text.to_string(),
                    },
                };
                notification_payload::<lsp_types::notification::DidOpenTextDocument>(&params)?
            };
            write_payload(&mut writer, &payload).await
        })
        .await?;

        if is_rust_file(file_path) && self.status() == LspServerStatus::Ready {
            // Editing invalidates stale disk-based flycheck errors; pull live
            // unsaved-buffer diagnostics immediately via `textDocument/diagnostic`.
            self.diagnostics.clear_pushed(&key_for_pull);
            if self.live_diagnostics_pull.load(Ordering::SeqCst) {
                spawn_diagnostic_pull(
                    &self.writer,
                    &self.pending_requests,
                    &self.request_id,
                    &self.diagnostics,
                    &self.diag_pull_seq,
                    &self.diag_result_ids,
                    key_for_pull,
                );
            }
        }
        Ok(())
    }

    /// # Errors
    ///
    /// Returns an error when the payload cannot be sent to the language server.
    pub async fn did_save(&self, file_path: &str) -> Result<()> {
        let params = DidSaveTextDocumentParams {
            text_document: TextDocumentIdentifier {
                uri: file_uri_typed(file_path)?,
            },
            text: None,
        };
        self.send_payload(&notification_payload::<
            lsp_types::notification::DidSaveTextDocument,
        >(&params)?)
            .await
    }

    /// # Errors
    ///
    /// Returns an error when the payload cannot be sent to the language server.
    pub async fn did_close(&self, file_path: &str) -> Result<()> {
        let key = path_from_uri(&file_uri(file_path));
        let payload = notification_payload::<lsp_types::notification::DidCloseTextDocument>(
            &DidCloseTextDocumentParams {
                text_document: TextDocumentIdentifier {
                    uri: file_uri_typed(file_path)?,
                },
            },
        )?;
        let result = with_write_timeout(async {
            // Hold the writer lock across open_documents removal and wire write
            // so a concurrent did_change cannot observe the document as open
            // and emit didChange after didClose.
            let mut writer = self.writer.lock().await;
            self.open_documents.lock().remove(&key);
            self.diag_result_ids.lock().remove(&key);
            write_payload(&mut writer, &payload).await
        })
        .await;
        // The diagnostics of a closed file are stale: rust-analyzer only
        // publishes new ones when the file is opened again.
        self.diagnostics.clear(&key);
        result
    }

    /// # Errors
    ///
    /// Returns an error when the file path cannot be turned into a URI or the
    /// request cannot be serialized. A failed send or a missing answer yields
    /// an empty list.
    pub async fn request_completions(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
    ) -> Result<Vec<LspCompletionItem>> {
        self.request_completions_with_timeout(file_path, line, col, COMPLETION_TIMEOUT)
            .await
    }

    /// [`Self::request_completions`] with an explicit timeout (tests use a short one).
    ///
    /// # Errors
    ///
    /// Returns an error when the file path cannot be converted to a URI or the
    /// request parameters fail to serialize.
    pub async fn request_completions_with_timeout(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
        timeout: Duration,
    ) -> Result<Vec<LspCompletionItem>> {
        if self.status() != LspServerStatus::Ready {
            return Ok(Vec::new());
        }
        let params = CompletionParams {
            text_document_position: TextDocumentPositionParams {
                text_document: TextDocumentIdentifier {
                    uri: file_uri_typed(file_path)?,
                },
                position: Position {
                    line: line.saturating_sub(1),
                    character: col.saturating_sub(1),
                },
            },
            work_done_progress_params: lsp_types::WorkDoneProgressParams::default(),
            partial_result_params: lsp_types::PartialResultParams::default(),
            context: None,
        };
        let params_value = serde_json::to_value(params)?;
        match self
            .send_typed_request(
                lsp_types::request::Completion::METHOD,
                params_value,
                timeout,
            )
            .await
        {
            Ok(result) => Ok(decode_completion_result(&result)),
            Err(_) => Ok(Vec::new()),
        }
    }

    /// # Errors
    ///
    /// Returns an error when the server is not ready, the file path cannot be
    /// turned into a URI, the request cannot be sent, the server returns an
    /// error, or the request times out. When the document is already formatted,
    /// the unchanged document text is returned.
    pub async fn request_formatting(&self, file_path: &str) -> Result<String> {
        if self.status() != LspServerStatus::Ready {
            return Err(anyhow!("Language server is not ready."));
        }
        let params = DocumentFormattingParams {
            text_document: TextDocumentIdentifier {
                uri: file_uri_typed(file_path)?,
            },
            options: FormattingOptions {
                tab_size: 4,
                insert_spaces: true,
                ..FormattingOptions::default()
            },
            work_done_progress_params: lsp_types::WorkDoneProgressParams::default(),
        };
        let doc_key = path_from_uri(&file_uri(file_path));
        let params_value = serde_json::to_value(params)?;
        let result = self
            .send_typed_request(
                lsp_types::request::Formatting::METHOD,
                params_value,
                FORMATTING_TIMEOUT,
            )
            .await
            .map_err(|error| {
                if error.to_string().starts_with("Formatting ")
                    || error.to_string().contains("timed out")
                    || error.to_string().contains("stopped")
                {
                    error
                } else {
                    anyhow!("Formatting failed: {error}")
                }
            })?;
        decode_formatting_result(&result, &doc_key, &self.open_documents)
    }

    /// Sends a request through the unified pending-request table, cancelling
    /// it via `$/cancelRequest` on timeout or caller drop.
    async fn send_typed_request(
        &self,
        method: &str,
        params: Value,
        timeout: Duration,
    ) -> Result<Value> {
        let req_id = self.next_id();
        let (tx, rx) = oneshot::channel();
        let payload = serde_json::to_string(&json!({
            "jsonrpc": "2.0",
            "id": req_id,
            "method": method,
            "params": params,
        }))?;
        self.pending_requests.lock().insert(req_id, tx);
        let mut guard = PendingRequestGuard {
            id: req_id,
            pending: Arc::clone(&self.pending_requests),
            writer: Arc::clone(&self.writer),
            cancel_on_drop: true,
            completed: false,
        };
        if let Err(error) = self.send_payload(&payload).await {
            guard.disarm();
            return Err(error);
        }
        match tokio::time::timeout(timeout, rx).await {
            Ok(Ok(outcome)) => {
                guard.complete();
                outcome.map_err(|error| anyhow!("{error}"))
            }
            Ok(Err(_closed)) => {
                guard.complete();
                Err(anyhow!("Language server stopped while handling {method}."))
            }
            Err(_timeout) => {
                // Dropping `guard` removes the pending entry and sends a
                // best-effort `$/cancelRequest`.
                drop(guard);
                Err(anyhow!(
                    "{method} timed out after {} seconds.",
                    timeout.as_secs()
                ))
            }
        }
    }

    /// Sends a generic JSON-RPC request and awaits its `result` value.
    async fn request_json(&self, method: &str, params: Value, timeout: Duration) -> Result<Value> {
        if self.status() != LspServerStatus::Ready {
            return Err(anyhow!("Language server is not ready."));
        }
        self.send_typed_request(method, params, timeout).await
    }

    /// Pulls live diagnostics for `file_path` via `textDocument/diagnostic`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_diagnostics(&self, file_path: &str) -> Result<()> {
        let key = path_from_uri(&file_uri(file_path));
        let seq = {
            let mut map = self.diag_pull_seq.lock();
            let entry = map.entry(key.clone()).or_insert(0);
            *entry = entry.saturating_add(1);
            *entry
        };
        let previous_result_id = self.diag_result_ids.lock().get(&key).cloned();
        let params = build_diagnostic_pull_params(&key, previous_result_id.as_deref());
        let result = self
            .request_json("textDocument/diagnostic", params, DIAGNOSTIC_PULL_TIMEOUT)
            .await?;
        let current_seq = self.diag_pull_seq.lock().get(&key).copied().unwrap_or(0);
        if seq != current_seq {
            return Ok(());
        }
        apply_pulled_diagnostics(&key, &result, &self.diag_result_ids, &self.diagnostics);
        Ok(())
    }

    /// Requests hover type/documentation info at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_hover(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
    ) -> Result<Option<LspHoverInfo>> {
        let result = self
            .request_json(
                "textDocument/hover",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_hover_response(&result))
    }

    /// Requests quick-fix/refactor actions for `range` in `file_path`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_code_actions(
        &self,
        file_path: &str,
        range: TextRange,
        diagnostics: Vec<LspDiagnostic>,
    ) -> Result<Vec<LspCodeAction>> {
        let raw_diags: Vec<Value> = diagnostics
            .into_iter()
            .map(|d| {
                let mut obj = json!({
                    "range": to_lsp_range_json(d.range),
                    "severity": severity_code(d.severity),
                    "message": d.message,
                });
                if let Some(source) = d.source {
                    obj["source"] = Value::String(source);
                }
                if let Some(code) = d.code {
                    obj["code"] = Value::String(code);
                }
                obj
            })
            .collect();
        let result = self
            .request_json(
                "textDocument/codeAction",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "range": to_lsp_range_json(range),
                    "context": {
                        "diagnostics": raw_diags,
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_code_actions_response(&result))
    }

    /// Requests signature help at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_signature_help(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
    ) -> Result<Option<LspSignatureHelp>> {
        let result = self
            .request_json(
                "textDocument/signatureHelp",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_signature_help_response(&result))
    }

    /// Requests go-to-definition locations at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_definition(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
    ) -> Result<Vec<LspLocation>> {
        let result = self
            .request_json(
                "textDocument/definition",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_locations_response(&result))
    }

    /// Requests find-references locations at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_references(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
        include_declaration: bool,
    ) -> Result<Vec<LspLocation>> {
        let result = self
            .request_json(
                "textDocument/references",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                    "context": {
                        "includeDeclaration": include_declaration,
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_locations_response(&result))
    }

    /// Requests workspace edits to rename the symbol at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_rename(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
        new_name: &str,
    ) -> Result<Vec<LspFileEdit>> {
        let result = self
            .request_json(
                "textDocument/rename",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                    "newName": new_name,
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_workspace_edit(&result))
    }

    /// Requests document outline symbols for `file_path`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_document_symbols(
        &self,
        file_path: &str,
    ) -> Result<Vec<LspDocumentSymbol>> {
        let result = self
            .request_json(
                "textDocument/documentSymbol",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_document_symbols_response(&result))
    }

    /// Requests same-file occurrence highlights at 1-based `(line, col)`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_document_highlights(
        &self,
        file_path: &str,
        line: u32,
        col: u32,
    ) -> Result<Vec<LspDocumentHighlight>> {
        let result = self
            .request_json(
                "textDocument/documentHighlight",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "position": {
                        "line": line.saturating_sub(1),
                        "character": col.saturating_sub(1),
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_document_highlights_response(&result))
    }

    /// Requests inlay hints for 1-based line range `[start_line, end_line]`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_inlay_hints(
        &self,
        file_path: &str,
        start_line: u32,
        end_line: u32,
    ) -> Result<Vec<LspInlayHint>> {
        let key = path_from_uri(&file_uri(file_path));
        let end_char = self
            .open_documents
            .lock()
            .get(&key)
            .and_then(|doc| line_utf16_len(&doc.text, end_line))
            .unwrap_or(u32::MAX);
        let result = self
            .request_json(
                "textDocument/inlayHint",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                    "range": {
                        "start": { "line": start_line.saturating_sub(1), "character": 0 },
                        "end": { "line": end_line.saturating_sub(1), "character": end_char },
                    },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_inlay_hints_response(&result))
    }

    /// Requests decoded semantic tokens for `file_path`.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or the request fails.
    pub async fn request_semantic_tokens(
        &self,
        file_path: &str,
    ) -> Result<Option<LspSemanticTokensResult>> {
        let legend = self.semantic_legend.lock().clone();
        if legend.token_types.is_empty() {
            return Ok(None);
        }
        let result = self
            .request_json(
                "textDocument/semanticTokens/full",
                json!({
                    "textDocument": { "uri": file_uri(file_path) },
                }),
                REQUEST_TIMEOUT,
            )
            .await?;
        Ok(parse_semantic_tokens_response(
            &result,
            legend.token_types,
            legend.token_modifiers,
        ))
    }

    /// Reloads `settings.toml` and sends `workspace/didChangeConfiguration` to
    /// the running server.
    ///
    /// # Errors
    ///
    /// Returns an error when sending the notification fails.
    pub async fn reload_config(&self) -> Result<()> {
        let ide_settings = load_settings().unwrap_or_default();
        self.live_diagnostics_pull.store(
            ide_settings.rust_analyzer.live_diagnostics_pull,
            Ordering::SeqCst,
        );
        let next_config =
            build_rust_analyzer_config(&ide_settings.rust_analyzer, &ide_settings.rust_cargo);
        *self.config_json.lock() = next_config.clone();

        if self.status() != LspServerStatus::Ready {
            return Ok(());
        }
        let payload = serde_json::to_string(&json!({
            "jsonrpc": "2.0",
            "method": "workspace/didChangeConfiguration",
            "params": {
                "settings": next_config,
            },
        }))?;
        self.send_payload(&payload).await
    }

    /// Triggers an on-demand `rust-analyzer/runFlycheck` notification.
    ///
    /// # Errors
    ///
    /// Returns an error when the server is not ready or sending fails.
    pub async fn run_flycheck(&self, file_path: Option<&str>) -> Result<()> {
        if self.status() != LspServerStatus::Ready {
            return Err(anyhow!("Language server is not ready."));
        }
        let params = file_path.map_or_else(
            || json!({ "textDocument": Value::Null }),
            |path| json!({ "textDocument": { "uri": file_uri(path) } }),
        );
        let payload = serde_json::to_string(&json!({
            "jsonrpc": "2.0",
            "method": "rust-analyzer/runFlycheck",
            "params": params,
        }))?;
        self.send_payload(&payload).await
    }

    /// Registers a diagnostics stream and returns its id and queue.
    ///
    /// The current snapshots are already queued. `None` means the server is
    /// not running; the stream ends immediately.
    pub fn subscribe_diagnostics(
        &self,
    ) -> Option<(
        u64,
        tokio::sync::mpsc::UnboundedReceiver<super::models::LspDiagnosticsUpdate>,
    )> {
        self.diagnostics.subscribe()
    }

    pub fn unsubscribe_diagnostics(&self, id: u64) {
        self.diagnostics.unsubscribe(id);
    }

    fn next_id(&self) -> u64 {
        self.request_id.fetch_add(1, Ordering::SeqCst)
    }

    async fn send_payload(&self, payload: &str) -> Result<()> {
        with_write_timeout(async {
            let mut writer_guard = self.writer.lock().await;
            write_payload(&mut writer_guard, payload).await
        })
        .await
    }
}

/// Runs [write] with [`WRITE_TIMEOUT`].
async fn with_write_timeout<T>(write: impl Future<Output = Result<T>>) -> Result<T> {
    with_write_timeout_for(WRITE_TIMEOUT, write).await
}

/// [`with_write_timeout`] with an explicit timeout (the tests use a short one).
async fn with_write_timeout_for<T>(
    timeout: Duration,
    write: impl Future<Output = Result<T>>,
) -> Result<T> {
    tokio::time::timeout(timeout, write).await.map_err(|_| {
        anyhow!(
            "The language server did not accept the message within {} seconds",
            timeout.as_secs()
        )
    })?
}

/// Writes one framed payload to the language server, if it is running.
async fn write_payload(
    writer: &mut Option<Box<dyn AsyncWrite + Send + Unpin>>,
    payload: &str,
) -> Result<()> {
    if let Some(writer) = writer.as_mut() {
        let bytes = encode_lsp_message(payload);
        writer.write_all(&bytes).await?;
        writer.flush().await?;
    }
    Ok(())
}

impl Drop for LspClient {
    fn drop(&mut self) {
        // The language server process is killed and reaped when the client is
        // dropped, it must not outlive the editor session. `Drop` cannot
        // await: the reader task is aborted and the child handle is dropped -
        // `kill_on_drop` kills the process and the Tokio reaper collects it.
        self.stopping.store(true, Ordering::SeqCst);
        if let Some(task) = self.reader_task.get_mut().take() {
            task.abort();
        }
        if let Some(task) = self.stderr_task.get_mut().take() {
            task.abort();
        }
        if let Ok(mut child) = self.child.try_lock()
            && let Some(mut child) = child.take()
        {
            // The process is signalled even when the handle was stored by a
            // caller that did not set `kill_on_drop`; the Tokio reaper
            // collects it afterwards.
            let _ = child.start_kill();
            drop(child);
        }
        if let Ok(mut writer) = self.writer.try_lock() {
            *writer = None;
        }
        *self.status.lock() = LspServerStatus::Stopped;
    }
}

struct IncomingOutcome {
    reply: Option<String>,
    refresh_diagnostics: bool,
}

/// Processes one incoming JSON-RPC message from the language server.
///
/// Returns an optional JSON-RPC response payload when the message is a
/// server-initiated request that requires a reply.
#[cfg(test)]
fn handle_incoming_lsp_message(
    raw: &str,
    diagnostics: &DiagnosticsHub,
    pending_requests: &PendingRequests,
) -> Option<String> {
    handle_incoming_lsp_message_with_extras(raw, diagnostics, pending_requests, None).reply
}

fn handle_incoming_lsp_message_with_extras(
    raw: &str,
    diagnostics: &DiagnosticsHub,
    pending_requests: &PendingRequests,
    config_json: Option<&Value>,
) -> IncomingOutcome {
    let none = IncomingOutcome {
        reply: None,
        refresh_diagnostics: false,
    };
    let Ok(mut parsed) = serde_json::from_str::<Value>(raw) else {
        return none;
    };

    let method = parsed["method"].as_str();

    // Diagnostics notification: "textDocument/publishDiagnostics"
    if method == Some("textDocument/publishDiagnostics") {
        let params = parsed["params"].take();
        // The value is deserialized by reference: the fallback still needs it.
        match <PublishDiagnosticsParams as serde::Deserialize>::deserialize(&params) {
            Ok(params) => {
                let file_path = path_from_uri(params.uri.as_str());
                let list = params
                    .diagnostics
                    .into_iter()
                    .map(|diagnostic| to_editor_diagnostic(&file_path, diagnostic))
                    .collect();
                diagnostics.publish(file_path, list);
            }
            Err(error) => {
                // One malformed field must not discard the whole file: the
                // diagnostics that parse on their own are kept.
                tracing::warn!("Failed to parse the published diagnostics: {error}");
                publish_valid_diagnostics(&params, diagnostics);
            }
        }
        return none;
    }

    if matches!(method, Some("window/logMessage" | "window/showMessage")) {
        let message = parsed["params"]["message"].as_str().unwrap_or("");
        if !message.is_empty() {
            let msg_type = parsed["params"]["type"].as_u64().unwrap_or(3);
            match msg_type {
                1 => tracing::warn!(target: "rust_analyzer", "{message}"),
                2 => tracing::info!(target: "rust_analyzer", "{message}"),
                _ => tracing::debug!(target: "rust_analyzer", "{message}"),
            }
        }
        return none;
    }

    // A server request carries both `method` and `id`: reply cleanly so
    // rust-analyzer never stalls waiting for a client answer.
    if let Some(method_name) = method
        && let Some(raw_id) = parsed.get("id")
        && !raw_id.is_null()
    {
        return IncomingOutcome {
            reply: Some(server_request_reply(
                raw_id,
                method_name,
                &parsed["params"],
                config_json,
            )),
            refresh_diagnostics: method_name == "workspace/diagnostic/refresh",
        };
    }

    let Some(id) = parsed["id"].as_u64() else {
        return none;
    };

    // Route every JSON-RPC response through the single unified request table.
    if let Some(sender) = pending_requests.lock().remove(&id) {
        let outcome = if let Some(error) = parsed.get("error").filter(|v| !v.is_null()) {
            let code = error["code"].as_i64();
            let message = error["message"]
                .as_str()
                .map_or_else(|| error.to_string(), ToString::to_string);
            Err(RpcError { code, message })
        } else {
            Ok(parsed["result"].take())
        };
        let _ = sender.send(outcome);
    }

    none
}

/// Builds the JSON-RPC response payload for a server-initiated LSP request.
fn server_request_reply(
    id: &Value,
    method: &str,
    params: &Value,
    config_json: Option<&Value>,
) -> String {
    let body = match method {
        "workspace/configuration" => {
            let items = params["items"].as_array().map_or(&[][..], Vec::as_slice);
            let values: Vec<Value> = items
                .iter()
                .map(|item| {
                    let section = item["section"].as_str().unwrap_or("");
                    if section.is_empty() || section == "rust-analyzer" {
                        config_json.cloned().unwrap_or(Value::Null)
                    } else {
                        Value::Null
                    }
                })
                .collect();
            json!({ "jsonrpc": "2.0", "id": id, "result": values })
        }
        "client/registerCapability"
        | "client/unregisterCapability"
        | "window/workDoneProgress/create"
        | "workspace/diagnostic/refresh"
        | "workspace/semanticTokens/refresh"
        | "workspace/inlayHint/refresh" => {
            json!({ "jsonrpc": "2.0", "id": id, "result": Value::Null })
        }
        _ => json!({
            "jsonrpc": "2.0",
            "id": id,
            "error": { "code": -32601, "message": format!("Method not found: {method}") }
        }),
    };
    body.to_string()
}

/// Decodes a `textDocument/completion` result with element-by-element fallback
/// so one malformed item never drops the rest of the completion list.
fn decode_completion_result(result: &Value) -> Vec<LspCompletionItem> {
    if result.is_null() {
        // A null result is a legal "no completions".
        return Vec::new();
    }
    let items = match <CompletionResponse as serde::Deserialize>::deserialize(result) {
        Ok(response) => match response {
            CompletionResponse::Array(items) => items,
            CompletionResponse::List(list) => list.items,
        },
        Err(error) => {
            tracing::warn!("Failed to parse the completion response: {error}");
            completion_items_fallback(result)
        }
    };
    items.into_iter().map(to_completion_item).collect()
}

/// Applies a `textDocument/formatting` result against the tracked open
/// document text.
fn decode_formatting_result(
    result: &Value,
    doc_key: &str,
    open_documents: &Arc<Mutex<HashMap<String, OpenDocument>>>,
) -> Result<String> {
    let edits = if result.is_null() {
        // A null result is a legal "no edits needed".
        Vec::new()
    } else {
        <Vec<TextEdit> as serde::Deserialize>::deserialize(result)
            .map_err(|error| anyhow!("Failed to parse formatting edits: {error}"))?
    };
    let original = open_documents.lock().get(doc_key).map(|d| d.text.clone());
    match (edits.is_empty(), original) {
        (true, Some(original)) => Ok(original),
        (false, Some(original)) => apply_lsp_text_edits(&original, &edits)
            .ok_or_else(|| anyhow!("Failed to apply formatting edits.")),
        // Without the document text only a single full-range edit could ever be
        // safe; rather than corrupting a file, return empty.
        (true | false, None) => Ok(String::new()),
    }
}

/// Builds the JSON-RPC params for `textDocument/diagnostic`, attaching
/// `previousResultId` when cached.
fn build_diagnostic_pull_params(file_path: &str, previous_result_id: Option<&str>) -> Value {
    let mut params = json!({
        "textDocument": { "uri": file_uri(file_path) },
    });
    if let Some(id) = previous_result_id {
        params["previousResultId"] = Value::String(id.to_string());
    }
    params
}

/// Updates the cached `resultId` and publishes pulled diagnostics unless the
/// server returned `kind: "unchanged"`.
fn apply_pulled_diagnostics(
    file_path: &str,
    result: &Value,
    diag_result_ids: &Arc<Mutex<HashMap<String, String>>>,
    diagnostics: &DiagnosticsHub,
) {
    if let Some(result_id) = result["resultId"].as_str() {
        diag_result_ids
            .lock()
            .insert(file_path.to_string(), result_id.to_string());
    }
    if result["kind"].as_str() == Some("unchanged") {
        return;
    }
    let items = parse_pulled_diagnostics(file_path, result);
    diagnostics.publish_pulled(file_path.to_string(), items);
}

/// Sends a best-effort `$/cancelRequest` notification on the active runtime.
fn spawn_cancel_request(
    writer: &Arc<AsyncMutex<Option<Box<dyn AsyncWrite + Send + Unpin>>>>,
    id: u64,
) {
    let writer = Arc::clone(writer);
    let payload = json!({
        "jsonrpc": "2.0",
        "method": "$/cancelRequest",
        "params": { "id": id },
    })
    .to_string();
    if let Ok(handle) = tokio::runtime::Handle::try_current() {
        handle.spawn(async move {
            let _ = with_write_timeout(async {
                let mut guard = writer.lock().await;
                write_payload(&mut guard, &payload).await
            })
            .await;
        });
    }
}

fn spawn_diagnostic_pull(
    writer: &Arc<AsyncMutex<Option<Box<dyn AsyncWrite + Send + Unpin>>>>,
    pending_requests: &PendingRequests,
    request_id: &Arc<AtomicU64>,
    diagnostics: &Arc<DiagnosticsHub>,
    diag_pull_seq: &Arc<Mutex<HashMap<String, u64>>>,
    diag_result_ids: &Arc<Mutex<HashMap<String, String>>>,
    file_path: String,
) {
    let seq = {
        let mut map = diag_pull_seq.lock();
        let entry = map.entry(file_path.clone()).or_insert(0);
        *entry = entry.saturating_add(1);
        *entry
    };
    let req_id = request_id.fetch_add(1, Ordering::SeqCst);
    let writer = Arc::clone(writer);
    let pending_requests = Arc::clone(pending_requests);
    let diagnostics = Arc::clone(diagnostics);
    let diag_pull_seq = Arc::clone(diag_pull_seq);
    let diag_result_ids = Arc::clone(diag_result_ids);

    tokio::spawn(async move {
        let (tx, rx) = oneshot::channel();
        pending_requests.lock().insert(req_id, tx);
        let mut guard = PendingRequestGuard {
            id: req_id,
            pending: Arc::clone(&pending_requests),
            writer: Arc::clone(&writer),
            cancel_on_drop: true,
            completed: false,
        };
        let previous_result_id = diag_result_ids.lock().get(&file_path).cloned();
        let payload = json!({
            "jsonrpc": "2.0",
            "id": req_id,
            "method": "textDocument/diagnostic",
            "params": build_diagnostic_pull_params(&file_path, previous_result_id.as_deref()),
        })
        .to_string();
        let write_ok = with_write_timeout(async {
            let mut writer_guard = writer.lock().await;
            write_payload(&mut writer_guard, &payload).await
        })
        .await
        .is_ok();
        if !write_ok {
            guard.disarm();
            return;
        }
        let result = match tokio::time::timeout(DIAGNOSTIC_PULL_TIMEOUT, rx).await {
            Ok(Ok(Ok(result))) => {
                guard.complete();
                result
            }
            Ok(Ok(Err(error))) => {
                guard.complete();
                if matches!(error.code, Some(-32801 | -32802)) {
                    tracing::debug!("Diagnostic pull cancelled/stale for {file_path}: {error}");
                } else {
                    tracing::debug!("Diagnostic pull failed for {file_path}: {error}");
                }
                return;
            }
            Ok(Err(_closed)) => {
                guard.complete();
                return;
            }
            Err(_timeout) => {
                drop(guard);
                tracing::debug!("Diagnostic pull timed out for {file_path}");
                return;
            }
        };
        let current_seq = diag_pull_seq.lock().get(&file_path).copied().unwrap_or(0);
        if seq != current_seq {
            return;
        }
        apply_pulled_diagnostics(&file_path, &result, &diag_result_ids, &diagnostics);
    });
}

/// Builds the `rust-analyzer` configuration JSON from persisted settings.
pub(crate) fn build_rust_analyzer_config(
    ra: &RustAnalyzerSettings,
    cargo: &RustCargoSettings,
) -> Value {
    let mut disabled: Vec<String> = ra
        .diagnostics_disabled
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .collect();
    disabled.sort();
    disabled.dedup();

    let features: Vec<String> = ra
        .cargo_features
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToString::to_string)
        .collect();

    let mut extra_env = serde_json::Map::new();
    for (k, v) in parse_env_entries(&cargo.extra_env) {
        extra_env.insert(k, Value::String(v));
    }
    let trimmed_flags = cargo.rustflags.trim();
    if !trimmed_flags.is_empty() && !extra_env.contains_key("RUSTFLAGS") {
        extra_env.insert(
            "RUSTFLAGS".to_string(),
            Value::String(trimmed_flags.to_string()),
        );
    }

    let check_cmd = if ra.check_command == "clippy" {
        "clippy"
    } else {
        "check"
    };
    let check_extra_args = split_shell_args(&ra.check_extra_args);
    let rustfmt_extra_args = split_shell_args(&ra.rustfmt_extra_args);

    let mut cfg = json!({
        "cachePriming": { "enable": ra.cache_priming },
        "checkOnSave": ra.check_on_save,
        "check": {
            "command": check_cmd,
            "allTargets": ra.check_all_targets,
            "extraArgs": check_extra_args,
        },
        "diagnostics": {
            "enable": ra.diagnostics_enable,
            "experimental": { "enable": ra.diagnostics_experimental },
            "disabled": disabled,
        },
        "cargo": {
            "buildScripts": { "enable": ra.build_scripts_enable },
            "allFeatures": ra.cargo_all_features,
            "noDefaultFeatures": ra.cargo_no_default_features,
            "features": features,
            "extraEnv": extra_env,
        },
        "procMacro": { "enable": ra.proc_macro_enable },
        "completion": {
            "autoimport": { "enable": ra.completion_autoimport },
            "postfix": { "enable": ra.completion_postfix },
            "callable": { "snippets": ra.completion_callable_snippets },
        },
        "inlayHints": {
            "typeHints": { "enable": ra.inlay_hints_enable && ra.inlay_type_hints },
            "parameterHints": { "enable": ra.inlay_hints_enable && ra.inlay_parameter_hints },
            "chainingHints": { "enable": ra.inlay_hints_enable && ra.inlay_chaining_hints },
            "bindingModeHints": { "enable": ra.inlay_hints_enable && ra.inlay_binding_mode_hints },
        },
        "lens": { "enable": ra.lens_enable },
        "rustfmt": { "extraArgs": rustfmt_extra_args },
    });

    if ra.lru_capacity > 0 {
        cfg["lru"] = json!({ "capacity": ra.lru_capacity });
    }
    if ra.num_threads > 0 {
        cfg["numThreads"] = json!(ra.num_threads);
    }
    let target = ra.cargo_target_override.trim();
    if !target.is_empty() {
        cfg["cargo"]["target"] = Value::String(target.to_string());
    }
    cfg
}

const fn severity_code(severity: LspDiagnosticSeverity) -> u32 {
    match severity {
        LspDiagnosticSeverity::Error => 1,
        LspDiagnosticSeverity::Warning => 2,
        LspDiagnosticSeverity::Information => 3,
        LspDiagnosticSeverity::Hint => 4,
    }
}

fn to_lsp_range_json(range: TextRange) -> Value {
    json!({
        "start": {
            "line": range.start.line.saturating_sub(1),
            "character": range.start.column.saturating_sub(1),
        },
        "end": {
            "line": range.end.line.saturating_sub(1),
            "character": range.end.column.saturating_sub(1),
        },
    })
}

fn from_lsp_range_json(range: &Value) -> Option<TextRange> {
    let start_line = u32::try_from(range["start"]["line"].as_u64()?).ok()?;
    let start_char = u32::try_from(range["start"]["character"].as_u64()?).ok()?;
    let end_line = u32::try_from(range["end"]["line"].as_u64()?).ok()?;
    let end_char = u32::try_from(range["end"]["character"].as_u64()?).ok()?;
    Some(TextRange::new(
        TextPosition::new(start_line.saturating_add(1), start_char.saturating_add(1)),
        TextPosition::new(end_line.saturating_add(1), end_char.saturating_add(1)),
    ))
}

fn parse_pulled_diagnostics(file_path: &str, result: &Value) -> Vec<LspDiagnostic> {
    let Some(items) = result["items"].as_array() else {
        return Vec::new();
    };
    items
        .iter()
        .filter_map(|item| serde_json::from_value::<lsp_types::Diagnostic>(item.clone()).ok())
        .map(|diagnostic| to_editor_diagnostic(file_path, diagnostic))
        .collect()
}

fn parse_markup_or_string(value: &Value) -> Option<String> {
    if let Some(s) = value.as_str() {
        return Some(s.to_string());
    }
    if let Some(s) = value["value"].as_str() {
        return Some(s.to_string());
    }
    if let Some(arr) = value.as_array() {
        let joined: Vec<String> = arr.iter().filter_map(parse_markup_or_string).collect();
        if !joined.is_empty() {
            return Some(joined.join("\n\n"));
        }
    }
    None
}

fn parse_hover_response(result: &Value) -> Option<LspHoverInfo> {
    if result.is_null() {
        return None;
    }
    let markdown = parse_markup_or_string(&result["contents"])?;
    if markdown.trim().is_empty() {
        return None;
    }
    let range = from_lsp_range_json(&result["range"]);
    Some(LspHoverInfo { markdown, range })
}

fn parse_text_edits_array(value: &Value) -> Vec<LspTextEdit> {
    let Some(arr) = value.as_array() else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|edit| {
            let range = from_lsp_range_json(&edit["range"])?;
            let new_text = edit["newText"].as_str()?.to_string();
            Some(LspTextEdit { range, new_text })
        })
        .collect()
}

fn parse_workspace_edit(value: &Value) -> Vec<LspFileEdit> {
    if value.is_null() {
        return Vec::new();
    }
    let mut files = Vec::new();
    if let Some(changes) = value["changes"].as_object() {
        for (uri, edits_val) in changes {
            let edits = parse_text_edits_array(edits_val);
            if !edits.is_empty() {
                files.push(LspFileEdit {
                    file_path: path_from_uri(uri),
                    edits,
                });
            }
        }
    }
    if let Some(doc_changes) = value["documentChanges"].as_array() {
        for change in doc_changes {
            let Some(uri) = change["textDocument"]["uri"].as_str() else {
                continue;
            };
            let edits = parse_text_edits_array(&change["edits"]);
            if !edits.is_empty() {
                files.push(LspFileEdit {
                    file_path: path_from_uri(uri),
                    edits,
                });
            }
        }
    }
    files
}

fn parse_code_actions_response(result: &Value) -> Vec<LspCodeAction> {
    let Some(arr) = result.as_array() else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|item| {
            let title = item["title"].as_str()?.to_string();
            let edits = parse_workspace_edit(&item["edit"]);
            if edits.is_empty() {
                return None;
            }
            let kind = item["kind"].as_str().map(ToString::to_string);
            let is_preferred = item["isPreferred"].as_bool().unwrap_or(false);
            Some(LspCodeAction {
                title,
                kind,
                is_preferred,
                edits,
            })
        })
        .collect()
}

fn parse_signature_help_response(result: &Value) -> Option<LspSignatureHelp> {
    let signatures = result["signatures"].as_array()?;
    let active_sig_idx = result["activeSignature"]
        .as_u64()
        .and_then(|v| usize::try_from(v).ok())
        .unwrap_or(0);
    let sig = signatures
        .get(active_sig_idx)
        .or_else(|| signatures.first())?;
    let label = sig["label"].as_str()?.to_string();
    let documentation = parse_markup_or_string(&sig["documentation"]);
    let parameters = sig["parameters"].as_array().map_or_default(|arr| {
        arr.iter()
            .filter_map(|p| {
                if let Some(s) = p["label"].as_str() {
                    return Some(s.to_string());
                }
                if let Some(pair) = p["label"].as_array()
                    && pair.len() == 2
                    && let (Some(start), Some(end)) = (pair[0].as_u64(), pair[1].as_u64())
                    && let (Ok(s), Ok(e)) = (usize::try_from(start), usize::try_from(end))
                    && let Some(slice) = slice_utf16_range(&label, s, e)
                {
                    return Some(slice.to_string());
                }
                None
            })
            .collect()
    });
    let active_parameter = sig["activeParameter"]
        .as_u64()
        .or_else(|| result["activeParameter"].as_u64())
        .and_then(|v| u32::try_from(v).ok());
    Some(LspSignatureHelp {
        label,
        documentation,
        parameters,
        active_parameter,
    })
}

fn parse_one_location(item: &Value) -> Option<LspLocation> {
    if let Some(uri) = item["uri"].as_str()
        && let Some(range) = from_lsp_range_json(&item["range"])
    {
        return Some(LspLocation {
            file_path: path_from_uri(uri),
            range,
        });
    }
    if let Some(uri) = item["targetUri"].as_str()
        && let Some(range) = from_lsp_range_json(&item["targetSelectionRange"])
            .or_else(|| from_lsp_range_json(&item["targetRange"]))
    {
        return Some(LspLocation {
            file_path: path_from_uri(uri),
            range,
        });
    }
    None
}

fn parse_locations_response(result: &Value) -> Vec<LspLocation> {
    if result.is_null() {
        return Vec::new();
    }
    if let Some(arr) = result.as_array() {
        return arr.iter().filter_map(parse_one_location).collect();
    }
    parse_one_location(result).into_iter().collect()
}

fn parse_one_document_symbol(item: &Value) -> Option<LspDocumentSymbol> {
    let name = item["name"].as_str()?.to_string();
    let kind = item["kind"]
        .as_u64()
        .and_then(|v| u32::try_from(v).ok())
        .unwrap_or(1);
    let detail = item["detail"].as_str().map(ToString::to_string);
    if let Some(range) = from_lsp_range_json(&item["range"]) {
        let selection_range = from_lsp_range_json(&item["selectionRange"]).unwrap_or(range);
        let children = item["children"]
            .as_array()
            .map_or_default(|arr| arr.iter().filter_map(parse_one_document_symbol).collect());
        return Some(LspDocumentSymbol {
            name,
            detail,
            kind,
            range,
            selection_range,
            children,
        });
    }
    let loc_range = from_lsp_range_json(&item["location"]["range"])?;
    Some(LspDocumentSymbol {
        name,
        detail: item["containerName"].as_str().map(ToString::to_string),
        kind,
        range: loc_range,
        selection_range: loc_range,
        children: Vec::new(),
    })
}

fn parse_document_symbols_response(result: &Value) -> Vec<LspDocumentSymbol> {
    let Some(arr) = result.as_array() else {
        return Vec::new();
    };
    arr.iter().filter_map(parse_one_document_symbol).collect()
}

fn parse_document_highlights_response(result: &Value) -> Vec<LspDocumentHighlight> {
    let Some(arr) = result.as_array() else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|item| {
            let range = from_lsp_range_json(&item["range"])?;
            let kind = item["kind"]
                .as_u64()
                .and_then(|v| u32::try_from(v).ok())
                .unwrap_or(1);
            Some(LspDocumentHighlight { range, kind })
        })
        .collect()
}

fn parse_inlay_hints_response(result: &Value) -> Vec<LspInlayHint> {
    let Some(arr) = result.as_array() else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|item| {
            let line = u32::try_from(item["position"]["line"].as_u64()?).ok()?;
            let ch = u32::try_from(item["position"]["character"].as_u64()?).ok()?;
            let label = if let Some(s) = item["label"].as_str() {
                s.to_string()
            } else {
                let parts = item["label"].as_array()?;
                parts
                    .iter()
                    .filter_map(|p| p["value"].as_str())
                    .collect::<Vec<_>>()
                    .join("")
            };
            if label.is_empty() {
                return None;
            }
            let kind = item["kind"]
                .as_u64()
                .and_then(|v| u32::try_from(v).ok())
                .unwrap_or(1);
            Some(LspInlayHint {
                position: TextPosition::new(line.saturating_add(1), ch.saturating_add(1)),
                label,
                kind,
            })
        })
        .collect()
}

#[optimize(speed)]
fn parse_semantic_tokens_response(
    result: &Value,
    legend_types: Vec<String>,
    legend_modifiers: Vec<String>,
) -> Option<LspSemanticTokensResult> {
    let data = result["data"].as_array()?;
    let mut tokens = Vec::with_capacity(data.len() / 5);
    let mut line = 0u32;
    let mut start_char = 0u32;
    let (chunks, _) = data.as_chunks::<5>();
    for chunk in chunks {
        let delta_line = u32::try_from(chunk[0].as_u64()?).ok()?;
        let delta_start = u32::try_from(chunk[1].as_u64()?).ok()?;
        let length = u32::try_from(chunk[2].as_u64()?).ok()?;
        let token_type = u32::try_from(chunk[3].as_u64()?).ok()?;
        let token_modifiers = u32::try_from(chunk[4].as_u64()?).ok()?;
        if delta_line > 0 {
            line = line.saturating_add(delta_line);
            start_char = delta_start;
        } else {
            start_char = start_char.saturating_add(delta_start);
        }
        tokens.push(LspSemanticTokenData {
            line,
            start_char,
            length,
            token_type,
            token_modifiers,
        });
    }
    Some(LspSemanticTokensResult {
        legend_types,
        legend_modifiers,
        tokens,
    })
}

/// Stores the diagnostics of [params] that deserialize on their own.
///
/// It is the fallback for a notification whose whole payload is rejected
/// because of a single malformed diagnostic. A payload without a URI or
/// without a diagnostics array is ignored entirely: a malformed message must
/// never clear the diagnostics of a file.
fn publish_valid_diagnostics(params: &Value, diagnostics: &DiagnosticsHub) {
    let Some(uri) = params["uri"].as_str() else {
        return;
    };
    let Some(items) = params["diagnostics"].as_array() else {
        return;
    };
    let file_path = path_from_uri(uri);
    let list: Vec<LspDiagnostic> = items
        .iter()
        .filter_map(|item| serde_json::from_value::<lsp_types::Diagnostic>(item.clone()).ok())
        .map(|diagnostic| to_editor_diagnostic(&file_path, diagnostic))
        .collect();
    // An empty raw array is the legitimate "no diagnostics" update; an array
    // whose items are all malformed keeps the previous diagnostics.
    if items.is_empty() || !list.is_empty() {
        diagnostics.publish(file_path, list);
    }
}

/// The completion items of a response that does not deserialize as a whole.
fn completion_items_fallback(result: &Value) -> Vec<lsp_types::CompletionItem> {
    result
        .as_array()
        .or_else(|| result["items"].as_array())
        .map_or_else(Vec::new, |items| {
            items
                .iter()
                .filter_map(|item| {
                    serde_json::from_value::<lsp_types::CompletionItem>(item.clone()).ok()
                })
                .collect()
        })
}

/// The editor view of a protocol diagnostic.
fn to_editor_diagnostic(file_path: &str, diagnostic: lsp_types::Diagnostic) -> LspDiagnostic {
    // The protocol is 0-based, the editor is 1-based.
    let position = |value: u32| value.saturating_add(1);
    LspDiagnostic {
        file_path: file_path.to_string(),
        range: TextRange::new(
            TextPosition::new(
                position(diagnostic.range.start.line),
                position(diagnostic.range.start.character),
            ),
            TextPosition::new(
                position(diagnostic.range.end.line),
                position(diagnostic.range.end.character),
            ),
        ),
        severity: severity_of(diagnostic.severity),
        message: diagnostic.message,
        source: diagnostic.source,
        code: diagnostic.code.map(code_text),
    }
}

/// The editor view of a protocol completion item.
fn to_completion_item(item: lsp_types::CompletionItem) -> LspCompletionItem {
    let text_edit_insert = item.text_edit.map(|edit| match edit {
        CompletionTextEdit::Edit(e) => e.new_text,
        CompletionTextEdit::InsertAndReplace(e) => e.new_text,
    });
    let insert_text = item
        .insert_text
        .or(text_edit_insert)
        .map(|text| strip_snippet_placeholders(&text));
    LspCompletionItem {
        label: item.label,
        kind: completion_kind_of(item.kind),
        detail: item.detail,
        documentation: item.documentation.map(documentation_text),
        insert_text,
    }
}

/// Removes LSP snippet placeholders (`$0`, `${1:default}`) so plain insertion
/// never writes literal dollar-syntax into source code.
fn strip_snippet_placeholders(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let chars: Vec<char> = raw.chars().collect();
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\\' && i + 1 < chars.len() && matches!(chars[i + 1], '$' | '}' | '\\') {
            out.push(chars[i + 1]);
            i += 2;
            continue;
        }
        if chars[i] == '$' && i + 1 < chars.len() {
            if chars[i + 1] == '{' {
                // `${1:default}` -> `default`, `${1}` -> ``
                let mut j = i + 2;
                while j < chars.len() && chars[j].is_ascii_digit() {
                    j += 1;
                }
                if j > i + 2 && j < chars.len() && chars[j] == ':' {
                    let mut k = j + 1;
                    let mut depth = 1usize;
                    while k < chars.len() && depth > 0 {
                        if chars[k] == '\\' && k + 1 < chars.len() {
                            out.push(chars[k + 1]);
                            k += 2;
                            continue;
                        }
                        if chars[k] == '{' {
                            depth += 1;
                            out.push(chars[k]);
                        } else if chars[k] == '}' {
                            depth -= 1;
                            if depth > 0 {
                                out.push(chars[k]);
                            }
                        } else {
                            out.push(chars[k]);
                        }
                        k += 1;
                    }
                    if depth == 0 {
                        i = k;
                        continue;
                    }
                } else if j > i + 2 && j < chars.len() && chars[j] == '}' {
                    i = j + 1;
                    continue;
                }
            } else if chars[i + 1].is_ascii_digit() {
                let mut j = i + 1;
                while j < chars.len() && chars[j].is_ascii_digit() {
                    j += 1;
                }
                i = j;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn is_rust_file(path: &str) -> bool {
    Path::new(path)
        .extension()
        .is_some_and(|ext| ext.eq_ignore_ascii_case("rs"))
}

/// Maps a file path to its LSP `languageId`.
fn lsp_language_id(file_path: &str) -> &'static str {
    let ext = Path::new(file_path)
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "rs" => "rust",
        "toml" => "toml",
        "json" => "json",
        "md" | "markdown" => "markdown",
        "yaml" | "yml" => "yaml",
        "sh" | "bash" => "shellscript",
        "c" | "h" => "c",
        "cpp" | "cc" | "cxx" | "hpp" => "cpp",
        "py" => "python",
        "js" | "mjs" | "cjs" => "javascript",
        "ts" | "mts" | "cts" => "typescript",
        "html" | "htm" => "html",
        "css" => "css",
        "xml" => "xml",
        _ => "plaintext",
    }
}

/// Slices `text` using LSP UTF-16 code unit `[start_utf16, end_utf16)` offsets.
#[optimize(speed)]
fn slice_utf16_range(text: &str, start_utf16: usize, end_utf16: usize) -> Option<&str> {
    if start_utf16 > end_utf16 {
        return None;
    }
    let mut utf16_pos = 0usize;
    let mut byte_start = None;
    let mut byte_end = None;
    for (byte_idx, ch) in text.char_indices() {
        if utf16_pos == start_utf16 {
            byte_start = Some(byte_idx);
        }
        if utf16_pos == end_utf16 {
            byte_end = Some(byte_idx);
            break;
        }
        utf16_pos = utf16_pos.saturating_add(ch.len_utf16());
    }
    if utf16_pos == start_utf16 && byte_start.is_none() {
        byte_start = Some(text.len());
    }
    if utf16_pos == end_utf16 && byte_end.is_none() {
        byte_end = Some(text.len());
    }
    text.get(byte_start?..byte_end?)
}

/// Returns the UTF-16 length of a 1-based line inside `text`.
fn line_utf16_len(text: &str, line_1based: u32) -> Option<u32> {
    let target = usize::try_from(line_1based.saturating_sub(1)).ok()?;
    let line = text.lines().nth(target)?;
    let units: usize = line.chars().map(char::len_utf16).sum();
    u32::try_from(units).ok()
}

/// Converts an LSP `(line, character)` position (0-based line, UTF-16 code unit
/// column) into a byte offset inside `text`.
#[optimize(speed)]
fn lsp_pos_to_byte_offset(text: &str, pos: Position) -> Option<usize> {
    let mut line_start = 0usize;
    let mut current_line = 0u32;
    while current_line < pos.line {
        let rel = text[line_start..].find('\n')?;
        line_start += rel + 1;
        current_line += 1;
    }
    let line_end = text[line_start..]
        .find('\n')
        .map_or(text.len(), |rel| line_start + rel);
    // Strip trailing '\r' for CRLF line endings when measuring line length.
    let line_slice = text[line_start..line_end]
        .strip_suffix('\r')
        .unwrap_or(&text[line_start..line_end]);
    let mut utf16_col = 0u32;
    for (byte_idx, ch) in line_slice.char_indices() {
        if utf16_col >= pos.character {
            return Some(line_start + byte_idx);
        }
        utf16_col = utf16_col.saturating_add(u32::try_from(ch.len_utf16()).unwrap_or(1));
    }
    Some(line_start + line_slice.len())
}

/// Applies LSP `TextEdit`s to `original`, returning `None` if any edit range
/// is invalid.
///
/// Edits are applied from the end of the document backwards so earlier offsets
/// stay valid.
#[optimize(speed)]
fn apply_lsp_text_edits(original: &str, edits: &[TextEdit]) -> Option<String> {
    let mut resolved: Vec<(usize, usize, &str)> = Vec::with_capacity(edits.len());
    for edit in edits {
        let start = lsp_pos_to_byte_offset(original, edit.range.start)?;
        let end = lsp_pos_to_byte_offset(original, edit.range.end)?;
        if start > end || end > original.len() {
            return None;
        }
        resolved.push((start, end, edit.new_text.as_str()));
    }
    resolved.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| b.1.cmp(&a.1)));
    let mut out = original.to_string();
    for (start, end, replacement) in resolved {
        out.replace_range(start..end, replacement);
    }
    Some(out)
}

/// The `file://` URI of [path] that the language server expects.
///
/// The URI is percent-encoded by the URL parser, so a path with spaces, `#` or
/// unicode characters stays a valid URI. A path that cannot be turned into a
/// file URL (a relative path, for example) keeps the plain `file://` form.
fn file_uri(path: &str) -> String {
    url::Url::from_file_path(path).map_or_else(|()| format!("file://{path}"), |url| url.to_string())
}

/// The file path of a `file://` [uri] of the language server.
///
/// The percent-encoding is decoded by the URL parser, so the returned path is
/// the one that was encoded by the server. A URI that is not a local file URL
/// is returned unchanged.
fn path_from_uri(uri: &str) -> String {
    url::Url::parse(uri)
        .ok()
        .and_then(|url| url.to_file_path().ok())
        .map_or_else(
            || uri.strip_prefix("file://").unwrap_or(uri).to_string(),
            |path| path.to_string_lossy().into_owned(),
        )
}

/// The typed URI of a file path.
fn file_uri_typed(path: &str) -> Result<Uri> {
    file_uri(path)
        .parse()
        .map_err(|error| anyhow!("Invalid file URI for {path}: {error}"))
}

/// The JSON-RPC payload of a request.
fn request_payload<R: lsp_types::request::Request>(id: u64, params: &R::Params) -> Result<String> {
    Ok(serde_json::to_string(&json!({
        "jsonrpc": "2.0",
        "id": id,
        "method": R::METHOD,
        "params": params,
    }))?)
}

/// The JSON-RPC payload of a notification.
fn notification_payload<N: lsp_types::notification::Notification>(
    params: &N::Params,
) -> Result<String> {
    Ok(serde_json::to_string(&json!({
        "jsonrpc": "2.0",
        "method": N::METHOD,
        "params": params,
    }))?)
}

/// The severity of a diagnostic, an error when it is missing.
fn severity_of(severity: Option<DiagnosticSeverity>) -> LspDiagnosticSeverity {
    let code = severity
        .and_then(|severity| serde_json::to_value(severity).ok())
        .and_then(|value| value.as_u64())
        .and_then(|number| u32::try_from(number).ok())
        .unwrap_or(1);
    LspDiagnosticSeverity::from_code(code)
}

/// The kind of a completion item, [`LspCompletionKind::Text`] when it is missing.
fn completion_kind_of(kind: Option<CompletionItemKind>) -> LspCompletionKind {
    let code = kind
        .and_then(|kind| serde_json::to_value(kind).ok())
        .and_then(|value| value.as_u64())
        .and_then(|number| u32::try_from(number).ok())
        .unwrap_or(1);
    LspCompletionKind::from_code(code)
}

/// The text of a documentation value.
fn documentation_text(documentation: Documentation) -> String {
    match documentation {
        Documentation::String(text) => text,
        Documentation::MarkupContent(markup) => markup.value,
    }
}

/// The text of a diagnostic code.
fn code_text(code: NumberOrString) -> String {
    match code {
        NumberOrString::Number(number) => number.to_string(),
        NumberOrString::String(text) => text,
    }
}

#[must_use]
pub fn detect_rust_analyzer_binary() -> Option<String> {
    for bin_dir in paths::toolchain_bin_dirs() {
        let candidate = Path::new(&bin_dir).join("rust-analyzer");
        if candidate.exists() {
            return Some(candidate.to_string_lossy().into_owned());
        }
    }
    // A language server that is on the PATH of the host (development).
    which::which("rust-analyzer")
        .ok()
        .map(|path| path.to_string_lossy().into_owned())
}

/// The command that starts the language server.
///
/// The language server is part of the on-device toolchain: it is started with
/// the toolchain directories on `PATH` and `LD_LIBRARY_PATH`, so that its
/// shared libraries are found by the Android linker and so that it finds the
/// toolchain it analyses.
pub(crate) fn rust_analyzer_command(
    bin: &str,
    project_root: Option<&str>,
    ca_bundle: Option<&str>,
) -> Command {
    let mut command = Command::from(rustdroid_runtime::env::command_for_binary(bin));

    if let Some(root) = project_root
        && Path::new(root).is_dir()
    {
        command.current_dir(root);
    }

    command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .env("PATH", default_path_env(None))
        .env("LD_LIBRARY_PATH", default_ld_library_path_env());

    if let Some(cert_path) = ca_bundle {
        command.env("CARGO_HTTP_CAINFO", cert_path);
    }

    if let Some(runtime_paths) = paths::paths() {
        if std::env::var_os("HOME").is_none_or(|v| v.is_empty())
            && Path::new(&runtime_paths.support_dir).is_dir()
        {
            command.env("HOME", &runtime_paths.support_dir);
        }
        if std::env::var_os("TMPDIR").is_none_or(|v| v.is_empty())
            && std::fs::create_dir_all(&runtime_paths.tmp_dir).is_ok()
        {
            command.env("TMPDIR", &runtime_paths.tmp_dir);
        }
    }

    if std::env::var_os("RUST_SRC_PATH").is_none_or(|v| v.is_empty())
        && let Some(toolchain_dir) = paths::toolchain_dir()
    {
        let src_dir = toolchain_dir.join("lib/rustlib/src/rust/library");
        if src_dir.is_dir() {
            command.env("RUST_SRC_PATH", src_dir);
        }
    }

    // The exec interposer rewrites the shebangs and the toolchain paths of
    // the language server and the processes it starts.
    if let Some(preload) = paths::ld_preload_env() {
        command.env("LD_PRELOAD", preload);
    }
    if let Some(toolchain_bin) = paths::toolchain_bin_dir() {
        command.env("RUSTDROID_TOOLCHAIN_BIN", toolchain_bin);
    }
    // Keep rust-analyzer's build scripts and proc-macro expansion in the same
    // executable app-private target directory used by Cargo builds.
    if std::env::var_os("CARGO_TARGET_DIR").is_none()
        && let Some(root) = project_root
        && let Some(target_dir) = paths::cargo_target_dir_for(Path::new(root))
    {
        command.env("CARGO_TARGET_DIR", target_dir);
    }

    let settings = load_settings().unwrap_or_default();
    let log_level = settings.rust_analyzer.log_level.trim();
    if std::env::var_os("RA_LOG").is_none_or(|v| v.is_empty())
        && matches!(log_level, "error" | "warn" | "info" | "debug")
    {
        command.env("RA_LOG", log_level);
    }
    for (key, value) in parse_env_entries(&settings.rust_cargo.extra_env) {
        command.env(key, value);
    }

    command
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        rustdroid_runtime::test_support::lock_env,
        std::{
            pin::Pin,
            task::{Context, Poll},
        },
    };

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

    #[allow(
        clippy::await_holding_lock,
        reason = "the environment lock serialises the process-global PATH for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_stop_kills_and_reaps_the_language_server() {
        // `PATH` is process global: the `sleep` and `sh` of this test must not
        // observe a temporary value of another test.
        let _env_guard = lock_env();
        let client = LspClient::new("/workspace".to_string());

        let child = Command::new("sleep")
            .arg("30")
            .spawn()
            .expect("the process should start");
        let pid = child.id().expect("the child has a process id");
        *client.child.lock().await = Some(child);

        client.stop().await.expect("the client should stop");

        assert!(
            !is_alive(pid),
            "the language server process was not killed and reaped"
        );
        assert_eq!(client.status(), LspServerStatus::Stopped);
    }

    #[tokio::test]
    async fn test_stopping_a_client_without_a_process_is_safe() {
        let client = LspClient::new("/workspace".to_string());

        client.stop().await.expect("the client should stop");
        client.stop().await.expect("a second stop should be safe");
    }

    #[allow(
        clippy::await_holding_lock,
        reason = "the environment lock serialises the process-global PATH for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_drop_kills_and_reaps_the_language_server() {
        // `PATH` is process global: see `test_stop_kills_and_reaps...`.
        let _env_guard = lock_env();
        let client = LspClient::new("/workspace".to_string());
        let child = Command::new("sleep")
            .arg("30")
            .spawn()
            .expect("the process should start");
        let pid = child.id().expect("the child has a process id");
        *client.child.lock().await = Some(child);

        drop(client);

        // Drop starts the kill through `kill_on_drop`; the runtime reaps the
        // child, so the poll waits for the process to disappear.
        let deadline = tokio::time::Instant::now() + Duration::from_secs(5);
        while is_alive(pid) && tokio::time::Instant::now() < deadline {
            tokio::time::sleep(Duration::from_millis(20)).await;
        }

        assert!(
            !is_alive(pid),
            "the language server process outlived its client"
        );
    }

    #[test]
    fn test_every_severity_is_named() {
        assert_eq!(
            severity_of(Some(DiagnosticSeverity::ERROR)).as_str(),
            "error"
        );
        assert_eq!(
            severity_of(Some(DiagnosticSeverity::WARNING)).as_str(),
            "warning"
        );
        assert_eq!(
            severity_of(Some(DiagnosticSeverity::INFORMATION)).as_str(),
            "info"
        );
        assert_eq!(severity_of(Some(DiagnosticSeverity::HINT)).as_str(), "hint");
        // A missing severity is an error.
        assert_eq!(severity_of(None), LspDiagnosticSeverity::Error);
    }

    #[tokio::test]
    async fn test_stop_clears_the_server_registries() {
        let client = LspClient::new("/workspace".to_string());
        client
            .diagnostics
            .publish("/workspace/src/main.rs".to_string(), Vec::new());
        let (req1_tx, req1_rx) = oneshot::channel();
        let (req2_tx, req2_rx) = oneshot::channel();
        client.pending_requests.lock().insert(1, req1_tx);
        client.pending_requests.lock().insert(2, req2_tx);
        client
            .diag_result_ids
            .lock()
            .insert("/workspace/src/main.rs".to_string(), "rev-1".to_string());

        client.stop().await.expect("the client should stop");

        assert!(
            client
                .diagnostics
                .snapshot("/workspace/src/main.rs")
                .is_empty()
        );
        assert!(client.pending_requests.lock().is_empty());
        assert!(client.diag_result_ids.lock().is_empty());
        // The waiters are released: their senders were dropped with the map.
        assert!(req1_rx.await.is_err());
        assert!(req2_rx.await.is_err());
    }

    #[test]
    fn test_ready_is_not_reported_after_a_stop() {
        let client = LspClient::new("/workspace".to_string());

        client.set_status(LspServerStatus::Starting);
        client.mark_ready();
        assert_eq!(client.status(), LspServerStatus::Ready);

        // The reader reported the end of the server during the handshake: a
        // late Ready must not overwrite it.
        client.set_status(LspServerStatus::Stopped);
        client.mark_ready();
        assert_eq!(client.status(), LspServerStatus::Stopped);
    }

    #[tokio::test]
    async fn test_did_close_prunes_the_diagnostics_of_the_file() {
        let client = LspClient::new("/workspace".to_string());
        let file = "/workspace/src/main.rs";
        let key = path_from_uri(&file_uri(file));
        client.diagnostics.publish(key.clone(), Vec::new());

        client
            .did_close(file)
            .await
            .expect("the notification is a no-op without a server");

        assert!(client.diagnostics.snapshot(&key).is_empty());
    }

    #[tokio::test]
    async fn test_a_completion_response_is_routed_to_its_request() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(7u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":7,"result":[{"label":"main","kind":3}]}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed completion response")
            .expect("rpc ok");
        let items = decode_completion_result(&result);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].label, "main");
        assert_eq!(items[0].kind, LspCompletionKind::Function);
        assert!(
            pending.lock().is_empty(),
            "the channel of the request is consumed"
        );
    }

    #[tokio::test]
    async fn test_the_initialize_response_is_routed_to_the_handshake() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(9u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":9,"result":{"capabilities":{}}}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed initialize response")
            .expect("rpc ok");
        assert!(result.get("capabilities").is_some());
        assert!(
            pending.lock().is_empty(),
            "the channel of the handshake is consumed"
        );
    }

    #[tokio::test]
    async fn test_an_initialize_error_is_routed_to_the_handshake() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(9u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":9,"error":{"code":-32603,"message":"boom"}}"#,
            &diagnostics,
            &pending,
        );

        let error = receiver
            .await
            .expect("the routed initialize error")
            .expect_err("rpc error");
        assert_eq!(error.code, Some(-32603));
        assert_eq!(error.message, "boom");
    }

    #[tokio::test]
    async fn test_a_formatting_response_is_routed_to_its_request() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(11u64, sender)])));
        let diagnostics = DiagnosticsHub::new();
        let docs = Arc::new(Mutex::new(HashMap::from([(
            "/workspace/src/main.rs".to_string(),
            OpenDocument {
                text: "fn main(){}\n".to_string(),
                version: 1,
            },
        )])));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":11,"result":[{"range":{"start":{"line":0,"character":0},"end":{"line":1,"character":0}},"newText":"fn main() {}\n"}]}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed formatting")
            .expect("rpc ok");
        assert_eq!(
            decode_formatting_result(&result, "/workspace/src/main.rs", &docs)
                .expect("formatting succeeded"),
            "fn main() {}\n"
        );
        assert!(
            pending.lock().is_empty(),
            "the channel of the request is consumed"
        );
    }

    #[tokio::test]
    async fn test_formatting_applies_multiple_partial_edits() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(12u64, sender)])));
        let diagnostics = DiagnosticsHub::new();
        let docs = Arc::new(Mutex::new(HashMap::from([(
            "/workspace/src/main.rs".to_string(),
            OpenDocument {
                text: "fn main() {\nlet x=1;\nlet y=2;\n}\n".to_string(),
                version: 1,
            },
        )])));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":12,"result":[
                {"range":{"start":{"line":1,"character":0},"end":{"line":1,"character":8}},"newText":"    let x = 1;"},
                {"range":{"start":{"line":2,"character":0},"end":{"line":2,"character":8}},"newText":"    let y = 2;"}
            ]}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed formatting")
            .expect("rpc ok");
        assert_eq!(
            decode_formatting_result(&result, "/workspace/src/main.rs", &docs)
                .expect("formatting succeeded"),
            "fn main() {\n    let x = 1;\n    let y = 2;\n}\n"
        );
    }

    #[tokio::test]
    async fn test_formatting_without_document_text_returns_empty() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(13u64, sender)])));
        let diagnostics = DiagnosticsHub::new();
        let docs = Arc::new(Mutex::new(HashMap::new()));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":13,"result":[{"range":{"start":{"line":1,"character":0},"end":{"line":1,"character":5}},"newText":"partial"}]}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed formatting")
            .expect("rpc ok");
        assert_eq!(
            decode_formatting_result(&result, "/workspace/src/unknown.rs", &docs)
                .expect("formatting outcome"),
            ""
        );
    }

    #[tokio::test]
    async fn test_formatting_null_returns_unchanged_open_document() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(14u64, sender)])));
        let diagnostics = DiagnosticsHub::new();
        let docs = Arc::new(Mutex::new(HashMap::from([(
            "/workspace/src/main.rs".to_string(),
            OpenDocument {
                text: "fn main() {}\n".to_string(),
                version: 1,
            },
        )])));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":14,"result":null}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed formatting")
            .expect("rpc ok");
        assert_eq!(
            decode_formatting_result(&result, "/workspace/src/main.rs", &docs)
                .expect("already formatted returns original text"),
            "fn main() {}\n"
        );
    }

    #[tokio::test]
    async fn test_formatting_error_is_propagated() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(15u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":15,"error":{"code":-32603,"message":"rustfmt not found"}}"#,
            &diagnostics,
            &pending,
        );

        let err = receiver
            .await
            .expect("the routed formatting")
            .expect_err("server error must be returned");
        assert!(err.to_string().contains("rustfmt not found"), "{err}");
    }

    #[test]
    fn test_server_requests_receive_replies() {
        let diagnostics = DiagnosticsHub::new();
        let pending = Arc::new(Mutex::new(HashMap::new()));

        let config_reply: Value = serde_json::from_str(
            &handle_incoming_lsp_message(
                r#"{"jsonrpc":"2.0","id":0,"method":"workspace/configuration","params":{"items":[{"section":"rust-analyzer"},{"section":"other"}]}}"#,
                &diagnostics,
                &pending,
            )
            .expect("configuration reply"),
        )
        .expect("valid json");
        assert_eq!(config_reply["id"], 0);
        assert_eq!(config_reply["result"], json!([null, null]));

        let refresh_reply: Value = serde_json::from_str(
            &handle_incoming_lsp_message(
                r#"{"jsonrpc":"2.0","id":1,"method":"workspace/diagnostic/refresh"}"#,
                &diagnostics,
                &pending,
            )
            .expect("refresh reply"),
        )
        .expect("valid json");
        assert_eq!(refresh_reply["id"], 1);
        assert!(refresh_reply["result"].is_null());

        let unknown_reply: Value = serde_json::from_str(
            &handle_incoming_lsp_message(
                r#"{"jsonrpc":"2.0","id":2,"method":"custom/unknown"}"#,
                &diagnostics,
                &pending,
            )
            .expect("unknown method reply"),
        )
        .expect("valid json");
        assert_eq!(unknown_reply["error"]["code"], -32601);
    }

    #[tokio::test]
    async fn test_completion_extracts_text_edit_and_strips_snippets() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(20u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":20,"result":{"isIncomplete":true,"items":[{"label":"println!(…)","kind":3,"detail":"macro_rules! println","textEdit":{"range":{"start":{"line":1,"character":4},"end":{"line":1,"character":6}},"newText":"println!($0)"}}]}}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed completions")
            .expect("rpc ok");
        let items = decode_completion_result(&result);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].label, "println!(…)");
        assert_eq!(items[0].insert_text.as_deref(), Some("println!()"));
    }

    #[test]
    fn test_strip_snippet_placeholders() {
        assert_eq!(strip_snippet_placeholders("println!($0)"), "println!()");
        assert_eq!(
            strip_snippet_placeholders("foo(${1:bar}, ${2:baz})$0"),
            "foo(bar, baz)"
        );
        assert_eq!(strip_snippet_placeholders("plain"), "plain");
        assert_eq!(strip_snippet_placeholders("a\\$0b"), "a$0b");
    }

    #[tokio::test]
    async fn test_request_formatting_fails_when_not_ready() {
        let client = LspClient::new("/workspace".to_string());
        let err = client
            .request_formatting("/workspace/src/main.rs")
            .await
            .expect_err("formatting while stopped must fail");
        assert!(err.to_string().contains("not ready"), "{err}");
    }

    #[test]
    fn test_lsp_language_id_mapping() {
        assert_eq!(lsp_language_id("/p/src/main.rs"), "rust");
        assert_eq!(lsp_language_id("/p/Cargo.toml"), "toml");
        assert_eq!(lsp_language_id("/p/README.md"), "markdown");
        assert_eq!(lsp_language_id("/p/config.json"), "json");
        assert_eq!(lsp_language_id("/p/notes.txt"), "plaintext");
    }

    #[test]
    fn test_a_path_with_spaces_round_trips_through_the_uri() {
        let path = "/workspace/my project/src/main.rs";

        let uri = file_uri(path);

        assert!(
            uri.starts_with("file:///workspace/my%20project/"),
            "the URI is percent-encoded: {uri}"
        );
        assert_eq!(path_from_uri(&uri), path);
    }

    #[test]
    fn test_publish_diagnostics_updates_the_file_map() {
        let diagnostics = DiagnosticsHub::new();
        let pending = Arc::new(Mutex::new(HashMap::new()));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"file:///workspace/src/main.rs","diagnostics":[{"range":{"start":{"line":0,"character":1},"end":{"line":1,"character":2}},"severity":1,"message":"boom"}]}}"#,
            &diagnostics,
            &pending,
        );

        let list = diagnostics.snapshot("/workspace/src/main.rs");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].range.start, TextPosition::new(1, 2));
        assert_eq!(list[0].range.end, TextPosition::new(2, 3));
        assert_eq!(list[0].severity, LspDiagnosticSeverity::Error);
        assert_eq!(list[0].message, "boom");
    }

    #[test]
    fn test_malformed_and_incomplete_messages_are_ignored() {
        let diagnostics = DiagnosticsHub::new();
        let pending = Arc::new(Mutex::new(HashMap::new()));

        for raw in [
            "{not json",
            // The notification carries no diagnostics array.
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"file:///workspace/src/main.rs"}}"#,
            // The params are not an object.
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":[]}"#,
        ] {
            handle_incoming_lsp_message(raw, &diagnostics, &pending);
        }

        assert!(
            diagnostics.snapshot("/workspace/src/main.rs").is_empty(),
            "nothing may be recorded for an incomplete message"
        );
    }

    #[test]
    fn test_one_malformed_diagnostic_does_not_drop_the_others() {
        let diagnostics = DiagnosticsHub::new();
        let pending = Arc::new(Mutex::new(HashMap::new()));

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"file:///workspace/src/main.rs","diagnostics":[
                {"range":{"start":{"line":0,"character":1},"end":{"line":1,"character":2}},"severity":1,"message":"good"},
                {"message":"no range"},
                {"range":{"start":{"line":2,"character":1},"end":{"line":3,"character":2}},"severity":2,"message":"also good"}
            ]}}"#,
            &diagnostics,
            &pending,
        );

        let list = diagnostics.snapshot("/workspace/src/main.rs");
        // The invalid diagnostic is skipped, the valid ones are kept.
        assert_eq!(list.len(), 2);
        assert_eq!(list[0].message, "good");
        assert_eq!(list[1].message, "also good");
        assert_eq!(list[1].severity, LspDiagnosticSeverity::Warning);
    }

    #[tokio::test]
    async fn test_one_malformed_completion_item_does_not_drop_the_others() {
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(5u64, sender)])));
        let diagnostics = DiagnosticsHub::new();

        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":5,"result":[{"label":"main","kind":3},{"kind":9}]}"#,
            &diagnostics,
            &pending,
        );

        let result = receiver
            .await
            .expect("the routed completions")
            .expect("rpc ok");
        let items = decode_completion_result(&result);
        // The item without a label is skipped, the valid one is kept.
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].label, "main");
        assert_eq!(items[0].kind, LspCompletionKind::Function);
    }

    #[test]
    fn test_a_malformed_diagnostic_message_never_clears_the_previous_ones() {
        let previous = LspDiagnostic {
            file_path: "/workspace/src/main.rs".to_string(),
            range: TextRange::new(TextPosition::new(1, 1), TextPosition::new(1, 2)),
            severity: LspDiagnosticSeverity::Error,
            message: "kept".to_string(),
            source: None,
            code: None,
        };
        let diagnostics = DiagnosticsHub::new();
        diagnostics.publish("/workspace/src/main.rs".to_string(), vec![previous]);
        let pending = Arc::new(Mutex::new(HashMap::new()));

        for raw in [
            // No URI.
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"diagnostics":[{"message":"no range"}]}}"#,
            // No diagnostics array.
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"file:///workspace/src/main.rs"}}"#,
            // Every diagnostic is malformed.
            r#"{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"file:///workspace/src/main.rs","diagnostics":[{"message":"no range"}]}}"#,
        ] {
            handle_incoming_lsp_message(raw, &diagnostics, &pending);
        }

        let list = diagnostics.snapshot("/workspace/src/main.rs");
        assert_eq!(list.len(), 1);
        assert_eq!(list[0].message, "kept");
    }

    #[tokio::test]
    async fn test_the_completion_fallback_handles_a_list_and_a_missing_result() {
        let diagnostics = DiagnosticsHub::new();

        // The CompletionList form with one malformed item.
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(6u64, sender)])));
        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":6,"result":{"items":[{"label":"main"},{"kind":9}]}}"#,
            &diagnostics,
            &pending,
        );
        let result = receiver
            .await
            .expect("the routed completions")
            .expect("rpc ok");
        let items = decode_completion_result(&result);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].label, "main");
        assert!(
            pending.lock().is_empty(),
            "the channel of the request is consumed"
        );

        // A result that is neither an array nor a list yields no items.
        let (sender, receiver) = oneshot::channel();
        let pending = Arc::new(Mutex::new(HashMap::from([(7u64, sender)])));
        handle_incoming_lsp_message(
            r#"{"jsonrpc":"2.0","id":7,"result":42}"#,
            &diagnostics,
            &pending,
        );
        let result = receiver
            .await
            .expect("the routed completions")
            .expect("rpc ok");
        assert!(decode_completion_result(&result).is_empty());
        assert!(
            pending.lock().is_empty(),
            "the channel of the request is consumed"
        );
    }

    /// A writer that answers an initialize request with a refusal.
    struct RefusingWriter {
        pending: PendingRequests,
    }

    impl AsyncWrite for RefusingWriter {
        fn poll_write(
            self: Pin<&mut Self>,
            _cx: &mut Context<'_>,
            buf: &[u8],
        ) -> Poll<std::io::Result<usize>> {
            let body = buf
                .windows(4)
                .position(|window| window == b"\r\n\r\n")
                .map_or(buf, |end| &buf[end + 4..]);
            let request: Value = serde_json::from_slice(body).expect("the framed request");
            let id = request["id"].as_u64().expect("the request id");
            let sender = self
                .pending
                .lock()
                .remove(&id)
                .expect("the registered initialize channel");
            sender
                .send(Err(RpcError {
                    code: Some(-32603),
                    message: "refused".to_string(),
                }))
                .expect("the initialize answer");
            Poll::Ready(Ok(buf.len()))
        }

        fn poll_flush(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }

        fn poll_shutdown(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }
    }

    #[tokio::test]
    async fn test_a_refused_initialize_is_reported_as_crashed() {
        let client = LspClient::new("/workspace".to_string());
        let pending = Arc::clone(&client.pending_requests);
        *client.writer.lock().await = Some(Box::new(RefusingWriter {
            pending: Arc::clone(&pending),
        }));

        let result = client.initialize().await;

        assert!(result.is_err(), "a refused initialize is an error");
        assert_eq!(client.status(), LspServerStatus::Crashed);
        assert!(
            pending.lock().is_empty(),
            "the initialize channel is cleaned up"
        );
    }

    #[tokio::test]
    async fn test_a_stalled_writer_times_out() {
        let result = with_write_timeout_for(
            Duration::from_millis(10),
            std::future::pending::<Result<()>>(),
        )
        .await;

        assert!(
            result.is_err(),
            "a writer that never accepts data times out"
        );
    }

    /// A writer that records every byte the client sends.
    struct RecordingWriter {
        written: Arc<Mutex<Vec<u8>>>,
    }

    impl AsyncWrite for RecordingWriter {
        fn poll_write(
            self: Pin<&mut Self>,
            _cx: &mut Context<'_>,
            buf: &[u8],
        ) -> Poll<std::io::Result<usize>> {
            self.written.lock().extend_from_slice(buf);
            Poll::Ready(Ok(buf.len()))
        }

        fn poll_flush(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }

        fn poll_shutdown(self: Pin<&mut Self>, _cx: &mut Context<'_>) -> Poll<std::io::Result<()>> {
            Poll::Ready(Ok(()))
        }
    }

    #[tokio::test]
    async fn test_concurrent_changes_are_written_in_version_order() {
        let client = LspClient::new("/workspace".to_string());
        let written = Arc::new(Mutex::new(Vec::new()));
        *client.writer.lock().await = Some(Box::new(RecordingWriter {
            written: Arc::clone(&written),
        }));

        let _ = tokio::join!(
            client.did_change("/workspace/src/main.rs", "first"),
            client.did_change("/workspace/src/main.rs", "second"),
            client.did_change("/workspace/src/main.rs", "third"),
        );

        let bytes = written.lock().clone();
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(&bytes[..]);
        let mut methods = Vec::new();
        let mut versions = Vec::new();
        let mut texts = Vec::new();
        while let Some(raw) = codec.decode(&mut buffer).expect("the frames are valid") {
            let value: Value = serde_json::from_str(&raw).expect("the frame is a JSON message");
            let method = value["method"].as_str().expect("a method").to_string();
            versions.push(
                value["params"]["textDocument"]["version"]
                    .as_i64()
                    .expect("a version"),
            );
            let text = if method == "textDocument/didOpen" {
                value["params"]["textDocument"]["text"].as_str()
            } else {
                value["params"]["contentChanges"][0]["text"].as_str()
            }
            .expect("a text")
            .to_string();
            methods.push(method);
            texts.push(text);
        }

        assert_eq!(versions, vec![1, 2, 3]);
        assert_eq!(methods[0], "textDocument/didOpen");
        assert_eq!(methods[1], "textDocument/didChange");
        assert_eq!(methods[2], "textDocument/didChange");
        texts.sort();
        assert_eq!(texts, vec!["first", "second", "third"]);
    }

    fn decode_frames(bytes: &[u8]) -> Vec<Value> {
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(bytes);
        let mut messages = Vec::new();
        while let Some(raw) = codec.decode(&mut buffer).expect("valid LSP frame") {
            messages.push(serde_json::from_str(&raw).expect("valid JSON-RPC payload"));
        }
        messages
    }

    #[tokio::test]
    async fn test_timed_out_request_cleans_up_and_sends_cancel() {
        let client = LspClient::new("/workspace".to_string());
        client.mark_starting();
        client.mark_ready();
        let written = Arc::new(Mutex::new(Vec::new()));
        *client.writer.lock().await = Some(Box::new(RecordingWriter {
            written: Arc::clone(&written),
        }));

        let result = client
            .send_typed_request("textDocument/hover", json!({}), Duration::from_millis(15))
            .await;

        assert!(result.is_err(), "request should time out");
        assert!(client.pending_requests.lock().is_empty());

        // Give the spawned `$/cancelRequest` task a moment to write.
        let deadline = tokio::time::Instant::now() + Duration::from_secs(1);
        let mut saw_cancel = false;
        while tokio::time::Instant::now() < deadline {
            let messages = decode_frames(&written.lock());
            if let Some(req_id) = messages
                .iter()
                .find(|m| m["method"] == "textDocument/hover")
                .and_then(|m| m["id"].as_u64())
                && messages
                    .iter()
                    .any(|m| m["method"] == "$/cancelRequest" && m["params"]["id"] == req_id)
            {
                saw_cancel = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        assert!(saw_cancel, "timed-out request must emit $/cancelRequest");
    }

    #[tokio::test]
    async fn test_dropped_request_future_cleans_up_and_sends_cancel() {
        let client = LspClient::new("/workspace".to_string());
        client.mark_starting();
        client.mark_ready();
        let written = Arc::new(Mutex::new(Vec::new()));
        *client.writer.lock().await = Some(Box::new(RecordingWriter {
            written: Arc::clone(&written),
        }));

        {
            let fut = client.send_typed_request(
                "textDocument/definition",
                json!({}),
                Duration::from_secs(30),
            );
            tokio::pin!(fut);
            // Poll until the request has been written and entered the await.
            let _ = tokio::time::timeout(Duration::from_millis(20), &mut fut).await;
        }

        assert!(
            client.pending_requests.lock().is_empty(),
            "dropping the request future must remove its pending entry"
        );

        let deadline = tokio::time::Instant::now() + Duration::from_secs(1);
        let mut saw_cancel = false;
        while tokio::time::Instant::now() < deadline {
            let messages = decode_frames(&written.lock());
            if let Some(req_id) = messages
                .iter()
                .find(|m| m["method"] == "textDocument/definition")
                .and_then(|m| m["id"].as_u64())
                && messages
                    .iter()
                    .any(|m| m["method"] == "$/cancelRequest" && m["params"]["id"] == req_id)
            {
                saw_cancel = true;
                break;
            }
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        assert!(
            saw_cancel,
            "dropped request future must emit $/cancelRequest"
        );
    }

    #[tokio::test]
    async fn test_stop_sends_shutdown_and_exit_when_ready() {
        let client = LspClient::new("/workspace".to_string());
        client.mark_starting();
        client.mark_ready();
        let written = Arc::new(Mutex::new(Vec::new()));
        *client.writer.lock().await = Some(Box::new(RecordingWriter {
            written: Arc::clone(&written),
        }));

        // Drive shutdown timeout quickly by closing once we inspect, or wait
        // for the bounded 1s shutdown timeout.
        client.stop().await.expect("stop succeeds");

        let messages = decode_frames(&written.lock());
        let methods: Vec<&str> = messages
            .iter()
            .filter_map(|m| m["method"].as_str())
            .collect();
        assert_eq!(methods, vec!["shutdown", "exit"]);
        assert_eq!(client.status(), LspServerStatus::Stopped);
        assert!(client.pending_requests.lock().is_empty());
    }

    #[tokio::test]
    async fn test_did_close_and_concurrent_did_change_never_emit_change_after_close() {
        let client = LspClient::new("/workspace".to_string());
        let written = Arc::new(Mutex::new(Vec::new()));
        *client.writer.lock().await = Some(Box::new(RecordingWriter {
            written: Arc::clone(&written),
        }));
        let file = "/workspace/src/main.rs";
        client.did_open(file, "fn main() {}").await.expect("open");
        written.lock().clear();

        let _ = tokio::join!(
            client.did_close(file),
            client.did_change(file, "fn main() { let x = 1; }"),
        );

        let messages = decode_frames(&written.lock());
        let methods: Vec<&str> = messages
            .iter()
            .filter_map(|m| m["method"].as_str())
            .collect();
        if let Some(close_idx) = methods.iter().position(|m| *m == "textDocument/didClose")
            && let Some(after) = methods.get(close_idx + 1)
        {
            assert_eq!(
                *after, "textDocument/didOpen",
                "any edit after didClose must reopen instead of sending didChange: {methods:?}"
            );
        }
    }

    #[test]
    fn test_signature_help_utf16_parameter_label_slicing() {
        // `→` is 3 UTF-8 bytes but 1 UTF-16 code unit; `😀` is 4 UTF-8 bytes
        // and 2 UTF-16 code units.
        let label = "fn f(a: &str /* →😀 */, b: i32)";
        let b_start: usize = label[..label.find("b: i32").expect("param b")]
            .chars()
            .map(char::len_utf16)
            .sum();
        let b_end = b_start + "b: i32".encode_utf16().count();
        let payload = json!({
            "signatures": [{
                "label": label,
                "parameters": [{ "label": [b_start, b_end] }]
            }],
            "activeSignature": 0,
            "activeParameter": 0
        });

        let sig = parse_signature_help_response(&payload).expect("signature help");
        assert_eq!(sig.parameters, vec!["b: i32".to_string()]);
    }

    #[test]
    fn test_line_utf16_len_handles_long_and_unicode_lines() {
        let long_line = "x".repeat(2500);
        let text = format!("a😀b\n{long_line}\n");
        assert_eq!(line_utf16_len(&text, 1), Some(4));
        assert_eq!(line_utf16_len(&text, 2), Some(2500));
        assert_eq!(line_utf16_len(&text, 3), None);
    }

    #[test]
    fn test_pulled_diagnostics_unchanged_preserves_existing_and_caches_result_id() {
        let diagnostics = DiagnosticsHub::new();
        diagnostics.open();
        let result_ids = Arc::new(Mutex::new(HashMap::new()));
        let file = "/workspace/src/main.rs";

        let full = json!({
            "kind": "full",
            "resultId": "rev-42",
            "items": [{
                "range": {
                    "start": { "line": 0, "character": 0 },
                    "end": { "line": 0, "character": 3 }
                },
                "severity": 1,
                "message": "kept diagnostic"
            }]
        });
        apply_pulled_diagnostics(file, &full, &result_ids, &diagnostics);
        assert_eq!(
            result_ids.lock().get(file).map(String::as_str),
            Some("rev-42")
        );
        assert_eq!(diagnostics.snapshot(file).len(), 1);

        let unchanged = json!({
            "kind": "unchanged",
            "resultId": "rev-43"
        });
        apply_pulled_diagnostics(file, &unchanged, &result_ids, &diagnostics);
        assert_eq!(
            result_ids.lock().get(file).map(String::as_str),
            Some("rev-43")
        );
        assert_eq!(diagnostics.snapshot(file).len(), 1);
        assert_eq!(diagnostics.snapshot(file)[0].message, "kept diagnostic");

        let params = build_diagnostic_pull_params(file, Some("rev-43"));
        assert_eq!(params["previousResultId"], "rev-43");
    }
}
