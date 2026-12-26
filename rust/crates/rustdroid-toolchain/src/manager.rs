use crate::digest::Sha256Digest;

use {
    anyhow::{Result, anyhow},
    lzma_rust2::XzReader,
    sha2::{Digest, Sha256},
    std::{
        collections::{HashMap, HashSet},
        ffi::OsStr,
        fs::{self, File},
        io::{BufReader, BufWriter, Read, Seek, SeekFrom, Write},
        path::{Component, Path, PathBuf},
        process::Command,
    },
    tar::Archive as TarArchive,
    walkdir::{Metadata, WalkDir},
    zip::ZipArchive,
};

#[cfg(unix)]
use std::os::unix::fs::PermissionsExt;

use super::models::{ToolInfo, ToolchainInfo};

/// The directory the on-device toolchain is installed into by default.
///
/// The directory is resolved from the runtime paths the platform layer
/// installs at startup; `toolchain` is the relative fallback for a host that
/// did not install them (the tests, for example).
#[must_use]
pub fn default_toolchain_path() -> String {
    rustdroid_runtime::paths::toolchain_dir().map_or_else(
        || "toolchain".to_string(),
        |dir| dir.to_string_lossy().into_owned(),
    )
}

/// Size of the chunk used while streaming a file through the hasher.
const CHECKSUM_CHUNK_SIZE: usize = 64 * 1024;

/// Size of the buffer used while copying an archive entry to the disk.
const COPY_BUFFER_SIZE: usize = 256 * 1024;

/// Maximum number of entries a toolchain archive may contain.
const MAX_ARCHIVE_ENTRIES: usize = 200_000;

/// Maximum size a single archive entry may expand to (1 GiB).
const MAX_ENTRY_UNCOMPRESSED_SIZE: u64 = 1024 * 1024 * 1024;

/// Maximum size the whole archive may expand to (4 GiB).
const MAX_TOTAL_UNCOMPRESSED_SIZE: u64 = 4 * 1024 * 1024 * 1024;

/// Maximum dictionary memory a single XZ block may request (128 MiB).
///
/// An XZ header can declare an arbitrarily large LZMA2 dictionary; the limit
/// makes a malicious archive fail before the allocation instead of exhausting
/// the device.
const MAX_XZ_DICTIONARY_KB: u32 = 128 * 1024;

/// The limits that are applied to the entries of a toolchain archive.
#[derive(Clone, Copy, Debug)]
pub(crate) struct ArchiveLimits {
    /// Maximum number of entries the archive may contain.
    max_entries: usize,
    /// Maximum size the whole archive may expand to, in bytes.
    max_total_size: u64,
}

impl ArchiveLimits {
    /// The limits of a production installation.
    const fn production() -> Self {
        Self {
            max_entries: MAX_ARCHIVE_ENTRIES,
            max_total_size: MAX_TOTAL_UNCOMPRESSED_SIZE,
        }
    }

    /// Lowered limits for a test.
    #[cfg(test)]
    pub(crate) const fn for_test(max_entries: usize, max_total_size: u64) -> Self {
        Self {
            max_entries,
            max_total_size,
        }
    }
}

// The removal of the stale staging directories fails when the flag of the
// current thread is set.
//
// The production code never sets the flag: the permissions of the file
// system are the only reason a leftover cannot be removed, and `root`
// bypasses them. The tests use the flag to exercise the handling of a
// leftover that cannot be removed. The flag belongs to the thread that
// installed it: the test harness runs every test in its own thread,
// therefore the other tests keep the normal removal.
#[cfg(test)]
thread_local! {
    static STALE_DIR_REMOVAL_FAILS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Make the removal of the stale staging directories fail (test helper).
#[cfg(test)]
pub(crate) fn fail_stale_dir_removal() {
    STALE_DIR_REMOVAL_FAILS.with(|fails| fails.set(true));
}

/// Restore the normal removal of the stale staging directories (test helper).
#[cfg(test)]
pub(crate) fn clear_stale_dir_removal_failure() {
    STALE_DIR_REMOVAL_FAILS.with(|fails| fails.set(false));
}

/// Maximum length of the name of an archive entry.
const MAX_ENTRY_NAME_LEN: usize = 4096;

/// Prefix of the staging directory that is created inside the target directory.
const STAGING_DIR_PREFIX: &str = ".rustdroid-staging-";

/// Unix file type mask used to detect symbolic links in ZIP entries.
const S_IFMT: u32 = 0o170_000;

/// Unix file type of a symbolic link.
const S_IFLNK: u32 = 0o120_000;

/// Query on-device toolchain presence, versions, and disk usage.
///
/// Every tool is probed on its own: the toolchain directory first and the
/// system `PATH` as a fallback, so a missing language server does not hide an
/// installed Cargo and vice versa. A missing toolchain is reported through the
/// the `available` fields of the [`ToolInfo`]s instead of an error.
///
/// # Errors
///
/// The function is currently infallible: a missing toolchain is reported through [`ToolchainInfo::is_installed`].
pub fn get_toolchain_info(custom_path: Option<String>) -> Result<ToolchainInfo> {
    Ok(get_toolchain_info_with_path(
        custom_path,
        &rustdroid_runtime::env::default_path_env(None),
    ))
}

/// [`get_toolchain_info`] with an explicit search path.
///
/// The tools that are not part of `custom_path` are looked up in
/// `search_path`, which is the `PATH` the child processes of the app run
/// with. The tests pass a controlled value instead of the environment.
pub(crate) fn get_toolchain_info_with_path(
    custom_path: Option<String>,
    search_path: &str,
) -> ToolchainInfo {
    let install_path = custom_path.unwrap_or_else(default_toolchain_path);
    let path = Path::new(&install_path);

    let rustc = probe_tool(path, "rustc", search_path);
    let cargo = probe_tool(path, "cargo", search_path);
    let rust_analyzer = probe_tool(path, "rust-analyzer", search_path);

    // The directory walk is only worth it when a tool was found somewhere:
    // an absent toolchain has nothing to measure.
    let disk_usage_mb = if rustc.available || cargo.available || rust_analyzer.available {
        compute_dir_size_mb(path)
    } else {
        0
    };

    assemble_toolchain_info(install_path, rustc, cargo, rust_analyzer, disk_usage_mb)
}

/// Query on-device toolchain presence, versions, and disk usage without
/// blocking the calling thread.
///
/// The three `--version` probes run concurrently as Tokio child processes,
/// and the recursive directory walk runs on the blocking pool.
///
/// # Errors
///
/// The function is currently infallible: a missing toolchain is reported through [`ToolchainInfo::is_installed`].
pub async fn get_toolchain_info_async(custom_path: Option<String>) -> Result<ToolchainInfo> {
    Ok(get_toolchain_info_async_with_path(
        custom_path,
        &rustdroid_runtime::env::default_path_env(None),
    )
    .await)
}

/// [`get_toolchain_info_async`] with an explicit search path.
pub(crate) async fn get_toolchain_info_async_with_path(
    custom_path: Option<String>,
    search_path: &str,
) -> ToolchainInfo {
    let install_path = custom_path.unwrap_or_else(default_toolchain_path);
    let path = PathBuf::from(&install_path);

    let (rustc, cargo, rust_analyzer) = tokio::join!(
        probe_tool_async(&path, "rustc", search_path),
        probe_tool_async(&path, "cargo", search_path),
        probe_tool_async(&path, "rust-analyzer", search_path),
    );

    let disk_usage_mb = if rustc.available || cargo.available || rust_analyzer.available {
        // The walk of the toolchain tree is CPU and disk work: it runs on
        // the blocking pool.
        let size_path = path;
        tokio::task::spawn_blocking(move || compute_dir_size_mb(&size_path))
            .await
            .unwrap_or(0)
    } else {
        0
    };

    assemble_toolchain_info(install_path, rustc, cargo, rust_analyzer, disk_usage_mb)
}

/// Probes one tool in `dir/bin` first and in `search_path` afterwards.
fn probe_tool(dir: &Path, name: &str, search_path: &str) -> ToolInfo {
    let bin = dir.join("bin").join(name);
    if bin.exists() {
        return ToolInfo {
            available: true,
            version: query_version(&bin),
        };
    }
    probe_path_tool(name, search_path)
}

/// Probes one tool in `search_path`.
fn probe_path_tool(name: &str, search_path: &str) -> ToolInfo {
    find_tool_on_path(name, search_path).map_or_else(ToolInfo::default, |bin| ToolInfo {
        available: true,
        version: query_version(&bin),
    })
}

/// Finds `name` in `search_path`.
///
/// The lookup is done here instead of letting the OS resolve the bare name:
/// the `PATH` that is handed to the child process is the one that decides
/// where a tool is found, and resolving it explicitly keeps the behaviour
/// deterministic (and testable).
fn find_tool_on_path(name: &str, search_path: &str) -> Option<PathBuf> {
    let names = executable_names(name);
    std::env::split_paths(search_path)
        .flat_map(|dir| names.iter().map(move |name| dir.join(name)))
        .find(|candidate| is_executable(candidate))
}

/// The file names `name` can have on this platform.
fn executable_names(name: &str) -> Vec<String> {
    let pathext = if cfg!(windows) {
        Some(std::env::var("PATHEXT").unwrap_or_else(|_| ".COM;.EXE;.BAT;.CMD".to_string()))
    } else {
        None
    };
    executable_names_with(name, pathext.as_deref())
}

/// [`executable_names`] with an explicit `PATHEXT` value.
///
/// Windows resolves a bare program name through `PATHEXT` (`cargo` is
/// `cargo.exe` on disk): every extension is tried in order, the bare name
/// first. A name that already carries an extension is used as it is.
fn executable_names_with(name: &str, pathext: Option<&str>) -> Vec<String> {
    let mut names = vec![name.to_string()];
    if Path::new(name).extension().is_none()
        && let Some(pathext) = pathext
    {
        names.extend(
            pathext
                .split(';')
                .filter(|extension| !extension.is_empty())
                .map(|extension| format!("{name}{extension}")),
        );
    }
    names
}

/// Whether [path] is a file that can be executed.
fn is_executable(path: &Path) -> bool {
    let Ok(metadata) = path.metadata() else {
        return false;
    };
    if !metadata.is_file() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        metadata.permissions().mode() & 0o111 != 0
    }
    #[cfg(not(unix))]
    {
        true
    }
}

