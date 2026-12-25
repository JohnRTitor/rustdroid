//! Staging, unstaging, discarding, hunk patching, conflict resolution, and `.gitignore`.

use std::{
    fs::{self, OpenOptions},
    io::Write,
    path::Path,
};

use {
    anyhow::{Context, Result, anyhow, bail},
    git2::{
        ApplyLocation, Diff, DiffOptions, IndexAddOption, Repository, build::CheckoutBuilder,
    },
};

use crate::{
    models::{GitConflictStrategy, GitDiscardScope, GitHunkAction},
    security::{validate_pathspec_safe_path, validate_plain_relative_path},
};

/// Stages the given relative paths (files, symlinks, deleted tracked files, or untracked directories).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened, a path is invalid, or the index cannot be written.
pub fn stage_paths(repo_path: &Path, paths: &[String]) -> Result<u32> {
    if paths.is_empty() {
        return Ok(0);
    }
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let workdir = repo
        .workdir()
        .ok_or_else(|| anyhow!("Cannot stage files in a bare repository"))?
        .to_path_buf();
    let mut index = repo.index().context("Failed to open repository index")?;
    let mut handled = 0u32;

    for raw in paths {
        let rel = validate_plain_relative_path(raw)?;
        let full = workdir.join(&rel);
        let meta = fs::symlink_metadata(&full);
        match meta {
            Ok(m) if m.file_type().is_dir() => {
                handled = handled.saturating_add(stage_dir_recursive(&repo, &workdir, &rel, &mut index)?);
            }
            Ok(_) => {
                index
                    .add_path(Path::new(&rel))
                    .with_context(|| format!("Failed to stage '{rel}'"))?;
                handled = handled.saturating_add(1);
            }
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
                // Deleted tracked file: remove from index if present.
                if index.get_path(Path::new(&rel), 0).is_some() {
                    index
                        .remove_path(Path::new(&rel))
                        .with_context(|| format!("Failed to stage deletion of '{rel}'"))?;
                    handled = handled.saturating_add(1);
                }
            }
            Err(err) => {
                return Err(err).with_context(|| format!("Failed to inspect '{rel}'"));
            }
        }
    }

    index.write().context("Failed to write repository index")?;
    Ok(handled)
}

/// Recursively stages all non-ignored files inside a directory relative to `workdir`.
fn stage_dir_recursive(
    repo: &Repository,
    workdir: &Path,
    rel_dir: &str,
    index: &mut git2::Index,
) -> Result<u32> {
    let mut count = 0u32;
    let abs_dir = workdir.join(rel_dir);
    let entries = fs::read_dir(&abs_dir)
        .with_context(|| format!("Failed to read directory '{rel_dir}'"))?;

    for entry in entries {
        let entry = entry.with_context(|| format!("Failed to read entry in '{rel_dir}'"))?;
        let name = entry.file_name();
        if name == ".git" {
            continue;
        }
        let child_rel = format!("{rel_dir}/{}", name.to_string_lossy());
        if repo.is_path_ignored(Path::new(&child_rel)).unwrap_or(false) {
            continue;
        }
        let file_type = entry
            .file_type()
            .with_context(|| format!("Failed to inspect '{child_rel}'"))?;
        if file_type.is_dir() {
            count = count.saturating_add(stage_dir_recursive(repo, workdir, &child_rel, index)?);
        } else {
            index
                .add_path(Path::new(&child_rel))
                .with_context(|| format!("Failed to stage '{child_rel}'"))?;
            count = count.saturating_add(1);
        }
    }
    Ok(count)
}

/// Stages all modified, deleted, and untracked (non-ignored) files.
///
/// # Errors
///
/// Returns an error when the repository or index cannot be updated.
pub fn stage_all(repo_path: &Path) -> Result<u32> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut index = repo.index().context("Failed to open repository index")?;
    let mut count = 0u32;

    index
        .add_all(
            ["*"].iter(),
            IndexAddOption::DEFAULT,
            Some(&mut |_path, _matched| {
                count = count.saturating_add(1);
                0
            }),
        )
        .context("Failed to stage all files")?;

    // Also record deletions/modifications of tracked files (including dotfiles).
    index
        .update_all(["*"].iter(), None)
        .context("Failed to update tracked files in index")?;

    index.write().context("Failed to write repository index")?;
    Ok(count)
}

