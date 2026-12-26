//! The runtime paths of the app.
//!
//! Rust never hardcodes `/data/data/<package>/...`: the Android and Dart
//! layers resolve the directories of the app and hand them to the core once at
//! startup (see [`install`]). Every module that needs a directory of the app
//! reads it from here instead of guessing a package name.

use std::{
    path::{Component, Path, PathBuf},
    sync::OnceLock,
};

use {parking_lot::Mutex, thiserror::Error};

/// The directories the backend works with.
///
/// The paths are absolute directories of the device (or of the development
/// host). They are resolved by the platform layer and installed once at
/// startup.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppRuntimePaths {
    /// The private files directory of the app.
    pub files_dir: String,
    /// The directory the permanent data of the app lives in.
    pub support_dir: String,
    /// The cache directory of the app.
    pub cache_dir: String,
    /// A writable temporary directory.
    pub tmp_dir: String,
    /// The directory the native libraries of the app are loaded from.
    ///
    /// It holds the exec interposer (`librustdroid_exec.so`). It is empty when
    /// the platform does not expose one.
    pub native_lib_dir: String,
    /// The default directory the projects of the user live in.
    pub projects_root: String,
    /// The projects directory on the shared storage, when it is available.
    pub external_projects_root: Option<String>,
    /// The directory that holds `settings.toml` and the custom themes.
    pub config_dir: String,
}

impl AppRuntimePaths {
    /// Checks that every required path is non-empty.
    ///
    /// `native_lib_dir` and `external_projects_root` are optional: the native
    /// library directory is not exposed on every platform and the external
    /// projects root only exists when the shared storage is available.
    ///
    /// # Errors
    ///
    /// Returns an error when a required path is empty.
    pub fn validate(&self) -> Result<(), RuntimePathError> {
        let required = [
            ("files_dir", &self.files_dir),
            ("support_dir", &self.support_dir),
            ("cache_dir", &self.cache_dir),
            ("tmp_dir", &self.tmp_dir),
            ("projects_root", &self.projects_root),
            ("config_dir", &self.config_dir),
        ];
        for (field, value) in required {
            if value.trim().is_empty() {
                return Err(RuntimePathError::EmptyPath { field });
            }
        }
        Ok(())
    }

    /// The directory the on-device toolchain is installed into.
    ///
    /// It is `<support dir>/toolchain` unless the user configured another
    /// directory (see [`set_toolchain_dir`]).
    #[must_use]
    pub fn toolchain_dir(&self) -> PathBuf {
        if let Some(configured) = configured_toolchain_dir() {
            return configured;
        }
        Path::new(&self.support_dir).join("toolchain")
    }

    /// The `bin` directory of the installed toolchain.
    #[must_use]
    pub fn toolchain_bin_dir(&self) -> PathBuf {
        self.toolchain_dir().join("bin")
    }

    /// The `lib` directory of the installed toolchain.
    #[must_use]
    pub fn toolchain_lib_dir(&self) -> PathBuf {
        self.toolchain_dir().join("lib")
    }

    /// The path of the central `redb` database holding per-project metadata,
    /// editor workspace sessions, and run configurations.
    #[must_use]
    pub fn project_state_db_path(&self) -> PathBuf {
        Path::new(&self.support_dir).join(PROJECT_STATE_DB_FILE)
    }
}

/// The single database file holding per-project IDE state inside `support_dir`.
pub const PROJECT_STATE_DB_FILE: &str = "project_state.redb";

/// Errors of the runtime path handling.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum RuntimePathError {
    /// A required path is empty.
    #[error("The runtime path `{field}` is empty")]
    EmptyPath {
        /// The name of the empty field.
        field: &'static str,
    },
    /// The paths were already installed with different values.
    #[error("The runtime paths were already initialized with different values")]
    AlreadyInitialized,
    /// The paths were not installed yet.
    #[error("The runtime paths were not initialized")]
    NotInitialized,
    /// The configured toolchain directory is not inside the app.
    #[error(
        "The toolchain directory `{0}` is not an absolute path inside the private directories of the app"
    )]
    UnsafeToolchainDir(String),
}