/// [`probe_tool`] with Tokio child processes.
async fn probe_tool_async(dir: &Path, name: &str, search_path: &str) -> ToolInfo {
    let bin = dir.join("bin").join(name);
    if tokio::fs::metadata(&bin).await.is_ok() {
        return ToolInfo {
            available: true,
            version: query_version_async(&bin).await,
        };
    }
    probe_path_tool_async(name, search_path).await
}

/// [`probe_path_tool`] with Tokio child processes.
async fn probe_path_tool_async(name: &str, search_path: &str) -> ToolInfo {
    match find_tool_on_path(name, search_path) {
        Some(bin) => ToolInfo {
            available: true,
            version: query_version_async(&bin).await,
        },
        None => ToolInfo::default(),
    }
}

/// Assembles the reported toolchain from the probes of its tools.
fn assemble_toolchain_info(
    install_path: String,
    rustc: ToolInfo,
    cargo: ToolInfo,
    rust_analyzer: ToolInfo,
    disk_usage_mb: u64,
) -> ToolchainInfo {
    ToolchainInfo {
        install_path,
        disk_usage_mb,
        rustc,
        cargo,
        rust_analyzer,
    }
}

/// Extracts the first non-empty version line from a `--version` probe,
/// logging actionable diagnostics whenever the probe fails or produces empty
/// output.
fn parse_version_output(bin_path: Option<&Path>, output: &std::process::Output) -> Option<String> {
    if !output.status.success() {
        let stderr = truncate_probe_text(&String::from_utf8_lossy(&output.stderr));
        let stdout = truncate_probe_text(&String::from_utf8_lossy(&output.stdout));
        tracing::warn!(
            bin = ?bin_path,
            status = %output.status,
            %stdout,
            %stderr,
            "toolchain version probe exited with non-zero status"
        );
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    if let Some(line) = first_non_empty_line(&stdout) {
        return Some(line);
    }
    let stderr = String::from_utf8_lossy(&output.stderr);
    if let Some(line) = first_non_empty_line(&stderr) {
        tracing::debug!(bin = ?bin_path, %line, "toolchain version probe reported version on stderr");
        return Some(line);
    }
    tracing::warn!(
        bin = ?bin_path,
        status = %output.status,
        "toolchain version probe succeeded with empty stdout and stderr"
    );
    None
}

fn first_non_empty_line(text: &str) -> Option<String> {
    text.lines()
        .map(str::trim)
        .find(|line| !line.is_empty())
        .map(str::to_string)
}

fn truncate_probe_text(text: &str) -> String {
    const MAX_LEN: usize = 300;
    let collapsed = text.replace(['\r', '\n'], " ").trim().to_string();
    if collapsed.len() <= MAX_LEN {
        return collapsed;
    }
    let end = collapsed.floor_char_boundary(MAX_LEN);
    format!("{}…", &collapsed[..end])
}

/// Compute the lowercase hex SHA-256 digest of the file at `path`.
///
/// The file is streamed in fixed size chunks, so hashing a large archive never
/// requires holding its content in memory.
///
/// # Errors
///
/// Returns an error when the file cannot be opened or cannot be read.
pub fn sha256_file(path: &Path) -> Result<String> {
    let mut file = File::open(path)
        .map_err(|e| anyhow!("Failed to open file {} for checksum: {e}", path.display()))?;

    sha256_reader(&mut file).map_err(|e| anyhow!("Failed to checksum file {}: {e}", path.display()))
}

/// Compute the lowercase hex SHA-256 digest of the data read from [reader].
///
/// The reader is consumed until its end, so the caller has to rewind it before
/// the data is read a second time.
fn sha256_reader<R: Read>(reader: &mut R) -> Result<String> {
    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; CHECKSUM_CHUNK_SIZE];

    loop {
        let read = reader
            .read(&mut buffer)
            .map_err(|e| anyhow!("Failed to read data for checksum: {e}"))?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }

    Ok(hex::encode(hasher.finalize()))
}

/// Install a toolchain archive that is already present on disk.
///
/// * `archive_path` - path of the downloaded archive on the local file system.
///   The archive is streamed from disk and is never loaded into memory as a
///   whole.
/// * `target_dir` - directory the toolchain is extracted into. It is created
///   when it does not exist yet.
/// * `expected_sha256` - the SHA-256 digest of the archive as hexadecimal
///   string (case insensitive). It is **required**: the installation is
///   refused when the digest is missing, blank or malformed, and a digest that
///   does not match the archive aborts the installation before anything is
///   written.
///
/// A ZIP archive and a `tar.xz` archive are both supported: the format is
/// detected from the content of the file, not from its name.
///
/// The archive is opened exactly once: the digest is computed from the same
/// file handle the archive is later extracted from, which rules out a race
/// between the verification and the extraction.
///
/// Archive entries are validated against path traversal attacks: entries using
/// absolute paths, containing `..` components, or resolving outside of
/// `target_dir` abort the installation. Relative symbolic links that stay
/// inside `target_dir` (such as `bin/clang -> clang-23` and `bin/ld.lld -> lld`)
/// are preserved; absolute, escaping, cyclic, or staging-colliding symbolic
/// links (and hard links) are skipped. An entry that would collide with the
/// staging directory of the installation is skipped as well, it would break
/// the merge of the staged files. The number of entries, the size of a single
/// entry, the total uncompressed size and the length of the entry names are
/// bounded, so that a hostile archive cannot exhaust the storage of the device.
///
/// The entries are expanded into a staging directory inside `target_dir` and
/// merged into `target_dir` only when the whole archive could be extracted.
///
/// A failure during the extraction leaves `target_dir` untouched, a failure
/// during the merge keeps the staging directory - the files that were not
/// merged yet can be copied into `target_dir` manually - but `target_dir` can
/// be left partially updated.
///
/// # Errors
///
/// Returns an error when the checksum is missing, malformed or does not match,
/// when the archive cannot be read, when the format is unsupported, when an
/// archive entry is unsafe, or when the toolchain directory cannot be written.
pub fn unpack_toolchain_archive(
    archive_path: &Path,
    target_dir: &str,
    expected_sha256: Option<&Sha256Digest>,
) -> Result<ToolchainInfo> {
    unpack_toolchain_archive_with_limits(
        archive_path,
        target_dir,
        expected_sha256,
        ArchiveLimits::production(),
    )
}

/// [`unpack_toolchain_archive`] with explicit archive limits.
///
/// The production limits are too large to be reached by a unit test, so the
/// tests call this function with lowered limits.
pub(crate) fn unpack_toolchain_archive_with_limits(
    archive_path: &Path,
    target_dir: &str,
    expected_sha256: Option<&Sha256Digest>,
    limits: ArchiveLimits,
) -> Result<ToolchainInfo> {
    // The file based installer fails closed: without an expected digest the
    // archive is not verified at all, and a tampered download would be
    // installed as a toolchain.
    let expected = expected_sha256.ok_or_else(|| {
        anyhow!("Refusing to install the toolchain archive without an expected SHA-256 checksum")
    })?;

    // The archive is opened exactly once and the digest is computed from that
    // very handle, so the verified bytes are the extracted bytes.
    let mut file = File::open(archive_path).map_err(|e| {
        anyhow!(
            "Failed to open toolchain archive {}: {e}",
            archive_path.display()
        )
    })?;

    verify_sha256(&mut file, expected, archive_path)?;

    file.seek(SeekFrom::Start(0)).map_err(|e| {
        anyhow!(
            "Failed to rewind toolchain archive {}: {e}",
            archive_path.display()
        )
    })?;

    // The installer merges the archive over the target: never merge into a
    // directory that holds unrelated data.
    ensure_dedicated_install_dir(Path::new(target_dir))?;

    match detect_archive_format(&mut file)? {
        ArchiveFormat::Zip => {
            let mut archive = ZipArchive::new(file).map_err(|e| {
                anyhow!(
                    "Failed to read toolchain archive {}: {e}",
                    archive_path.display()
                )
            })?;
            extract_toolchain_archive(&mut archive, target_dir, limits)
        }
        ArchiveFormat::TarXz => {
            let decoder =
                XzReader::new_mem_limit(BufReader::new(file), false, MAX_XZ_DICTIONARY_KB);
            let mut archive = TarArchive::new(decoder);
            extract_tar_toolchain_archive(&mut archive, target_dir, limits)
        }
    }
}

