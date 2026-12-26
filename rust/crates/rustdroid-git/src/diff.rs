//! Structured diff hunks for the diff viewer.
//!
//! The line diff is computed by `similar` (Patience algorithm) instead of a
//! fragile regex parser, so every hunk carries exact line numbers, the
//! added/removed counters and word-level inline highlights.

use std::path::Path;

use {
    anyhow::{Context, Result},
    git2::{Delta, Diff, DiffOptions, Repository, Tree},
    similar::{ChangeTag, TextDiff},
};

use crate::{models::GitChangeKind, staging::open_repo};

/// The kind of a line of a diff.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum GitDiffLineKind {
    /// An unchanged line.
    Context,
    /// An added line.
    Added,
    /// A removed line.
    Removed,
}

/// A highlighted span inside a changed line.
///
/// The offsets are character (Unicode scalar) offsets into the content of the
/// line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InlineSpan {
    /// The first character of the span.
    pub start: u32,
    /// The end of the span, exclusive.
    pub end: u32,
}

/// A line of a diff hunk.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitDiffLine {
    /// Whether the line is context, added or removed.
    pub kind: GitDiffLineKind,
    /// The 1-based line number in the old file.
    pub old_lineno: Option<u32>,
    /// The 1-based line number in the new file.
    pub new_lineno: Option<u32>,
    /// The text of the line without its line ending.
    pub content: String,
    /// The word-level highlights of a changed line.
    pub inline_spans: Vec<InlineSpan>,
}

/// A range of lines of one side of a diff hunk.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HunkRange {
    /// The first line of the range.
    pub start: u32,
    /// The number of lines of the range.
    pub lines: u32,
}

/// A hunk of a diff.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitDiffHunk {
    /// The unified header (`@@ -1,3 +1,4 @@`).
    pub header: String,
    /// The range of the hunk in the old file.
    pub old: HunkRange,
    /// The range of the hunk in the new file.
    pub new: HunkRange,
    /// The lines of the hunk.
    pub lines: Vec<GitDiffLine>,
}

/// The diff of one file.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitDiffFile {
    /// The path of the file.
    pub path: String,
    /// The previous path for renamed/copied files.
    pub old_path: Option<String>,
    /// The status/kind of change for this file.
    pub status: GitChangeKind,
    /// The number of added lines.
    pub added: u32,
    /// The number of removed lines.
    pub removed: u32,
    /// Whether the file is binary (no hunks are built for it).
    pub is_binary: bool,
    /// The hunks of the diff.
    pub hunks: Vec<GitDiffHunk>,
}

/// The diff of a working tree, commit, or stash.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GitDiff {
    /// The diffs of the changed files.
    pub files: Vec<GitDiffFile>,
    /// The number of added lines over all files.
    pub added: u32,
    /// The number of removed lines over all files.
    pub removed: u32,
}

/// The default number of context lines around a change.
pub const DEFAULT_CONTEXT: usize = 3;

/// The largest file that is diffed (4 MiB).
pub const MAX_DIFF_FILE_SIZE: u64 = 4 * 1024 * 1024;

/// A diff index as a `u32`.
fn to_u32(value: usize) -> u32 {
    u32::try_from(value).unwrap_or(u32::MAX)
}

/// Converts a `git2::Delta` into a [`GitChangeKind`].
#[must_use]
pub(crate) fn delta_change_kind(delta: Delta) -> GitChangeKind {
    match delta {
        Delta::Added => GitChangeKind::Added,
        Delta::Deleted => GitChangeKind::Deleted,
        Delta::Renamed => GitChangeKind::Renamed,
        Delta::Copied => GitChangeKind::Copied,
        Delta::Typechange => GitChangeKind::Typechange,
        Delta::Untracked => GitChangeKind::Untracked,
        Delta::Conflicted => GitChangeKind::Conflicted,
        _ => GitChangeKind::Modified,
    }
}

