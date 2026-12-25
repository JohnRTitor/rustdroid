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