/// The archive formats the installer unpacks.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ArchiveFormat {
    /// A ZIP archive.
    Zip,
    /// A POSIX tar archive compressed with XZ.
    TarXz,
}

/// Detect the format of the archive behind [file].
///
/// The format is read from the first bytes of the file, the name of the
/// downloaded file is not trusted. The file is rewound afterwards.
fn detect_archive_format(file: &mut File) -> Result<ArchiveFormat> {
    let mut magic = [0u8; 8192];
    let read = file
        .read(&mut magic)
        .map_err(|e| anyhow!("Failed to read the toolchain archive: {e}"))?;
    file.seek(SeekFrom::Start(0))
        .map_err(|e| anyhow!("Failed to rewind the toolchain archive: {e}"))?;

    match infer::get(&magic[..read]).map(|kind| kind.mime_type()) {
        Some("application/zip") => Ok(ArchiveFormat::Zip),
        Some("application/x-xz") => Ok(ArchiveFormat::TarXz),
        _ => Err(anyhow!(
            "Unsupported toolchain archive format: expected a ZIP archive or a tar.xz archive"
        )),
    }
}

/// Top-level entries of a Rust toolchain installation.
///
/// Every toolchain archive is rooted at the toolchain directory (`bin/...`,
/// `lib/...`, ...), so a toolchain directory is recognised by these entries.
/// An interrupted merge can leave any subset of them behind, for example only
/// `lib` after the standard library was installed.
const TOOLCHAIN_LAYOUT_ENTRIES: &[&str] = &[
    "bin", "lib", "libexec", "share", "etc", "include", "src", "doc", "man",
];

/// Refuses to install into a directory that holds unrelated data.
///
/// The installer merges the archive over the target directory, and a file of
/// the archive replaces a directory of the same name. A missing or empty
/// target is fine, and so is an existing toolchain directory (it carries an
/// entry of [`TOOLCHAIN_LAYOUT_ENTRIES`]); every other non-empty directory is
/// refused.
///
/// The default toolchain directory of the app is always accepted: it is owned
/// by the installer, so everything inside it is a leftover of an earlier
/// installation and never unrelated user data.
fn ensure_dedicated_install_dir(target: &Path) -> Result<()> {
    let default = rustdroid_runtime::paths::paths()
        .map(|paths| Path::new(&paths.support_dir).join("toolchain"));
    ensure_dedicated_install_dir_at(target, default.as_deref())
}

/// [`ensure_dedicated_install_dir`] against an explicit [default] toolchain
/// directory.
///
/// [default] is `None` when the runtime paths were not installed (unit tests,
/// for example): the default directory is then unknown and the heuristic
/// applies to every directory.
fn ensure_dedicated_install_dir_at(target: &Path, default: Option<&Path>) -> Result<()> {
    if !target.exists() {
        return Ok(());
    }

    // The app owns the default directory: merging over the leftovers of an
    // interrupted installation is exactly what the next installation does.
    if default.is_some_and(|default| same_directory(target, default)) {
        return Ok(());
    }

    let entries = fs::read_dir(target).map_err(|e| {
        anyhow!(
            "Failed to read the install directory {}: {e}",
            target.display()
        )
    })?;

    // The leftovers of a killed installation are swept by the extraction,
    // they do not make the directory foreign.
    let mut has_real_entry = false;
    let mut looks_like_toolchain = false;
    let mut found = Vec::new();
    for entry in entries {
        let entry = entry.map_err(|e| {
            anyhow!(
                "Failed to read the install directory {}: {e}",
                target.display()
            )
        })?;
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if name.starts_with(STAGING_DIR_PREFIX) {
            continue;
        }
        has_real_entry = true;
        if found.len() < 5 {
            found.push(name.to_string());
        }
        if TOOLCHAIN_LAYOUT_ENTRIES.contains(&name.as_ref())
            && fs::metadata(entry.path()).is_ok_and(|metadata| metadata.is_dir())
        {
            looks_like_toolchain = true;
        }
    }

    if !has_real_entry || looks_like_toolchain {
        return Ok(());
    }
    Err(anyhow!(
        "Refusing to install the toolchain into {}: the directory is not empty and does not look like a toolchain directory (found: {})",
        target.display(),
        found.join(", ")
    ))
}

/// Whether [a] and [b] name the same existing directory.
///
/// The platform paths are resolved before they are compared: `/data/data` is a
/// symbolic link of `/data/user/0` on Android, for example.
fn same_directory(a: &Path, b: &Path) -> bool {
    match (fs::canonicalize(a), fs::canonicalize(b)) {
        (Ok(a), Ok(b)) => a == b,
        _ => false,
    }
}

/// Verify the SHA-256 digest of the archive behind [file] against [expected].
///
/// The archive is hashed through the already opened handle, therefore the
/// bytes that are verified are exactly the bytes that are extracted later on.
/// A malformed expectation is rejected and a mismatch aborts the installation.
fn verify_sha256(file: &mut File, expected: &Sha256Digest, zip_path: &Path) -> Result<()> {
    let actual = sha256_reader(file).map_err(|e| {
        anyhow!(
            "Failed to checksum toolchain archive {}: {e}",
            zip_path.display()
        )
    })?;

    if !expected.matches(&actual) {
        return Err(anyhow!(
            "Toolchain archive checksum mismatch: expected {expected}, got {actual}"
        ));
    }

    Ok(())
}

/// Extract every entry of the ZIP [archive] into [`target_dir`] and apply
/// execute permissions to the toolchain binaries.
///
/// See [`install_archive`] for the staging behaviour.
fn extract_toolchain_archive<R: Read + Seek>(
    archive: &mut ZipArchive<R>,
    target_dir: &str,
    limits: ArchiveLimits,
) -> Result<ToolchainInfo> {
    if archive.len() > limits.max_entries {
        return Err(anyhow!(
            "Refusing to install toolchain archive with {} entries: the limit is {} entries",
            archive.len(),
            limits.max_entries
        ));
    }

    install_archive(target_dir, |staging_dir| {
        extract_into_staging(archive, staging_dir, &limits)
    })
}

/// Extract every entry of the tar.xz [archive] into [`target_dir`] and apply
/// execute permissions to the toolchain binaries.
///
/// See [`install_archive`] for the staging behaviour.
fn extract_tar_toolchain_archive<R: Read>(
    archive: &mut TarArchive<R>,
    target_dir: &str,
    limits: ArchiveLimits,
) -> Result<ToolchainInfo> {
    install_archive(target_dir, |staging_dir| {
        extract_tar_into_staging(archive, staging_dir, &limits)
    })
}

/// Expand an archive into a staging directory and merge it into [`target_dir`].
///
/// The entries are expanded into a staging directory that lives inside
/// [`target_dir`]. Only when the whole archive could be extracted the staged
/// files are merged into [`target_dir`]:
///
/// * a failure during the extraction removes the staging directory again and
///   leaves [`target_dir`] untouched,
/// * a failure during the merge keeps the staging directory - the files that
///   were not merged yet are not lost and can be copied into [`target_dir`]
///   manually - but [`target_dir`] can be left partially updated.
fn install_archive(
    target_dir: &str,
    extract: impl FnOnce(&Path) -> Result<()>,
) -> Result<ToolchainInfo> {
    let target_path = Path::new(target_dir);
    fs::create_dir_all(target_path)
        .map_err(|e| anyhow!("Failed to create toolchain dir {target_dir}: {e}"))?;

    // The staging directories of an interrupted installation are removed
    // before the new installation starts, they would inflate the reported
    // disk usage of the toolchain forever. The staging directories of the
    // running process are kept, they are in use or they still hold the files
    // of a failed merge.
    remove_stale_staging_dirs(target_path)?;

    // The staging directory is a sibling of the extracted files, so merging
    // it into the target directory is a rename on the same file system. The
    // guard removes it again when the extraction fails.
    let staging = tempfile::Builder::new()
        .prefix(&format!("{STAGING_DIR_PREFIX}{}-", std::process::id()))
        .tempdir_in(target_path)
        .map_err(|e| {
            anyhow!(
                "Failed to create staging dir inside {}: {e}",
                target_path.display()
            )
        })?;
    let staging_dir = staging.path().to_path_buf();

    // A failure drops the guard and removes the staging directory again.
    extract(&staging_dir)?;

    if let Err(error) = merge_staging_dir(&staging_dir, target_path) {
        // The staging directory is kept on purpose: the files that were not
        // merged yet would be lost otherwise and the user can copy them into
        // the target directory manually.
        let staging_dir = staging.keep();
        return Err(anyhow!(
            "Failed to merge the staged toolchain into {}: {error}. The staged files are kept in {} and can be copied into the target directory manually",
            target_path.display(),
            staging_dir.display()
        ));
    }

    // The staging directory is removed before the toolchain info is read:
    // its leftover directories would inflate the reported disk usage.
    drop(staging);
    get_toolchain_info(Some(target_dir.to_string()))
}

