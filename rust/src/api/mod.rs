// The bridge API takes owned values: flutter_rust_bridge moves them across
// the Dart boundary and the wrappers hand them to the implementation.
#![expect(
    clippy::needless_pass_by_value,
    reason = "owned values are required by the flutter_rust_bridge API"
)]

pub mod background;
pub mod build;
pub mod editor;
pub mod git;
pub mod http_client;
pub mod lsp;
pub mod project;
pub mod runtime;
pub mod search;
pub mod settings;
pub mod terminal;
pub mod toolchain;

/// Entry point called by `RustLib.init()` on the Dart side. Keep it declared —
/// `flutter_rust_bridge.yaml` points at `crate::api`, and the generated
/// `frb_generated.rs` refers to `init_app` by name.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    // Default utilities - feel free to customize
    flutter_rust_bridge::setup_default_user_utils();
    // The log of the backend is installed once, before any other call.
    crate::logging::init();
}