/// The installed runtime paths.
static RUNTIME_PATHS: OnceLock<AppRuntimePaths> = OnceLock::new();

/// Installs the runtime paths of the app.
///
/// The function is called once at startup. Installing the same paths again is
/// a no-op, installing different paths is an error: the directories of the app
/// must not change while the backend is running.
///
/// # Errors
///
/// Returns an error when the paths are invalid or different paths were installed before.
pub fn install(paths: AppRuntimePaths) -> Result<(), RuntimePathError> {
    paths.validate()?;
    match RUNTIME_PATHS.set(paths) {
        Ok(()) => Ok(()),
        Err(rejected) => {
            if RUNTIME_PATHS.get() == Some(&rejected) {
                Ok(())
            } else {
                Err(RuntimePathError::AlreadyInitialized)
            }
        }
    }
}

/// The installed runtime paths, `None` before startup.
pub fn paths() -> Option<&'static AppRuntimePaths> {
    RUNTIME_PATHS.get()
}

/// Ensures a PEM CA bundle exists on disk and returns its path.
///
/// Rust HTTP clients use compiled-in webpki roots, but some tools (notably
/// `cargo`) require a CA bundle *file path* (`CARGO_HTTP_CAINFO`). The bundle
/// is materialized from `webpki-root-certs` into a writable runtime directory
/// so no packaged asset is needed.
#[must_use]
pub fn ensure_ca_bundle() -> Option<PathBuf> {
    let paths = paths()?;
    let dir = PathBuf::from(&paths.support_dir).join("certificates");
    // Distinct name so an old Dart-extracted `cacert.pem` from a previous app
    // version is not trusted/reused by accident.
    let path = dir.join("webpki-cacert.pem");
    if std::fs::symlink_metadata(&path).is_ok_and(|meta| meta.is_file()) {
        return Some(path);
    }
    if let Err(error) = std::fs::create_dir_all(&dir) {
        tracing::warn!("Could not create CA bundle directory {}: {error}", dir.display());
        return None;
    }
    let pem = webpki_root_certs_pem();
    let mut tmp = match tempfile::Builder::new()
        .prefix("webpki-cacert.pem.tmp.")
        .tempfile_in(&dir)
    {
        Ok(file) => file,
        Err(error) => {
            tracing::warn!("Could not create temporary CA bundle in {}: {error}", dir.display());
            return None;
        }
    };
    if let Err(error) = std::io::Write::write_all(&mut tmp, pem.as_bytes()) {
        tracing::warn!("Could not write CA bundle: {error}");
        return None;
    }
    if let Err(error) = tmp.persist(&path) {
        tracing::warn!("Could not install CA bundle {}: {error}", path.display());
        return None;
    }
    Some(path)
}

fn webpki_root_certs_pem() -> String {
    // Conservative capacity: ~1.3KB per cert.
    let mut pem = String::with_capacity(webpki_root_certs::TLS_SERVER_ROOT_CERTS.len() * 1400);
    for cert in webpki_root_certs::TLS_SERVER_ROOT_CERTS {
        pem.push_str("-----BEGIN CERTIFICATE-----\n");
        push_base64_lines(&mut pem, cert.as_ref());
        pem.push_str("-----END CERTIFICATE-----\n");
    }
    pem
}

fn push_base64_lines(out: &mut String, bytes: &[u8]) {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut line_len = 0usize;
    for chunk in bytes.chunks(3) {
        let mut buf = [0u8; 4];
        let n = chunk.len();
        let b0 = chunk[0];
        let b1 = if n > 1 { chunk[1] } else { 0 };
        let b2 = if n > 2 { chunk[2] } else { 0 };
        buf[0] = ALPHABET[((b0 >> 2) & 0x3f) as usize];
        buf[1] = ALPHABET[(((b0 & 0x03) << 4) | ((b1 >> 4) & 0x0f)) as usize];
        buf[2] = if n > 1 { ALPHABET[(((b1 & 0x0f) << 2) | ((b2 >> 6) & 0x03)) as usize] } else { b'=' };
        buf[3] = if n > 2 { ALPHABET[(b2 & 0x3f) as usize] } else { b'=' };
        for b in buf {
            out.push(char::from(b));
            line_len += 1;
            if line_len == 64 {
                out.push('\n');
                line_len = 0;
            }
        }
    }
    if line_len != 0 {
        out.push('\n');
    }
}

