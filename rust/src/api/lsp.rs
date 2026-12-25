use anyhow::{Result, anyhow};

pub use rustdroid_lsp_client::models::{
    LspCodeAction, LspCompletionItem, LspCompletionKind, LspDiagnostic, LspDiagnosticSeverity,
    LspDiagnosticsUpdate, LspDocumentHighlight, LspDocumentSymbol, LspFileEdit, LspHoverInfo,
    LspInlayHint, LspLocation, LspSemanticTokenData, LspSemanticTokensResult, LspSignatureHelp,
    LspTextEdit,
};

use crate::{
    frb_generated::StreamSink,
    lsp::{init_lsp_client, lsp_client, stop_lsp_client},
};
use rustdroid_lsp_client::models::LspServerStatus;
use rustdroid_runtime::text::{TextPosition, TextRange};

#[flutter_rust_bridge::frb(mirror(LspCompletionKind))]
pub enum _LspCompletionKind {
    Text = 1,
    Method = 2,
    Function = 3,
    Constructor = 4,
    Field = 5,
    Variable = 6,
    Class = 7,
    Interface = 8,
    Module = 9,
    Property = 10,
    Unit = 11,
    Value = 12,
    Enum = 13,
    Keyword = 14,
    Snippet = 15,
    Color = 16,
    File = 17,
    Reference = 18,
    Folder = 19,
    EnumMember = 20,
    Constant = 21,
    Struct = 22,
    Event = 23,
    Operator = 24,
    TypeParameter = 25,
}

#[flutter_rust_bridge::frb(mirror(LspCompletionItem))]
pub struct _LspCompletionItem {
    pub label: String,
    pub kind: LspCompletionKind,
    pub detail: Option<String>,
    pub documentation: Option<String>,
    pub insert_text: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(LspDiagnosticSeverity))]
pub enum _LspDiagnosticSeverity {
    Error = 1,
    Warning = 2,
    Information = 3,
    Hint = 4,
}

#[flutter_rust_bridge::frb(mirror(LspDiagnostic))]
pub struct _LspDiagnostic {
    pub file_path: String,
    pub range: TextRange,
    pub severity: LspDiagnosticSeverity,
    pub message: String,
    pub source: Option<String>,
    pub code: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(LspDiagnosticsUpdate))]
pub struct _LspDiagnosticsUpdate {
    pub file_path: String,
    pub diagnostics: Vec<LspDiagnostic>,
}

#[flutter_rust_bridge::frb(mirror(LspHoverInfo))]
pub struct _LspHoverInfo {
    pub markdown: String,
    pub range: Option<TextRange>,
}

#[flutter_rust_bridge::frb(mirror(LspLocation))]
pub struct _LspLocation {
    pub file_path: String,
    pub range: TextRange,
}

#[flutter_rust_bridge::frb(mirror(LspTextEdit))]
pub struct _LspTextEdit {
    pub range: TextRange,
    pub new_text: String,
}

#[flutter_rust_bridge::frb(mirror(LspFileEdit))]
pub struct _LspFileEdit {
    pub file_path: String,
    pub edits: Vec<LspTextEdit>,
}

#[flutter_rust_bridge::frb(mirror(LspCodeAction))]
pub struct _LspCodeAction {
    pub title: String,
    pub kind: Option<String>,
    pub is_preferred: bool,
    pub edits: Vec<LspFileEdit>,
}

#[flutter_rust_bridge::frb(mirror(LspSignatureHelp))]
pub struct _LspSignatureHelp {
    pub label: String,
    pub documentation: Option<String>,
    pub parameters: Vec<String>,
    pub active_parameter: Option<u32>,
}

#[flutter_rust_bridge::frb(mirror(LspDocumentSymbol))]
pub struct _LspDocumentSymbol {
    pub name: String,
    pub detail: Option<String>,
    pub kind: u32,
    pub range: TextRange,
    pub selection_range: TextRange,
    pub children: Vec<LspDocumentSymbol>,
}

#[flutter_rust_bridge::frb(mirror(LspDocumentHighlight))]
pub struct _LspDocumentHighlight {
    pub range: TextRange,
    pub kind: u32,
}

