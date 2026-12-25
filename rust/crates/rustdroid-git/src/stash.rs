//! Stash list, save, apply, pop, drop, and stash diff.

use std::path::Path;

use {
    anyhow::{Context, Result},
    git2::StashFlags,
};

use crate::{
    commits::short_id,
    diff::{GitDiff, build_structured_diff},
    models::GitStashEntry,
    staging::{open_repo, resolve_signature},
};

/// Lists all stashes in the repository (newest first, index 0 = `stash@{0}`).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or stashes cannot be read.
pub fn list_stashes(repo_path: &Path) -> Result<Vec<GitStashEntry>> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    let mut raw = Vec::new();
    repo.stash_foreach(|index, message, oid| {
        raw.push((index, message.to_string(), *oid));
        true
    })
    .context("Failed to list stashes")?;

    let mut entries = Vec::with_capacity(raw.len());
    for (index, message, oid) in raw {
        let timestamp_secs = repo.find_commit(oid).ok().map(|c| c.time().seconds());
        entries.push(GitStashEntry {
            index,
            message,
            oid: short_id(oid),
            timestamp_secs,
        });
    }
    Ok(entries)
}

/// Counts stashes without allocating messages.
pub(crate) fn count_stashes(repo_path: &Path) -> usize {
    let Ok(mut repo) = git2::Repository::open(repo_path) else {
        return 0;
    };
    let mut count = 0usize;
    let _ = repo.stash_foreach(|_, _, _| {
        count += 1;
        true
    });
    count
}

/// Saves current working tree changes to a new stash entry.
///
/// # Errors
///
/// Returns an error when there is nothing to stash or stash creation fails.
pub fn save_stash(
    repo_path: &Path,
    message: Option<&str>,
    include_untracked: bool,
    keep_index: bool,
    author_name: Option<&str>,
    author_email: Option<&str>,
) -> Result<String> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    let sig = resolve_signature(&repo, author_name, author_email)?;
    let mut flags = StashFlags::DEFAULT;
    if include_untracked {
        flags |= StashFlags::INCLUDE_UNTRACKED;
    }
    if keep_index {
        flags |= StashFlags::KEEP_INDEX;
    }
    let msg = message
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or("WIP");
    let oid = repo
        .stash_save(&sig, msg, Some(flags))
        .context("Failed to save stash")?;
    Ok(short_id(oid))
}

/// Applies the stash at `index` without removing it.
///
/// # Errors
///
/// Returns an error when the stash index is invalid or applying fails.
pub fn apply_stash(repo_path: &Path, index: usize) -> Result<()> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    repo.stash_apply(index, None)
        .with_context(|| format!("Failed to apply stash@{{{index}}}"))?;
    Ok(())
}

/// Applies and removes the stash at `index`.
///
/// # Errors
///
/// Returns an error when the stash index is invalid or popping fails.
pub fn pop_stash(repo_path: &Path, index: usize) -> Result<()> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    repo.stash_pop(index, None)
        .with_context(|| format!("Failed to pop stash@{{{index}}}"))?;
    Ok(())
}

/// Drops (deletes) the stash at `index`.
///
/// # Errors
///
/// Returns an error when the stash index is invalid or dropping fails.
pub fn drop_stash(repo_path: &Path, index: usize) -> Result<()> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    repo.stash_drop(index)
        .with_context(|| format!("Failed to drop stash@{{{index}}}"))?;
    Ok(())
}

/// Computes a structured diff for the stash entry at `index`.
///
/// # Errors
///
/// Returns an error when the stash entry cannot be found or diffed.
pub fn diff_stash(repo_path: &Path, index: usize, context: usize) -> Result<GitDiff> {
    crate::configure_platform();
    let mut repo = open_repo(repo_path)?;
    let mut target_oid = None;
    repo.stash_foreach(|i, _msg, oid| {
        if i == index {
            target_oid = Some(*oid);
            return false;
        }
        true
    })?;
    let oid = target_oid.with_context(|| format!("stash@{{{index}}} not found"))?;
    let commit = repo.find_commit(oid)?;
    let new_tree = commit.tree()?;
    let old_tree = commit.parent(0).ok().and_then(|p| p.tree().ok());
    let diff = repo.diff_tree_to_tree(old_tree.as_ref(), Some(&new_tree), None)?;
    build_structured_diff(&repo, &diff, old_tree.as_ref(), None, None, context)
}
