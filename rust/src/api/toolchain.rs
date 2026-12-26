use {anyhow::Result, std::path::Path};

use crate::frb_generated::StreamSink;

pub use rustdroid_toolchain::{
    downloader::{ToolchainProgress, ToolchainStage},
    models::{ToolInfo, ToolchainInfo},
};

use rustdroid_toolchain::{
    downloader,
    manager::{get_toolchain_info_async as query_toolchain_async, unpack_toolchain_archive},
};

/// The Dart views of the toolchain types.
///
/// The types are defined in `rustdroid-toolchain`, so `flutter_rust_bridge`
/// would treat them as opaque handles without the mirror declarations: every
/// field is listed here to keep the generated Dart classes plain data
/// classes. A field that is missing here is silently dropped from the Dart
/// class.
#[flutter_rust_bridge::frb(mirror(ToolchainInfo))]
pub struct _ToolchainInfo {
    pub install_path: String,
    pub disk_usage_mb: u64,
    pub rustc: ToolInfo,
    pub cargo: ToolInfo,
    pub rust_analyzer: ToolInfo,
}

#[flutter_rust_bridge::frb(mirror(ToolInfo))]
pub struct _ToolInfo {
    pub available: bool,
    pub version: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(ToolchainStage))]
pub enum _ToolchainStage {
    Downloading,
    Verifying,
    Done,
}

#[flutter_rust_bridge::frb(mirror(ToolchainProgress))]
pub struct _ToolchainProgress {
    pub stage: ToolchainStage,
    pub received: u64,
    pub total: u64,
    pub message: String,
    pub path: Option<String>,
    pub sha256: Option<String>,
}

/// Query status and installed versions of the on-device Rust toolchain.
///
/// Every tool is probed on its own: a missing toolchain is reported through
/// the `available` fields of the [`ToolInfo`]s and never as an error.
///
/// `custom_path` is validated like an installation target: the probe executes
/// the binaries it finds, so a directory on shared storage (or one that holds
/// the settings) is refused instead of being trusted.
///
/// # Errors
///
/// Returns an error when `custom_path` is not a safe toolchain directory. A
/// missing toolchain is reported in [`ToolchainInfo::is_installed`].
pub async fn get_toolchain_info(custom_path: Option<String>) -> Result<ToolchainInfo> {
    let custom_path = match custom_path {
        Some(path) => {
            let paths = rustdroid_runtime::paths::paths()
                .ok_or_else(|| anyhow::anyhow!("The runtime paths were not initialized"))?;
            Some(
                rustdroid_runtime::paths::validate_toolchain_dir(Path::new(&path), paths)?
                    .to_string_lossy()
                    .into_owned(),
            )
        }
        None => None,
    };
    query_toolchain_async(custom_path).await
}

/// Install a toolchain archive that has already been downloaded to disk.
///
/// The archive at `archive_path` is streamed from disk instead of being held
/// in memory, which keeps the peak memory usage low for large toolchain
/// downloads. A ZIP archive and a `tar.xz` archive are both supported, the
/// format is detected from the file content.
///
/// `expected_sha256` is the hexadecimal SHA-256 digest of the archive and it
/// is **required**: the installation is refused when the digest is missing,
/// blank or malformed. The digest is verified against the very same file
/// handle the archive is extracted from, *before* anything is written, so a
/// mismatch (or a tampered download) fails the installation without touching
/// the toolchain directory.
///
/// # Errors
///
/// Returns an error when the checksum is missing, malformed or does not
/// match, when the archive cannot be read, when its format is unsupported,
/// when it contains unsafe entries, or when the toolchain directory cannot be
/// written.
pub async fn install_toolchain_archive(
    archive_path: String,
    target_dir: String,
    expected_sha256: Option<String>,
) -> Result<ToolchainInfo> {
    // The target comes from Dart: it is validated at the bridge like the
    // settings setter, so an archive can never be merged into the settings,
    // the projects or another protected directory.
    let paths = rustdroid_runtime::paths::paths()
        .ok_or_else(|| anyhow::anyhow!("The runtime paths were not initialized"))?;
    let target_dir =
        rustdroid_runtime::paths::validate_toolchain_dir(Path::new(&target_dir), paths)?;
    let expected = expected_sha256.as_deref().map(str::parse).transpose()?;
    // The extraction is CPU and disk heavy (it can expand gigabytes): it runs
    // on the blocking pool of the runtime.
    tokio::task::spawn_blocking(move || {
        unpack_toolchain_archive(
            Path::new(&archive_path),
            &target_dir.to_string_lossy(),
            expected.as_ref(),
        )
    })
    .await?
}

