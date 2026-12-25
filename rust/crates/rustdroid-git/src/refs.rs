//! Branches, merge, detached checkout, and tag management.

use std::path::Path;

use {
    anyhow::{Context, Result, bail},
    git2::{BranchType, Repository, build::CheckoutBuilder},
};

use crate::{
    commits::{conflicted_paths, short_id},
    models::{GitBranch, GitPullOutcome, GitTag},
    staging::{open_repo, resolve_signature},
};

/// Lists all local and remote branches (across all configured remotes).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or branches cannot be read.
pub fn list_branches(repo_path: &Path) -> Result<Vec<GitBranch>> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let current = head_branch_name(&repo);
    let mut branches = Vec::new();

    for entry in repo.branches(Some(BranchType::Local))? {
        let (branch, _) = entry?;
        let Some(name) = branch.name().ok().map(short_reference_name) else {
            continue;
        };
        if name.is_empty() {
            continue;
        }
        let upstream_branch = branch.upstream().ok();
        let upstream = upstream_branch
            .as_ref()
            .and_then(|u| u.name().ok().map(short_reference_name));
        let (ahead, behind) = match (
            branch.get().target(),
            upstream_branch.as_ref().and_then(|u| u.get().target()),
        ) {
            (Some(local_oid), Some(remote_oid)) => {
                repo.graph_ahead_behind(local_oid, remote_oid).unwrap_or((0, 0))
            }
            _ => (0, 0),
        };
        let commit = branch.get().peel_to_commit().ok();

        branches.push(GitBranch {
            is_current: current.as_deref() == Some(name.as_str()),
            name,
            is_remote: false,
            remote_name: None,
            upstream,
            ahead,
            behind,
            target_short_id: commit.as_ref().map(|c| short_id(c.id())),
            last_commit_summary: commit
                .as_ref()
                .and_then(|c| c.summary().ok().flatten().map(str::to_string)),
            last_commit_time_secs: commit.as_ref().map(|c| c.time().seconds()),
        });
    }

    for entry in repo.branches(Some(BranchType::Remote))? {
        let (branch, _) = entry?;
        let Some(name) = branch.name().ok().map(short_reference_name) else {
            continue;
        };
        if name.is_empty() || name.ends_with("/HEAD") {
            continue;
        }
        let remote_name = name.split_once('/').map(|(r, _)| r.to_string());
        let commit = branch.get().peel_to_commit().ok();

        branches.push(GitBranch {
            name,
            is_current: false,
            is_remote: true,
            remote_name,
            upstream: None,
            ahead: 0,
            behind: 0,
            target_short_id: commit.as_ref().map(|c| short_id(c.id())),
            last_commit_summary: commit
                .as_ref()
                .and_then(|c| c.summary().ok().flatten().map(str::to_string)),
            last_commit_time_secs: commit.as_ref().map(|c| c.time().seconds()),
        });
    }

    Ok(branches)
}

/// Creates a new local branch at `target_ref` (or HEAD) and optionally checks it out.
///
/// # Errors
///
/// Returns an error when the name is empty, the target commit does not exist, or the branch exists.
pub fn create_branch(
    repo_path: &Path,
    name: &str,
    target_ref: Option<&str>,
    checkout: bool,
) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let branch_name = name.trim();
    if branch_name.is_empty() {
        bail!("Branch name cannot be empty");
    }

    let target_commit = if let Some(spec) = target_ref.map(str::trim).filter(|s| !s.is_empty()) {
        repo.revparse_single(spec)
            .with_context(|| format!("Reference '{spec}' not found"))?
            .peel_to_commit()
            .with_context(|| format!("'{spec}' does not point at a commit"))?
    } else {
        repo.head()
            .with_context(|| {
                format!("Cannot create branch '{branch_name}': the repository has no commit yet")
            })?
            .peel_to_commit()
            .with_context(|| {
                format!("Cannot create branch '{branch_name}': HEAD does not point at a commit")
            })?
    };

    repo.branch(branch_name, &target_commit, false)
        .with_context(|| format!("Failed to create branch '{branch_name}': it may already exist"))?;

    if checkout {
        let ref_name = format!("refs/heads/{branch_name}");
        repo.checkout_tree(target_commit.as_object(), Some(&mut CheckoutBuilder::new()))
            .with_context(|| format!("Failed to update working tree for '{branch_name}'"))?;
        repo.set_head(&ref_name)
            .with_context(|| format!("Failed to switch HEAD to '{branch_name}'"))?;
    }

    Ok(branch_name.to_string())
}