/// Remove the staging directories that were left behind by an earlier
/// installation.
///
/// The name of a staging directory carries the id of the process that created
/// it. The directories of the running process are kept: they belong to an
/// installation that is still running or to a failed merge whose files can
/// be recovered manually. The directories of every other process are
/// leftovers of an installation that was killed - they are removed, they
/// would inflate the reported disk usage of the toolchain forever.
///
/// A leftover that cannot be removed is reported and the sweep continues: a
/// stale staging directory must never block the installation of the
/// toolchain.
fn remove_stale_staging_dirs(target: &Path) -> Result<()> {
    let entries = fs::read_dir(target)
        .map_err(|e| anyhow!("Failed to read toolchain dir {}: {e}", target.display()))?;

    for entry in entries {
        let entry =
            entry.map_err(|e| anyhow!("Failed to read toolchain dir {}: {e}", target.display()))?;
        let path = entry.path();

        let Some(name) = path.file_name().and_then(|name| name.to_str()) else {
            continue;
        };
        if !name.starts_with(STAGING_DIR_PREFIX) || belongs_to_current_process(name) {
            continue;
        }

        // Only directories are removed: the installer never creates a file
        // with the name of a staging directory.
        match entry.file_type() {
            Ok(file_type) if file_type.is_dir() => {}
            _ => continue,
        }

        if let Err(error) = remove_stale_dir(&path) {
            // The leftover only inflates the reported disk usage of the
            // toolchain, it must not stop the installation.
            tracing::warn!(
                "Failed to remove the stale staging dir {}: {error}. The installation continues.",
                path.display()
            );
        }
    }

    Ok(())
}

/// Remove the stale staging directory [path] and everything it contains.
///
/// # Errors
///
/// Returns an error when the directory cannot be removed. The caller
/// reports the failure and continues with the next leftover.
fn remove_stale_dir(path: &Path) -> std::io::Result<()> {
    #[cfg(test)]
    {
        if STALE_DIR_REMOVAL_FAILS.with(std::cell::Cell::get) {
            return Err(std::io::Error::new(
                std::io::ErrorKind::PermissionDenied,
                "the removal of the stale staging directory is blocked",
            ));
        }
    }

    fs::remove_dir_all(path)
}

/// Whether the staging directory [name] was created by the running process.
fn belongs_to_current_process(name: &str) -> bool {
    let Some(rest) = name.strip_prefix(STAGING_DIR_PREFIX) else {
        return false;
    };
    let Some((pid, _counter)) = rest.split_once('-') else {
        return false;
    };

    pid.parse::<u32>()
        .is_ok_and(|pid| pid == std::process::id())
}

/// Expand every entry of [archive] into the staging directory [`staging_dir`].
///
/// The entries are bounded by [limits]: an archive with too many entries or
/// with a payload that is too large is refused.
fn extract_into_staging<R: Read + Seek>(
    archive: &mut ZipArchive<R>,
    staging_dir: &Path,
    limits: &ArchiveLimits,
) -> Result<()> {
    let mut validator = DirectoryValidator::new(staging_dir)?;
    let mut total_size = 0u64;
    let mut collisions = StagingCollisions::default();
    let mut created_symlinks = Vec::new();

    for index in 0..archive.len() {
        let mut entry = archive
            .by_index(index)
            .map_err(|e| anyhow!("Failed to read entry {index}: {e}"))?;

        let entry_name = entry
            .name()
            .map_err(|e| anyhow!("Failed to read the name of entry {index}: {e}"))?
            .into_owned();

        if entry_name.len() > MAX_ENTRY_NAME_LEN {
            return Err(anyhow!(
                "Refusing to extract toolchain entry with an excessively long name ({} bytes, the limit is {MAX_ENTRY_NAME_LEN} bytes)",
                entry_name.len()
            ));
        }

        let unix_mode = entry.unix_mode();
        let relative = relative_entry_path(&entry_name)?;

        // An entry that would end up inside the staging directory breaks the
        // merge, so it is skipped instead of aborting the whole installation.
        // The skipped entries are counted and reported as a whole, a hostile
        // archive must not flood the log of the device.
        if let Some(component) = staging_dir_component(&relative) {
            collisions.record(&entry_name, component);
            continue;
        }

        // Preserve relative symlinks that stay inside the staging directory;
        // skip absolute or escaping ones.
        if unix_mode.is_some_and(|mode| mode & S_IFMT == S_IFLNK) {
            let mut target_bytes = Vec::new();
            let declared_size = entry.size();
            if declared_size > MAX_ENTRY_NAME_LEN as u64 {
                continue;
            }
            if copy_entry_limited(
                &mut entry,
                &mut target_bytes,
                declared_size,
                &mut total_size,
                limits.max_total_size,
            )
            .is_err()
            {
                continue;
            }
            let Ok(target_str) = std::str::from_utf8(&target_bytes) else {
                continue;
            };
            let outpath = validator.resolve(&relative, &entry_name)?;
            if create_safe_symlink(&relative, Path::new(target_str), &outpath)? {
                created_symlinks.push(relative);
            }
            continue;
        }

        let outpath = validator.resolve(&relative, &entry_name)?;

        if entry.is_dir() {
            remove_symlink_at(&outpath)?;
            fs::create_dir_all(&outpath)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", outpath.display()))?;
            continue;
        }

        let declared_size = entry.size();
        if declared_size > MAX_ENTRY_UNCOMPRESSED_SIZE {
            return Err(anyhow!(
                "Refusing to extract toolchain entry '{entry_name}': it declares {declared_size} bytes, which exceeds the maximum uncompressed size of a single entry ({MAX_ENTRY_UNCOMPRESSED_SIZE} bytes)"
            ));
        }
        if declared_size > limits.max_total_size.saturating_sub(total_size) {
            return Err(anyhow!(
                "Refusing to extract toolchain archive: it expands beyond the maximum uncompressed size of {} bytes",
                limits.max_total_size
            ));
        }

        if let Some(parent) = outpath.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", parent.display()))?;
        }
        remove_symlink_at(&outpath)?;

        {
            let outfile = File::create(&outpath)
                .map_err(|e| anyhow!("Failed to create {}: {e}", outpath.display()))?;
            let mut writer = BufWriter::with_capacity(COPY_BUFFER_SIZE, outfile);
            copy_entry_limited(
                &mut entry,
                &mut writer,
                declared_size,
                &mut total_size,
                limits.max_total_size,
            )
            .map_err(|e| anyhow!("Failed to write {}: {e}", outpath.display()))?;
            writer
                .flush()
                .map_err(|e| anyhow!("Failed to write {}: {e}", outpath.display()))?;
        }

        apply_executable_permission(&outpath, &relative, unix_mode)?;
    }

    prune_escaping_symlinks(staging_dir, &created_symlinks)?;
    Ok(())
}