/// Unstages the given relative paths back to HEAD (or removes from index when HEAD is unborn).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened, a path is invalid, or the index cannot be updated.
pub fn unstage_paths(repo_path: &Path, paths: &[String]) -> Result<u32> {
    if paths.is_empty() {
        return Ok(0);
    }
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut index = repo.index().context("Failed to open repository index")?;
    let head_tree = head_tree_or_none(&repo)?;
    let mut handled = 0u32;

    for raw in paths {
        let rel = validate_plain_relative_path(raw)?;
        let path = Path::new(&rel);
        if let Some(tree) = head_tree.as_ref() {
            if let Ok(entry) = tree.get_path(path) {
                if let Some(blob_id) = (entry.kind() == Some(git2::ObjectType::Blob)).then(|| entry.id()) {
                    let blob = repo.find_blob(blob_id).context("Failed to read HEAD blob")?;
                    let mode = u32::try_from(entry.filemode()).unwrap_or(0o100_644);
                    let index_entry = git2::IndexEntry {
                        ctime: git2::IndexTime::new(0, 0),
                        mtime: git2::IndexTime::new(0, 0),
                        dev: 0,
                        ino: 0,
                        mode,
                        uid: 0,
                        gid: 0,
                        file_size: u32::try_from(blob.size()).unwrap_or(u32::MAX),
                        id: blob_id,
                        flags: 0,
                        flags_extended: 0,
                        path: rel.as_bytes().to_vec(),
                    };
                    index
                        .add(&index_entry)
                        .with_context(|| format!("Failed to restore '{rel}' in index"))?;
                    handled = handled.saturating_add(1);
                } else {
                    // Restore directory entries from HEAD tree via reset_default if safe.
                    index.write().context("Failed to flush index before reset")?;
                    let safe = validate_pathspec_safe_path(&rel)?;
                    let head_obj = repo.head()?.peel(git2::ObjectType::Any)?;
                    repo.reset_default(Some(&head_obj), [safe.as_str()])
                        .with_context(|| format!("Failed to unstage '{rel}'"))?;
                    index.read(true).context("Failed to reload index after reset")?;
                    handled = handled.saturating_add(1);
                }
            } else {
                // Path does not exist in HEAD: remove from index.
                let _ = index.remove_path(path);
                handled = handled.saturating_add(1);
            }
        } else {
            // Unborn HEAD: remove file or directory from index.
            if index.get_path(path, 0).is_some() {
                index
                    .remove_path(path)
                    .with_context(|| format!("Failed to unstage '{rel}'"))?;
                handled = handled.saturating_add(1);
            } else {
                let _ = index.remove_dir(path, 0);
                handled = handled.saturating_add(1);
            }
        }
    }

    // Re-read only if reset_default wasn't overwritten; safe to always write updated index.
    index.write().context("Failed to write repository index")?;
    Ok(handled)
}

/// Unstages all staged entries back to HEAD (or clears the index if HEAD is unborn).
///
/// # Errors
///
/// Returns an error when the repository or index cannot be updated.
pub fn unstage_all(repo_path: &Path) -> Result<u32> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut index = repo.index().context("Failed to open repository index")?;
    let previous = u32::try_from(index.len()).unwrap_or(u32::MAX);

    if let Some(tree) = head_tree_or_none(&repo)? {
        index.read_tree(&tree).context("Failed to reset index to HEAD")?;
    } else {
        index.clear().context("Failed to clear index")?;
    }
    index.write().context("Failed to write repository index")?;
    Ok(previous)
}