/// Checks out an existing local branch, creates a local tracking branch for a remote branch,
/// or creates a new branch from HEAD when `create` is true.
///
/// # Errors
///
/// Returns an error when the branch does not exist or conflicts prevent checkout.
pub fn checkout_branch(repo_path: &Path, branch: &str, create: bool) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let branch_name = branch.trim();
    if branch_name.is_empty() {
        bail!("Branch name cannot be empty");
    }

    if create {
        return create_branch(repo_path, branch_name, None, true);
    }

    if let Ok(local) = repo.find_branch(branch_name, BranchType::Local) {
        let reference = local.get();
        let ref_name = reference.name().with_context(|| {
            format!("Branch '{branch_name}' does not have a valid reference name")
        })?;
        let target_commit = reference
            .peel_to_commit()
            .with_context(|| format!("Branch '{branch_name}' does not point at a commit"))?;
        repo.checkout_tree(target_commit.as_object(), Some(&mut CheckoutBuilder::new()))
            .with_context(|| {
                format!("Failed to update the working tree for branch '{branch_name}'")
            })?;
        repo.set_head(ref_name)
            .with_context(|| format!("Failed to switch to branch '{branch_name}'"))?;
        return Ok(short_reference_name(ref_name));
    }

    // If `branch_name` refers to a remote tracking branch (e.g. `origin/feature`),
    // create or switch to a matching local tracking branch.
    if let Ok(remote_branch) = repo.find_branch(branch_name, BranchType::Remote)
        && let Some((_remote, local_short)) = branch_name.split_once('/')
    {
        let target_commit = remote_branch.get().peel_to_commit()?;
        let mut local = if let Ok(existing) = repo.find_branch(local_short, BranchType::Local) {
            existing
        } else {
            repo.branch(local_short, &target_commit, false)
                .with_context(|| format!("Failed to create tracking branch '{local_short}'"))?
        };
        let _ = local.set_upstream(Some(branch_name));
        let ref_name = local
            .get()
            .name()
            .with_context(|| format!("Invalid reference name for '{local_short}'"))?
            .to_string();
        let commit = local.get().peel_to_commit()?;
        repo.checkout_tree(commit.as_object(), Some(&mut CheckoutBuilder::new()))
            .with_context(|| format!("Failed to update working tree for '{local_short}'"))?;
        repo.set_head(&ref_name)
            .with_context(|| format!("Failed to switch to branch '{local_short}'"))?;
        return Ok(local_short.to_string());
    }

    bail!("Branch '{branch_name}' does not exist in this repository")
}

/// Checks out a commit or ref in detached HEAD state.
///
/// # Errors
///
/// Returns an error when the ref cannot be resolved or checkout fails.
pub fn checkout_detached(repo_path: &Path, target_ref: &str) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(target_ref.trim())
        .with_context(|| format!("Reference '{target_ref}' not found"))?;
    let commit = obj
        .peel_to_commit()
        .with_context(|| format!("'{target_ref}' does not point at a commit"))?;

    repo.checkout_tree(commit.as_object(), Some(&mut CheckoutBuilder::new()))
        .context("Failed to update working tree")?;
    repo.set_head_detached(commit.id())
        .context("Failed to detach HEAD")?;
    Ok(short_id(commit.id()))
}

/// Renames a local branch.
///
/// # Errors
///
/// Returns an error when the old branch is missing or the new name is invalid/taken.
pub fn rename_branch(repo_path: &Path, old_name: &str, new_name: &str) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let old = old_name.trim();
    let new = new_name.trim();
    if old.is_empty() || new.is_empty() {
        bail!("Branch names cannot be empty");
    }
    let mut branch = repo
        .find_branch(old, BranchType::Local)
        .with_context(|| format!("Branch '{old}' does not exist"))?;
    branch
        .rename(new, false)
        .with_context(|| format!("Failed to rename branch '{old}' to '{new}'"))?;
    Ok(new.to_string())
}

/// Deletes a local branch. Refuses deleting the currently checked-out branch.
///
/// # Errors
///
/// Returns an error when deleting the current branch or when `force` is false and unmerged.
pub fn delete_branch(repo_path: &Path, name: &str, force: bool) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let target = name.trim();
    if head_branch_name(&repo).as_deref() == Some(target) {
        bail!("Cannot delete the currently checked-out branch '{target}'");
    }
    let mut branch = repo
        .find_branch(target, BranchType::Local)
        .with_context(|| format!("Branch '{target}' does not exist"))?;

    if !force
        && let (Ok(head_commit), Some(branch_oid)) = (
            repo.head().and_then(|h| h.peel_to_commit()),
            branch.get().target(),
        )
        && !repo.graph_descendant_of(head_commit.id(), branch_oid).unwrap_or(false)
        && head_commit.id() != branch_oid
    {
        bail!("Branch '{target}' is not fully merged. Use force delete to remove it anyway.");
    }

    branch
        .delete()
        .with_context(|| format!("Failed to delete branch '{target}'"))?;
    Ok(())
}

