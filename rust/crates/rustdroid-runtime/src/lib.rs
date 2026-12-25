//! The runtime foundation of RustDroid.
//!
//! The crate owns the runtime paths that the platform layer installs at
//! startup, the environment of the child processes (the toolchain `PATH` and
//! `LD_LIBRARY_PATH`) and the non-secret settings in `settings.toml`. It has no
//! dependency on the IDE features, so every other crate can rely on it.

pub mod env;
pub mod fs;
pub mod paths;
pub mod settings;
pub mod text;

#[cfg(any(test, feature = "test-support"))]
pub mod test_support;
