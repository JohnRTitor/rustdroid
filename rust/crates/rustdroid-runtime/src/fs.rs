//! File system helpers shared by the backend.

use std::{
    io::{self, Write},
    path::Path,
};

use tempfile::NamedTempFile;

/// Writes `bytes` to `path` atomically using a unique sibling temporary file,
/// syncing file data before renaming over the destination.
///
/// # Errors
///
/// Returns an I/O error if the parent directory cannot be created or the write,
/// sync, or atomic persist fails.
pub fn atomic_write(path: &Path, bytes: &[u8]) -> io::Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    std::fs::create_dir_all(parent)?;

    let mut tmp = NamedTempFile::new_in(parent)?;
    tmp.write_all(bytes)?;
    tmp.as_file().sync_all()?;
    tmp.persist(path).map_err(|err| err.error)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;

    #[test]
    fn test_atomic_write_round_trips_and_leaves_no_temporary_file() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let path = dir.path().join("nested/file.txt");

        atomic_write(&path, b"hello").expect("the file is written");

        assert_eq!(fs::read(&path).expect("the file is read"), b"hello");
        let leftovers: Vec<_> = fs::read_dir(path.parent().expect("a parent"))
            .expect("the directory")
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.file_name())
            .filter(|name| name != "file.txt")
            .collect();
        assert!(leftovers.is_empty(), "leftover files: {leftovers:?}");
    }

    #[test]
    fn test_atomic_write_replaces_the_existing_content() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let path = dir.path().join("file.txt");
        fs::write(&path, "old content").expect("the old file");

        atomic_write(&path, b"new").expect("the file is written");

        assert_eq!(fs::read_to_string(&path).expect("the file"), "new");
    }

    #[test]
    fn test_a_failed_persist_leaves_no_temporary_file() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        // Renaming a file over a directory fails: the persist fails after the
        // temporary file was written.
        let path = dir.path().join("occupied");
        fs::create_dir(&path).expect("the directory");

        assert!(atomic_write(&path, b"x").is_err());

        let leftovers: Vec<_> = fs::read_dir(dir.path())
            .expect("the directory")
            .filter_map(std::result::Result::ok)
            .map(|entry| entry.file_name())
            .filter(|name| name != "occupied")
            .collect();
        assert!(leftovers.is_empty(), "leftover files: {leftovers:?}");
    }
}
