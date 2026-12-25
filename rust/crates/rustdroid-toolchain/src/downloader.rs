//! Streaming download of the toolchain archives.
//!
//! The archive is streamed from the network into the file while its SHA-256
//! digest is computed on the very same bytes: the file is hashed once, not
//! downloaded and then read again from the disk.
//!
//! Only `https` URLs of GitHub are requested (the release assets are served
//! there and GitHub redirects to its CDN), and every redirect hop is
//! validated like the first URL.

use crate::digest::{DigestError, Sha256Digest};

use std::path::{Path, PathBuf};

use {
    backon::{BackoffBuilder, ExponentialBuilder},
    headers::{ContentRange, HeaderMapExt},
    reqwest::{Client, ClientBuilder},
    sha2::{Digest, Sha256},
    thiserror::Error,
    tokio::io::{AsyncReadExt, AsyncWriteExt},
};

/// A stage of a toolchain download.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ToolchainStage {
    /// The archive is being received.
    Downloading,
    /// The digest is being verified.
    Verifying,
    /// The transfer is complete.
    Done,
}

/// The progress of a toolchain download.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ToolchainProgress {
    /// The stage of the download.
    pub stage: ToolchainStage,
    /// The bytes that were received so far.
    pub received: u64,
    /// The total size, 0 when the server does not report it.
    pub total: u64,
    /// A short human readable status.
    pub message: String,
    /// The path of the archive once the download is done.
    pub path: Option<String>,
    /// The lowercase hex SHA-256 digest once the download is done.
    pub sha256: Option<String>,
}

impl ToolchainProgress {
    /// A progress event without a result yet.
    fn running(stage: ToolchainStage, received: u64, total: u64, message: String) -> Self {
        Self {
            stage,
            received,
            total,
            message,
            path: None,
            sha256: None,
        }
    }
}

/// The outcome of a streaming download.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DownloadResult {
    /// The path of the downloaded archive.
    pub path: String,
    /// The lowercase hex SHA-256 digest of the archive.
    pub sha256: String,
    /// The number of downloaded bytes.
    pub size: u64,
}