/// Discards changes for `paths`.
///
/// - [`GitDiscardScope::All`]: restores tracked files from HEAD (discarding both staged and unstaged changes) and deletes untracked files/directories.
/// - [`GitDiscardScope::Unstaged`]: restores tracked files from the index (preserving staged changes) and deletes untracked files/directories.
///
/// # Errors
///
/// Returns an error when the repository cannot be opened, a path is invalid, or restoration fails.
pub fn discard_paths(repo_path: &Path, paths: &[String], scope: GitDiscardScope) -> Result<u32> {
    if paths.is_empty() {
        return Ok(0);
    }
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let workdir = repo
        .workdir()
        .ok_or_else(|| anyhow!("Cannot discard files in a bare repository"))?
        .to_path_buf();

    let mut clean_paths = Vec::with_capacity(paths.len());
    for raw in paths {
        clean_paths.push(validate_pathspec_safe_path(raw)?);
    }

    let mut handled = 0u32;
    let mut tracked_to_checkout = Vec::new();
    let index = repo.index().context("Failed to read index")?;
    let head_tree = head_tree_or_none(&repo)?;

    for rel in &clean_paths {
        let status = repo.status_file(Path::new(rel)).ok();
        let in_index = index.get_path(Path::new(rel), 0).is_some();
        let in_head = head_tree
            .as_ref()
            .is_some_and(|tree| tree.get_path(Path::new(rel)).is_ok());

        let is_untracked = status.is_some_and(|s| s.intersects(git2::Status::WT_NEW)) && !in_index;
        let has_any_change = status.is_some_and(|s| !s.is_empty());
        let full = workdir.join(rel);

        if is_untracked || (matches!(scope, GitDiscardScope::All) && !in_head && in_index) {
            if full.exists() || fs::symlink_metadata(&full).is_ok() {
                let meta = fs::symlink_metadata(&full)
                    .with_context(|| format!("Failed to inspect '{rel}'"))?;
                if meta.file_type().is_dir() {
                    fs::remove_dir_all(&full)
                        .with_context(|| format!("Failed to remove directory '{rel}'"))?;
                } else {
                    fs::remove_file(&full)
                        .with_context(|| format!("Failed to remove file '{rel}'"))?;
                }
                handled = handled.saturating_add(1);
            }
            if matches!(scope, GitDiscardScope::All) && in_index && !in_head {
                tracked_to_checkout.push(rel.clone());
            }
        } else if has_any_change || in_head || in_index {
            if has_any_change {
                handled = handled.saturating_add(1);
            }
            if in_head || in_index {
                tracked_to_checkout.push(rel.clone());
            }
        }
    }

    if !tracked_to_checkout.is_empty() {
        match scope {
            GitDiscardScope::All => {
                if head_tree.is_some() {
                    let mut checkout = CheckoutBuilder::new();
                    checkout
                        .force()
                        .remove_untracked(true)
                        .update_index(true)
                        .disable_pathspec_match(true);
                    for rel in &tracked_to_checkout {
                        checkout.path(rel)?;
                    }
                    repo.checkout_head(Some(&mut checkout))
                        .context("Failed to discard changes from HEAD")?;
                } else {
                    let mut idx = repo.index()?;
                    for rel in &tracked_to_checkout {
                        let _ = idx.remove_path(Path::new(rel));
                    }
                    idx.write()?;
                }
            }
            GitDiscardScope::Unstaged => {
                let mut checkout = CheckoutBuilder::new();
                checkout
                    .force()
                    .remove_untracked(false)
                    .disable_pathspec_match(true);
                for rel in &tracked_to_checkout {
                    checkout.path(rel)?;
                }
                repo.checkout_index(None, Some(&mut checkout))
                    .context("Failed to discard unstaged changes from index")?;
            }
        }
    }

    Ok(handled)
}