/// Builds the structured diff of `old_text` and `new_text`.
#[must_use]
#[optimize(speed)]
pub fn diff_texts(old_text: &str, new_text: &str, path: &str, context: usize) -> GitDiffFile {
    let diff = TextDiff::configure()
        .algorithm(similar::Algorithm::Patience)
        .diff_lines(old_text, new_text);

    let mut hunks = Vec::new();
    let mut added = 0u32;
    let mut removed = 0u32;

    for group in diff.grouped_ops(context) {
        let mut lines = Vec::new();
        let mut old_start = u32::MAX;
        let mut new_start = u32::MAX;
        let mut old_lines = 0u32;
        let mut new_lines = 0u32;

        for op in &group {
            old_start = old_start.min(to_u32(op.old_range().start));
            new_start = new_start.min(to_u32(op.new_range().start));
            old_lines += to_u32(op.old_range().end - op.old_range().start);
            new_lines += to_u32(op.new_range().end - op.new_range().start);

            for change in diff.iter_inline_changes(op) {
                let kind = match change.tag() {
                    ChangeTag::Equal => GitDiffLineKind::Context,
                    ChangeTag::Delete => GitDiffLineKind::Removed,
                    ChangeTag::Insert => GitDiffLineKind::Added,
                };
                match kind {
                    GitDiffLineKind::Added => added += 1,
                    GitDiffLineKind::Removed => removed += 1,
                    GitDiffLineKind::Context => {}
                }

                let mut line_text = String::new();
                let mut inline_spans = Vec::new();
                let mut offset = 0u32;
                for (emphasized, value) in change.iter_strings_lossy() {
                    let length = to_u32(value.chars().count());
                    if emphasized && length > 0 && kind != GitDiffLineKind::Context {
                        inline_spans.push(InlineSpan {
                            start: offset,
                            end: offset + length,
                        });
                    }
                    line_text.push_str(&value);
                    offset += length;
                }

                lines.push(GitDiffLine {
                    kind,
                    old_lineno: change
                        .old_index()
                        .map(|index| to_u32(index).saturating_add(1)),
                    new_lineno: change
                        .new_index()
                        .map(|index| to_u32(index).saturating_add(1)),
                    content: line_text.trim_end_matches(['\n', '\r']).to_string(),
                    inline_spans,
                });
            }
        }

        let old_display = if old_lines == 0 {
            old_start
        } else {
            old_start.saturating_add(1)
        };
        let new_display = if new_lines == 0 {
            new_start
        } else {
            new_start.saturating_add(1)
        };
        let old = HunkRange {
            start: old_display,
            lines: old_lines,
        };
        let new = HunkRange {
            start: new_display,
            lines: new_lines,
        };
        let header = format!(
            "@@ -{},{} +{},{} @@",
            old.start, old.lines, new.start, new.lines
        );
        hunks.push(GitDiffHunk {
            header,
            old,
            new,
            lines,
        });
    }

    GitDiffFile {
        path: path.to_string(),
        old_path: None,
        status: GitChangeKind::Modified,
        added,
        removed,
        is_binary: false,
        hunks,
    }
}

/// Builds the diff of a single worktree or index delta.
fn build_worktree_diff_file(
    repo: &Repository,
    workdir: &Path,
    head_tree: Option<&git2::Tree<'_>>,
    index: &git2::Index,
    delta: &git2::DiffDelta<'_>,
    staged: bool,
    context: usize,
) -> Result<Option<GitDiffFile>> {
    let path = delta
        .new_file()
        .path()
        .or_else(|| delta.old_file().path())
        .map_or_default(|path| path.to_string_lossy().into_owned());
    if path.is_empty() {
        return Ok(None);
    }
    let old_path = match delta.status() {
        Delta::Renamed | Delta::Copied => delta
            .old_file()
            .path()
            .map(|p| p.to_string_lossy().into_owned())
            .filter(|p| p != &path),
        _ => None,
    };
    let status = delta_change_kind(delta.status());

    let old_side = if staged {
        let lookup_path = old_path.as_deref().unwrap_or(&path);
        blob_side(
            repo,
            head_tree.and_then(|tree| {
                tree.get_path(Path::new(lookup_path))
                    .ok()
                    .filter(|entry| entry.kind() == Some(git2::ObjectType::Blob))
                    .map(|entry| entry.id())
            }),
        )?
    } else {
        blob_side(
            repo,
            index.get_path(Path::new(&path), 0).map(|entry| entry.id),
        )?
    };
    let new_side = if staged {
        blob_side(
            repo,
            index.get_path(Path::new(&path), 0).map(|entry| entry.id),
        )?
    } else {
        workdir_side(workdir, &path)?
    };

    let old_bytes = old_side.bytes();
    let new_bytes = new_side.bytes();
    let binary = old_side.is_too_large()
        || new_side.is_too_large()
        || is_binary(old_bytes)
        || is_binary(new_bytes);

    let mut file = if binary {
        GitDiffFile {
            path,
            old_path: None,
            status,
            added: 0,
            removed: 0,
            is_binary: true,
            hunks: Vec::new(),
        }
    } else {
        diff_texts(
            &String::from_utf8_lossy(old_bytes),
            &String::from_utf8_lossy(new_bytes),
            &path,
            context,
        )
    };
    file.old_path = old_path;
    file.status = status;

    if !file.is_binary && file.hunks.is_empty() && status != GitChangeKind::Conflicted {
        return Ok(None);
    }
    Ok(Some(file))
}