/// The toolchain install directory the user configured, if any.
static TOOLCHAIN_DIR: Mutex<Option<PathBuf>> = Mutex::new(None);

/// The configured toolchain directory, `None` when the default is used.
fn configured_toolchain_dir() -> Option<PathBuf> {
    TOOLCHAIN_DIR.lock().clone()
}

/// Sets the directory the on-device toolchain is installed into.
///
/// `None` restores the default (`<support dir>/toolchain`). The directory must
/// be an absolute path strictly inside one of the private directories of the
/// app: archives are extracted into it, so it must never point at shared
/// storage or at a runtime root itself.
///
/// # Errors
///
/// Returns [`RuntimePathError::NotInitialized`] when the runtime paths were not
/// installed yet and [`RuntimePathError::UnsafeToolchainDir`] for a directory
/// outside of the private directories of the app.
pub fn set_toolchain_dir(dir: Option<PathBuf>) -> Result<(), RuntimePathError> {
    match dir {
        None => {
            clear_toolchain_dir();
            Ok(())
        }
        Some(dir) => {
            // The lock is not held while the directory is validated: the
            // validation reads the installed paths only.
            let paths = paths().ok_or(RuntimePathError::NotInitialized)?;
            let dir = validate_toolchain_dir(&dir, paths)?;
            *TOOLCHAIN_DIR.lock() = Some(dir);
            Ok(())
        }
    }
}

/// Restores the default toolchain directory (`<support dir>/toolchain`).
pub fn clear_toolchain_dir() {
    *TOOLCHAIN_DIR.lock() = None;
}

/// Validates a toolchain directory against the private directories of the
/// app and returns it.
///
/// The directory must be absolute, must not climb with `..`, must be a strict
/// child of the files, support, cache or temporary directory, and must not
/// overlap the config directory, the projects roots or the CA bundle. The
/// installer merges archives into the directory, so pointing it at a runtime
/// root (which holds `settings.toml`, the projects or the cache) or at a
/// directory that holds them would let an archive overwrite unrelated data.
///
/// The existing part of the path is resolved first: a symbolic link inside a
/// private directory must not lead outside of it. The resolved path is
/// returned, so the caller stores and extracts into the path that was checked.
///
/// # Errors
///
/// Returns [`RuntimePathError::EmptyPath`] when a required runtime path is
/// empty and [`RuntimePathError::UnsafeToolchainDir`] when the directory fails
/// one of the checks.
pub fn validate_toolchain_dir(
    dir: &Path,
    paths: &AppRuntimePaths,
) -> Result<PathBuf, RuntimePathError> {
    let unsafe_dir = || RuntimePathError::UnsafeToolchainDir(dir.display().to_string());

    // An empty required root would accept every path: `starts_with` of an
    // empty path is always true.
    paths.validate()?;

    if !dir.is_absolute() || dir.components().any(|c| matches!(c, Component::ParentDir)) {
        return Err(unsafe_dir());
    }

    // Resolve the symlinks before the containment checks: a link inside a
    // private directory could otherwise point at shared storage.
    let resolved = resolve_existing_prefix(dir).ok_or_else(unsafe_dir)?;

    let roots = [
        &paths.files_dir,
        &paths.support_dir,
        &paths.cache_dir,
        &paths.tmp_dir,
    ];
    let inside = roots.iter().any(|root| {
        let root = resolve_existing_prefix(Path::new(root))
            .unwrap_or_else(|| Path::new(root).to_path_buf());
        resolved.starts_with(&root) && resolved != root
    });
    if !inside {
        return Err(unsafe_dir());
    }

    // The archive is merged into the directory: it must neither contain one
    // of these paths nor live inside one of them.
    let mut protected = vec![
        Some(PathBuf::from(&paths.config_dir)),
        Some(PathBuf::from(&paths.projects_root)),
        paths.external_projects_root.clone().map(PathBuf::from),
    ];
    // The materialized CA bundle lives under support_dir/certificates.
    protected.push(Some(PathBuf::from(&paths.support_dir).join("certificates")));
    for protected in protected.into_iter().flatten() {
        // The optional paths may be unset: an empty path is a prefix of every
        // path and would reject everything.
        if protected.as_os_str().is_empty() {
            continue;
        }
        let protected = resolve_existing_prefix(&protected).unwrap_or(protected);
        if resolved.starts_with(&protected) || protected.starts_with(&resolved) {
            return Err(unsafe_dir());
        }
    }

    // A shared temporary directory (the desktop `/tmp`) is writable by other
    // local users: an existing target there must belong to the app and must
    // not be world-writable, or they could replace the installed binaries
    // before they run.
    if !is_private_target(&resolved, paths) {
        return Err(unsafe_dir());
    }

    // The resolved path is returned: the caller stores and extracts into the
    // path that was checked, not into one that a symlink could redirect later.
    Ok(resolved)
}

