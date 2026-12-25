//! The toolchain directory before the runtime paths are installed.
//!
//! The test lives in an integration test on purpose: the unit tests of the
//! crate share one process where the runtime paths are installed already, so
//! the "not initialized" state can only be observed in a fresh process.

use {
    rustdroid_runtime::paths::{RuntimePathError, set_toolchain_dir},
    std::path::PathBuf,
};

#[test]
fn test_set_toolchain_dir_requires_the_runtime_paths() {
    // No paths are installed in this process.
    assert_eq!(
        set_toolchain_dir(Some(PathBuf::from("/app/files/toolchain"))),
        Err(RuntimePathError::NotInitialized)
    );

    // The default can always be restored.
    assert_eq!(set_toolchain_dir(None), Ok(()));
}