/// Errors of the streaming download.
#[derive(Debug, Error)]
pub enum DownloadError {
    /// The URL is malformed or not trusted.
    #[error("Refusing to fetch {url}: {reason}")]
    UntrustedUrl {
        /// The requested URL.
        url: String,
        /// The reason of the refusal.
        reason: String,
    },
    /// The request failed.
    #[error("The request failed: {message}")]
    Request {
        /// The reason of the failure.
        message: String,
    },
    /// The server answered with an error status.
    #[error("The server answered with the status {status}")]
    Status {
        /// The status code.
        status: u16,
    },
    /// The transfer is larger than allowed.
    #[error("The download is larger than the allowed {limit} bytes")]
    TooLarge {
        /// The size the server announced, 0 when it announced none.
        announced: u64,
        /// The allowed size.
        limit: u64,
    },
    /// The archive could not be written.
    #[error("The archive could not be written: {0}")]
    Io(#[from] std::io::Error),
    /// The digest does not match the published one.
    #[error("The SHA-256 digest does not match: expected {expected}, got {actual}")]
    ChecksumMismatch {
        /// The published digest.
        expected: String,
        /// The digest of the downloaded bytes.
        actual: String,
    },
    /// The expected digest is empty or malformed.
    #[error(transparent)]
    Digest(#[from] DigestError),
    /// The caller cancelled the download.
    #[error("The download was cancelled")]
    Cancelled,
}

impl DownloadError {
    /// Whether another attempt may succeed.
    ///
    /// Only transient failures are retried: an untrusted URL, an oversized
    /// archive, a checksum mismatch or a cancelled download would fail the
    /// same way again.
    fn is_retryable(&self) -> bool {
        match self {
            Self::Request { .. } => true,
            Self::Status { status } => *status == 408 || *status == 429 || *status >= 500,
            _ => false,
        }
    }
}

/// The progress callback of a download.
///
/// It returns `false` to cancel the download. The partially downloaded file is
/// kept in that case, so a later call resumes it with an HTTP `Range` request.
type ProgressFn<'a> = &'a mut (dyn FnMut(ToolchainProgress) -> bool + Send);

/// The number of attempts of a download before it gives up.
const MAX_DOWNLOAD_ATTEMPTS: u32 = 3;

/// Validates that `url` points at a trusted GitHub download location.
///
/// Only `https` URLs on port 443 served by `github.com` or by a
/// `*.githubusercontent.com` host are accepted: the release metadata must
/// never send the app to a foreign host.
///
/// # Errors
///
/// Returns an error when the URL is malformed, is not HTTPS, or names a host or port that is not allowed.
pub fn validate_download_url(url: &str) -> Result<(), DownloadError> {
    let parsed = reqwest::Url::parse(url).map_err(|error| DownloadError::UntrustedUrl {
        url: url.to_string(),
        reason: format!("the URL is malformed ({error})"),
    })?;

    if parsed.scheme() != "https" {
        return Err(DownloadError::UntrustedUrl {
            url: url.to_string(),
            reason: "only https URLs are allowed".to_string(),
        });
    }

    let host = parsed.host_str().unwrap_or_default();
    let trusted_host = host == "github.com" || host.ends_with(".githubusercontent.com");
    if !trusted_host {
        return Err(DownloadError::UntrustedUrl {
            url: url.to_string(),
            reason: format!("the host \"{host}\" is not allowed"),
        });
    }

    if parsed.port_or_known_default() != Some(443) {
        return Err(DownloadError::UntrustedUrl {
            url: url.to_string(),
            reason: format!("the port {} is not allowed", parsed.port().unwrap_or(443)),
        });
    }

    Ok(())
}

/// Builds the client of the downloads: every redirect hop is validated.
///
/// The client starts from the CA bundle of the app, so a download trusts the
/// same roots as the shared HTTP client of the backend. The short helper is
/// repeated here because the shared client lives in `rustdroid_core`, which
/// depends on this crate and must not be depended on in return.
fn download_client() -> Result<Client, DownloadError> {
    with_ca_bundle(Client::builder())
        .redirect(reqwest::redirect::Policy::custom(|attempt| {
            // A custom policy does not inherit the default hop limit.
            if attempt.previous().len() >= 5 {
                return attempt.error("too many redirects");
            }
            match validate_download_url(attempt.url().as_str()) {
                Ok(()) => attempt.follow(),
                Err(error) => attempt.error(error),
            }
        }))
        .user_agent(concat!("RustDroid/", env!("CARGO_PKG_VERSION")))
        // A stalled connection must not hold the worker forever; a slow but
        // progressing download is not killed by a total deadline.
        .connect_timeout(std::time::Duration::from_secs(30))
        .read_timeout(std::time::Duration::from_secs(60))
        .build()
        .map_err(|error| DownloadError::Request {
            message: error.to_string(),
        })
}

/// Adds the certificates of the app CA bundle to a client builder.
///
/// A missing or unreadable bundle is not an error: the client then uses the
/// roots of rustls.
fn with_ca_bundle(builder: ClientBuilder) -> ClientBuilder {
    let mut builder = builder;
    if let Some(pem) = rustdroid_runtime::paths::read_ca_bundle()
        && let Ok(certificates) = reqwest::Certificate::from_pem_bundle(&pem)
    {
        for certificate in certificates {
            builder = builder.add_root_certificate(certificate);
        }
    }
    builder
}

/// Downloads `url` to `destination`, hashing the bytes while they stream.
///
/// `max_bytes` bounds the transfer: a server that announces or sends more is
/// refused. When `expected_sha256` is given the archive is only kept when its
/// digest matches; a mismatch removes the downloaded file.
///
/// An interrupted transfer (a dropped connection, a 5xx answer) is retried a
/// bounded number of times. The received bytes are kept in a `.part` file next
/// to the destination, tagged with the expected digest, and the next attempt
/// resumes them with an HTTP `Range` request, so a large archive is not
/// downloaded from zero again. The partial file survives the call too: a later
/// download of the same destination resumes it as well. It is removed when the
/// digest does not match or the archive is larger than allowed.
///
/// The progress callback cancels the download by returning `false`; the
/// partial file is kept for a later resume.
///
/// # Errors
///
/// Returns an error when the URL is not trusted, when the request fails on
/// every attempt, when the archive is larger than allowed, when it cannot be
/// written, when the digest does not match, or when the download is cancelled.
pub async fn download_archive(
    url: &str,
    destination: &Path,
    expected_sha256: Option<&Sha256Digest>,
    max_bytes: u64,
    on_progress: ProgressFn<'_>,
) -> Result<DownloadResult, DownloadError> {
    validate_download_url(url)?;

    let client = download_client()?;
    download_with_retries(
        &client,
        url,
        destination,
        expected_sha256,
        max_bytes,
        on_progress,
    )
    .await
}

/// Runs `download_once` until it succeeds or the attempts are exhausted.
async fn download_with_retries(
    client: &Client,
    url: &str,
    destination: &Path,
    expected_sha256: Option<&Sha256Digest>,
    max_bytes: u64,
    on_progress: ProgressFn<'_>,
) -> Result<DownloadResult, DownloadError> {
    // Three attempts in total: the first one and two retries with an
    // exponentially growing, jittered delay. The `Retryable` combinator is
    // not used: it retries an `FnMut` closure, and the download borrows the
    // `&mut` progress callback, which cannot escape the closure body. The
    // `Backoff` iterator gives the same delay schedule.
    let mut backoff = ExponentialBuilder::default()
        .with_min_delay(std::time::Duration::from_millis(300))
        .with_max_times(MAX_DOWNLOAD_ATTEMPTS as usize - 1)
        .with_jitter()
        .build();

    loop {
        match download_once(
            client,
            url,
            destination,
            expected_sha256,
            max_bytes,
            on_progress,
        )
        .await
        {
            Ok(result) => return Ok(result),
            Err(error) => {
                if !error.is_retryable() {
                    return Err(error);
                }
                match backoff.next() {
                    // The partial file is kept: the next attempt resumes it.
                    Some(delay) => tokio::time::sleep(delay).await,
                    None => return Err(error),
                }
            }
        }
    }
}

/// One attempt of `download_archive`, resuming `<destination>.part`.
async fn download_once(
    client: &Client,
    url: &str,
    destination: &Path,
    expected_sha256: Option<&Sha256Digest>,
    max_bytes: u64,
    on_progress: ProgressFn<'_>,
) -> Result<DownloadResult, DownloadError> {
    let partial = partial_path(destination, expected_sha256);
    let mut resume_from = partial_length(&partial, max_bytes).await;

    // The second round only runs when the server refuses the range of a
    // complete partial file (416): it is dropped and downloaded from zero.
    for _ in 0..2 {
        let mut request = client.get(url);
        if resume_from > 0 {
            request = request.header(reqwest::header::RANGE, format!("bytes={resume_from}-"));
        }
        let response = request
            .send()
            .await
            .map_err(|error| DownloadError::Request {
                message: error.to_string(),
            })?;

        if response.status() == reqwest::StatusCode::RANGE_NOT_SATISFIABLE && resume_from > 0 {
            let _ = tokio::fs::remove_file(&partial).await;
            resume_from = 0;
            continue;
        }

        return stream_response(
            response,
            &partial,
            destination,
            resume_from,
            expected_sha256,
            max_bytes,
            on_progress,
        )
        .await;
    }

    Err(DownloadError::Request {
        message: "the server refused the range request of the partial download".to_string(),
    })
}

/// The path of the partial file of [destination].
///
/// The expected digest tags the name: a partial belongs to exactly one
/// published archive, so a republished asset with the same file name never
/// resumes the bytes of an older release. The tag is derived from the digest
/// text, so an arbitrary string can never escape the directory.
fn partial_path(destination: &Path, expected_sha256: Option<&Sha256Digest>) -> PathBuf {
    let mut name = destination.as_os_str().to_os_string();
    if let Some(digest) = expected_sha256 {
        let tag = hex::encode(Sha256::digest(digest.as_str().as_bytes()));
        name.push(format!(".{}", &tag[..16]));
    }
    name.push(".part");
    PathBuf::from(name)
}

/// The length of the resumable partial file, 0 when there is none.
///
/// A partial file that is not a regular file (a symlink planted in a shared
/// temporary directory) or that is already larger than allowed is removed:
/// it is never appended to.
async fn partial_length(partial: &Path, max_bytes: u64) -> u64 {
    let Ok(metadata) = tokio::fs::symlink_metadata(partial).await else {
        return 0;
    };
    if !metadata.file_type().is_file() || metadata.len() > max_bytes {
        let _ = tokio::fs::remove_file(partial).await;
        return 0;
    }
    metadata.len()
}

/// Streams [response] into [partial], hashing and reporting as it goes.
///
/// `resume_from` is the number of bytes already in [partial]: a `206 Partial
/// Content` answer appends to them while a `200 OK` answer (the server ignored
/// the range) starts the file over. [partial] is renamed to [destination] only
/// after the transfer and the digest verification succeeded.
async fn stream_response(
    mut response: reqwest::Response,
    partial: &Path,
    destination: &Path,
    resume_from: u64,
    expected_sha256: Option<&Sha256Digest>,
    max_bytes: u64,
    on_progress: ProgressFn<'_>,
) -> Result<DownloadResult, DownloadError> {
    let status = response.status();
    if !status.is_success() {
        return Err(DownloadError::Status {
            status: status.as_u16(),
        });
    }

    let resuming = status == reqwest::StatusCode::PARTIAL_CONTENT;
    if resuming && resume_from == 0 {
        return Err(DownloadError::Request {
            message: "the server answered a partial response to a full request".to_string(),
        });
    }

    let total = response_total(&response, resuming, resume_from)?;
    if total > max_bytes {
        // A partial file can never be resumed into an archive that is bigger
        // than allowed: it would fail the same way on every later attempt.
        let _ = tokio::fs::remove_file(partial).await;
        return Err(DownloadError::TooLarge {
            announced: total,
            limit: max_bytes,
        });
    }

    if let Some(parent) = partial.parent() {
        tokio::fs::create_dir_all(parent).await?;
        restrict_download_directory(parent).await?;
    }

    let mut file = open_partial(partial, resuming).await?;
    let mut hasher = Sha256::new();
    let mut received = 0u64;

    if resuming {
        // The digest covers the whole archive: the bytes that are already on
        // the disk are hashed before the rest streams in.
        received = hash_partial(&mut hasher, partial).await?;
        if received != resume_from {
            return Err(DownloadError::Request {
                message: "the partial file changed while it was resumed".to_string(),
            });
        }
    }

    let transfer = transfer_body(
        &mut response,
        &mut file,
        &mut hasher,
        &mut received,
        total,
        max_bytes,
        on_progress,
    )
    .await;

    drop(file);

    if let Err(error) = transfer {
        // An interrupted transfer is kept: the next attempt resumes it. Only
        // a file that can never be completed is removed.
        if matches!(
            &error,
            DownloadError::TooLarge { .. } | DownloadError::ChecksumMismatch { .. }
        ) {
            let _ = tokio::fs::remove_file(partial).await;
        }
        return Err(error);
    }

    let sha256 = hex::encode(hasher.finalize());

    if let Some(expected) = expected_sha256 {
        if !on_progress(ToolchainProgress::running(
            ToolchainStage::Verifying,
            received,
            if total > received { total } else { received },
            "Verifying the SHA-256 digest".to_string(),
        )) {
            return Err(DownloadError::Cancelled);
        }
        if !expected.matches(&sha256) {
            let _ = tokio::fs::remove_file(partial).await;
            return Err(DownloadError::ChecksumMismatch {
                expected: expected.to_string(),
                actual: sha256,
            });
        }
    }

    tokio::fs::rename(partial, destination).await?;

    on_progress(ToolchainProgress {
        stage: ToolchainStage::Done,
        received,
        total: if total > received { total } else { received },
        message: "Download complete".to_string(),
        path: Some(destination.to_string_lossy().into_owned()),
        sha256: Some(sha256.clone()),
    });

    Ok(DownloadResult {
        path: destination.to_string_lossy().into_owned(),
        sha256,
        size: received,
    })
}

/// Streams the body of [response] into [file], updating [hasher] and reporting.
///
/// `received` starts at the bytes that are already on the disk and is updated
/// with every chunk. The transfer fails with `DownloadError::Cancelled` when
/// the progress callback asks to stop.
async fn transfer_body(
    response: &mut reqwest::Response,
    file: &mut tokio::fs::File,
    hasher: &mut Sha256,
    received: &mut u64,
    total: u64,
    max_bytes: u64,
    on_progress: ProgressFn<'_>,
) -> Result<(), DownloadError> {
    let mut last_report: Option<std::time::Instant> = None;
    while let Some(chunk) = response
        .chunk()
        .await
        .map_err(|error| DownloadError::Request {
            message: error.to_string(),
        })?
    {
        *received += chunk.len() as u64;
        if *received > max_bytes {
            return Err(DownloadError::TooLarge {
                announced: total,
                limit: max_bytes,
            });
        }
        file.write_all(&chunk).await?;
        hasher.update(&chunk);
        // The progress events are throttled: one per 100 ms is plenty for a
        // progress bar, and each event crosses the FFI boundary.
        let due = last_report.is_none_or(|at: std::time::Instant| at.elapsed().as_millis() >= 100);
        if due {
            last_report = Some(std::time::Instant::now());
            let amount = *received;
            if !on_progress(ToolchainProgress::running(
                ToolchainStage::Downloading,
                amount,
                // The announced total describes the encoded body, the received
                // bytes are the decoded ones: the reported total must never be
                // smaller than what was received.
                if total > amount { total } else { amount },
                format!("{amount} of {total} bytes"),
            )) {
                return Err(DownloadError::Cancelled);
            }
        }
    }
    file.flush().await?;
    file.sync_all().await?;
    Ok(())
}

/// Restricts the download directory to its owner on Unix.
///
/// The partial file is resumed by path, so another local user must not be
/// able to plant or replace it. The directory is the app's own download
/// directory: 0700 is enough for everything the app does in it.
#[cfg(unix)]
async fn restrict_download_directory(directory: &Path) -> Result<(), DownloadError> {
    use std::os::unix::fs::PermissionsExt;

    let metadata = tokio::fs::metadata(directory).await?;
    if metadata.permissions().mode() & 0o077 != 0 {
        tokio::fs::set_permissions(directory, std::fs::Permissions::from_mode(0o700)).await?;
    }
    Ok(())
}

/// Nothing to restrict outside of Unix.
#[cfg(not(unix))]
async fn restrict_download_directory(_directory: &Path) -> Result<(), DownloadError> {
    Ok(())
}

/// The total size of the archive of [response].
///
/// The announced size of a partial answer covers the remaining bytes only:
/// the total is the partial file plus the rest. The `Content-Range` of a
/// partial answer must start exactly at `resume_from`, otherwise the answer
/// does not belong to the partial file.
fn response_total(
    response: &reqwest::Response,
    resuming: bool,
    resume_from: u64,
) -> Result<u64, DownloadError> {
    if !resuming {
        return Ok(response.content_length().unwrap_or(0));
    }
    let content_range = response
        .headers()
        .typed_get::<ContentRange>()
        .ok_or_else(|| DownloadError::Request {
            message: "the server sent an invalid Content-Range".to_string(),
        })?;
    let start = content_range
        .bytes_range()
        .map(|(start, _end)| start)
        .ok_or_else(|| DownloadError::Request {
            message: "the server sent an unsatisfied Content-Range".to_string(),
        })?;
    if start != resume_from {
        return Err(DownloadError::Request {
            message: format!("the server resumed at {start} instead of {resume_from}"),
        });
    }
    Ok(content_range
        .bytes_len()
        .unwrap_or_else(|| resume_from.saturating_add(response.content_length().unwrap_or(0))))
}

/// Opens the partial file: appended to when [resuming], recreated otherwise.
async fn open_partial(partial: &Path, resuming: bool) -> Result<tokio::fs::File, DownloadError> {
    if resuming {
        // The partial file was checked to be a regular file: appending never
        // follows a planted symlink.
        return Ok(tokio::fs::OpenOptions::new()
            .append(true)
            .open(partial)
            .await?);
    }
    let _ = tokio::fs::remove_file(partial).await;
    // A new file is created exclusively: a pre-created symlink can never
    // redirect the write to another file.
    Ok(tokio::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(partial)
        .await?)
}

/// Hashes the bytes that are already in [partial] and returns their count.
async fn hash_partial(hasher: &mut Sha256, partial: &Path) -> Result<u64, DownloadError> {
    let mut existing = tokio::fs::File::open(partial).await?;
    let mut buffer = vec![0u8; 64 * 1024];
    let mut count = 0u64;
    loop {
        let read = existing.read(&mut buffer).await?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
        count += read as u64;
    }
    Ok(count)
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        std::{
            io::{Read, Write},
            net::TcpListener,
            sync::mpsc,
            thread,
        },
    };

    /// Starts a one-shot HTTP server and returns its URL.
    fn one_shot_server<R: AsRef<[u8]> + Send + 'static>(response: R) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").expect("a free port");
        let address = listener.local_addr().expect("the address");
        thread::spawn(move || {
            let (mut stream, _) = listener.accept().expect("a connection");
            let mut buffer = [0u8; 4096];
            let _ = stream.read(&mut buffer);
            stream.write_all(response.as_ref()).expect("the response");
        });
        format!("http://{address}/archive.zip")
    }