/// Applies a single hunk action (`Stage`, `Unstage`, or `Discard`) for `file_path`.
///
/// # Errors
///
/// Returns an error when the hunk index is out of range or the patch cannot be applied.
pub fn apply_hunk(
    repo_path: &Path,
    file_path: &str,
    hunk_index: usize,
    action: GitHunkAction,
) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let rel = validate_plain_relative_path(file_path)?;

    // Untracked files have no index entry: delegate whole-file stage/discard cleanly.
    let status = repo.status_file(Path::new(&rel)).ok();
    let is_untracked = status.is_some_and(|s| s == git2::Status::WT_NEW);
    if is_untracked {
        return match action {
            GitHunkAction::Stage => {
                let _ = stage_paths(repo_path, &[rel])?;
                Ok(())
            }
            GitHunkAction::Discard => {
                let _ = discard_paths(repo_path, &[rel], GitDiscardScope::Unstaged)?;
                Ok(())
            }
            GitHunkAction::Unstage => bail!("Cannot unstage a hunk from an untracked file"),
        };
    }

    let mut diff_opts = DiffOptions::new();
    diff_opts
        .pathspec(&rel)?
        .disable_pathspec_match(true)
        .context_lines(3);

    let (diff, location) = match action {
        GitHunkAction::Stage => {
            let index = repo.index()?;
            (
                repo.diff_index_to_workdir(Some(&index), Some(&mut diff_opts))?,
                ApplyLocation::Index,
            )
        }
        GitHunkAction::Unstage => {
            diff_opts.reverse(true);
            let head_tree = head_tree_or_none(&repo)?;
            let index = repo.index()?;
            (
                repo.diff_tree_to_index(head_tree.as_ref(), Some(&index), Some(&mut diff_opts))?,
                ApplyLocation::Index,
            )
        }
        GitHunkAction::Discard => {
            diff_opts.reverse(true);
            let index = repo.index()?;
            (
                repo.diff_index_to_workdir(Some(&index), Some(&mut diff_opts))?,
                ApplyLocation::WorkDir,
            )
        }
    };

    let patch_text = extract_single_hunk_patch(&diff, &rel, hunk_index)?;
    let patch_diff = Diff::from_buffer(patch_text.as_bytes())
        .context("Failed to parse generated hunk patch")?;
    repo.apply(&patch_diff, location, None)
        .context("Failed to apply hunk patch")?;
    Ok(())
}

/// Serializes the `target_hunk` of `diff` into a standalone unified patch string.
fn extract_single_hunk_patch(diff: &Diff<'_>, rel: &str, target_hunk: usize) -> Result<String> {
    let mut current_hunk = 0usize;
    let mut found = false;
    let mut header = String::new();
    let mut body = String::new();

    diff.print(git2::DiffFormat::Patch, |_delta, hunk, line| {
        if let Some(h) = hunk {
            match line.origin() {
                'H' => {
                    if let Ok(text) = std::str::from_utf8(line.content()) {
                        if current_hunk == target_hunk {
                            found = true;
                            header.push_str(text);
                        }
                    }
                    let _ = h;
                    current_hunk += 1;
                }
                origin @ ('+' | '-' | ' ') => {
                    // `current_hunk` was already incremented after the hunk header line.
                    if found && current_hunk == target_hunk + 1 {
                        body.push(origin);
                        if let Ok(text) = std::str::from_utf8(line.content()) {
                            body.push_str(text);
                        }
                    }
                }
                origin @ ('=' | '>' | '<') => {
                    if found && current_hunk == target_hunk + 1 {
                        body.push(origin);
                        if let Ok(text) = std::str::from_utf8(line.content()) {
                            body.push_str(text);
                        }
                    }
                }
                _ => {}
            }
        }
        true
    })?;

    if !found {
        bail!("Hunk #{target_hunk} not found for '{rel}'");
    }

    Ok(format!(
        "diff --git a/{rel} b/{rel}\n--- a/{rel}\n+++ b/{rel}\n{header}{body}"
    ))
}

/// Resolves a conflicted path using `Ours`, `Theirs`, or `MarkResolved`.
///
/// # Errors
///
/// Returns an error when the path is not conflicted or writing/staging fails.
pub fn resolve_conflict(
    repo_path: &Path,
    file_path: &str,
    strategy: GitConflictStrategy,
) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let rel = validate_plain_relative_path(file_path)?;
    let workdir = repo
        .workdir()
        .ok_or_else(|| anyhow!("Cannot resolve conflicts in a bare repository"))?
        .to_path_buf();
    let path = Path::new(&rel);
    let mut index = repo.index().context("Failed to open index")?;

    let conflict = index
        .conflict_get(path)
        .with_context(|| format!("'{rel}' is not in a conflicted state"))?;

    match strategy {
        GitConflictStrategy::MarkResolved => {
            index.conflict_remove(path)?;
            if workdir.join(path).exists() || fs::symlink_metadata(workdir.join(path)).is_ok() {
                index.add_path(path)?;
            } else {
                let _ = index.remove_path(path);
            }
        }
        GitConflictStrategy::Ours | GitConflictStrategy::Theirs => {
            let chosen = match strategy {
                GitConflictStrategy::Ours => conflict.our,
                GitConflictStrategy::Theirs => conflict.their,
                GitConflictStrategy::MarkResolved => unreachable!(),
            };
            index.conflict_remove(path)?;
            if let Some(entry) = chosen {
                let blob = repo
                    .find_blob(entry.id)
                    .with_context(|| format!("Failed to read conflict blob for '{rel}'"))?;
                let abs = workdir.join(path);
                if let Some(parent) = abs.parent() {
                    fs::create_dir_all(parent)?;
                }
                fs::write(&abs, blob.content())
                    .with_context(|| format!("Failed to write resolved content to '{rel}'"))?;
                index.add_path(path)?;
            } else {
                let abs = workdir.join(path);
                if abs.exists() {
                    fs::remove_file(&abs)
                        .with_context(|| format!("Failed to remove deleted file '{rel}'"))?;
                }
                let _ = index.remove_path(path);
            }
        }
    }

    index.write().context("Failed to write index")?;
    Ok(())
}

