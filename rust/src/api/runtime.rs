use std::path::PathBuf;

use anyhow::Result;

pub use rustdroid_runtime::{
    paths::AppRuntimePaths,
    text::{TextPosition, TextRange},
};

use rustdroid_runtime::paths;

/// The Dart view of [`TextPosition`].
#[flutter_rust_bridge::frb(mirror(TextPosition))]
pub struct _TextPosition {
    pub line: u32,
    pub column: u32,
}

/// The Dart view of [`TextRange`].
#[flutter_rust_bridge::frb(mirror(TextRange))]
pub struct _TextRange {
    pub start: TextPosition,
    pub end: TextPosition,
}

/// The Dart view of [`AppRuntimePaths`].
///
/// The type is defined in `rustdroid-runtime`, so `flutter_rust_bridge` would
/// treat it as an opaque handle without the mirror declaration: the fields
/// are listed here to keep the generated Dart class a plain data class.
#[flutter_rust_bridge::frb(mirror(AppRuntimePaths))]
pub struct _AppRuntimePaths {
    pub files_dir: String,
    pub support_dir: String,
    pub cache_dir: String,
    pub tmp_dir: String,
    pub native_lib_dir: String,
    pub projects_root: String,
    pub external_projects_root: Option<String>,
    pub config_dir: String,
    pub ca_bundle_path: String,
}

/// Installs the runtime paths of the app.
///
/// The Dart layer resolves the directories of the platform once at startup
/// and hands them to the backend. Every Rust module reads the directories from
/// the installed paths instead of hardcoding a package name.
///
/// Installing the same paths again is a no-op; installing different paths
/// while the backend runs is an error.
///
/// # Errors
///
/// Returns an error when the paths are invalid or different paths were
/// installed before.
pub fn initialize_runtime_paths(paths: AppRuntimePaths) -> Result<()> {
    rustdroid_runtime::paths::install(paths)?;
    rustdroid_git::configure_platform();
    Ok(())
}

/// The runtime paths that are currently installed.
///
/// Read-only diagnostics view: the Dart layer owns and installs the paths, so
/// this is `None` before `initialize_runtime_paths` ran.
#[flutter_rust_bridge::frb(sync)]
pub fn runtime_paths() -> Option<AppRuntimePaths> {
    paths::paths().cloned()
}

/// The version of the Rust core, used as the app version source of truth.
#[flutter_rust_bridge::frb(sync)]
#[must_use]
pub fn app_version() -> String {
    env!("CARGO_PKG_VERSION").to_owned()
}

/// The directory the on-device toolchain is installed into.
///
/// It is `None` before the runtime paths are installed.
#[flutter_rust_bridge::frb(sync)]
pub fn toolchain_install_dir() -> Option<String> {
    paths::toolchain_dir().map(|dir| dir.to_string_lossy().into_owned())
}

/// Sets the directory the on-device toolchain is installed into.
///
/// `None` restores the default (`<support dir>/toolchain`); a blank value does
/// the same. The directory must be an absolute path inside the private
/// directories of the app: it is the target the toolchain archives are
/// extracted into.
///
/// # Errors
///
/// Returns an error when the directory is not an absolute path inside the
/// private app directories or the runtime paths were not initialized yet.
pub fn set_toolchain_install_dir(directory: Option<String>) -> Result<()> {
    let directory = directory
        .map(|value| value.trim().to_string())
        .filter(|value| !value.is_empty())
        .map(PathBuf::from);
    paths::set_toolchain_dir(directory)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use rustdroid_runtime::test_support::{ensure_paths, reset_toolchain_dir};

    use super::*;

    #[test]
    fn test_set_toolchain_install_dir_trims_and_restores_the_default() {
        // The toolchain directory is process global: serialize with the other
        // tests that read or write it.
        let _env_guard = reset_toolchain_dir();
        ensure_paths();

        set_toolchain_install_dir(Some("  /app/files/custom  ".to_string()))
            .expect("a private subdirectory is accepted");
        assert_eq!(
            toolchain_install_dir().as_deref(),
            Some("/app/files/custom")
        );

        // A blank value restores the default, like `None`.
        set_toolchain_install_dir(Some("   ".to_string()))
            .expect("a blank value restores the default");
        assert_eq!(
            toolchain_install_dir().as_deref(),
            Some("/app/files/toolchain")
        );

        set_toolchain_install_dir(None).expect("the default is restored");
        assert_eq!(
            toolchain_install_dir().as_deref(),
            Some("/app/files/toolchain")
        );
    }

    #[test]
    fn test_set_toolchain_install_dir_reports_an_unsafe_directory() {
        let _env_guard = reset_toolchain_dir();
        ensure_paths();

        let error = set_toolchain_install_dir(Some("/storage/emulated/0/toolchain".to_string()))
            .expect_err("shared storage is refused");

        assert!(
            error.to_string().contains("private directories"),
            "the error names the refused location: {error}"
        );
        assert_eq!(
            toolchain_install_dir().as_deref(),
            Some("/app/files/toolchain")
        );
    }
}