/// Whether the existing target directory (if any) is private to the app.
///
/// A directory that does not exist yet passes: the installer creates it. The
/// owner is compared with the owner of the private files directory, because
/// the effective user id is not available in `std`.
#[cfg(unix)]
fn is_private_target(dir: &Path, paths: &AppRuntimePaths) -> bool {
    use std::os::unix::fs::MetadataExt;

    let Ok(target) = std::fs::metadata(dir) else {
        return true;
    };
    let Ok(private) = std::fs::metadata(&paths.files_dir) else {
        return true;
    };
    target.is_dir() && target.uid() == private.uid() && target.mode() & 0o002 == 0
}

/// A directory that does not exist yet passes: the installer creates it.
#[cfg(not(unix))]
fn is_private_target(_dir: &Path, _paths: &AppRuntimePaths) -> bool {
    true
}

/// Resolves the symbolic links of the existing prefix of `path`.
///
/// The missing tail is appended unchanged, so a directory that does not exist
/// yet is resolved as far as the file system knows it. `None` when no ancestor
/// of the path can be resolved.
#[must_use]
pub fn resolve_existing_prefix(path: &Path) -> Option<PathBuf> {
    let mut existing = path;
    let mut missing = Vec::new();
    loop {
        if let Ok(mut resolved) = existing.canonicalize() {
            for component in missing.iter().rev() {
                resolved.push(component);
            }
            return Some(resolved);
        }
        missing.push(existing.file_name()?.to_os_string());
        existing = existing.parent()?;
    }
}

/// The path of the central project state database, when the runtime paths are
/// known.
#[must_use]
pub fn project_state_db_path() -> Option<PathBuf> {
    paths().map(AppRuntimePaths::project_state_db_path)
}

/// The directory the on-device toolchain is installed into, when the runtime
/// paths are known.
pub fn toolchain_dir() -> Option<PathBuf> {
    paths().map(AppRuntimePaths::toolchain_dir)
}

/// `bin` directory of a toolchain installation.
#[must_use]
pub fn toolchain_bin_dirs_of(paths: &AppRuntimePaths) -> Vec<String> {
    vec![paths.toolchain_bin_dir().to_string_lossy().into_owned()]
}

/// `lib` directory of a toolchain installation.
#[must_use]
pub fn toolchain_lib_dirs_of(paths: &AppRuntimePaths) -> Vec<String> {
    vec![paths.toolchain_lib_dir().to_string_lossy().into_owned()]
}

/// `bin` directory of the installed toolchain.
pub fn toolchain_bin_dirs() -> Vec<String> {
    paths().map_or_default(toolchain_bin_dirs_of)
}

/// `lib` directory of the installed toolchain.
pub fn toolchain_lib_dirs() -> Vec<String> {
    paths().map_or_default(toolchain_lib_dirs_of)
}

