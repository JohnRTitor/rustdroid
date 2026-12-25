use {
    parking_lot::Mutex,
    std::collections::{HashMap, HashSet},
    tokio::sync::mpsc::{UnboundedReceiver, UnboundedSender, unbounded_channel},
};

use super::models::{LspDiagnostic, LspDiagnosticsUpdate};

/// The diagnostics of one server and the streams subscribed to them.
///
/// Diagnostics come from two independent sources:
/// - `pushed`: `textDocument/publishDiagnostics` (usually `rustc`/`clippy`
///   flycheck results from disk).
/// - `pulled`: `textDocument/diagnostic` (live in-memory `rust-analyzer`
///   diagnostics for unsaved buffers).
///
/// Merging both layers keeps unsaved-buffer errors visible without letting
/// flycheck clobber them, and allows clearing stale `pushed` diagnostics as
/// soon as the user edits a file.
pub(crate) struct DiagnosticsHub {
    state: Mutex<HubState>,
}

struct HubState {
    closed: bool,
    next_id: u64,
    pushed: HashMap<String, Vec<LspDiagnostic>>,
    pulled: HashMap<String, Vec<LspDiagnostic>>,
    subscribers: HashMap<u64, UnboundedSender<LspDiagnosticsUpdate>>,
}

impl DiagnosticsHub {
    pub(crate) fn new() -> Self {
        Self {
            state: Mutex::new(HubState {
                closed: false,
                next_id: 1,
                pushed: HashMap::new(),
                pulled: HashMap::new(),
                subscribers: HashMap::new(),
            }),
        }
    }

    /// Reopens the hub for a fresh server process.
    pub(crate) fn open(&self) {
        let mut state = self.state.lock();
        state.closed = false;
        state.pushed.clear();
        state.pulled.clear();
    }

    /// Stores `diagnostics` as the pushed (`publishDiagnostics`) snapshot of
    /// `file_path` and emits the merged snapshot for subscribers.
    pub(crate) fn publish(&self, file_path: String, diagnostics: Vec<LspDiagnostic>) {
        let mut state = self.state.lock();
        if state.closed {
            return;
        }
        state.pushed.insert(file_path.clone(), diagnostics);
        emit_merged(&mut state, file_path);
    }

    /// Stores `diagnostics` as the pulled (`textDocument/diagnostic`) snapshot
    /// of `file_path` and emits the merged snapshot for subscribers.
    pub(crate) fn publish_pulled(&self, file_path: String, diagnostics: Vec<LspDiagnostic>) {
        let mut state = self.state.lock();
        if state.closed {
            return;
        }
        state.pulled.insert(file_path.clone(), diagnostics);
        emit_merged(&mut state, file_path);
    }

    /// Clears stale pushed (`rustc`/flycheck) diagnostics for `file_path`
    /// while preserving live pulled diagnostics.
    pub(crate) fn clear_pushed(&self, file_path: &str) {
        let mut state = self.state.lock();
        if state.closed {
            return;
        }
        if state.pushed.remove(file_path).is_some() {
            emit_merged(&mut state, file_path.to_string());
        }
    }

    /// Clears both layers for `file_path` and tells subscribers it has no
    /// problems.
    pub(crate) fn clear(&self, file_path: &str) {
        let mut state = self.state.lock();
        if state.closed {
            return;
        }
        state.pushed.remove(file_path);
        state.pulled.remove(file_path);
        let update = LspDiagnosticsUpdate {
            file_path: file_path.to_string(),
            diagnostics: Vec::new(),
        };
        state
            .subscribers
            .retain(|_, sender| sender.send(update.clone()).is_ok());
    }

    /// Registers a stream and queues every current merged snapshot for it.
    ///
    /// Returns `None` when the server is not running.
    pub(crate) fn subscribe(&self) -> Option<(u64, UnboundedReceiver<LspDiagnosticsUpdate>)> {
        let mut state = self.state.lock();
        if state.closed {
            return None;
        }
        let id = state.next_id;
        state.next_id = state.next_id.saturating_add(1);
        let (sender, receiver) = unbounded_channel();
        let mut files: Vec<String> = state
            .pushed
            .keys()
            .chain(state.pulled.keys())
            .cloned()
            .collect();
        files.sort();
        files.dedup();
        for file_path in files {
            let diagnostics = merged_for(&state, &file_path);
            let _ = sender.send(LspDiagnosticsUpdate {
                file_path,
                diagnostics,
            });
        }
        state.subscribers.insert(id, sender);
        Some((id, receiver))
    }