/// Builds the structured diff of the working tree (or of the index when `staged` is true).
///
/// Optionally restricts the diff to a single `file_path` (fast path without scanning the repo).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or read.
pub fn diff_worktree(
    repo_path: &Path,
    staged: bool,
    file_path: Option<&str>,
    context: usize,
    ignore_whitespace: bool,
) -> Result<GitDiff> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let workdir = repo.workdir().unwrap_or(repo_path).to_path_buf();
    let head_tree = if staged {
        crate::staging::head_tree_or_none(&repo)?
    } else {
        None
    };
    let index = repo.index().context("Failed to read the index")?;

    let mut options = DiffOptions::new();
    options
        .include_untracked(!staged)
        .recurse_untracked_dirs(!staged)
        .ignore_whitespace(ignore_whitespace);

    if let Some(fp) = file_path.map(str::trim).filter(|s| !s.is_empty()) {
        options.pathspec(fp)?.disable_pathspec_match(true);
    }

    let diff = if staged {
        repo.diff_tree_to_index(head_tree.as_ref(), Some(&index), Some(&mut options))
    } else {
        repo.diff_index_to_workdir(Some(&index), Some(&mut options))
    }
    .context("Failed to compute the diff")?;

    let mut files = Vec::new();
    let mut total_added = 0u32;
    let mut total_removed = 0u32;

    for delta in diff.deltas() {
        let Some(file) = build_worktree_diff_file(
            &repo,
            &workdir,
            head_tree.as_ref(),
            &index,
            &delta,
            staged,
            context,
        )?
        else {
            continue;
        };
        total_added += file.added;
        total_removed += file.removed;
        files.push(file);
    }

    Ok(GitDiff {
        files,
        added: total_added,
        removed: total_removed,
    })
}

/// Computes the structured diff of a single commit against its first parent (or empty tree).
///
/// # Errors
///
/// Returns an error when the commit cannot be found or its diff cannot be computed.
pub fn diff_commit(
    repo_path: &Path,
    oid_str: &str,
    file_path: Option<&str>,
    context: usize,
    ignore_whitespace: bool,
) -> Result<GitDiff> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(oid_str.trim())
        .with_context(|| format!("Commit '{oid_str}' not found"))?;
    let commit = obj
        .peel_to_commit()
        .with_context(|| format!("'{oid_str}' does not point to a commit"))?;

    let new_tree = commit.tree().context("Failed to read commit tree")?;
    let old_tree = commit.parent(0).ok().and_then(|p| p.tree().ok());

    let mut opts = DiffOptions::new();
    opts.ignore_whitespace(ignore_whitespace);
    if let Some(fp) = file_path.map(str::trim).filter(|s| !s.is_empty()) {
        opts.pathspec(fp)?.disable_pathspec_match(true);
    }
    let mut diff = repo
        .diff_tree_to_tree(old_tree.as_ref(), Some(&new_tree), Some(&mut opts))
        .context("Failed to diff commit")?;
    let _ = diff.find_similar(None);

    build_structured_diff(
        &repo,
        &diff,
        old_tree.as_ref(),
        Some(&new_tree),
        file_path,
        context,
    )
}

/// Converts a `git2::Diff` between two trees into a [`GitDiff`].
pub(crate) fn build_structured_diff(
    repo: &Repository,
    diff: &Diff<'_>,
    old_tree: Option<&Tree<'_>>,
    new_tree: Option<&Tree<'_>>,
    _file_path: Option<&str>,
    context: usize,
) -> Result<GitDiff> {
    let mut files = Vec::new();
    let mut total_added = 0u32;
    let mut total_removed = 0u32;

    for delta in diff.deltas() {
        let path = delta
            .new_file()
            .path()
            .or_else(|| delta.old_file().path())
            .map_or_default(|p| p.to_string_lossy().into_owned());
        if path.is_empty() {
            continue;
        }
        let old_path = match delta.status() {
            Delta::Renamed | Delta::Copied => delta
                .old_file()
                .path()
                .map(|p| p.to_string_lossy().into_owned())
                .filter(|p| p != &path),
            _ => None,
        };
        let status = delta_change_kind(delta.status());

        let old_side = blob_side(repo, {
            let id = delta.old_file().id();
            if id.is_zero() {
                old_tree.and_then(|t| {
                    t.get_path(Path::new(old_path.as_deref().unwrap_or(&path)))
                        .ok()
                        .filter(|e| e.kind() == Some(git2::ObjectType::Blob))
                        .map(|e| e.id())
                })
            } else {
                Some(id)
            }
        })?;
        let new_side = blob_side(repo, {
            let id = delta.new_file().id();
            if id.is_zero() {
                new_tree.and_then(|t| {
                    t.get_path(Path::new(&path))
                        .ok()
                        .filter(|e| e.kind() == Some(git2::ObjectType::Blob))
                        .map(|e| e.id())
                })
            } else {
                Some(id)
            }
        })?;

        let old_bytes = old_side.bytes();
        let new_bytes = new_side.bytes();
        let is_binary = old_side.is_too_large()
            || new_side.is_too_large()
            || is_binary(old_bytes)
            || is_binary(new_bytes);

        let mut file = if is_binary {
            GitDiffFile {
                path,
                old_path: None,
                status,
                added: 0,
                removed: 0,
                is_binary: true,
                hunks: Vec::new(),
            }
        } else {
            diff_texts(
                &String::from_utf8_lossy(old_bytes),
                &String::from_utf8_lossy(new_bytes),
                &path,
                context,
            )
        };
        file.old_path = old_path;
        file.status = status;

        if !file.is_binary && file.hunks.is_empty() {
            continue;
        }
        total_added += file.added;
        total_removed += file.removed;
        files.push(file);
    }

    Ok(GitDiff {
        files,
        added: total_added,
        removed: total_removed,
    })
}