/// Expand every entry of the tar [archive] into the staging directory
/// [`staging_dir`].
///
/// The entries are bounded by [limits] exactly like the ZIP entries. Relative
/// symlinks that stay inside the staging directory are preserved; hard links,
/// special entries, and unsafe symlinks are skipped.
fn extract_tar_into_staging<R: Read>(
    archive: &mut TarArchive<R>,
    staging_dir: &Path,
    limits: &ArchiveLimits,
) -> Result<()> {
    let mut validator = DirectoryValidator::new(staging_dir)?;
    let mut total_size = 0u64;
    let mut collisions = StagingCollisions::default();
    let mut created_symlinks = Vec::new();
    let mut entry_count = 0usize;

    let entries = archive
        .entries()
        .map_err(|e| anyhow!("Failed to read toolchain archive entries: {e}"))?;

    for entry in entries {
        let mut entry =
            entry.map_err(|e| anyhow!("Failed to read a toolchain archive entry: {e}"))?;

        entry_count += 1;
        if entry_count > limits.max_entries {
            return Err(anyhow!(
                "Refusing to install toolchain archive with more than {} entries",
                limits.max_entries
            ));
        }

        let entry_type = entry.header().entry_type();
        let is_symlink = entry_type.is_symlink();
        // Hard links and special files are never materialised.
        if !entry_type.is_file() && !entry_type.is_dir() && !is_symlink {
            continue;
        }

        let entry_name = entry
            .path()
            .map_err(|e| anyhow!("Failed to read the name of a toolchain archive entry: {e}"))?
            .to_string_lossy()
            .into_owned();

        if entry_name.len() > MAX_ENTRY_NAME_LEN {
            return Err(anyhow!(
                "Refusing to extract toolchain entry with an excessively long name ({} bytes, the limit is {MAX_ENTRY_NAME_LEN} bytes)",
                entry_name.len()
            ));
        }

        let relative = relative_entry_path(&entry_name)?;

        if let Some(component) = staging_dir_component(&relative) {
            collisions.record(&entry_name, component);
            continue;
        }

        let outpath = validator.resolve(&relative, &entry_name)?;

        if is_symlink {
            let Some(target) = entry
                .link_name()
                .map_err(|e| anyhow!("Failed to read symlink target of '{entry_name}': {e}"))?
            else {
                continue;
            };
            if create_safe_symlink(&relative, &target, &outpath)? {
                created_symlinks.push(relative);
            }
            continue;
        }

        if entry_type.is_dir() {
            remove_symlink_at(&outpath)?;
            fs::create_dir_all(&outpath)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", outpath.display()))?;
            continue;
        }

        let declared_size = entry.header().size().map_err(|e| {
            anyhow!("Failed to read the size of the toolchain entry '{entry_name}': {e}")
        })?;
        if declared_size > MAX_ENTRY_UNCOMPRESSED_SIZE {
            return Err(anyhow!(
                "Refusing to extract toolchain entry '{entry_name}': it declares {declared_size} bytes, which exceeds the maximum uncompressed size of a single entry ({MAX_ENTRY_UNCOMPRESSED_SIZE} bytes)"
            ));
        }
        if declared_size > limits.max_total_size.saturating_sub(total_size) {
            return Err(anyhow!(
                "Refusing to extract toolchain archive: it expands beyond the maximum uncompressed size of {} bytes",
                limits.max_total_size
            ));
        }

        if let Some(parent) = outpath.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", parent.display()))?;
        }
        remove_symlink_at(&outpath)?;

        {
            let outfile = File::create(&outpath)
                .map_err(|e| anyhow!("Failed to create {}: {e}", outpath.display()))?;
            let mut writer = BufWriter::with_capacity(COPY_BUFFER_SIZE, outfile);
            copy_entry_limited(
                &mut entry,
                &mut writer,
                declared_size,
                &mut total_size,
                limits.max_total_size,
            )
            .map_err(|e| anyhow!("Failed to write {}: {e}", outpath.display()))?;
            writer
                .flush()
                .map_err(|e| anyhow!("Failed to write {}: {e}", outpath.display()))?;
        }

        let unix_mode = entry.header().mode().ok();
        apply_executable_permission(&outpath, &relative, unix_mode)?;
    }

    prune_escaping_symlinks(staging_dir, &created_symlinks)?;
    Ok(())
}

/// Remove an existing symlink at `path` so subsequent writes cannot follow it.
fn remove_symlink_at(path: &Path) -> Result<()> {
    if let Ok(metadata) = fs::symlink_metadata(path)
        && metadata.file_type().is_symlink()
    {
        fs::remove_file(path)
            .map_err(|e| anyhow!("Failed to replace symlink {}: {e}", path.display()))?;
    }
    Ok(())
}

/// Maximum symlink hops followed while verifying created symlinks stay inside
/// the staging directory.
const MAX_SYMLINK_HOPS: usize = 40;

/// Returns `true` when `target` is a safe relative symlink target for an entry
/// at `link_relative` that stays strictly inside the archive root.
fn is_safe_internal_symlink(link_relative: &Path, target: &Path) -> bool {
    let target_str = target.to_string_lossy();
    if target_str.is_empty() || target_str.len() > MAX_ENTRY_NAME_LEN || target_str.contains('\0') {
        return false;
    }
    if target.is_absolute() {
        return false;
    }

    let mut depth = 0usize;
    if let Some(parent) = link_relative.parent() {
        for component in parent.components() {
            match component {
                Component::Normal(_) => depth += 1,
                Component::CurDir => {}
                Component::ParentDir | Component::RootDir | Component::Prefix(_) => return false,
            }
        }
    }

    for component in target.components() {
        match component {
            Component::RootDir | Component::Prefix(_) => return false,
            Component::CurDir => {}
            Component::ParentDir => {
                if depth == 0 {
                    return false;
                }
                depth -= 1;
            }
            Component::Normal(name) => {
                if name
                    .to_str()
                    .is_some_and(|s| s.starts_with(STAGING_DIR_PREFIX))
                {
                    return false;
                }
                depth += 1;
            }
        }
    }

    depth >= 1
}

/// Create a Unix symlink at `outpath -> target` when `target` is a safe
/// relative path inside the archive root. Returns `true` if a symlink was
/// created.
fn create_safe_symlink(link_relative: &Path, target: &Path, outpath: &Path) -> Result<bool> {
    if !is_safe_internal_symlink(link_relative, target) {
        return Ok(false);
    }

    #[cfg(unix)]
    {
        if let Some(parent) = outpath.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", parent.display()))?;
        }
        if let Ok(metadata) = fs::symlink_metadata(outpath) {
            if metadata.file_type().is_dir() {
                return Ok(false);
            }
            fs::remove_file(outpath)
                .map_err(|e| anyhow!("Failed to replace {}: {e}", outpath.display()))?;
        }
        std::os::unix::fs::symlink(target, outpath).map_err(|e| {
            anyhow!(
                "Failed to create symlink {} -> {}: {e}",
                outpath.display(),
                target.display()
            )
        })?;
        Ok(true)
    }

    #[cfg(not(unix))]
    {
        let _ = outpath;
        Ok(false)
    }
}

/// Remove any symlink created during extraction that chains through another
/// symlink to escape `staging_dir` or form a cycle.
fn prune_escaping_symlinks(staging_dir: &Path, symlinks: &[PathBuf]) -> Result<()> {
    #[cfg(unix)]
    {
        // Evaluate every symlink before deleting any, so removing one member
        // of a cycle or escape chain cannot hide another member of the same chain.
        let unsafe_links: Vec<&PathBuf> = symlinks
            .iter()
            .filter(|relative| !symlink_stays_inside_root(staging_dir, relative))
            .collect();
        for relative in unsafe_links {
            let path = staging_dir.join(relative);
            if fs::symlink_metadata(&path).is_ok_and(|m| m.file_type().is_symlink()) {
                fs::remove_file(&path).map_err(|e| {
                    anyhow!("Failed to remove unsafe symlink {}: {e}", path.display())
                })?;
            }
        }
    }
    #[cfg(not(unix))]
    {
        let _ = (staging_dir, symlinks);
    }
    Ok(())
}

/// Walk `relative` within `root` expanding any existing symlinks step by step,
/// returning `false` if any step escapes `root`, becomes absolute, or exceeds
/// [`MAX_SYMLINK_HOPS`].
#[cfg(unix)]
fn symlink_stays_inside_root(root: &Path, relative: &Path) -> bool {
    let mut pending: std::collections::VecDeque<std::ffi::OsString> = relative
        .components()
        .filter_map(|c| match c {
            Component::Normal(name) => Some(name.to_os_string()),
            Component::ParentDir => Some(std::ffi::OsString::from("..")),
            Component::CurDir | Component::RootDir | Component::Prefix(_) => None,
        })
        .collect();
    let mut current: Vec<std::ffi::OsString> = Vec::new();
    let mut hops = 0usize;

    while let Some(part) = pending.pop_front() {
        if part == "." || part.is_empty() {
            continue;
        }
        if part == ".." {
            if current.pop().is_none() {
                return false;
            }
            continue;
        }

        current.push(part);
        let mut disk_path = root.to_path_buf();
        for segment in &current {
            disk_path.push(segment);
        }

        let Ok(metadata) = fs::symlink_metadata(&disk_path) else {
            // Target does not exist yet (e.g. provided by another archive);
            // keep checking any remaining components lexically.
            continue;
        };
        if !metadata.file_type().is_symlink() {
            continue;
        }

        hops += 1;
        if hops > MAX_SYMLINK_HOPS {
            return false;
        }
        let Ok(target) = fs::read_link(&disk_path) else {
            return false;
        };
        if target.is_absolute() {
            return false;
        }
        current.pop();
        let target_parts: Vec<std::ffi::OsString> = target
            .components()
            .filter_map(|c| match c {
                Component::Normal(name) => Some(name.to_os_string()),
                Component::ParentDir => Some(std::ffi::OsString::from("..")),
                Component::CurDir | Component::RootDir | Component::Prefix(_) => None,
            })
            .collect();
        for part in target_parts.into_iter().rev() {
            pending.push_front(part);
        }
    }

    !current.is_empty()
}

/// The path component of [relative] that would collide with the staging
/// directory, if there is one.
///
/// The staging directory lives inside the target directory, therefore an
/// entry that carries such a component would be written into the staging
/// directory itself and would break the merge of the staged files.
#[optimize(speed)]
fn staging_dir_component(relative: &Path) -> Option<&str> {
    relative.components().find_map(|component| match component {
        Component::Normal(name) => name
            .to_str()
            .filter(|name| name.starts_with(STAGING_DIR_PREFIX)),
        _ => None,
    })
}

