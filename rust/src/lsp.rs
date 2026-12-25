//! Process-global language server registry and Android launch hooks.
//!
//! All protocol, transport, codec, and diagnostics logic lives in
//! `rustdroid-lsp-client`.

use {
    parking_lot::Mutex,
    rustdroid_lsp_client::{LspClient, LspLaunchHooks, models::LspServerStatus},
    std::sync::Arc,
};

/// The language server of the app.
///
/// The registry holds an [`Arc`]: a caller clones the handle under the lock
/// and runs the (possibly slow) LSP request after the lock is released, so no
/// request holds the registry lock while it waits for its answer.
static GLOBAL_LSP_CLIENT: Mutex<Option<Arc<LspClient>>> = Mutex::new(None);

/// Serialises startup/replacement calls so concurrent callers cannot spawn
/// duplicate `rust-analyzer` processes while one handshake is in flight.
static STARTUP_LOCK: tokio::sync::Mutex<()> = tokio::sync::Mutex::const_new(());

fn launch_hooks() -> LspLaunchHooks {
    LspLaunchHooks {
        detect_ca_bundle: Some(rustdroid_build::runner::detect_ca_bundle),
        prepare_workspace: Some(|root| {
            Box::pin(async move {
                let _ = rustdroid_build::runner::ensure_android_cargo_config_async(&root).await;
            })
        }),
    }
}

/// Starts (or reuses) the language server client for `project_root`.
///
/// The client is published to the global registry before its handshake begins
/// so status queries report `starting` instead of `stopped`.
///
/// # Errors
///
/// Returns an error when `rust-analyzer` cannot be found, started, or
/// initialized. The failed client remains registered with status `Crashed` so
/// status queries reflect the failure.
pub async fn init_lsp_client(project_root: String) -> anyhow::Result<()> {
    let _startup_guard = STARTUP_LOCK.lock().await;

    // Skip restarting when a client for this exact project is already starting
    // or ready; a stopped or crashed client is replaced.
    if let Some(existing) = lsp_client()
        && existing.project_root == project_root
        && matches!(
            existing.status(),
            LspServerStatus::Starting | LspServerStatus::Ready
        )
    {
        return Ok(());
    }

    let client = Arc::new(LspClient::with_hooks(project_root, launch_hooks()));
    client.mark_starting();

    // Replace and stop the previous server before spawning the new one so two
    // language server processes never compete for the same workspace or target
    // directory, and status queries immediately observe `starting`.
    let previous = GLOBAL_LSP_CLIENT.lock().replace(Arc::clone(&client));
    if let Some(previous) = previous {
        let _ = previous.stop().await;
    }

    client.start().await
}

/// The language server of the app, `None` when it was not started or stopped.
///
/// The registry lock is only held while the handle is cloned.
#[must_use]
pub fn lsp_client() -> Option<Arc<LspClient>> {
    GLOBAL_LSP_CLIENT.lock().as_ref().map(Arc::clone)
}

/// Stops the language server and releases it from the registry.
///
/// # Errors
///
/// The errors of killing and waiting for the language server are not
/// reported: the process is released either way.
pub async fn stop_lsp_client() -> anyhow::Result<()> {
    let client = GLOBAL_LSP_CLIENT.lock().take();
    match client {
        Some(client) => client.stop().await,
        None => Ok(()),
    }
}

#[cfg(test)]
mod tests {
    use {super::*, rustdroid_runtime::test_support::lock_env};

    /// Serialises the tests that read or replace the process-global client.
    static REGISTRY_LOCK: Mutex<()> = Mutex::new(());

    #[allow(
        clippy::await_holding_lock,
        reason = "the registry and environment locks serialise the process-global state for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_init_lsp_client_stops_the_previous_client() {
        let _registry_guard = REGISTRY_LOCK.lock();
        let _env_guard = lock_env();

        let _ = init_lsp_client("/workspace/first".to_string()).await;

        let first_client = lsp_client().expect("the client should be available");

        let _ = init_lsp_client("/workspace/second".to_string()).await;

        assert_eq!(
            first_client.status(),
            LspServerStatus::Stopped,
            "the client of the previous project was not stopped"
        );

        assert_eq!(
            lsp_client()
                .expect("the client should be available")
                .project_root,
            "/workspace/second"
        );

        crate::api::lsp::stop_lsp_server()
            .await
            .expect("the client should stop");
        assert!(
            lsp_client().is_none(),
            "the stopped client must be released"
        );
    }

    #[allow(
        clippy::await_holding_lock,
        reason = "the test serialises the process-global registry, the lock is held for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_a_running_request_does_not_hold_the_registry_lock() {
        let _registry_guard = REGISTRY_LOCK.lock();

        let client = std::sync::Arc::new(LspClient::new("/workspace/lock".to_string()));
        client.mark_starting();
        client.mark_ready();
        *GLOBAL_LSP_CLIENT.lock() = Some(std::sync::Arc::clone(&client));

        let request = tokio::spawn(async move {
            let _ = client
                .request_completions_with_timeout(
                    "/workspace/x.rs",
                    1,
                    1,
                    std::time::Duration::from_millis(600),
                )
                .await;
        });
        tokio::time::sleep(std::time::Duration::from_millis(100)).await;
        assert!(!request.is_finished(), "the request is still waiting");

        assert!(
            GLOBAL_LSP_CLIENT.try_lock().is_some(),
            "the registry lock is held while a request waits"
        );

        request.await.expect("the request ends");
        stop_lsp_client().await.expect("the client stops");
    }

    #[allow(
        clippy::await_holding_lock,
        reason = "the registry and environment locks serialise the process-global state for the whole test on purpose"
    )]
    #[tokio::test]
    async fn test_the_registry_hands_out_shared_handles() {
        let _registry_guard = REGISTRY_LOCK.lock();
        let _env_guard = lock_env();

        let _ = init_lsp_client("/workspace/shared".to_string()).await;

        let first = lsp_client().expect("the client is registered");
        let second = lsp_client().expect("the client is registered");
        assert!(
            std::sync::Arc::ptr_eq(&first, &second),
            "both callers share the client"
        );

        drop(first);
        assert!(lsp_client().is_some(), "the client stays registered");

        stop_lsp_client().await.expect("the client stops");
        assert!(lsp_client().is_none(), "the stopped client is released");
    }
}
