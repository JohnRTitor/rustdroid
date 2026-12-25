//! The environment of the child processes.
//!
//! The terminal, the Cargo builds and the language server all start
//! processes that need the on-device toolchain on `PATH` and
//! `LD_LIBRARY_PATH`. The builders live here so that no feature module has to
//! depend on the terminal to get them.

use crate::paths::{self, AppRuntimePaths};

/// `PATH` for child processes.
///
/// The toolchain `bin` directory is prepended, so that the toolchain binaries
/// win over the system ones. The entries of the inherited value are appended
/// one by one (an empty inherited value is skipped, an empty entry of `PATH`
/// would mean the current working directory), followed by the system
/// directories.
#[must_use]
pub fn default_path_env(custom_bin_dir: Option<&str>) -> String {
    path_env_value(
        paths::paths(),
        custom_bin_dir,
        std::env::var("PATH").ok().as_deref(),
    )
}

/// `PATH` built from the toolchain directories and an optional inherited
/// value.
fn path_env_value(
    paths: Option<&AppRuntimePaths>,
    custom_bin_dir: Option<&str>,
    inherited: Option<&str>,
) -> String {
    let mut parts = Vec::new();
    if let Some(custom) = custom_bin_dir {
        parts.push(custom.to_string());
    }
    // Android RustDroid toolchain bin directory
    if let Some(paths) = paths {
        parts.extend(paths::toolchain_bin_dirs_of(paths));
    }
    if let Some(inherited) = inherited {
        let inherited = inherited.trim();
        if !inherited.is_empty() {
            // The inherited value is a search path itself: its entries are
            // appended one by one, never as one ambiguous entry.
            parts.extend(
                std::env::split_paths(inherited).map(|part| part.to_string_lossy().into_owned()),
            );
        }
    }
    parts.push("/system/bin".to_string());
    parts.push("/bin".to_string());
    parts.push("/usr/bin".to_string());
    // An empty entry would mean the current working directory.
    parts.retain(|part| !part.is_empty());
    join_search_path(parts)
}

/// Joins path entries with the `PATH` separator of the platform.
///
/// An entry that cannot be represented in a `PATH` value (it contains the
/// separator on Unix) is dropped by [`std::env::join_paths`]: a search path
/// with an ambiguous entry would resolve to the wrong directory.
fn join_search_path(parts: Vec<String>) -> String {
    std::env::join_paths(&parts).map_or_else(
        |_| {
            parts
                .into_iter()
                .filter(|part| !part.contains(if cfg!(windows) { ';' } else { ':' }))
                .collect::<Vec<_>>()
                .join(if cfg!(windows) { ";" } else { ":" })
        },
        |joined| joined.to_string_lossy().into_owned(),
    )
}

/// `LD_LIBRARY_PATH` for child processes.
///
/// The toolchain `lib` directory is prepended so that the dynamic linker
/// (`/system/bin/linker64` on Android) resolves the shared libraries shipped
/// with the toolchain, and the inherited value is kept as the last entry.
#[must_use]
pub fn default_ld_library_path_env() -> String {
    ld_library_path_value(
        paths::paths(),
        std::env::var("LD_LIBRARY_PATH").ok().as_deref(),
    )
}

/// The Android dynamic linker used to execute binaries in app-data storage
/// where `SELinux` denies direct `execute_no_trans` when `targetSdk >= 29`.
pub const ANDROID_LINKER: &str = "/system/bin/linker64";

/// Environment variable read by the exec interposer to report the real binary
/// path from `readlink("/proc/self/exe")` when launched via [`ANDROID_LINKER`].
pub const PROC_SELF_EXE_ENV: &str = "RUSTDROID_EXEC__PROC_SELF_EXE";

/// System prefixes whose binaries may be executed directly on Android without
/// going through [`ANDROID_LINKER`].
const ANDROID_DIRECT_EXEC_PREFIXES: [&str; 6] = [
    "/system/",
    "/system_ext/",
    "/vendor/",
    "/odm/",
    "/product/",
    "/apex/",
];

/// Whether `program` should be invoked through [`ANDROID_LINKER`] on Android.
///
/// Bare names (without `/`) are left to `PATH` lookup (where the child process
/// or OS resolves them). Paths under read-only system partitions run directly.
#[must_use]
pub fn needs_android_linker(program: &str) -> bool {
    if !program.contains('/') {
        return false;
    }
    let clean_system = ANDROID_DIRECT_EXEC_PREFIXES
        .iter()
        .any(|prefix| program.starts_with(prefix))
        && !program.split('/').any(|part| part == "..");
    !clean_system
}

/// Creates a [`std::process::Command`] for `program`, wrapping app-data
/// binaries in [`ANDROID_LINKER`] on Android so `targetSdk >= 29` `SELinux` W^X
/// rules do not reject them with `Permission denied` (`EACCES`).
#[must_use]
pub fn command_for_binary(program: &str) -> std::process::Command {
    if cfg!(target_os = "android") && needs_android_linker(program) {
        let mut command = std::process::Command::new(ANDROID_LINKER);
        command.arg(program);
        command.env(PROC_SELF_EXE_ENV, program);
        command
    } else {
        std::process::Command::new(program)
    }
}