/// Sets or clears the upstream tracking branch for a local branch.
///
/// # Errors
///
/// Returns an error when the branch does not exist or the upstream name is invalid.
pub fn set_branch_upstream(
    repo_path: &Path,
    branch_name: &str,
    upstream: Option<&str>,
) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut branch = repo
        .find_branch(branch_name.trim(), BranchType::Local)
        .with_context(|| format!("Branch '{branch_name}' does not exist"))?;
    let up = upstream.map(str::trim).filter(|s| !s.is_empty());
    branch
        .set_upstream(up)
        .with_context(|| format!("Failed to update upstream for '{branch_name}'"))?;
    Ok(())
}

/// Merges `source_branch` (local or remote) into the currently checked-out branch.
///
/// # Errors
///
/// Returns an error when HEAD is detached/unborn or the branch cannot be found.
pub fn merge_branch(repo_path: &Path, source_branch: &str) -> Result<GitPullOutcome> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let current = head_branch_name(&repo)
        .ok_or_else(|| anyhow::anyhow!("Cannot merge: HEAD is detached or unborn"))?;
    let source = source_branch.trim();

    let annotated = repo
        .find_branch(source, BranchType::Local)
        .or_else(|_| repo.find_branch(source, BranchType::Remote))
        .with_context(|| format!("Branch '{source}' not found"))?
        .get()
        .peel_to_commit()
        .and_then(|c| repo.find_annotated_commit(c.id()))
        .with_context(|| format!("Failed to resolve commit for '{source}'"))?;

    perform_merge(&repo, &current, source, &annotated)
}

/// Performs merge analysis and executes fast-forward, merge commit, or conflict pause.
pub(crate) fn perform_merge(
    repo: &Repository,
    current_branch: &str,
    source_label: &str,
    annotated: &git2::AnnotatedCommit<'_>,
) -> Result<GitPullOutcome> {
    let (analysis, _pref) = repo.merge_analysis(&[annotated])?;

    if analysis.is_up_to_date() {
        return Ok(GitPullOutcome {
            succeeded: true,
            summary: format!("'{current_branch}' is already up to date with '{source_label}'"),
            updated_oid: None,
            conflicts: Vec::new(),
        });
    }

    if analysis.is_fast_forward() {
        let target_commit = repo.find_commit(annotated.id())?;
        fast_forward(repo, current_branch, &target_commit)?;
        return Ok(GitPullOutcome {
            succeeded: true,
            summary: format!(
                "Fast-forwarded '{}' to {} ('{}')",
                current_branch,
                short_id(target_commit.id()),
                source_label
            ),
            updated_oid: Some(target_commit.id().to_string()),
            conflicts: Vec::new(),
        });
    }

    if analysis.is_normal() {
        let head_commit = repo.head()?.peel_to_commit()?;
        let their_commit = repo.find_commit(annotated.id())?;
        repo.merge(&[annotated], None, None)
            .with_context(|| format!("Failed to merge '{source_label}' into '{current_branch}'"))?;

        let conflicts = conflicted_paths(repo);
        if !conflicts.is_empty() {
            return Ok(GitPullOutcome {
                succeeded: false,
                summary: format!(
                    "Merge of '{source_label}' produced {} conflict(s). Resolve them and continue or abort.",
                    conflicts.len()
                ),
                updated_oid: None,
                conflicts,
            });
        }

        let mut index = repo.index()?;
        let tree_id = index.write_tree()?;
        let tree = repo.find_tree(tree_id)?;
        let sig = resolve_signature(repo, None, None)?;
        let msg = format!("Merge '{source_label}' into {current_branch}");
        let merge_oid = repo.commit(
            Some("HEAD"),
            &sig,
            &sig,
            &msg,
            &tree,
            &[&head_commit, &their_commit],
        )?;
        let _ = repo.cleanup_state();

        return Ok(GitPullOutcome {
            succeeded: true,
            summary: format!(
                "Merged '{source_label}' into '{current_branch}' ({})",
                short_id(merge_oid)
            ),
            updated_oid: Some(merge_oid.to_string()),
            conflicts: Vec::new(),
        });
    }

    bail!("Cannot merge '{source_label}' into '{current_branch}' in the current repository state")
}

