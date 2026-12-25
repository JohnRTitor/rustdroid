//! The logging of the backend.
//!
//! The events are written through `tracing`. On Android they are routed to
//! logcat; on the development host no subscriber is installed, so the events
//! are dropped.
//!
//! `tracing-android` pulls `tracing-subscriber` with its default features, so
//! the minimized feature set of the manifest is overridden on Android: the
//! `fmt` and `ansi` layers are compiled anyway. The subscriber is
//! Android-only, so the host build does not compile it at all.

use std::sync::Once;

/// The tag of the logcat lines.
#[cfg(target_os = "android")]
const LOG_TAG: &str = "RustDroid";

/// Installs the global logger once.
///
/// The function is called at startup; repeated calls are no-ops.
pub fn init() {
    static INIT: Once = Once::new();
    INIT.call_once(|| {
        #[cfg(target_os = "android")]
        {
            use tracing_subscriber::layer::SubscriberExt as _;

            if let Ok(layer) = tracing_android::layer(LOG_TAG) {
                let subscriber = tracing_subscriber::registry().with(layer);
                let _ = tracing::subscriber::set_global_default(subscriber);
            }
        }
    });
}