/// The path of the exec interposer (`librustdroid_exec.so`), when it is
/// packaged in the native libraries of the app.
///
/// The interposer rewrites `/bin/sh`, the shebangs and the toolchain paths of
/// the processes the IDE starts. It is optional: a build without it runs the
/// processes unmodified.
#[must_use]
pub fn exec_shim_path() -> Option<PathBuf> {
    let paths = paths()?;
    if paths.native_lib_dir.is_empty() {
        return None;
    }
    let shim = Path::new(&paths.native_lib_dir).join("librustdroid_exec.so");
    shim.exists().then_some(shim)
}

/// The `LD_PRELOAD` value for a child process: the exec interposer prepended
/// to the inherited value, `None` when the interposer is not packaged.
#[must_use]
pub fn ld_preload_env() -> Option<String> {
    let shim = exec_shim_path()?;
    let shim = shim.to_string_lossy();
    match std::env::var("LD_PRELOAD") {
        Ok(inherited) if !inherited.trim().is_empty() => Some(format!("{shim}:{inherited}")),
        _ => Some(shim.into_owned()),
    }
}

/// The `bin` directory of the installed toolchain, `None` when the runtime
/// paths are not installed.
#[must_use]
pub fn toolchain_bin_dir() -> Option<String> {
    paths().map(|paths| paths.toolchain_bin_dir().to_string_lossy().into_owned())
}

/// Name of the subdirectory under `cache_dir` that holds redirected Cargo
/// target directories for projects outside app-private storage.
pub const CARGO_TARGET_CACHE_SUBDIR: &str = "cargo-target";

/// Deterministic 64-bit FNV-1a digest for isolating per-project Cargo target
/// directories without pulling an extra hashing crate into `rustdroid-runtime`.
fn fnv1a64(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for byte in bytes {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0100_0000_01b3);
    }
    hash
}

/// Returns whether `path` is equal to or inside any private directory of the
/// app (`files_dir`, `support_dir`, `cache_dir`, `tmp_dir`).
#[must_use]
pub fn is_inside_private_roots(path: &Path, paths: &AppRuntimePaths) -> bool {
    let resolved = resolve_existing_prefix(path).unwrap_or_else(|| path.to_path_buf());
    let roots = [
        &paths.files_dir,
        &paths.support_dir,
        &paths.cache_dir,
        &paths.tmp_dir,
    ];
    roots.iter().any(|root| {
        if root.trim().is_empty() {
            return false;
        }
        let root_path = Path::new(root);
        let resolved_root =
            resolve_existing_prefix(root_path).unwrap_or_else(|| root_path.to_path_buf());
        resolved == resolved_root || resolved.starts_with(&resolved_root)
    })
}

/// Computes the redirected `CARGO_TARGET_DIR` for `project_path` using the
/// given runtime `paths` and platform flag.
///
/// On Android, shared storage (`/storage/emulated/0/...`) is mounted `noexec`
/// and strips `+x`, preventing Cargo build scripts (`execve`), proc-macro
/// `.so` libraries (`dlopen`), and compiled binaries from running in place.
/// Projects outside app-private storage therefore build into a per-project
/// directory under `<cache_dir>/cargo-target/<safe_name>-<hash16>`.
#[must_use]
pub fn cargo_target_dir_for_with_paths(
    project_path: &Path,
    paths: &AppRuntimePaths,
    is_android: bool,
) -> Option<PathBuf> {
    if !is_android || paths.cache_dir.trim().is_empty() {
        return None;
    }
    if is_inside_private_roots(project_path, paths) {
        return None;
    }
    let resolved =
        resolve_existing_prefix(project_path).unwrap_or_else(|| project_path.to_path_buf());
    let raw_name = resolved
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("project");
    let safe_name: String = raw_name
        .chars()
        .map(|ch| {
            if ch.is_ascii_alphanumeric() || ch == '_' || ch == '-' {
                ch
            } else {
                '_'
            }
        })
        .collect();
    let safe_name = if safe_name.is_empty() {
        "project"
    } else {
        safe_name.as_str()
    };
    let digest = fnv1a64(resolved.to_string_lossy().as_bytes());
    Some(
        Path::new(&paths.cache_dir)
            .join(CARGO_TARGET_CACHE_SUBDIR)
            .join(format!("{safe_name}-{digest:016x}")),
    )
}