    pub(crate) fn unsubscribe(&self, id: u64) {
        self.state.lock().subscribers.remove(&id);
    }

    /// Ends every stream and forgets the snapshots of the stopped server.
    pub(crate) fn close(&self) {
        let mut state = self.state.lock();
        state.closed = true;
        state.pushed.clear();
        state.pulled.clear();
        state.subscribers.clear();
    }

    #[cfg(test)]
    pub(crate) fn snapshot(&self, file_path: &str) -> Vec<LspDiagnostic> {
        let state = self.state.lock();
        merged_for(&state, file_path)
    }
}

fn emit_merged(state: &mut HubState, file_path: String) {
    let diagnostics = merged_for(state, &file_path);
    let update = LspDiagnosticsUpdate {
        file_path,
        diagnostics,
    };
    state
        .subscribers
        .retain(|_, sender| sender.send(update.clone()).is_ok());
}

fn merged_for(state: &HubState, file_path: &str) -> Vec<LspDiagnostic> {
    let mut merged = Vec::new();
    let mut seen = HashSet::new();
    // Pulled live diagnostics come first; pushed flycheck diagnostics fill in
    // anything not already reported identically.
    for list in [state.pulled.get(file_path), state.pushed.get(file_path)]
        .into_iter()
        .flatten()
    {
        for diag in list {
            let key = (
                diag.range.start.line,
                diag.range.start.column,
                diag.range.end.line,
                diag.range.end.column,
                diag.severity.as_str(),
                diag.message.clone(),
            );
            if seen.insert(key) {
                merged.push(diag.clone());
            }
        }
    }
    merged
}

impl Default for DiagnosticsHub {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use {
        crate::models::LspDiagnosticSeverity,
        rustdroid_runtime::text::{TextPosition, TextRange},
    };

    fn diagnostic(message: &str) -> LspDiagnostic {
        LspDiagnostic {
            file_path: "/workspace/src/main.rs".to_string(),
            range: TextRange::new(TextPosition::new(1, 1), TextPosition::new(1, 2)),
            severity: LspDiagnosticSeverity::Error,
            message: message.to_string(),
            source: None,
            code: None,
        }
    }

    #[tokio::test]
    async fn test_subscribe_gets_existing_snapshots_then_newer_updates_in_order() {
        let hub = DiagnosticsHub::new();
        hub.publish("/workspace/src/main.rs".to_string(), vec![diagnostic("old")]);
        let (_id, mut updates) = hub.subscribe().expect("the hub is open");

        assert_eq!(updates.recv().await.expect("the seed").diagnostics[0].message, "old");

        hub.publish("/workspace/src/main.rs".to_string(), vec![diagnostic("new")]);
        assert_eq!(updates.recv().await.expect("the update").diagnostics[0].message, "new");

        hub.clear("/workspace/src/main.rs");
        assert!(updates.recv().await.expect("the clear").diagnostics.is_empty());
    }

    #[tokio::test]
    async fn test_closing_ends_every_subscription() {
        let hub = DiagnosticsHub::new();
        let (_first_id, mut first) = hub.subscribe().expect("the first stream");
        let (_second_id, mut second) = hub.subscribe().expect("the second stream");

        hub.close();

        assert!(first.recv().await.is_none());
        assert!(second.recv().await.is_none());
    }

    #[tokio::test]
    async fn test_a_dropped_subscriber_does_not_break_another() {
        let hub = DiagnosticsHub::new();
        let (_dropped_id, dropped) = hub.subscribe().expect("the dropped stream");
        let (_live_id, mut live) = hub.subscribe().expect("the live stream");
        drop(dropped);

        hub.publish("/workspace/src/main.rs".to_string(), vec![diagnostic("kept")]);

        assert_eq!(live.recv().await.expect("the update").diagnostics[0].message, "kept");
    }

    #[test]
    fn test_pulled_and_pushed_merge_and_clear_pushed_keeps_pulled() {
        let hub = DiagnosticsHub::new();
        let file = "/workspace/src/main.rs".to_string();
        hub.publish_pulled(file.clone(), vec![diagnostic("live syntax")]);
        hub.publish(
            file.clone(),
            vec![diagnostic("live syntax"), diagnostic("flycheck error")],
        );

        let merged = hub.snapshot(&file);
        assert_eq!(merged.len(), 2);
        assert_eq!(merged[0].message, "live syntax");
        assert_eq!(merged[1].message, "flycheck error");

        hub.clear_pushed(&file);
        let after = hub.snapshot(&file);
        assert_eq!(after.len(), 1);
        assert_eq!(after[0].message, "live syntax");
    }
}