/// Computes the SHA-256 digest of a local toolchain archive.
///
/// Used for offline/side-load imports when no trusted checksum manifest is
/// available. The digest is computed from the local file contents.
pub async fn hash_toolchain_archive(path: String) -> Result<String> {
    let path = std::path::PathBuf::from(path);
    tokio::task::spawn_blocking(move || rustdroid_toolchain::manager::sha256_file(&path)).await?
}

/// Downloads a toolchain archive and hashes it while it streams.
///
/// Only `https` URLs of GitHub are requested and every redirect hop is
/// validated. `max_bytes` bounds the transfer and `expected_sha256` is
/// verified while the bytes are written: the archive is never read from the
/// disk a second time. The progress is reported through the stream.
///
/// # Errors
///
/// This function never returns an error: the download errors are delivered
/// through the progress stream.
pub async fn download_toolchain_archive(
    url: String,
    destination: String,
    expected_sha256: Option<String>,
    max_bytes: u64,
    progress: StreamSink<ToolchainProgress>,
) -> Result<()> {
    let expected = match expected_sha256
        .as_deref()
        .map(str::parse::<rustdroid_toolchain::digest::Sha256Digest>)
    {
        Some(Ok(digest)) => Some(digest),
        Some(Err(error)) => {
            let _ = progress.add_error(error.to_string());
            return Ok(());
        }
        None => None,
    };
    let result = downloader::download_archive(
        &url,
        Path::new(&destination),
        expected.as_ref(),
        max_bytes,
        &mut |event| {
            // The app cancelled the stream (it was closed or disposed): the
            // download stops and keeps its partial file for a later resume.
            progress.add(event).is_ok()
        },
    )
    .await;

    match result {
        Ok(_) => Ok(()),
        Err(error) => {
            // The generated Dart returns the stream and ignores the result of
            // the call: the error has to travel through the stream.
            let _ = progress.add_error(error.to_string());
            Ok(())
        }
    }
}

#[cfg(test)]
mod tests {
    use rustdroid_runtime::test_support::ensure_paths;

    use super::*;

    #[tokio::test]
    async fn test_get_toolchain_info_refuses_a_protected_path() {
        ensure_paths();

        // The path comes from Dart: the probe executes the binaries it finds
        // there, so the settings directory is refused before anything runs.
        let error = get_toolchain_info(Some("/app/files/config".to_string()))
            .await
            .expect_err("the config directory is not a toolchain directory");

        assert!(
            error.to_string().contains("private directories"),
            "the error names the refused location: {error}"
        );
    }

    #[tokio::test]
    async fn test_install_refuses_a_protected_target_before_touching_the_archive() {
        ensure_paths();

        // The target is the settings directory: it is refused before the
        // archive is opened, so the missing archive path is irrelevant.
        let error = install_toolchain_archive(
            "/nonexistent/toolchain.zip".to_string(),
            "/app/files/config".to_string(),
            None,
        )
        .await
        .expect_err("the config directory is not a toolchain directory");

        assert!(
            error.to_string().contains("private directories"),
            "the error names the refused location: {error}"
        );
    }

    #[tokio::test]
    async fn test_install_opens_the_archive_for_a_valid_target() {
        ensure_paths();

        // A valid target passes the validation: the missing archive is the
        // error that is reported.
        let error = install_toolchain_archive(
            "/nonexistent/toolchain.zip".to_string(),
            "/app/files/custom/toolchain".to_string(),
            None,
        )
        .await
        .expect_err("the archive does not exist");

        assert!(
            !error.to_string().contains("private directories"),
            "a valid target is not refused: {error}"
        );
    }
}