/// Lists all tags sorted by name (lightweight and annotated).
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or tags cannot be read.
pub fn list_tags(repo_path: &Path) -> Result<Vec<GitTag>> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut tags = Vec::new();

    repo.tag_foreach(|oid, name_bytes| {
        let full_name = String::from_utf8_lossy(name_bytes);
        let name = full_name
            .strip_prefix("refs/tags/")
            .unwrap_or(&full_name)
            .to_string();

        if let Ok(tag_obj) = repo.find_tag(oid) {
            let target_oid = tag_obj.target_id();
            tags.push(GitTag {
                name,
                target_id: short_id(target_oid),
                target_full_hash: target_oid.to_string(),
                is_annotated: true,
                tagger: tag_obj
                    .tagger()
                    .and_then(|t| t.name().ok().map(str::to_string)),
                message: tag_obj
                    .message()
                    .ok()
                    .flatten()
                    .map(|m| m.trim().to_string()),
                timestamp_secs: tag_obj.tagger().map(|t| t.when().seconds()),
            });
        } else {
            let ts = repo.find_commit(oid).ok().map(|c| c.time().seconds());
            tags.push(GitTag {
                name,
                target_id: short_id(oid),
                target_full_hash: oid.to_string(),
                is_annotated: false,
                tagger: None,
                message: None,
                timestamp_secs: ts,
            });
        }
        true
    })?;

    tags.sort_by(|a, b| a.name.cmp(&b.name));
    Ok(tags)
}

/// Creates a lightweight tag (when `message` is empty/None) or an annotated tag.
///
/// # Errors
///
/// Returns an error when the tag name is empty, already exists, or the target cannot be found.
pub fn create_tag(
    repo_path: &Path,
    name: &str,
    target_ref: Option<&str>,
    message: Option<&str>,
    author_name: Option<&str>,
    author_email: Option<&str>,
) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let tag_name = name.trim();
    if tag_name.is_empty() {
        bail!("Tag name cannot be empty");
    }

    let target_obj = if let Some(spec) = target_ref.map(str::trim).filter(|s| !s.is_empty()) {
        repo.revparse_single(spec)
            .with_context(|| format!("Target '{spec}' not found"))?
    } else {
        repo.head()
            .context("Cannot create tag: repository has no commits yet")?
            .peel(git2::ObjectType::Commit)?
    };

    if let Some(msg) = message.map(str::trim).filter(|s| !s.is_empty()) {
        let sig = resolve_signature(&repo, author_name, author_email)?;
        repo.tag(tag_name, &target_obj, &sig, msg, false)
            .with_context(|| format!("Failed to create annotated tag '{tag_name}'"))?;
    } else {
        repo.tag_lightweight(tag_name, &target_obj, false)
            .with_context(|| format!("Failed to create tag '{tag_name}'"))?;
    }

    Ok(tag_name.to_string())
}

/// Deletes a local tag by name.
///
/// # Errors
///
/// Returns an error when the tag does not exist or cannot be removed.
pub fn delete_tag(repo_path: &Path, name: &str) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    repo.tag_delete(name.trim())
        .with_context(|| format!("Failed to delete tag '{name}'"))?;
    Ok(())
}

/// Moves `branch` to `commit` and updates the working tree accordingly.
pub(crate) fn fast_forward(
    repo: &Repository,
    branch: &str,
    commit: &git2::Commit<'_>,
) -> Result<()> {
    repo.checkout_tree(commit.as_object(), Some(&mut CheckoutBuilder::new()))
        .with_context(|| {
            format!(
                "Failed to update the working tree to commit {} (local changes may conflict)",
                commit.id()
            )
        })?;

    repo.reference(
        &format!("refs/heads/{branch}"),
        commit.id(),
        true,
        "pull: fast-forward",
    )
    .with_context(|| format!("Failed to fast-forward branch '{branch}'"))?;

    Ok(())
}

/// Short name of a reference (`refs/heads/main` -> `main`, `refs/remotes/origin/main` -> `origin/main`).
pub(crate) fn short_reference_name(reference_name: &str) -> String {
    reference_name
        .strip_prefix("refs/heads/")
        .or_else(|| reference_name.strip_prefix("refs/remotes/"))
        .unwrap_or(reference_name)
        .to_string()
}

/// The branch HEAD points at, or `None` when HEAD is detached or unborn.
pub(crate) fn head_branch_name(repo: &Repository) -> Option<String> {
    let head = repo.head().ok()?;
    let name = head.name().ok()?;
    name.strip_prefix("refs/heads/").map(str::to_string)
}

/// The remote branch name tracked by `branch` (without remote prefix), if any.
pub(crate) fn upstream_branch_name(repo: &Repository, branch: &str) -> Option<String> {
    let local = repo.find_branch(branch, BranchType::Local).ok()?;
    let upstream = local.upstream().ok()?;
    let short = short_reference_name(upstream.name().ok()?);
    match short.split_once('/') {
        Some((_, name)) => Some(name.to_string()),
        None => Some(short),
    }
}
