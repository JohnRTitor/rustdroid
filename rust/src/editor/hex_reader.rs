//! Windowed reading of large files for the hex viewer.
//!
//! A file is never loaded as a whole: the viewer asks for a window around the
//! position it shows, so even a multi-gigabyte binary stays cheap.

use std::io::SeekFrom;

use {
    thiserror::Error,
    tokio::io::{AsyncReadExt, AsyncSeekExt},
};

/// The largest window the viewer may request (1 MiB).
pub const MAX_HEX_PAGE_LEN: usize = 1024 * 1024;

/// A window of a file for the hex viewer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HexPage {
    /// The offset of the first byte of `bytes` in the file.
    pub offset: u64,
    /// The raw bytes of the window.
    pub bytes: Vec<u8>,
    /// The size of the whole file.
    pub total_size: u64,
    /// Whether the window reaches the end of the file.
    pub eof: bool,
}

/// Errors of the windowed file reader.
#[derive(Debug, Error)]
pub enum HexReadError {
    /// The requested window length is invalid.
    #[error("The window length {length} is invalid: it must be between 1 and {max} bytes")]
    InvalidLength {
        /// The requested length.
        length: usize,
        /// The largest allowed length.
        max: usize,
    },
    /// The file could not be read.
    #[error("The file could not be read: {0}")]
    Io(#[from] std::io::Error),
}

/// Reads `length` bytes starting at `offset` of the file at `path`.
///
/// The offset is clamped to the end of the file and the window is truncated
/// at the end of the file, so a window that starts past the end is empty
/// rather than an error.
///
/// # Errors
///
/// Returns an error when the length is zero or larger than
/// [`MAX_HEX_PAGE_LEN`], or when the file cannot be read.
pub async fn read_hex_page(
    path: &str,
    offset: u64,
    length: usize,
) -> Result<HexPage, HexReadError> {
    if length == 0 || length > MAX_HEX_PAGE_LEN {
        return Err(HexReadError::InvalidLength {
            length,
            max: MAX_HEX_PAGE_LEN,
        });
    }

    let mut file = tokio::fs::File::open(path).await?;
    let total_size = file.metadata().await?.len();
    let offset = offset.min(total_size);
    file.seek(SeekFrom::Start(offset)).await?;

    let mut buffer = vec![0u8; length];
    let mut read = 0;
    while read < length {
        match file.read(&mut buffer[read..]).await {
            Ok(0) => break,
            Ok(bytes) => read += bytes,
            // A signal interrupted the read: try again.
            Err(error) if error.kind() == std::io::ErrorKind::Interrupted => {}
            Err(error) => return Err(HexReadError::Io(error)),
        }
    }
    buffer.truncate(read);

    Ok(HexPage {
        offset,
        bytes: buffer,
        total_size,
        eof: offset + read as u64 >= total_size,
    })
}

#[cfg(test)]
mod tests {
    use {super::*, std::io::Write};

    fn temp_file(content: &[u8]) -> (tempfile::TempDir, String) {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let path = dir.path().join("binary.bin");
        let mut file = std::fs::File::create(&path).expect("the file is created");
        file.write_all(content).expect("the file is written");
        (dir, path.to_string_lossy().into_owned())
    }

    #[tokio::test]
    async fn test_reads_a_window() {
        let (_dir, path) = temp_file(&(0u8..=255).collect::<Vec<u8>>());

        let page = read_hex_page(&path, 16, 32).await.expect("the window");

        assert_eq!(page.offset, 16);
        assert_eq!(page.bytes, (16u8..48).collect::<Vec<u8>>());
        assert_eq!(page.total_size, 256);
        assert!(!page.eof);
    }

    #[test]
    fn test_reads_the_last_window() {
        let (_dir, path) = temp_file(b"0123456789");
        let page = tokio::runtime::Runtime::new()
            .expect("a runtime")
            .block_on(read_hex_page(&path, 7, 100))
            .expect("the window");

        assert_eq!(page.offset, 7);
        assert_eq!(page.bytes, b"789");
        assert_eq!(page.total_size, 10);
        assert!(page.eof);
    }

    #[test]
    fn test_an_offset_past_the_end_is_an_empty_window() {
        let (_dir, path) = temp_file(b"abc");
        let page = tokio::runtime::Runtime::new()
            .expect("a runtime")
            .block_on(read_hex_page(&path, 1000, 16))
            .expect("the window");

        assert_eq!(page.offset, 3);
        assert!(page.bytes.is_empty());
        assert!(page.eof);
    }

    #[test]
    fn test_a_zero_length_file_is_an_empty_page() {
        let (_dir, path) = temp_file(b"");
        let page = tokio::runtime::Runtime::new()
            .expect("a runtime")
            .block_on(read_hex_page(&path, 0, 16))
            .expect("the window");

        assert_eq!(page.offset, 0);
        assert!(page.bytes.is_empty());
        assert_eq!(page.total_size, 0);
        assert!(page.eof);
    }

    #[test]
    fn test_a_window_that_ends_exactly_at_eof() {
        let (_dir, path) = temp_file(b"0123456789");
        let page = tokio::runtime::Runtime::new()
            .expect("a runtime")
            .block_on(read_hex_page(&path, 4, 6))
            .expect("the window");

        assert_eq!(page.bytes, b"456789");
        assert!(page.eof);
    }

    #[test]
    fn test_rejects_an_invalid_length() {
        let (_dir, path) = temp_file(b"abc");
        let runtime = tokio::runtime::Runtime::new().expect("a runtime");

        assert!(matches!(
            runtime.block_on(read_hex_page(&path, 0, 0)),
            Err(HexReadError::InvalidLength { length: 0, .. })
        ));
        assert!(matches!(
            runtime.block_on(read_hex_page(&path, 0, MAX_HEX_PAGE_LEN + 1)),
            Err(HexReadError::InvalidLength { .. })
        ));
    }

    #[test]
    fn test_a_missing_file_is_an_io_error() {
        let runtime = tokio::runtime::Runtime::new().expect("a runtime");

        assert!(matches!(
            runtime.block_on(read_hex_page("/definitely/not/here.bin", 0, 16)),
            Err(HexReadError::Io(_))
        ));
    }
}