/// Counts the archive entries that are skipped because they would collide
/// with the staging directory of the installation.
///
/// A hostile archive can carry hundreds of thousands of such entries. The
/// entries are counted and only the first one is reported, so that the
/// installation does not flood the log of the device with one line per
/// entry.
#[derive(Debug, Default)]
struct StagingCollisions {
    /// Number of the skipped entries.
    count: usize,
    /// Name of the first skipped entry.
    first_entry: Option<String>,
    /// The path component of the first skipped entry that collides with the
    /// staging directory.
    first_component: Option<String>,
}

impl StagingCollisions {
    /// Record the entry [`entry_name`] that was skipped because its path
    /// component [component] collides with the staging directory.
    fn record(&mut self, entry_name: &str, component: &str) {
        if self.count == 0 {
            self.first_entry = Some(entry_name.to_string());
            self.first_component = Some(component.to_string());
        }
        self.count += 1;
    }

    /// The number of the skipped entries.
    fn count(&self) -> usize {
        self.count
    }

    /// The summary of the skipped entries.
    ///
    /// The summary is a single line that names the first skipped entry and
    /// the total number of the skipped entries. It is `None` when no entry
    /// was skipped at all.
    fn summary(&self) -> Option<String> {
        let first_entry = self.first_entry.as_deref()?;
        let first_component = self.first_component.as_deref().unwrap_or_default();

        Some(format!(
            "Skipped {} toolchain archive entries that collide with the staging directory, the first one is '{first_entry}' (the path component '{first_component}')",
            self.count()
        ))
    }
}

impl Drop for StagingCollisions {
    fn drop(&mut self) {
        // The summary is reported on every path of the extraction, also when
        // the extraction fails: the number of the skipped entries has to be
        // visible.
        if let Some(summary) = self.summary() {
            tracing::warn!("{summary}");
        }
    }
}

/// Copy the content of an archive entry into [writer].
///
/// The copy is bounded twice: an entry may never expand beyond the size it
/// declares in the archive and the sum of all entries may never exceed
/// [`max_total_size`]. Both limits are enforced while the data is written, so
/// that a hostile archive cannot fill up the storage of the device.
fn copy_entry_limited<R: Read, W: Write>(
    reader: &mut R,
    writer: &mut W,
    declared_size: u64,
    total_size: &mut u64,
    max_total_size: u64,
) -> Result<u64> {
    let mut buffer = vec![0u8; COPY_BUFFER_SIZE];
    let mut written = 0u64;

    loop {
        let remaining = declared_size.saturating_sub(written);
        // One byte more than the remaining budget is read, so that an entry
        // which expands beyond its declared size is detected.
        let chunk = usize::try_from(remaining.saturating_add(1).min(COPY_BUFFER_SIZE as u64))
            .unwrap_or(COPY_BUFFER_SIZE);

        let read = reader
            .read(&mut buffer[..chunk])
            .map_err(|e| anyhow!("Failed to read archive entry: {e}"))?;
        if read == 0 {
            break;
        }

        written += read as u64;
        if written > declared_size {
            return Err(anyhow!(
                "Archive entry expands beyond its declared size of {declared_size} bytes"
            ));
        }

        *total_size += read as u64;
        if *total_size > max_total_size {
            return Err(anyhow!(
                "Toolchain archive expands beyond the maximum uncompressed size of {max_total_size} bytes"
            ));
        }

        writer
            .write_all(&buffer[..read])
            .map_err(|e| anyhow!("Failed to write archive entry: {e}"))?;
    }

    Ok(written)
}

/// Validate the name of an archive entry and return it as a relative path.
///
/// Absolute paths, rooted paths and paths containing `..` components are
/// rejected: those are the lexical forms of a zip-slip attack and they are
/// enough to keep every entry inside the staging directory.
///
/// `.` components carry no meaning in an archive path, so they are dropped:
/// the root entry of a tar archive (`./`) becomes the empty path, which names
/// the staging directory itself.
#[optimize(speed)]
fn relative_entry_path(entry_name: &str) -> Result<PathBuf> {
    if entry_name.trim().is_empty() {
        return Err(anyhow!(
            "Refusing to extract toolchain entry with an empty name"
        ));
    }

    let relative = Path::new(entry_name);
    if relative.is_absolute() {
        return Err(anyhow!(
            "Refusing to extract toolchain entry with an absolute path: {entry_name}"
        ));
    }

    let mut normalized = PathBuf::new();
    for component in relative.components() {
        match component {
            Component::ParentDir => {
                return Err(anyhow!(
                    "Refusing to extract toolchain entry that escapes the target directory: {entry_name}"
                ));
            }
            Component::RootDir | Component::Prefix(_) => {
                return Err(anyhow!(
                    "Refusing to extract toolchain entry with a rooted path: {entry_name}"
                ));
            }
            Component::CurDir => {}
            Component::Normal(name) => normalized.push(name),
        }
    }

    Ok(normalized)
}

/// Apply the execute permission to [outpath] when the entry requires it.
#[cfg(unix)]
fn apply_executable_permission(
    outpath: &Path,
    relative: &Path,
    unix_mode: Option<u32>,
) -> Result<()> {
    if !entry_is_executable(relative, unix_mode) {
        return Ok(());
    }

    let mut permissions = fs::metadata(outpath)
        .map_err(|e| anyhow!("Failed to read permissions of {}: {e}", outpath.display()))?
        .permissions();
    permissions.set_mode(0o755);
    fs::set_permissions(outpath, permissions)
        .map_err(|e| anyhow!("Failed to set permissions of {}: {e}", outpath.display()))?;

    Ok(())
}

/// The file mode of an archive entry is a Unix concept, on other platforms the
/// recorded mode is ignored.
#[cfg(not(unix))]
fn apply_executable_permission(
    _outpath: &Path,
    _relative: &Path,
    _unix_mode: Option<u32>,
) -> Result<()> {
    Ok(())
}

/// Decide whether the extracted entry has to be marked executable.
///
/// The mode recorded in the archive wins when it carries an executable bit.
/// Otherwise the decision is derived from the path of the entry *inside* the
/// archive: the binaries live in a `bin` directory and the shared libraries
/// are loaded by the dynamic linker.
#[cfg(unix)]
fn entry_is_executable(relative: &Path, unix_mode: Option<u32>) -> bool {
    if let Some(mode) = unix_mode
        && mode & 0o111 != 0
    {
        return true;
    }

    is_executable_by_path(relative)
}

/// Decide whether the entry has to be executable because of its path inside
/// the archive.
#[cfg(unix)]
fn is_executable_by_path(relative: &Path) -> bool {
    if let Some(parent) = relative.parent()
        && parent.components().any(
            |component| matches!(component, Component::Normal(name) if name == OsStr::new("bin")),
        )
    {
        return true;
    }

    match relative
        .extension()
        .and_then(|extension| extension.to_str())
    {
        // `libfoo.so` as well as the versioned `libfoo.so.1`.
        Some("so") => true,
        Some(extension) if extension.starts_with("so.") => true,
        _ => false,
    }
}

/// Move the content of the staging directory [staging] into [target].
///
/// Files that already exist in the target are replaced, files that are not
/// part of the archive are left untouched: the toolchain is assembled from
/// several archives.
fn merge_staging_dir(staging: &Path, target: &Path) -> Result<()> {
    merge_directory(staging, target)
}

/// Merge the content of the directory [source] into the directory [target].
fn merge_directory(source: &Path, target: &Path) -> Result<()> {
    // The entries are collected first: the files are moved out of [source]
    // while the directory is walked.
    let entries: Vec<PathBuf> = fs::read_dir(source)
        .map_err(|e| anyhow!("Failed to read staging dir {}: {e}", source.display()))?
        .map(|entry| {
            entry
                .map(|entry| entry.path())
                .map_err(|e| anyhow!("Failed to read staging dir {}: {e}", source.display()))
        })
        .collect::<Result<Vec<PathBuf>>>()?;

    for source_path in entries {
        let Some(file_name) = source_path.file_name() else {
            continue;
        };
        let file_type = fs::symlink_metadata(&source_path)
            .map_err(|e| anyhow!("Failed to inspect {}: {e}", source_path.display()))?
            .file_type();
        let destination = target.join(file_name);

        if file_type.is_dir() {
            // A file of the same name in the target is replaced by the directory.
            if let Ok(metadata) = fs::symlink_metadata(&destination)
                && !metadata.is_dir()
            {
                fs::remove_file(&destination)
                    .map_err(|e| anyhow!("Failed to replace {}: {e}", destination.display()))?;
            }
            fs::create_dir_all(&destination)
                .map_err(|e| anyhow!("Failed to create dir {}: {e}", destination.display()))?;
            merge_directory(&source_path, &destination)?;
        } else {
            merge_file(&source_path, &destination)?;
        }
    }

    Ok(())
}