/// One side of a file diff.
#[derive(Debug, Clone, PartialEq, Eq)]
enum FileSide {
    Missing,
    TooLarge,
    Content(Vec<u8>),
}

impl FileSide {
    fn bytes(&self) -> &[u8] {
        match self {
            FileSide::Content(content) => content,
            FileSide::Missing | FileSide::TooLarge => &[],
        }
    }

    fn is_too_large(&self) -> bool {
        matches!(self, FileSide::TooLarge)
    }
}

/// Reads the content of a blob, bounded by [`MAX_DIFF_FILE_SIZE`].
fn blob_side(repo: &Repository, id: Option<git2::Oid>) -> Result<FileSide> {
    let Some(id) = id else {
        return Ok(FileSide::Missing);
    };
    let object = repo
        .find_object(id, None)
        .context("Failed to read a Git object")?;
    if object.kind() != Some(git2::ObjectType::Blob) {
        return Ok(FileSide::Missing);
    }
    let blob = object.peel_to_blob().context("Failed to read a blob")?;
    if blob.size() as u64 > MAX_DIFF_FILE_SIZE {
        return Ok(FileSide::TooLarge);
    }
    Ok(FileSide::Content(blob.content().to_vec()))
}

/// Reads a file of the working tree, bounded by [`MAX_DIFF_FILE_SIZE`].
fn workdir_side(repo_path: &Path, path: &str) -> Result<FileSide> {
    let full_path = repo_path.join(path);
    let metadata = match std::fs::symlink_metadata(&full_path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(FileSide::Missing),
        Err(error) => return Err(error).with_context(|| format!("Failed to inspect {path}")),
    };
    let file_type = metadata.file_type();
    if file_type.is_symlink() {
        let target = std::fs::read_link(&full_path)
            .with_context(|| format!("Failed to read the link {path}"))?;
        let bytes = target.to_string_lossy().into_owned().into_bytes();
        if bytes.len() as u64 > MAX_DIFF_FILE_SIZE {
            return Ok(FileSide::TooLarge);
        }
        return Ok(FileSide::Content(bytes));
    }
    if !file_type.is_file() {
        return Ok(FileSide::Missing);
    }
    if metadata.len() > MAX_DIFF_FILE_SIZE {
        return Ok(FileSide::TooLarge);
    }
    match std::fs::read(&full_path) {
        Ok(content) => Ok(FileSide::Content(content)),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(FileSide::Missing),
        Err(error) => Err(error).with_context(|| format!("Failed to read {path}")),
    }
}

fn is_binary(content: &[u8]) -> bool {
    content.contains(&0)
}

#[cfg(test)]
mod tests {
    use {super::*, git2::Repository, std::fs, tempfile::tempdir};

    #[test]
    fn test_diff_texts_reports_hunks_with_line_numbers() {
        let old = "fn main() {\n    let old_value = 1;\n}\n";
        let new = "fn main() {\n    let new_value = 1;\n    more();\n}\n";

        let file = diff_texts(old, new, "main.rs", 3);

        assert_eq!(file.path, "main.rs");
        assert_eq!(file.added, 2);
        assert_eq!(file.removed, 1);
        assert!(!file.is_binary);
        assert_eq!(file.hunks.len(), 1);
        let hunk = &file.hunks[0];
        assert_eq!(hunk.old.start, 1);
        assert_eq!(hunk.new.start, 1);
        assert!(hunk.header.starts_with("@@ -1,3 +1,4 @@"));

        let removed = hunk
            .lines
            .iter()
            .find(|line| line.kind == GitDiffLineKind::Removed)
            .expect("the removed line");
        assert_eq!(removed.old_lineno, Some(2));
        assert_eq!(removed.new_lineno, None);
        assert_eq!(removed.content, "    let old_value = 1;");
        assert!(!removed.inline_spans.is_empty());
    }