    /// Starts an HTTP server that answers [responses] in order, one per
    /// connection, and reports the request of every connection.
    fn server(responses: Vec<String>) -> (String, mpsc::Receiver<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").expect("a free port");
        let address = listener.local_addr().expect("the address");
        let (sender, receiver) = mpsc::channel();
        thread::spawn(move || {
            for response in responses {
                let (mut stream, _) = listener.accept().expect("a connection");
                let mut buffer = [0u8; 8192];
                let read = stream.read(&mut buffer).expect("the request");
                let _ = sender.send(String::from_utf8_lossy(&buffer[..read]).into_owned());
                stream.write_all(response.as_bytes()).expect("the response");
            }
        });
        (format!("http://{address}/archive.zip"), receiver)
    }

    fn runtime() -> tokio::runtime::Runtime {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .expect("a runtime")
    }

    #[test]
    fn test_only_https_urls_of_github_are_trusted() {
        assert!(validate_download_url("https://github.com/o/r/releases/download/v1/a.zip").is_ok());
        assert!(validate_download_url("https://objects.githubusercontent.com/blob").is_ok());

        assert!(matches!(
            validate_download_url("http://github.com/o/r"),
            Err(DownloadError::UntrustedUrl { .. })
        ));
        assert!(matches!(
            validate_download_url("https://example.com/archive.zip"),
            Err(DownloadError::UntrustedUrl { .. })
        ));
        assert!(matches!(
            validate_download_url("https://github.com:8443/archive.zip"),
            Err(DownloadError::UntrustedUrl { .. })
        ));
        assert!(matches!(
            validate_download_url("not a url"),
            Err(DownloadError::UntrustedUrl { .. })
        ));
        // A lookalike host is not a subdomain of githubusercontent.com.
        assert!(matches!(
            validate_download_url("https://evilgithubusercontent.com/x"),
            Err(DownloadError::UntrustedUrl { .. })
        ));
    }