/// The redirected `CARGO_TARGET_DIR` for `project_path`, or `None` when Cargo
/// should keep its default `<project_path>/target` directory.
#[must_use]
pub fn cargo_target_dir_for(project_path: &Path) -> Option<PathBuf> {
    let paths = paths()?;
    cargo_target_dir_for_with_paths(project_path, paths, cfg!(target_os = "android"))
}

#[cfg(test)]
mod tests {
    use {super::*, crate::test_support::sample_paths};

    #[test]
    fn test_validate_accepts_complete_paths() {
        assert_eq!(sample_paths().validate(), Ok(()));
    }

    /// Paths whose private roots are real directories in a temporary
    /// directory, so the file system checks can be exercised.
    #[cfg(unix)]
    fn tempdir_paths() -> (tempfile::TempDir, AppRuntimePaths) {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let files = dir.path().join("files");
        std::fs::create_dir_all(&files).expect("the private directory");
        let files = files
            .canonicalize()
            .expect("the private directory resolves")
            .to_string_lossy()
            .into_owned();

        let mut paths = sample_paths();
        paths.files_dir.clone_from(&files);
        paths.support_dir.clone_from(&files);
        paths.cache_dir = format!("{files}/cache");
        paths.tmp_dir = format!("{files}/tmp");
        paths.projects_root = format!("{files}/Projects");
        paths.config_dir = format!("{files}/config");
        (dir, paths)
    }

    #[test]
    fn test_validate_rejects_an_empty_required_path() {
        let mut paths = sample_paths();
        paths.projects_root = "  ".to_string();

        assert_eq!(
            paths.validate(),
            Err(RuntimePathError::EmptyPath {
                field: "projects_root"
            })
        );
    }

    #[test]
    fn test_validate_allows_the_optional_paths_to_be_empty() {
        let mut paths = sample_paths();
        paths.native_lib_dir = String::new();
        paths.external_projects_root = None;

        assert_eq!(paths.validate(), Ok(()));
    }

    #[test]
    fn test_toolchain_lives_in_the_support_dir() {
        // The toolchain directory is process global: serialize with the
        // tests that configure another one.
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let paths = sample_paths();

        assert_eq!(paths.toolchain_dir(), PathBuf::from("/app/files/toolchain"));
        assert_eq!(
            paths.toolchain_bin_dir(),
            PathBuf::from("/app/files/toolchain/bin")
        );
        assert_eq!(
            paths.toolchain_lib_dir(),
            PathBuf::from("/app/files/toolchain/lib")
        );
    }