/// Appends `pattern` to `<workdir>/.gitignore` (creating the file if needed, skipping duplicates).
///
/// # Errors
///
/// Returns an error when the pattern is invalid or `.gitignore` cannot be written.
pub fn add_to_gitignore(repo_path: &Path, pattern: &str) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let workdir = repo
        .workdir()
        .ok_or_else(|| anyhow!("Cannot modify .gitignore in a bare repository"))?
        .to_path_buf();

    let clean = pattern.trim();
    if clean.is_empty() || clean.contains(['\n', '\r', '\0']) {
        bail!("Invalid .gitignore pattern");
    }

    let gitignore_path = workdir.join(".gitignore");
    let existing = fs::read_to_string(&gitignore_path).unwrap_or_default();
    if existing.lines().any(|line| line.trim() == clean) {
        return Ok(());
    }

    let mut file = OpenOptions::new()
        .create(true)
        .append(true)
        .open(&gitignore_path)
        .context("Failed to open .gitignore")?;

    if !existing.is_empty() && !existing.ends_with('\n') {
        writeln!(file)?;
    }
    writeln!(file, "{clean}")?;
    Ok(())
}

/// Opens a Git repository with a readable error message.
pub(crate) fn open_repo(path: &Path) -> Result<Repository> {
    Repository::open(path)
        .with_context(|| format!("Path is not a valid git repository: {}", path.display()))
}

/// Returns the HEAD tree, or `None` when HEAD is unborn.
pub(crate) fn head_tree_or_none(repo: &Repository) -> Result<Option<git2::Tree<'_>>> {
    match repo.head() {
        Ok(head) => Ok(Some(head.peel_to_tree().context("Failed to read HEAD tree")?)),
        Err(err)
            if err.code() == git2::ErrorCode::UnbornBranch
                || err.code() == git2::ErrorCode::NotFound =>
        {
            Ok(None)
        }
        Err(err) => Err(err).context("Failed to read HEAD"),
    }
}

/// Returns the signature to use for commits/tags: explicit values -> repo config -> fallback.
pub(crate) fn resolve_signature(
    repo: &Repository,
    author_name: Option<&str>,
    author_email: Option<&str>,
) -> Result<git2::Signature<'static>> {
    let explicit_name = author_name.map(str::trim).filter(|s| !s.is_empty());
    let explicit_email = author_email.map(str::trim).filter(|s| !s.is_empty());
    if let (Some(name), Some(email)) = (explicit_name, explicit_email) {
        return git2::Signature::now(name, email).context("Failed to build commit signature");
    }
    if let Ok(sig) = repo.signature() {
        let name = explicit_name
            .or_else(|| sig.name().ok())
            .unwrap_or("RustDroid")
            .to_string();
        let email = explicit_email
            .or_else(|| sig.email().ok())
            .unwrap_or("rustdroid@local")
            .to_string();
        return git2::Signature::now(&name, &email).context("Failed to build commit signature");
    }
    git2::Signature::now(
        explicit_name.unwrap_or("RustDroid"),
        explicit_email.unwrap_or("rustdroid@local"),
    )
    .context("Failed to build commit signature")
}
