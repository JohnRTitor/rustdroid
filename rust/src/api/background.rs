//! Stopping every background session of the IDE.

/// Stops the running Cargo build, every terminal session (local PTY and SSH)
/// and the language server.
///
/// This is the action behind the Stop button of the foreground notification:
/// the Android service cannot reach the Rust sessions directly, so the
/// notification forwards the action to the Dart layer, which calls this.
///
/// Returns the number of terminal sessions that were released.
#[must_use]
pub async fn stop_all_background_work() -> u32 {
    crate::api::build::stop_cargo_build();
    let terminals = rustdroid_terminal::get_terminal_manager().kill_all();
    let _ = crate::lsp::stop_lsp_client().await;
    u32::try_from(terminals).unwrap_or(u32::MAX)
}