    #[test]
    fn test_streams_a_file_and_hashes_it() {
        let body = b"hello toolchain";
        let url = one_shot_server(format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nContent-Type: application/octet-stream\r\n\r\nhello toolchain",
            body.len()
        ));
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        let mut progress = Vec::new();

        let result = runtime()
            .block_on(async {
                let response = Client::new().get(&url).send().await.expect("the response");
                stream_response(
                    response,
                    &partial_path(&destination, None),
                    &destination,
                    0,
                    None,
                    1024,
                    &mut |event| {
                        progress.push(event);
                        true
                    },
                )
                .await
            })
            .expect("the download");

        assert_eq!(result.size, body.len() as u64);
        assert_eq!(std::fs::read(&destination).expect("the file"), body);
        assert_eq!(result.sha256, hex::encode(Sha256::digest(body)));
        assert_eq!(
            progress.last().map(|event| event.stage),
            Some(ToolchainStage::Done)
        );
        assert!(
            progress
                .iter()
                .any(|event| event.stage == ToolchainStage::Downloading)
        );
    }

    #[test]
    fn test_a_blank_checksum_is_refused() {
        assert!(matches!(
            "   ".parse::<Sha256Digest>(),
            Err(DigestError::Empty)
        ));
    }

    #[test]
    fn test_an_untrusted_url_is_refused_before_any_request() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(download_archive(
            "https://example.com/archive.zip",
            &destination,
            None,
            1024,
            &mut |_| true,
        ));

        assert!(matches!(result, Err(DownloadError::UntrustedUrl { .. })));
    }

    #[test]
    fn test_a_checksum_mismatch_removes_the_file() {
        let url = one_shot_server(b"HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndata");
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(async {
            let response = Client::new().get(&url).send().await.expect("the response");
            stream_response(
                response,
                &partial_path(&destination, None),
                &destination,
                0,
                Some(
                    &"0000000000000000000000000000000000000000000000000000000000000000"
                        .parse::<Sha256Digest>()
                        .unwrap(),
                ),
                1024,
                &mut |_| true,
            )
            .await
        });

        assert!(matches!(
            result,
            Err(DownloadError::ChecksumMismatch { .. })
        ));
        assert!(!destination.exists());
        // No temporary file is left behind.
        assert_eq!(
            std::fs::read_dir(dir.path())
                .expect("the directory")
                .count(),
            0
        );
    }

    #[test]
    fn test_a_body_larger_than_allowed_is_refused() {
        let url = one_shot_server(b"HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n0123456789");
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(async {
            let response = Client::new().get(&url).send().await.expect("the response");
            stream_response(
                response,
                &partial_path(&destination, None),
                &destination,
                0,
                None,
                5,
                &mut |_| true,
            )
            .await
        });

        assert!(matches!(result, Err(DownloadError::TooLarge { .. })));
        assert!(!destination.exists());
    }

    #[test]
    fn test_an_error_status_is_refused() {
        let url = one_shot_server(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(async {
            let response = Client::new().get(&url).send().await.expect("the response");
            stream_response(
                response,
                &partial_path(&destination, None),
                &destination,
                0,
                None,
                1024,
                &mut |_| true,
            )
            .await
        });

        assert!(matches!(result, Err(DownloadError::Status { status: 404 })));
    }

    #[test]
    fn test_a_partial_download_is_resumed_with_a_range_request() {
        let body = b"hello toolchain";
        let expected = hex::encode(Sha256::digest(body));
        let digest = expected.parse::<Sha256Digest>().unwrap();
        let (url, requests) = server(vec![
            "HTTP/1.1 206 Partial Content\r\nContent-Length: 9\r\nContent-Range: bytes 6-14/15\r\n\r\ntoolchain"
                .to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, Some(&digest)), b"hello ")
            .expect("the partial file");

        let result = runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                Some(&digest),
                1024,
                &mut |_| true,
            ))
            .expect("the resumed download");

        // The digest covers the bytes of the disk and of the network.
        assert_eq!(result.sha256, digest.as_str());
        assert_eq!(result.size, body.len() as u64);
        assert_eq!(std::fs::read(&destination).expect("the file"), body);
        let request = requests.recv().expect("the request").to_lowercase();
        assert!(request.contains("range: bytes=6-"), "{request}");
    }

    #[test]
    fn test_a_server_that_ignores_the_range_restarts_the_download() {
        let body = b"hello toolchain";
        let (url, _requests) = server(vec![format!(
            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{}",
            body.len(),
            String::from_utf8_lossy(body)
        )]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), b"stale").expect("the partial file");

        let result = runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |_| true,
            ))
            .expect("the download");

        // The stale prefix is not kept in front of the full body.
        assert_eq!(std::fs::read(&destination).expect("the file"), body);
        assert_eq!(result.size, body.len() as u64);
    }

    #[test]
    fn test_a_complete_partial_file_is_restarted_after_a_416() {
        let body = b"0123456789";
        let (url, requests) = server(vec![
            "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Length: 0\r\n\r\n".to_string(),
            format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{}",
                body.len(),
                String::from_utf8_lossy(body)
            ),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), body).expect("the partial file");

        runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |_| true,
            ))
            .expect("the download");

        assert_eq!(std::fs::read(&destination).expect("the file"), body);
        assert!(!partial_path(&destination, None).exists());
        let first = requests.recv().expect("the request").to_lowercase();
        assert!(first.contains("range: bytes=10-"), "{first}");
        // After the 416 the partial file is gone: the retry asks for the
        // whole file again instead of sending the same range forever.
        let second = requests.recv().expect("the request").to_lowercase();
        assert!(!second.contains("range:"), "{second}");
    }

    #[test]
    fn test_a_cancelled_download_keeps_the_partial_file() {
        let (url, _requests) = server(vec![
            "HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n0123456789".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(download_with_retries(
            &Client::new(),
            &url,
            &destination,
            None,
            1024,
            &mut |_| false,
        ));

        assert!(matches!(result, Err(DownloadError::Cancelled)));
        assert!(!destination.exists());
        // What arrived is kept, so a later call can resume it.
        let partial = std::fs::read(partial_path(&destination, None)).expect("the partial file");
        assert!(!partial.is_empty());
    }

    #[test]
    fn test_a_transient_failure_is_retried() {
        let (url, _requests) = server(vec![
            "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n".to_string(),
            "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndata".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |_| true,
            ))
            .expect("the retried download");

        assert_eq!(std::fs::read(&destination).expect("the file"), b"data");
    }

    #[test]
    fn test_only_transient_errors_are_retryable() {
        assert!(
            DownloadError::Request {
                message: String::new()
            }
            .is_retryable()
        );
        for status in [408u16, 429, 500, 503] {
            assert!(DownloadError::Status { status }.is_retryable(), "{status}");
        }
        for status in [400u16, 403, 404, 416] {
            assert!(!DownloadError::Status { status }.is_retryable(), "{status}");
        }
        assert!(!DownloadError::Cancelled.is_retryable());
        assert!(!DownloadError::Digest(DigestError::Empty).is_retryable());
    }

    #[test]
    fn test_the_retries_are_bounded() {
        let (url, requests) = server(vec![
            "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n".to_string(),
            "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n".to_string(),
            "HTTP/1.1 500 Internal Server Error\r\nContent-Length: 0\r\n\r\n".to_string(),
            "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndata".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(download_with_retries(
            &Client::new(),
            &url,
            &destination,
            None,
            1024,
            &mut |_| true,
        ));

        assert!(matches!(result, Err(DownloadError::Status { status: 500 })));
        // Exactly MAX_DOWNLOAD_ATTEMPTS requests were sent: the successful
        // fourth answer was never consumed.
        let mut attempts = 0;
        while requests.try_recv().is_ok() {
            attempts += 1;
        }
        assert_eq!(attempts, MAX_DOWNLOAD_ATTEMPTS);
        assert!(!destination.exists());
    }

    #[test]
    fn test_a_redirect_to_a_foreign_host_is_refused() {
        let url = one_shot_server(
            "HTTP/1.1 302 Found\r\nLocation: https://example.com/archive.zip\r\nContent-Length: 0\r\n\r\n",
        );

        let result = runtime().block_on(async {
            download_client()
                .expect("the client")
                .get(&url)
                .send()
                .await
        });

        assert!(result.is_err());
    }

    #[test]
    fn test_a_redirect_that_downgrades_to_http_is_refused() {
        let url = one_shot_server(
            "HTTP/1.1 302 Found\r\nLocation: http://github.com/archive.zip\r\nContent-Length: 0\r\n\r\n",
        );

        let result = runtime().block_on(async {
            download_client()
                .expect("the client")
                .get(&url)
                .send()
                .await
        });

        assert!(result.is_err());
    }

    #[test]
    fn test_a_partial_response_to_a_full_request_is_refused() {
        let url = one_shot_server(
            "HTTP/1.1 206 Partial Content\r\nContent-Length: 2\r\nContent-Range: bytes 0-1/2\r\n\r\nab",
        );
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(async {
            let response = Client::new().get(&url).send().await.expect("the response");
            stream_response(
                response,
                &partial_path(&destination, None),
                &destination,
                0,
                None,
                1024,
                &mut |_| true,
            )
            .await
        });

        assert!(matches!(result, Err(DownloadError::Request { .. })));
    }

    #[test]
    fn test_a_content_range_that_does_not_match_the_partial_file_is_refused() {
        let url = one_shot_server(
            "HTTP/1.1 206 Partial Content\r\nContent-Length: 9\r\nContent-Range: bytes 0-8/15\r\n\r\n012345678",
        );
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), b"hello ").expect("the partial file");

        let result = runtime().block_on(async {
            let response = Client::new().get(&url).send().await.expect("the response");
            stream_response(
                response,
                &partial_path(&destination, None),
                &destination,
                6,
                None,
                1024,
                &mut |_| true,
            )
            .await
        });

        assert!(matches!(result, Err(DownloadError::Request { .. })));
    }

    #[cfg(unix)]
    #[test]
    fn test_a_partial_file_that_is_a_symlink_is_never_appended_to() {
        let victim = tempfile::NamedTempFile::new().expect("the victim file");
        std::fs::write(victim.path(), b"victim").expect("the victim content");
        let (url, _requests) = server(vec![
            "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndata".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::os::unix::fs::symlink(victim.path(), partial_path(&destination, None))
            .expect("the symlink");

        runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |_| true,
            ))
            .expect("the download");

        // The planted symlink was removed, the victim was never written.
        assert_eq!(
            std::fs::read(victim.path()).expect("the victim content"),
            b"victim"
        );
        assert_eq!(std::fs::read(&destination).expect("the file"), b"data");
    }

    #[test]
    fn test_an_oversized_partial_file_is_removed_before_the_request() {
        let (url, requests) = server(vec![
            "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ndata".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), vec![0u8; 2048])
            .expect("the partial file");

        runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |_| true,
            ))
            .expect("the download");

        // No range was requested for the oversized partial.
        let request = requests.recv().expect("the request").to_lowercase();
        assert!(!request.contains("range:"), "{request}");
    }

    #[test]
    fn test_a_transfer_that_outgrows_the_limit_removes_the_partial_file() {
        // The answer announces no length: the limit is only noticed while
        // the body streams in.
        let (url, _requests) = server(vec!["HTTP/1.1 200 OK\r\n\r\n0123456789".to_string()]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");

        let result = runtime().block_on(download_with_retries(
            &Client::new(),
            &url,
            &destination,
            None,
            5,
            &mut |_| true,
        ));

        assert!(matches!(result, Err(DownloadError::TooLarge { .. })));
        assert!(!partial_path(&destination, None).exists());
        assert!(!destination.exists());
    }

    #[test]
    fn test_an_announced_too_large_download_removes_the_stale_partial() {
        let (url, _requests) = server(vec![
            "HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n0123456789".to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), b"01234").expect("the partial file");

        let result = runtime().block_on(download_with_retries(
            &Client::new(),
            &url,
            &destination,
            None,
            5,
            &mut |_| true,
        ));

        assert!(matches!(result, Err(DownloadError::TooLarge { .. })));
        assert!(!partial_path(&destination, None).exists());
    }

    #[test]
    fn test_the_reported_total_is_never_below_the_received_bytes() {
        // The server lies: it reports a total that is smaller than the
        // partial file it is asked to resume.
        let (url, _requests) = server(vec![
            "HTTP/1.1 206 Partial Content\r\nContent-Length: 9\r\nContent-Range: bytes 6-14/5\r\n\r\ntoolchain"
                .to_string(),
        ]);
        let dir = tempfile::tempdir().expect("a temporary directory");
        let destination = dir.path().join("archive.zip");
        std::fs::write(partial_path(&destination, None), b"hello ").expect("the partial file");

        let mut events = Vec::new();
        runtime()
            .block_on(download_with_retries(
                &Client::new(),
                &url,
                &destination,
                None,
                1024,
                &mut |event| {
                    events.push(event);
                    true
                },
            ))
            .expect("the download");

        assert!(!events.is_empty());
        for event in events {
            assert!(
                event.total >= event.received,
                "{} < {}",
                event.total,
                event.received
            );
        }
    }
}