    #[test]
    fn test_diff_texts_of_identical_texts_is_empty() {
        let file = diff_texts("same\n", "same\n", "same.rs", 3);
        assert!(file.hunks.is_empty());
        assert_eq!(file.added, 0);
        assert_eq!(file.removed, 0);
    }

    #[test]
    fn test_diff_texts_of_a_new_file() {
        let file = diff_texts("", "one\ntwo\n", "new.rs", 3);
        assert_eq!(file.added, 2);
        assert_eq!(file.removed, 0);
        assert_eq!(file.hunks[0].old.start, 0);
        assert!(file.hunks[0].header.starts_with("@@ -0,0 +1,2 @@"));
    }

    #[test]
    fn test_diff_texts_separates_distant_changes_into_hunks() {
        let old = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\nn\n";
        let new = "A\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\nN\n";
        let file = diff_texts(old, new, "many.rs", 2);
        assert_eq!(file.hunks.len(), 2);
    }

    #[test]
    fn test_inline_spans_are_character_offsets() {
        let old = "let héllo = 1;\n";
        let new = "let wörld = 1;\n";
        let file = diff_texts(old, new, "unicode.rs", 3);
        for line in &file.hunks[0].lines {
            if line.kind == GitDiffLineKind::Context {
                continue;
            }
            let chars = to_u32(line.content.chars().count());
            for span in &line.inline_spans {
                assert!(span.start < span.end);
                assert!(span.end <= chars);
            }
        }
    }

    fn repo_with_commit() -> (tempfile::TempDir, Repository) {
        let dir = tempdir().expect("a temporary directory");
        let repo = Repository::init(dir.path()).expect("a repository");
        fs::write(dir.path().join("main.rs"), "fn main() {\n}\n").expect("a file");
        let mut index = repo.index().expect("the index");
        index
            .add_all(["*"], git2::IndexAddOption::DEFAULT, None)
            .expect("staged");
        index.write().expect("written");
        let tree_id = index.write_tree().expect("tree");
        let tree = repo.find_tree(tree_id).expect("tree");
        let sig = git2::Signature::now("Tester", "tester@example.com").expect("sig");
        repo.commit(Some("HEAD"), &sig, &sig, "Initial", &tree, &[])
            .expect("commit");
        drop(tree);
        (dir, repo)
    }

    #[test]
    fn test_diff_worktree_reports_modified_untracked_and_staged() {
        let (dir, repo) = repo_with_commit();
        fs::write(
            dir.path().join("main.rs"),
            "fn main() {\n    // staged\n}\n",
        )
        .unwrap();
        let mut index = repo.index().unwrap();
        index.add_path(Path::new("main.rs")).unwrap();
        index.write().unwrap();
        fs::write(dir.path().join("new.rs"), "pub fn new() {}\n").unwrap();

        let staged = diff_worktree(dir.path(), true, None, 3, false).unwrap();
        assert_eq!(staged.added, 1);
        assert_eq!(staged.files[0].status, GitChangeKind::Modified);

        let unstaged = diff_worktree(dir.path(), false, Some("new.rs"), 3, false).unwrap();
        assert_eq!(unstaged.files.len(), 1);
        assert_eq!(unstaged.files[0].path, "new.rs");
        assert_eq!(unstaged.files[0].status, GitChangeKind::Untracked);
    }

    #[test]
    fn test_diff_worktree_marks_binary_and_too_large() {
        let (dir, _repo) = repo_with_commit();
        fs::write(dir.path().join("image.bin"), [0u8, 1, 2, 3]).unwrap();
        let content = vec![b'a'; usize::try_from(MAX_DIFF_FILE_SIZE).unwrap() + 1];
        fs::write(dir.path().join("huge.txt"), content).unwrap();

        let diff = diff_worktree(dir.path(), false, None, 3, false).unwrap();
        assert!(
            diff.files
                .iter()
                .find(|f| f.path == "image.bin")
                .unwrap()
                .is_binary
        );
        assert!(
            diff.files
                .iter()
                .find(|f| f.path == "huge.txt")
                .unwrap()
                .is_binary
        );
    }
}