/// `LD_LIBRARY_PATH` built from the toolchain libraries and an optional
/// inherited value.
fn ld_library_path_value(paths: Option<&AppRuntimePaths>, inherited: Option<&str>) -> String {
    let mut parts = paths.map_or_default(paths::toolchain_lib_dirs_of);
    if let Some(inherited) = inherited {
        let inherited = inherited.trim();
        if !inherited.is_empty() {
            parts.extend(
                std::env::split_paths(inherited).map(|part| part.to_string_lossy().into_owned()),
            );
        }
    }
    // An empty entry would make the dynamic linker search the current
    // working directory.
    parts.retain(|part| !part.is_empty());
    join_search_path(parts)
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        crate::{
            paths::{toolchain_bin_dirs_of, toolchain_lib_dirs_of},
            test_support::{EnvGuard, sample_paths},
        },
    };

    /// The entries of a `PATH` like value.
    fn entries_of(value: &str) -> Vec<&str> {
        value.split(if cfg!(windows) { ';' } else { ':' }).collect()
    }

    #[test]
    fn test_path_env_skips_an_empty_inherited_path() {
        // An empty entry of `PATH` means the current working directory, it
        // must never be part of the search path of a child process.
        // The toolchain directory is process global: serialize with the tests
        // that configure another one.
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let paths = sample_paths();
        let value = path_env_value(Some(&paths), None, Some(""));

        assert!(
            !entries_of(&value).iter().any(|entry| entry.is_empty()),
            "PATH must not contain an empty entry: {value}"
        );
        assert!(
            !value.contains("::"),
            "PATH must not contain an empty entry: {value}"
        );
        // The toolchain directory is still part of the search path.
        for bin_dir in toolchain_bin_dirs_of(&paths) {
            assert!(
                entries_of(&value).contains(&bin_dir.as_str()),
                "PATH must contain the toolchain bin directory {bin_dir}: {value}"
            );
        }
    }

    #[test]
    fn test_path_env_skips_a_blank_inherited_path() {
        let value = path_env_value(None, None, Some("   \t "));

        assert!(
            !entries_of(&value).iter().any(|entry| entry.is_empty()),
            "PATH must not contain an empty entry: {value}"
        );
        assert!(
            !value.contains("::"),
            "PATH must not contain an empty entry: {value}"
        );
    }

    #[test]
    fn test_path_env_keeps_a_non_empty_inherited_path() {
        let value = path_env_value(None, None, Some("/opt/rustdroid/bin"));

        assert!(
            entries_of(&value).contains(&"/opt/rustdroid/bin"),
            "PATH must keep the inherited value: {value}"
        );
    }

    #[test]
    fn test_default_path_env_has_no_empty_entry() {
        // `PATH` is process global: guard the mutation so that no other test
        // observes the temporary value.
        let value = {
            let _env_guard = EnvGuard::set("PATH", "");
            default_path_env(None)
        };

        assert!(
            !entries_of(&value).iter().any(|entry| entry.is_empty()),
            "PATH must not contain an empty entry: {value}"
        );
        assert!(
            !value.contains("::"),
            "PATH must not contain an empty entry: {value}"
        );
    }

    #[test]
    fn test_ld_library_path_env_skips_an_empty_inherited_path() {
        // An empty entry of `LD_LIBRARY_PATH` makes the dynamic linker
        // search the current working directory, it must never be part of
        // the library search path of a child process.
        // The toolchain directory is process global: serialize with the tests
        // that configure another one.
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let paths = sample_paths();
        let value = ld_library_path_value(Some(&paths), Some(""));

        assert!(
            !entries_of(&value).iter().any(|entry| entry.is_empty()),
            "LD_LIBRARY_PATH must not contain an empty entry: {value}"
        );
        assert!(
            !value.contains("::"),
            "LD_LIBRARY_PATH must not contain an empty entry: {value}"
        );
        // The toolchain directory is still part of the search path.
        for lib_dir in toolchain_lib_dirs_of(&paths) {
            assert!(
                entries_of(&value).contains(&lib_dir.as_str()),
                "LD_LIBRARY_PATH must contain the toolchain lib directory {lib_dir}: {value}"
            );
        }
    }

    #[test]
    fn test_ld_library_path_env_skips_a_blank_inherited_path() {
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let paths = sample_paths();
        let value = ld_library_path_value(Some(&paths), Some("   \t "));

        assert!(
            !entries_of(&value).iter().any(|entry| entry.is_empty()),
            "LD_LIBRARY_PATH must not contain an empty entry: {value}"
        );
        assert!(
            !value.contains("::"),
            "LD_LIBRARY_PATH must not contain an empty entry: {value}"
        );
    }

    #[test]
    fn test_ld_library_path_env_keeps_a_non_empty_inherited_path() {
        let value = ld_library_path_value(None, Some("/opt/rustdroid/lib"));

        assert!(
            entries_of(&value).contains(&"/opt/rustdroid/lib"),
            "LD_LIBRARY_PATH must keep the inherited value: {value}"
        );
    }

    #[test]
    fn test_needs_android_linker() {
        assert!(needs_android_linker(
            "/data/user/0/dev.masum.rustdroid/files/toolchain/bin/cargo"
        ));
        assert!(needs_android_linker("./target/debug/hello"));
        assert!(needs_android_linker("/system/../data/local/tmp/cargo"));

        assert!(!needs_android_linker("cargo"));
        assert!(!needs_android_linker("/system/bin/sh"));
        assert!(!needs_android_linker("/system/bin/linker64"));
        assert!(!needs_android_linker(
            "/apex/com.android.runtime/bin/linker64"
        ));
        assert!(!needs_android_linker("/vendor/bin/toybox"));
    }
}
