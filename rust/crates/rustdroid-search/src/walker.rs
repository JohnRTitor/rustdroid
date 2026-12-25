//! The `.gitignore`-aware file walker of a project.

use std::path::Path;

use ignore::WalkBuilder;

use super::{ALWAYS_SKIPPED_DIRS, SearchError};

/// Lists the files of the project at `root`, relative to it.
///
/// The walker of `ignore` applies the `.gitignore` rules of the project (and
/// of its parents), so the build output a project ignores is never listed.
/// The heavy directories are skipped even when a project forgets to ignore
/// them. At most `limit` files are returned.
///
/// # Errors
///
/// Returns an error when `root` is not a directory.
pub fn list_project_files(root: &str, limit: usize) -> Result<Vec<String>, SearchError> {
    let root_path = Path::new(root);
    if !root_path.is_dir() {
        return Err(SearchError::NotADirectory {
            path: root.to_string(),
        });
    }

    let mut files = Vec::new();
    let walker = WalkBuilder::new(root_path)
        .standard_filters(true)
        // Hidden files are part of a project (.github/, .env, .cargo/): only
        // the .gitignore rules and the heavy directories are skipped.
        .hidden(false)
        // A project that is not a git repository yet still carries a
        // .gitignore: its rules are honoured as well.
        .require_git(false)
        .filter_entry(|entry| {
            entry.depth() == 0
                || !entry.file_type().is_some_and(|kind| kind.is_dir())
                || !ALWAYS_SKIPPED_DIRS
                    .iter()
                    .any(|dir| entry.file_name() == *dir)
        })
        .build();

    for entry in walker.flatten() {
        if files.len() >= limit {
            break;
        }
        if !entry.file_type().is_some_and(|kind| kind.is_file()) {
            continue;
        }
        let path = entry.path();
        // A path outside the root would be an absolute path in the result:
        // skip it instead of leaking it.
        let Ok(relative) = path.strip_prefix(root_path) else {
            continue;
        };
        files.push(relative.to_string_lossy().into_owned());
    }

    files.sort();
    Ok(files)
}

#[cfg(test)]
mod tests {
    use {super::*, std::fs};

    fn project() -> tempfile::TempDir {
        let dir = tempfile::tempdir().expect("a temporary directory");
        fs::write(dir.path().join("main.rs"), "fn main() {}").expect("a file");
        fs::create_dir_all(dir.path().join("src")).expect("a directory");
        fs::write(dir.path().join("src/lib.rs"), "pub fn f() {}").expect("a file");
        fs::create_dir_all(dir.path().join("target/debug")).expect("a directory");
        fs::write(dir.path().join("target/debug/artifact"), "binary").expect("a file");
        fs::write(dir.path().join(".gitignore"), "target/\nsecret.txt\n").expect("a file");
        fs::write(dir.path().join("secret.txt"), "secret").expect("a file");
        dir
    }

    #[test]
    fn test_lists_the_project_files_relative_to_the_root() {
        let dir = project();

        let files = list_project_files(&dir.path().to_string_lossy(), 100).expect("the files");

        assert_eq!(files, vec![".gitignore", "main.rs", "src/lib.rs"]);
    }

    #[test]
    fn test_lists_hidden_files() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        fs::create_dir_all(dir.path().join(".github/workflows")).expect("a directory");
        fs::write(dir.path().join(".github/workflows/ci.yml"), "on: push").expect("a file");
        fs::write(dir.path().join(".env"), "SECRET=1").expect("a file");
        fs::write(dir.path().join("main.rs"), "fn main() {}").expect("a file");

        let files = list_project_files(&dir.path().to_string_lossy(), 100).expect("the files");

        assert!(files.iter().any(|file| file == ".env"));
        assert!(files.iter().any(|file| file == ".github/workflows/ci.yml"));
        assert!(files.iter().any(|file| file == "main.rs"));
    }

    #[test]
    fn test_a_zero_limit_lists_nothing() {
        let dir = project();

        let files = list_project_files(&dir.path().to_string_lossy(), 0).expect("the files");

        assert!(files.is_empty());
    }

    #[test]
    fn test_respects_the_limit() {
        let dir = project();

        let files = list_project_files(&dir.path().to_string_lossy(), 1).expect("the files");

        assert_eq!(files.len(), 1);
    }

    #[test]
    fn test_skips_the_build_directories_even_without_gitignore() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        fs::write(dir.path().join("main.rs"), "fn main() {}").expect("a file");
        fs::create_dir_all(dir.path().join("target/debug")).expect("a directory");
        fs::write(dir.path().join("target/debug/artifact"), "binary").expect("a file");

        let files = list_project_files(&dir.path().to_string_lossy(), 100).expect("the files");

        assert_eq!(files, vec!["main.rs"]);
    }

    #[test]
    fn test_a_missing_root_is_an_error() {
        let error = list_project_files("/definitely/not/here", 10).expect_err("an error");

        assert!(matches!(error, SearchError::NotADirectory { .. }));
    }
}