    #[test]
    fn test_configured_toolchain_dir_accepts_a_private_subdirectory() {
        let paths = sample_paths();

        assert_eq!(
            validate_toolchain_dir(Path::new("/app/files/custom/toolchain"), &paths),
            Ok(PathBuf::from("/app/files/custom/toolchain"))
        );
        assert_eq!(
            validate_toolchain_dir(Path::new("/app/cache/toolchain"), &paths),
            Ok(PathBuf::from("/app/cache/toolchain"))
        );
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_a_runtime_root() {
        let paths = sample_paths();

        assert_eq!(
            validate_toolchain_dir(Path::new("/app/files"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(
                "/app/files".to_string()
            ))
        );
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_shared_storage() {
        let paths = sample_paths();

        assert!(matches!(
            validate_toolchain_dir(Path::new("/storage/emulated/0/toolchain"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_a_relative_path() {
        let paths = sample_paths();

        assert!(matches!(
            validate_toolchain_dir(Path::new("toolchain"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_a_parent_component() {
        let paths = sample_paths();

        assert!(matches!(
            validate_toolchain_dir(Path::new("/app/files/toolchain/../config"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_protected_directories() {
        let paths = sample_paths();

        // The settings, the projects and the CA bundle must never be
        // overwritten by a toolchain archive.
        for dir in [
            "/app/files/config",
            "/app/files/config/toolchain",
            "/app/files/Projects",
            "/app/files/Projects/toolchain",
            "/app/files/certificates",
        ] {
            assert!(
                matches!(
                    validate_toolchain_dir(Path::new(dir), &paths),
                    Err(RuntimePathError::UnsafeToolchainDir(_))
                ),
                "{dir} must be refused"
            );
        }
    }

    #[test]
    fn test_configured_toolchain_dir_accepts_unset_optional_paths() {
        // The external projects root is optional: an empty value must not make
        // every directory unsafe.
        let mut paths = sample_paths();
        paths.external_projects_root = Some(String::new());

        assert_eq!(
            validate_toolchain_dir(Path::new("/app/files/custom/toolchain"), &paths),
            Ok(PathBuf::from("/app/files/custom/toolchain"))
        );
    }

    #[test]
    fn test_configured_toolchain_dir_rejects_the_external_projects_root() {
        let mut paths = sample_paths();
        paths.external_projects_root = Some("/app/files/ExternalProjects".to_string());

        assert!(matches!(
            validate_toolchain_dir(Path::new("/app/files/ExternalProjects/toolchain"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
    }

    #[test]
    fn test_configured_toolchain_dir_accepts_a_directory_in_every_private_root() {
        // The roots are distinct here: the aliased sample paths would hide a
        // missing root.
        let mut paths = sample_paths();
        paths.cache_dir = "/app/cache".to_string();
        paths.tmp_dir = "/app/tmp".to_string();

        for root in ["/app/files", "/app/cache", "/app/tmp"] {
            let dir = PathBuf::from(format!("{root}/toolchain"));
            assert_eq!(validate_toolchain_dir(Path::new(&dir), &paths), Ok(dir));
        }
    }

    #[test]
    #[cfg(unix)]
    fn test_configured_toolchain_dir_rejects_a_symlink_outside_the_app() {
        let (dir, paths) = tempdir_paths();
        let files = PathBuf::from(&paths.files_dir);
        let outside = dir.path().join("outside");
        std::fs::create_dir_all(&outside).expect("the outside directory");
        std::os::unix::fs::symlink(&outside, files.join("link")).expect("the symlink");

        // The link itself is inside the private directory, but it resolves
        // outside of it.
        assert!(matches!(
            validate_toolchain_dir(&files.join("link/toolchain"), &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
        // A real subdirectory is still accepted.
        assert_eq!(
            validate_toolchain_dir(&files.join("custom/toolchain"), &paths),
            Ok(files.join("custom/toolchain"))
        );
    }

    #[test]
    #[cfg(unix)]
    fn test_configured_toolchain_dir_rejects_a_world_writable_target() {
        use std::os::unix::fs::PermissionsExt;

        let (_dir, paths) = tempdir_paths();
        let target = PathBuf::from(&paths.files_dir).join("toolchain");
        std::fs::create_dir_all(&target).expect("the target directory");

        // A target that other users could write into is refused, even when it
        // is inside the private root.
        std::fs::set_permissions(&target, std::fs::Permissions::from_mode(0o777))
            .expect("the permissions are set");
        assert!(matches!(
            validate_toolchain_dir(&target, &paths),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));

        std::fs::set_permissions(&target, std::fs::Permissions::from_mode(0o755))
            .expect("the permissions are set");
        assert_eq!(validate_toolchain_dir(&target, &paths), Ok(target));
    }

    #[test]
    fn test_set_toolchain_dir_overrides_the_default() {
        // The toolchain directory is process global: every test that reads or
        // writes it holds the environment lock.
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let _ = install(sample_paths());

        set_toolchain_dir(Some(PathBuf::from("/app/files/custom/toolchain")))
            .expect("a private subdirectory is accepted");

        assert_eq!(
            toolchain_dir(),
            Some(PathBuf::from("/app/files/custom/toolchain"))
        );
        assert_eq!(
            toolchain_bin_dirs(),
            vec!["/app/files/custom/toolchain/bin".to_string()]
        );
        assert_eq!(
            toolchain_lib_dirs(),
            vec!["/app/files/custom/toolchain/lib".to_string()]
        );

        // `None` restores the default.
        set_toolchain_dir(None).expect("the default is restored");
        assert_eq!(toolchain_dir(), Some(PathBuf::from("/app/files/toolchain")));
    }

    #[test]
    fn test_set_toolchain_dir_rejects_an_unsafe_directory() {
        let _env_guard = crate::test_support::reset_toolchain_dir();
        let _ = install(sample_paths());

        assert!(matches!(
            set_toolchain_dir(Some(PathBuf::from("/storage/emulated/0/toolchain"))),
            Err(RuntimePathError::UnsafeToolchainDir(_))
        ));
        // The refused value never becomes the configured directory.
        assert_eq!(toolchain_dir(), Some(PathBuf::from("/app/files/toolchain")));
    }

    #[test]
    fn test_install_is_idempotent_for_the_same_paths() {
        // The global paths are shared by every test of the process: install
        // the sample paths once and verify that a second install is accepted.
        let paths = sample_paths();
        let first = install(paths.clone());
        assert!(first.is_ok() || first == Err(RuntimePathError::AlreadyInitialized));

        assert_eq!(install(paths), Ok(()));
    }

    #[test]
    fn test_install_rejects_different_paths() {
        let mut different = sample_paths();
        different.projects_root = "/app/files/OtherProjects".to_string();

        // When the sample paths were not installed by another test yet this
        // installs them; afterwards the different paths are refused.
        let _ = install(sample_paths());
        assert_eq!(
            install(different),
            Err(RuntimePathError::AlreadyInitialized)
        );
    }

    #[test]
    fn test_cargo_target_dir_for_returns_none_off_android() {
        let paths = sample_paths();
        let target = cargo_target_dir_for_with_paths(
            Path::new("/storage/emulated/0/RustDroid/Projects/tokio_app"),
            &paths,
            false,
        );
        assert_eq!(target, None);
    }

    #[test]
    fn test_cargo_target_dir_for_returns_none_for_private_projects() {
        let mut paths = sample_paths();
        paths.cache_dir = "/app/cache".to_string();
        paths.tmp_dir = "/app/tmp".to_string();

        for private in [
            "/app/files/Projects/hello",
            "/app/cache/scratch",
            "/app/tmp/demo",
        ] {
            assert_eq!(
                cargo_target_dir_for_with_paths(Path::new(private), &paths, true),
                None,
                "private project {private} should keep default target dir"
            );
        }
    }

    #[test]
    fn test_cargo_target_dir_for_redirects_shared_storage_projects() {
        let mut paths = sample_paths();
        paths.cache_dir = "/app/cache".to_string();

        let first = cargo_target_dir_for_with_paths(
            Path::new("/storage/emulated/0/RustDroid/Projects/app"),
            &paths,
            true,
        )
        .expect("shared storage project must be redirected");
        let second = cargo_target_dir_for_with_paths(
            Path::new("/storage/emulated/0/Other/app"),
            &paths,
            true,
        )
        .expect("other shared storage project must be redirected");

        assert!(first.starts_with("/app/cache/cargo-target"));
        assert!(second.starts_with("/app/cache/cargo-target"));
        assert_ne!(first, second, "distinct paths must not collide");
        assert!(
            first
                .file_name()
                .unwrap()
                .to_string_lossy()
                .starts_with("app-")
        );
    }

    #[test]
    fn webpki_root_certs_pem_has_one_block_per_root() {
        let pem = super::webpki_root_certs_pem();
        let begin_count = pem.matches("-----BEGIN CERTIFICATE-----").count();
        let end_count = pem.matches("-----END CERTIFICATE-----").count();
        assert_eq!(begin_count, webpki_root_certs::TLS_SERVER_ROOT_CERTS.len());
        assert_eq!(end_count, begin_count);
        assert!(pem.ends_with("-----END CERTIFICATE-----\n"));
    }

    #[test]
    fn test_cargo_target_dir_for_sanitizes_project_name() {
        let mut paths = sample_paths();
        paths.cache_dir = "/app/cache".to_string();

        let target = cargo_target_dir_for_with_paths(
            Path::new("/storage/emulated/0/Projects/my app!"),
            &paths,
            true,
        )
        .expect("shared storage project must be redirected");

        let name = target.file_name().unwrap().to_string_lossy();
        assert!(
            name.starts_with("my_app_-"),
            "unexpected sanitized dir name: {name}"
        );
    }
}