#[flutter_rust_bridge::frb(mirror(LspInlayHint))]
pub struct _LspInlayHint {
    pub position: TextPosition,
    pub label: String,
    pub kind: u32,
}

#[flutter_rust_bridge::frb(mirror(LspSemanticTokenData))]
pub struct _LspSemanticTokenData {
    pub line: u32,
    pub start_char: u32,
    pub length: u32,
    pub token_type: u32,
    pub token_modifiers: u32,
}

#[flutter_rust_bridge::frb(mirror(LspSemanticTokensResult))]
pub struct _LspSemanticTokensResult {
    pub legend_types: Vec<String>,
    pub legend_modifiers: Vec<String>,
    pub tokens: Vec<LspSemanticTokenData>,
}

/// Start the rust-analyzer language server client for `project_root`.
///
/// # Errors
///
/// Returns an error when `rust-analyzer` cannot be found, started, or
/// initialized. [`get_lsp_status`] reports the failed server as `crashed`.
pub async fn start_lsp_server(project_root: String) -> Result<()> {
    init_lsp_client(project_root).await
}

/// Stop the rust-analyzer language server client.
///
/// The client is removed from the global registry and the registries of the
/// server are cleared; the client itself is freed once no in-flight request
/// still holds it.
///
/// # Errors
///
/// The current implementation always succeeds: the errors of killing and
/// waiting for the language server are not reported.
pub async fn stop_lsp_server() -> Result<()> {
    stop_lsp_client().await
}

/// Query the current status of rust-analyzer ("stopped", "starting", "ready", "crashed").
#[must_use]
pub fn get_lsp_status() -> String {
    if let Some(client) = lsp_client() {
        return match client.status() {
            LspServerStatus::Stopped => "stopped".to_string(),
            LspServerStatus::Starting => "starting".to_string(),
            LspServerStatus::Ready => "ready".to_string(),
            LspServerStatus::Crashed => "crashed".to_string(),
        };
    }
    "stopped".to_string()
}

/// Send textDocument/didOpen notification to LSP.
///
/// # Errors
///
/// Returns an error when the notification cannot be sent.
pub async fn lsp_did_open(file_path: String, text: String) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.did_open(&file_path, &text).await;
    }
    Ok(())
}

/// Send textDocument/didChange notification to LSP.
///
/// # Errors
///
/// Returns an error when the notification cannot be sent.
pub async fn lsp_did_change(file_path: String, text: String) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.did_change(&file_path, &text).await;
    }
    Ok(())
}

/// Send textDocument/didSave notification to LSP.
///
/// # Errors
///
/// Returns an error when the notification cannot be sent.
pub async fn lsp_did_save(file_path: String) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.did_save(&file_path).await;
    }
    Ok(())
}

/// Send textDocument/didClose notification to LSP.
///
/// # Errors
///
/// Returns an error when the notification cannot be sent.
pub async fn lsp_did_close(file_path: String) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.did_close(&file_path).await;
    }
    Ok(())
}