/// Move the file [source] onto [destination], replacing an existing file.
fn merge_file(source: &Path, destination: &Path) -> Result<()> {
    // A directory of the same name in the target is replaced by the file.
    if let Ok(metadata) = fs::symlink_metadata(destination)
        && metadata.is_dir()
    {
        fs::remove_dir_all(destination)
            .map_err(|e| anyhow!("Failed to replace {}: {e}", destination.display()))?;
    }

    match fs::rename(source, destination) {
        Ok(()) => Ok(()),
        Err(error) => {
            // `rename` does not replace an existing file on every platform.
            if fs::symlink_metadata(destination).is_ok() {
                fs::remove_file(destination)
                    .map_err(|e| anyhow!("Failed to replace {}: {e}", destination.display()))?;
                fs::rename(source, destination).map_err(|e| {
                    anyhow!(
                        "Failed to move {} to {}: {e}",
                        source.display(),
                        destination.display()
                    )
                })?;
                Ok(())
            } else {
                Err(anyhow!(
                    "Failed to move {} to {}: {error}",
                    source.display(),
                    destination.display()
                ))
            }
        }
    }
}

/// Validates the destination path of the archive entries.
///
/// The directories that were already inspected during the current extraction
/// run are remembered, so that a big archive does not trigger a
/// `symlink_metadata` call for every path component of every entry.
struct DirectoryValidator {
    /// Root of the staging directory the entries are extracted into.
    root: PathBuf,
    /// Canonical form of the staging directory.
    canonical_root: PathBuf,
    /// Directories that are known not to be symbolic links.
    validated_dirs: HashSet<PathBuf>,
    /// Canonical form of the already inspected directories.
    canonical_dirs: HashMap<PathBuf, PathBuf>,
}

impl DirectoryValidator {
    /// Create a validator for the staging directory [root].
    fn new(root: &Path) -> Result<Self> {
        let canonical_root = fs::canonicalize(root)
            .map_err(|e| anyhow!("Failed to resolve staging dir {}: {e}", root.display()))?;

        let mut validated_dirs = HashSet::new();
        validated_dirs.insert(root.to_path_buf());

        Ok(Self {
            root: root.to_path_buf(),
            canonical_root,
            validated_dirs,
            canonical_dirs: HashMap::new(),
        })
    }

    /// Resolve the on-disk destination of the entry [relative].
    ///
    /// The resolved path is guaranteed to stay inside the staging directory:
    /// the lexical validation already rejected every absolute path and every
    /// path with a `..` component, and the directories of the path are checked
    /// for symbolic links.
    fn resolve(&mut self, relative: &Path, entry_name: &str) -> Result<PathBuf> {
        // The empty path names the staging directory itself: it is the root
        // entry of an archive (`./`), a directory entry without a parent to
        // validate.
        if relative.as_os_str().is_empty() {
            return Ok(self.root.clone());
        }

        let outpath = self.root.join(relative);

        if let Some(parent) = relative.parent() {
            let mut current = self.root.clone();
            for component in parent.components() {
                current.push(component);
                self.validate_directory(&current, entry_name)?;
            }
        }

        // Final containment check on the canonicalized parent directory.
        if let Some(parent) = outpath.parent() {
            let canonical_parent = self.canonical_directory(parent)?;
            if !canonical_parent.starts_with(&self.canonical_root) {
                return Err(anyhow!(
                    "Refusing to extract toolchain entry outside of the target directory: {entry_name}"
                ));
            }
        }

        Ok(outpath)
    }

    /// Make sure that [dir] is a real directory and not a symbolic link.
    fn validate_directory(&mut self, dir: &Path, entry_name: &str) -> Result<()> {
        if self.validated_dirs.contains(dir) {
            return Ok(());
        }

        match fs::symlink_metadata(dir) {
            Ok(metadata) => {
                if metadata.file_type().is_symlink() {
                    return Err(anyhow!(
                        "Refusing to extract toolchain entry through a symbolic link: {entry_name}"
                    ));
                }
                self.validated_dirs.insert(dir.to_path_buf());
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
                // The directory does not exist yet, it is created by the
                // extraction itself and therefore cannot be a symbolic link.
                self.validated_dirs.insert(dir.to_path_buf());
            }
            Err(error) => {
                return Err(anyhow!("Failed to inspect {}: {error}", dir.display()));
            }
        }

        Ok(())
    }

    /// Canonical form of [dir], cached over the entries of the archive.
    fn canonical_directory(&mut self, dir: &Path) -> Result<PathBuf> {
        if let Some(canonical) = self.canonical_dirs.get(dir) {
            return Ok(canonical.clone());
        }

        let canonical = canonicalize_existing_ancestor(dir)?;
        self.canonical_dirs
            .insert(dir.to_path_buf(), canonical.clone());

        Ok(canonical)
    }
}

/// Canonicalize the deepest existing ancestor of [path].
fn canonicalize_existing_ancestor(path: &Path) -> Result<PathBuf> {
    let mut current = path.to_path_buf();
    loop {
        match fs::canonicalize(&current) {
            Ok(canonical) => return Ok(canonical),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                if !current.pop() {
                    return Err(anyhow!("Failed to resolve path {}", path.display()));
                }
            }
            Err(e) => {
                return Err(anyhow!("Failed to resolve path {}: {e}", current.display()));
            }
        }
    }
}

fn version_command(bin_path: &Path) -> Command {
    let mut cmd = rustdroid_runtime::env::command_for_binary(&bin_path.to_string_lossy());
    cmd.arg("--version");
    cmd.env("PATH", rustdroid_runtime::env::default_path_env(None));
    cmd.env(
        "LD_LIBRARY_PATH",
        rustdroid_runtime::env::default_ld_library_path_env(),
    );
    // Match runner.rs so tools like `cargo` always have a writable HOME,
    // CARGO_HOME, TMPDIR, CA bundle, and cwd on Android.
    if let Some(runtime_paths) = rustdroid_runtime::paths::paths() {
        let support = Path::new(&runtime_paths.support_dir);
        if support.is_dir() {
            cmd.current_dir(support);
            if std::env::var_os("HOME").is_none_or(|v| v.is_empty()) {
                cmd.env("HOME", support);
            }
            if std::env::var_os("CARGO_HOME").is_none_or(|v| v.is_empty()) {
                cmd.env("CARGO_HOME", support.join(".cargo"));
            }
        }
        if std::env::var_os("TMPDIR").is_none_or(|v| v.is_empty())
            && std::fs::create_dir_all(&runtime_paths.tmp_dir).is_ok()
        {
            cmd.env("TMPDIR", &runtime_paths.tmp_dir);
        }
        if !runtime_paths.ca_bundle_path.is_empty()
            && Path::new(&runtime_paths.ca_bundle_path).is_file()
        {
            cmd.env("CARGO_HTTP_CAINFO", &runtime_paths.ca_bundle_path);
            cmd.env("SSL_CERT_FILE", &runtime_paths.ca_bundle_path);
        }
    }
    if let Some(preload) = rustdroid_runtime::paths::ld_preload_env() {
        cmd.env("LD_PRELOAD", preload);
    }
    if let Some(bin) = rustdroid_runtime::paths::toolchain_bin_dir() {
        cmd.env("RUSTDROID_TOOLCHAIN_BIN", bin);
    }
    cmd
}

/// The maximum time a `--version` probe may take.
///
/// A tool that hangs would wedge the whole toolchain probe forever: the
/// shared probe of the controller is only cleared when it completes. The
/// child is killed when the deadline passes.
const VERSION_PROBE_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(10);

/// How often a running probe is checked for its exit.
const VERSION_PROBE_POLL: std::time::Duration = std::time::Duration::from_millis(10);

fn query_version(bin_path: &Path) -> Option<String> {
    query_version_with_timeout(bin_path, VERSION_PROBE_TIMEOUT)
}

/// [`query_version`] with an explicit timeout (the tests use a short one).
fn query_version_with_timeout(bin_path: &Path, timeout: std::time::Duration) -> Option<String> {
    let output = output_with_timeout(version_command(bin_path), timeout)?;
    parse_version_output(Some(bin_path), &output)
}

/// Runs `command` and waits at most `timeout` for it.
///
/// The output is piped and read only after the child exited, so a child that
/// blocks on a full pipe cannot deadlock the wait: it is killed at the
/// deadline instead.
fn output_with_timeout(
    mut command: Command,
    timeout: std::time::Duration,
) -> Option<std::process::Output> {
    command.stdout(std::process::Stdio::piped());
    command.stderr(std::process::Stdio::piped());
    let mut child = command.spawn().ok()?;

    let deadline = std::time::Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => return child.wait_with_output().ok(),
            Ok(None) if std::time::Instant::now() < deadline => {
                std::thread::sleep(VERSION_PROBE_POLL);
            }
            _ => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
        }
    }
}

/// [`query_version`] as a Tokio child process.
async fn query_version_async(bin_path: &Path) -> Option<String> {
    query_version_async_with_timeout(bin_path, VERSION_PROBE_TIMEOUT).await
}

