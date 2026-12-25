//! Helpers for the tests of the workspace crates.
//!
//! The module is compiled for the tests of this crate and, with the
//! `test-support` feature, for the tests of the crates that depend on it.

use std::sync::Mutex;

use crate::paths::{AppRuntimePaths, install};

/// Serialises the tests that mutate the process-wide environment.
pub static ENV_LOCK: Mutex<()> = Mutex::new(());

/// Lock the process-wide environment so that concurrent tests cannot observe
/// a temporarily modified variable.
pub fn lock_env() -> std::sync::MutexGuard<'static, ()> {
    ENV_LOCK
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// A temporary, process-wide environment change for a test.
///
/// The process environment is not thread-safe: the guard holds [`ENV_LOCK`]
/// for its whole lifetime and restores the previous value when it is dropped,
/// so no other code that takes the lock observes the temporary value.
pub struct EnvGuard {
    key: &'static str,
    previous: Option<std::ffi::OsString>,
    _lock: std::sync::MutexGuard<'static, ()>,
}

impl EnvGuard {
    /// Sets `key` to `value` until the guard is dropped.
    #[must_use]
    pub fn set(key: &'static str, value: &str) -> Self {
        let lock = lock_env();
        let previous = std::env::var_os(key);
        // SAFETY: the environment is only mutated while `ENV_LOCK` is held
        // and the guard keeps the lock for the whole mutation.
        unsafe { std::env::set_var(key, value) };
        Self {
            key,
            previous,
            _lock: lock,
        }
    }
}

impl Drop for EnvGuard {
    fn drop(&mut self) {
        // SAFETY: `self._lock` is still held, the fields are dropped after
        // this method returns.
        unsafe {
            match &self.previous {
                Some(previous) => std::env::set_var(self.key, previous),
                None => std::env::remove_var(self.key),
            }
        }
    }
}

/// Paths that look like a real installation.
#[must_use]
pub fn sample_paths() -> AppRuntimePaths {
    AppRuntimePaths {
        files_dir: "/app/files".to_string(),
        support_dir: "/app/files".to_string(),
        cache_dir: "/app/cache".to_string(),
        tmp_dir: "/app/cache".to_string(),
        native_lib_dir: "/app/lib".to_string(),
        projects_root: "/app/files/Projects".to_string(),
        external_projects_root: None,
        config_dir: "/app/files/config".to_string(),
        ca_bundle_path: "/app/files/certificates/cacert.pem".to_string(),
    }
}

/// Installs the sample paths unless they are installed already.
///
/// The runtime paths are process global: every test that needs them calls
/// this helper, the first call installs them and the others are no-ops.
pub fn ensure_paths() {
    let _ = install(sample_paths());
}

/// Locks the process-wide environment and restores the default toolchain
/// directory.
///
/// The configured directory is process global like the environment: the
/// returned guard keeps the lock for as long as it is alive, so a test can
/// neither observe nor set the directory concurrently.
pub fn reset_toolchain_dir() -> std::sync::MutexGuard<'static, ()> {
    let guard = lock_env();
    crate::paths::clear_toolchain_dir();
    guard
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_the_env_guard_restores_the_previous_value() {
        const KEY: &str = "RUSTDROID_ENV_GUARD_TEST";
        let ambient = std::env::var_os(KEY);

        {
            let _guard = EnvGuard::set(KEY, "temporary");
            assert_eq!(std::env::var(KEY).ok().as_deref(), Some("temporary"));
        }

        assert_eq!(std::env::var_os(KEY), ambient);
    }
}