/// Request autocompletion items at cursor position (line, col).
///
/// # Errors
///
/// Returns an error when the client is not initialised; a failed request
/// yields an empty result.
pub async fn lsp_request_completions(
    file_path: String,
    line: u32,
    col: u32,
) -> Result<Vec<LspCompletionItem>> {
    if let Some(client) = lsp_client() {
        return client.request_completions(&file_path, line, col).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request document formatting edits from LSP.
///
/// # Errors
///
/// Returns an error when the client is not initialised; a failed request
/// yields an empty result.
pub async fn lsp_request_formatting(file_path: String) -> Result<String> {
    if let Some(client) = lsp_client() {
        return client.request_formatting(&file_path).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Stream the complete diagnostics snapshot of each file the server publishes.
///
/// The stream ends when the server stops or crashes. It must be subscribed
/// again after a restart.
///
/// # Errors
///
/// This function never returns an error: a missing server yields an empty
/// stream and delivery failures end only that subscription.
pub async fn stream_lsp_diagnostics(sink: StreamSink<LspDiagnosticsUpdate>) -> Result<()> {
    let Some(client) = lsp_client() else {
        return Ok(());
    };
    let Some((id, mut updates)) = client.subscribe_diagnostics() else {
        return Ok(());
    };
    while let Some(update) = updates.recv().await {
        if sink.add(update).is_err() {
            break;
        }
    }
    client.unsubscribe_diagnostics(id);
    Ok(())
}

/// Pull live diagnostics for `file_path` via `textDocument/diagnostic`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_diagnostics(file_path: String) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.request_diagnostics(&file_path).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request hover documentation at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_hover(
    file_path: String,
    line: u32,
    col: u32,
) -> Result<Option<LspHoverInfo>> {
    if let Some(client) = lsp_client() {
        return client.request_hover(&file_path, line, col).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request quick fixes and refactors for `range` in `file_path`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_code_actions(
    file_path: String,
    range: TextRange,
    diagnostics: Vec<LspDiagnostic>,
) -> Result<Vec<LspCodeAction>> {
    if let Some(client) = lsp_client() {
        return client
            .request_code_actions(&file_path, range, diagnostics)
            .await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request signature help at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_signature_help(
    file_path: String,
    line: u32,
    col: u32,
) -> Result<Option<LspSignatureHelp>> {
    if let Some(client) = lsp_client() {
        return client.request_signature_help(&file_path, line, col).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request go-to-definition locations at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_definition(
    file_path: String,
    line: u32,
    col: u32,
) -> Result<Vec<LspLocation>> {
    if let Some(client) = lsp_client() {
        return client.request_definition(&file_path, line, col).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request find-references locations at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_references(
    file_path: String,
    line: u32,
    col: u32,
    include_declaration: bool,
) -> Result<Vec<LspLocation>> {
    if let Some(client) = lsp_client() {
        return client
            .request_references(&file_path, line, col, include_declaration)
            .await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request workspace edits to rename the symbol at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_rename(
    file_path: String,
    line: u32,
    col: u32,
    new_name: String,
) -> Result<Vec<LspFileEdit>> {
    if let Some(client) = lsp_client() {
        return client
            .request_rename(&file_path, line, col, &new_name)
            .await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request outline symbols for `file_path`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_document_symbols(file_path: String) -> Result<Vec<LspDocumentSymbol>> {
    if let Some(client) = lsp_client() {
        return client.request_document_symbols(&file_path).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request same-file occurrence highlights at 1-based `(line, col)`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_document_highlights(
    file_path: String,
    line: u32,
    col: u32,
) -> Result<Vec<LspDocumentHighlight>> {
    if let Some(client) = lsp_client() {
        return client
            .request_document_highlights(&file_path, line, col)
            .await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request inlay hints for 1-based line range `[start_line, end_line]`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_inlay_hints(
    file_path: String,
    start_line: u32,
    end_line: u32,
) -> Result<Vec<LspInlayHint>> {
    if let Some(client) = lsp_client() {
        return client
            .request_inlay_hints(&file_path, start_line, end_line)
            .await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Request decoded semantic tokens for `file_path`.
///
/// # Errors
///
/// Returns an error when the client is not initialized or the request fails.
pub async fn lsp_request_semantic_tokens(
    file_path: String,
) -> Result<Option<LspSemanticTokensResult>> {
    if let Some(client) = lsp_client() {
        return client.request_semantic_tokens(&file_path).await;
    }
    Err(anyhow!("LSP client not initialized"))
}

/// Reload `settings.toml` and push `workspace/didChangeConfiguration` live.
///
/// # Errors
///
/// Returns an error when sending the notification fails.
pub async fn lsp_reload_config() -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.reload_config().await;
    }
    Ok(())
}

/// Trigger an on-demand `rust-analyzer/runFlycheck` notification.
///
/// # Errors
///
/// Returns an error when the client is not initialized or sending fails.
pub async fn lsp_run_flycheck(file_path: Option<String>) -> Result<()> {
    if let Some(client) = lsp_client() {
        return client.run_flycheck(file_path.as_deref()).await;
    }
    Err(anyhow!("LSP client not initialized"))
}