/// [`query_version_async`] with an explicit timeout.
async fn query_version_async_with_timeout(
    bin_path: &Path,
    timeout: std::time::Duration,
) -> Option<String> {
    let mut command = tokio::process::Command::from(version_command(bin_path));
    // Dropping the future on timeout kills the child instead of leaving it
    // behind.
    command.kill_on_drop(true);
    let output = match tokio::time::timeout(timeout, command.output()).await {
        Ok(Ok(output)) => output,
        Ok(Err(error)) => {
            tracing::warn!(
                bin = %bin_path.display(),
                %error,
                "failed to spawn toolchain version probe"
            );
            return None;
        }
        Err(_) => {
            tracing::warn!(
                bin = %bin_path.display(),
                timeout_ms = timeout.as_millis(),
                "toolchain version probe timed out"
            );
            return None;
        }
    };
    parse_version_output(Some(bin_path), &output)
}

fn compute_dir_size_mb(dir: &Path) -> u64 {
    if !dir.exists() {
        return 0;
    }
    let total_bytes: u64 = WalkDir::new(dir)
        .into_iter()
        .filter_map(std::result::Result::ok)
        .filter_map(|e| e.metadata().ok())
        .filter(Metadata::is_file)
        .map(|m| m.len())
        .sum();
    total_bytes / (1024 * 1024)
}

#[cfg(test)]
mod tests {
    use std::{
        fs,
        process::Command,
        time::{Duration, Instant},
    };

    use super::{
        StagingCollisions, executable_names_with, output_with_timeout,
        query_version_async_with_timeout,
    };

    #[test]
    #[cfg(unix)]
    fn test_a_hanging_tool_is_killed_after_the_timeout() {
        let mut command = Command::new("sh");
        command.arg("-c").arg("exec sleep 60");

        let started = Instant::now();
        let output = output_with_timeout(command, Duration::from_millis(100));

        assert!(output.is_none(), "a hanging tool has no output");
        assert!(
            started.elapsed() < Duration::from_secs(5),
            "the probe returns at the deadline instead of waiting for the tool"
        );
    }

    #[tokio::test]
    #[cfg(unix)]
    async fn test_a_hanging_async_tool_is_killed_after_the_timeout() {
        use std::os::unix::fs::PermissionsExt;

        let dir = tempfile::tempdir().expect("Failed to create tempdir");
        let script = dir.path().join("hang");
        fs::write(&script, "#!/bin/sh\nexec sleep 60\n").expect("Failed to write the tool");
        fs::set_permissions(&script, fs::Permissions::from_mode(0o755))
            .expect("Failed to make the tool executable");

        let started = Instant::now();
        let version = query_version_async_with_timeout(&script, Duration::from_millis(100)).await;

        assert!(version.is_none(), "a hanging tool has no version");
        assert!(
            started.elapsed() < Duration::from_secs(5),
            "the probe returns at the deadline instead of waiting for the tool"
        );
    }

    #[test]
    fn test_executable_names_expand_pathext_for_bare_names() {
        assert_eq!(
            executable_names_with("cargo", Some(".COM;.EXE")),
            vec!["cargo", "cargo.COM", "cargo.EXE"]
        );
        // A name that already carries an extension is used as it is.
        assert_eq!(
            executable_names_with("cargo.exe", Some(".COM;.EXE")),
            vec!["cargo.exe"]
        );
        // Empty PATHEXT entries are skipped.
        assert_eq!(
            executable_names_with("cargo", Some(";.EXE;")),
            vec!["cargo", "cargo.EXE"]
        );
        // Without PATHEXT the bare name is all there is.
        assert_eq!(executable_names_with("cargo", None), vec!["cargo"]);
    }

    #[test]
    fn test_staging_collisions_count_the_skipped_entries() {
        let mut collisions = StagingCollisions::default();

        // Nothing was skipped yet, there is nothing to report.
        assert_eq!(collisions.count(), 0);
        assert!(
            collisions.summary().is_none(),
            "An archive without collisions must not be reported"
        );

        collisions.record(".rustdroid-staging-1-0/evil.sh", ".rustdroid-staging-1-0");
        collisions.record(
            "share/.rustdroid-staging-2-0/evil.sh",
            ".rustdroid-staging-2-0",
        );

        assert_eq!(collisions.count(), 2);
    }

    #[test]
    fn test_staging_collisions_report_the_first_entry_and_the_total_count() {
        let mut collisions = StagingCollisions::default();

        for index in 0..1_000 {
            collisions.record(
                &format!(".rustdroid-staging-{index}-0/evil.sh"),
                ".rustdroid-staging",
            );
        }

        let summary = collisions
            .summary()
            .expect("The skipped entries have to be reported");

        // The summary names the first skipped entry and the total number of
        // the skipped entries.
        assert!(
            summary.contains("1000"),
            "The summary has to report the number of the skipped entries: {summary}"
        );
        assert!(
            summary.contains(".rustdroid-staging-0-0/evil.sh"),
            "The summary has to name the first skipped entry: {summary}"
        );
        // The summary is a single line, the log of the device must not be
        // flooded with one line per entry.
        assert!(
            !summary.contains('\n'),
            "The summary has to be a single line: {summary}"
        );
    }

    /// A temporary directory for the install dir tests.
    fn install_dir_test_dir() -> tempfile::TempDir {
        tempfile::tempdir().expect("Failed to create tempdir")
    }

    #[test]
    fn test_dedicated_install_dir_accepts_an_empty_dir() {
        let dir = install_dir_test_dir();

        super::ensure_dedicated_install_dir_at(dir.path(), None)
            .expect("An empty directory is a valid install directory");
    }

    #[test]
    fn test_dedicated_install_dir_accepts_a_missing_dir() {
        let dir = install_dir_test_dir();

        super::ensure_dedicated_install_dir_at(&dir.path().join("toolchain"), None)
            .expect("A missing directory is created by the installation");
    }

    #[test]
    fn test_dedicated_install_dir_accepts_the_leftovers_of_a_partial_merge() {
        let dir = install_dir_test_dir();

        // Only the standard library was merged: there is no `bin` yet, but the
        // directory is the toolchain of the app.
        std::fs::create_dir(dir.path().join("lib")).expect("Failed to create lib");
        std::fs::create_dir(dir.path().join(".rustdroid-staging-4242-0"))
            .expect("Failed to create staging dir");

        super::ensure_dedicated_install_dir_at(dir.path(), None)
            .expect("The leftovers of a partial merge are not foreign data");
    }

    #[test]
    fn test_dedicated_install_dir_accepts_the_default_dir() {
        let dir = install_dir_test_dir();
        std::fs::write(dir.path().join("leftover.txt"), "junk").expect("Failed to write file");

        // The app owns the default directory: whatever is inside it is a
        // leftover of an earlier installation.
        super::ensure_dedicated_install_dir_at(dir.path(), Some(dir.path()))
            .expect("The default toolchain directory is always accepted");
    }

    #[test]
    fn test_dedicated_install_dir_refuses_unrelated_data() {
        let dir = install_dir_test_dir();
        std::fs::write(dir.path().join("notes.txt"), "my notes").expect("Failed to write file");

        let error = super::ensure_dedicated_install_dir_at(dir.path(), None)
            .expect_err("A directory of unrelated data must be refused");

        assert!(error.to_string().contains("notes.txt"));
    }

    #[test]
    fn test_dedicated_install_dir_refuses_a_bin_file() {
        let dir = install_dir_test_dir();
        std::fs::write(dir.path().join("bin"), "not a directory").expect("Failed to write file");

        super::ensure_dedicated_install_dir_at(dir.path(), None)
            .expect_err("A `bin` file does not make a toolchain directory");
    }

    fn fake_output(code: i32, stdout: &str, stderr: &str) -> std::process::Output {
        #[cfg(unix)]
        let status = {
            use std::os::unix::process::ExitStatusExt;
            std::process::ExitStatus::from_raw(code << 8)
        };
        #[cfg(not(unix))]
        let status = std::process::Command::new("cmd")
            .args(["/C", &format!("exit {code}")])
            .status()
            .expect("exit status");
        std::process::Output {
            status,
            stdout: stdout.as_bytes().to_vec(),
            stderr: stderr.as_bytes().to_vec(),
        }
    }

    #[test]
    fn test_parse_version_output_handles_cargo_multiline_and_crlf() {
        let out = fake_output(
            0,
            "\r\ncargo 1.100.1 (abcdef 2026-12-01)\r\nextra line\r\n",
            "",
        );
        assert_eq!(
            super::parse_version_output(None, &out),
            Some("cargo 1.100.1 (abcdef 2026-12-01)".to_string())
        );
    }

    #[test]
    fn test_parse_version_output_reads_stderr_when_stdout_empty_on_success() {
        let out = fake_output(0, "   \n", "cargo 1.100.1 (abcdef 2026-12-01)\n");
        assert_eq!(
            super::parse_version_output(None, &out),
            Some("cargo 1.100.1 (abcdef 2026-12-01)".to_string())
        );
    }

    #[test]
    fn test_parse_version_output_rejects_nonzero_exit_and_empty_output() {
        let failed = fake_output(127, "cargo 1.100.1\n", "missing lib");
        assert_eq!(super::parse_version_output(None, &failed), None);

        let empty = fake_output(0, "", "  \n");
        assert_eq!(super::parse_version_output(None, &empty), None);
    }
}
