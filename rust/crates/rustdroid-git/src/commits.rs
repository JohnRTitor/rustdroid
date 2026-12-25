//! Commits, amending, history walk/search, commit detail, reset, revert, cherry-pick, and state ops.

use std::{collections::HashMap, path::Path};

use {
    anyhow::{Context, Result, bail},
    git2::{DiffOptions, Oid, Repository, RepositoryState, ResetType, Sort, Status},
};

use crate::{
    diff::delta_change_kind,
    models::{
        GitCommitDetail, GitCommitFileStat, GitCommitInfo, GitCommitOptions, GitHistoryQuery,
        GitPullOutcome, GitResetMode,
    },
    staging::{open_repo, resolve_signature, stage_all},
};

/// Creates or amends a commit.
///
/// When `opts.stage_all` is false, only already-staged index changes are committed.
///
/// # Errors
///
/// Returns an error when the commit message is empty, there are no staged changes
/// (unless amending or merging), or HEAD cannot be updated.
pub fn commit(repo_path: &Path, opts: &GitCommitOptions) -> Result<String> {
    crate::configure_platform();
    let message = opts.message.trim();
    if message.is_empty() {
        bail!("Commit message cannot be empty");
    }

    if opts.stage_all {
        let _ = stage_all(repo_path)?;
    }

    let mut repo = open_repo(repo_path)?;
    let is_merge_state = repo.state() == RepositoryState::Merge;
    let mut merge_oids = Vec::new();
    if is_merge_state {
        let _ = repo.mergehead_foreach(|oid| {
            merge_oids.push(*oid);
            true
        });
    }
    let mut index = repo.index().context("Failed to read index")?;
    if index.has_conflicts() {
        bail!("Cannot commit while there are unresolved conflicts");
    }

    let tree_id = index.write_tree().context("Failed to write index tree")?;
    let tree = repo.find_tree(tree_id).context("Failed to load index tree")?;
    let sig = resolve_signature(
        &repo,
        opts.author_name.as_deref(),
        opts.author_email.as_deref(),
    )?;

    if opts.amend {
        let head = repo
            .head()
            .context("Cannot amend: repository has no commits yet")?;
        let head_commit = head
            .peel_to_commit()
            .context("Cannot amend: HEAD does not point at a commit")?;
        let amended_oid = head_commit
            .amend(Some("HEAD"), None, Some(&sig), None, Some(message), Some(&tree))
            .context("Failed to amend commit")?;
        return Ok(amended_oid.to_string());
    }

    let head_commit = repo.head().ok().and_then(|h| h.peel_to_commit().ok());

    // Prevent accidental empty commits when committing staged-only without a merge.
    if !is_merge_state && let Some(parent) = head_commit.as_ref() {
        let parent_tree = parent.tree().context("Failed to read HEAD tree")?;
        let diff = repo.diff_tree_to_tree(Some(&parent_tree), Some(&tree), None)?;
        if diff.deltas().len() == 0 {
            bail!("Nothing staged to commit");
        }
    } else if !is_merge_state && index.is_empty() {
        bail!("Nothing staged to commit");
    }

    let mut parent_commits = Vec::new();
    if let Some(hc) = head_commit {
        parent_commits.push(hc);
    }
    if is_merge_state {
        for oid in merge_oids {
            if let Ok(c) = repo.find_commit(oid) {
                parent_commits.push(c);
            }
        }
    }

    let parent_refs: Vec<&git2::Commit<'_>> = parent_commits.iter().collect();
    let oid = repo
        .commit(Some("HEAD"), &sig, &sig, message, &tree, &parent_refs)
        .context("Failed to create commit")?;

    if repo.state() != RepositoryState::Clean {
        let _ = repo.cleanup_state();
    }

    Ok(oid.to_string())
}

/// Walks commit history with optional ref scope, pagination, and search query.
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or walked.
pub fn get_history(repo_path: &Path, query: &GitHistoryQuery) -> Result<Vec<GitCommitInfo>> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let mut revwalk = repo.revwalk().context("Failed to initialize revwalk")?;
    revwalk
        .set_sorting(Sort::TOPOLOGICAL | Sort::TIME)
        .context("Failed to configure revwalk sorting")?;

    if query.all_refs {
        let pushed_any = revwalk.push_glob("refs/*").is_ok();
        if !pushed_any && revwalk.push_head().is_err() {
            return Ok(Vec::new());
        }
    } else if let Some(ref_name) = query.ref_name.as_deref().filter(|s| !s.trim().is_empty()) {
        let trimmed = ref_name.trim();
        let obj = repo
            .revparse_single(trimmed)
            .with_context(|| format!("Reference '{trimmed}' not found"))?;
        revwalk
            .push(obj.id())
            .with_context(|| format!("Failed to walk from '{trimmed}'"))?;
    } else if revwalk.push_head().is_err() {
        return Ok(Vec::new());
    }

    let refs_by_commit = collect_refs_by_commit(&repo);
    let needle = query
        .search
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_ascii_lowercase);

    let limit = if query.limit == 0 { 50 } else { query.limit };
    let mut matched = 0usize;
    let mut commits = Vec::new();

    for oid in revwalk {
        let oid = oid.context("Failed to read commit oid")?;
        let commit = repo.find_commit(oid).context("Failed to load commit")?;
        let info = build_commit_info(&commit, &refs_by_commit);

        if let Some(ref q) = needle {
            let hit = info.id.to_ascii_lowercase().contains(q)
                || info.full_hash.to_ascii_lowercase().contains(q)
                || info.message.to_ascii_lowercase().contains(q)
                || info.body.to_ascii_lowercase().contains(q)
                || info.author.to_ascii_lowercase().contains(q)
                || info.email.to_ascii_lowercase().contains(q);
            if !hit {
                continue;
            }
        }

        if matched < query.skip {
            matched += 1;
            continue;
        }
        matched += 1;
        commits.push(info);
        if commits.len() >= limit {
            break;
        }
    }

    Ok(commits)
}

/// Returns detailed metadata and per-file diff statistics for a commit.
///
/// # Errors
///
/// Returns an error when the commit cannot be found or its diff cannot be computed.
pub fn get_commit_detail(repo_path: &Path, oid_str: &str) -> Result<GitCommitDetail> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(oid_str.trim())
        .with_context(|| format!("Commit '{oid_str}' not found"))?;
    let commit = obj
        .peel_to_commit()
        .with_context(|| format!("'{oid_str}' does not point to a commit"))?;

    let refs_by_commit = collect_refs_by_commit(&repo);
    let info = build_commit_info(&commit, &refs_by_commit);

    let new_tree = commit.tree().context("Failed to load commit tree")?;
    let old_tree = commit.parent(0).ok().and_then(|p| p.tree().ok());

    let mut diff_opts = DiffOptions::new();
    let mut diff = repo
        .diff_tree_to_tree(old_tree.as_ref(), Some(&new_tree), Some(&mut diff_opts))
        .context("Failed to diff commit tree")?;
    let _ = diff.find_similar(None);

    let mut files = Vec::new();
    let mut insertions = 0u32;
    let mut deletions = 0u32;

    for idx in 0..diff.deltas().len() {
        let Some(delta) = diff.get_delta(idx) else {
            continue;
        };
        let path = delta
            .new_file()
            .path()
            .or_else(|| delta.old_file().path())
            .map_or_default(|p| p.to_string_lossy().into_owned());
        let old_path = match delta.status() {
            git2::Delta::Renamed | git2::Delta::Copied => delta
                .old_file()
                .path()
                .map(|p| p.to_string_lossy().into_owned())
                .filter(|p| p != &path),
            _ => None,
        };
        let kind = delta_change_kind(delta.status());

        let mut added = 0u32;
        let mut removed = 0u32;
        let mut is_binary = delta.flags().is_binary();
        if let Ok(Some(patch)) = git2::Patch::from_diff(&diff, idx) {
            if let Ok((_, a, d)) = patch.line_stats() {
                added = u32::try_from(a).unwrap_or(u32::MAX);
                removed = u32::try_from(d).unwrap_or(u32::MAX);
            }
            if patch.delta().flags().is_binary() {
                is_binary = true;
            }
        }
        insertions = insertions.saturating_add(added);
        deletions = deletions.saturating_add(removed);
        files.push(GitCommitFileStat {
            path,
            old_path,
            kind,
            added,
            removed,
            is_binary,
        });
    }

    let files_changed = u32::try_from(files.len()).unwrap_or(u32::MAX);
    Ok(GitCommitDetail {
        info,
        files_changed,
        insertions,
        deletions,
        files,
    })
}

/// Resets HEAD to `target_ref` using `Soft`, `Mixed`, or `Hard`.
///
/// # Errors
///
/// Returns an error when the target reference is invalid or reset fails.
pub fn reset(repo_path: &Path, target_ref: &str, mode: GitResetMode) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(target_ref.trim())
        .with_context(|| format!("Target '{target_ref}' not found"))?;
    let reset_type = match mode {
        GitResetMode::Soft => ResetType::Soft,
        GitResetMode::Mixed => ResetType::Mixed,
        GitResetMode::Hard => ResetType::Hard,
    };
    repo.reset(&obj, reset_type, None)
        .with_context(|| format!("Failed to reset to '{target_ref}'"))?;
    Ok(())
}

/// Reverts the given commit by creating a new inverse commit (or leaving conflict state).
///
/// # Errors
///
/// Returns an error when the commit cannot be found or reverted.
pub fn revert_commit(repo_path: &Path, oid_str: &str) -> Result<GitPullOutcome> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(oid_str.trim())
        .with_context(|| format!("Commit '{oid_str}' not found"))?;
    let target = obj
        .peel_to_commit()
        .with_context(|| format!("'{oid_str}' is not a commit"))?;

    let mut opts = git2::RevertOptions::new();
    if target.parent_count() > 1 {
        opts.mainline(1);
    }
    repo.revert(&target, Some(&mut opts))
        .with_context(|| format!("Failed to revert '{}'", short_id(target.id())))?;

    let conflicts = conflicted_paths(&repo);
    if !conflicts.is_empty() {
        return Ok(GitPullOutcome {
            succeeded: false,
            summary: format!(
                "Revert of {} produced {} conflict(s). Resolve them and continue or abort.",
                short_id(target.id()),
                conflicts.len()
            ),
            updated_oid: None,
            conflicts,
        });
    }

    let mut index = repo.index()?;
    let tree_id = index.write_tree()?;
    let tree = repo.find_tree(tree_id)?;
    let sig = resolve_signature(&repo, None, None)?;
    let head = repo.head()?.peel_to_commit()?;
    let summary = target.summary().ok().flatten().unwrap_or("commit");
    let msg = format!("Revert \"{summary}\"\n\nThis reverts commit {}.", target.id());
    let new_oid = repo.commit(Some("HEAD"), &sig, &sig, &msg, &tree, &[&head])?;
    let _ = repo.cleanup_state();

    Ok(GitPullOutcome {
        succeeded: true,
        summary: format!("Reverted {} as {}", short_id(target.id()), short_id(new_oid)),
        updated_oid: Some(new_oid.to_string()),
        conflicts: Vec::new(),
    })
}

/// Cherry-picks the given commit onto HEAD (or leaves conflict state on conflict).
///
/// # Errors
///
/// Returns an error when the commit cannot be found or cherry-picked.
pub fn cherry_pick_commit(repo_path: &Path, oid_str: &str) -> Result<GitPullOutcome> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let obj = repo
        .revparse_single(oid_str.trim())
        .with_context(|| format!("Commit '{oid_str}' not found"))?;
    let target = obj
        .peel_to_commit()
        .with_context(|| format!("'{oid_str}' is not a commit"))?;

    let mut opts = git2::CherrypickOptions::new();
    if target.parent_count() > 1 {
        opts.mainline(1);
    }
    repo.cherrypick(&target, Some(&mut opts))
        .with_context(|| format!("Failed to cherry-pick '{}'", short_id(target.id())))?;

    let conflicts = conflicted_paths(&repo);
    if !conflicts.is_empty() {
        return Ok(GitPullOutcome {
            succeeded: false,
            summary: format!(
                "Cherry-pick of {} produced {} conflict(s). Resolve them and continue or abort.",
                short_id(target.id()),
                conflicts.len()
            ),
            updated_oid: None,
            conflicts,
        });
    }

    let mut index = repo.index()?;
    let tree_id = index.write_tree()?;
    let tree = repo.find_tree(tree_id)?;
    let sig = resolve_signature(&repo, None, None)?;
    let head = repo.head()?.peel_to_commit()?;
    let msg = target
        .message()
        .unwrap_or("Cherry-picked commit")
        .to_string();
    let new_oid = repo.commit(Some("HEAD"), &sig, &sig, &msg, &tree, &[&head])?;
    let _ = repo.cleanup_state();

    Ok(GitPullOutcome {
        succeeded: true,
        summary: format!(
            "Cherry-picked {} as {}",
            short_id(target.id()),
            short_id(new_oid)
        ),
        updated_oid: Some(new_oid.to_string()),
        conflicts: Vec::new(),
    })
}

/// Continues an in-progress merge, rebase, cherry-pick, or revert after conflicts are resolved.
///
/// # Errors
///
/// Returns an error if conflicts remain or no operation is in progress.
pub fn continue_operation(repo_path: &Path) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let state = repo.state();
    let index = repo.index()?;
    if index.has_conflicts() {
        bail!("Resolve all conflicted files before continuing");
    }
    drop(index);

    match state {
        RepositoryState::Rebase | RepositoryState::RebaseMerge | RepositoryState::RebaseInteractive => {
            let sig = resolve_signature(&repo, None, None)?;
            let mut rebase = repo.open_rebase(None).context("Failed to open active rebase")?;
            match rebase.commit(None, &sig, None) {
                Ok(_) => {}
                Err(err) if err.code() == git2::ErrorCode::Applied => {}
                Err(err) => return Err(err).context("Failed to commit rebased patch"),
            }
            while let Some(op_res) = rebase.next() {
                op_res.context("Failed to apply next rebase step")?;
                if repo.index()?.has_conflicts() {
                    return Ok("Rebase paused due to additional conflicts.".to_string());
                }
                match rebase.commit(None, &sig, None) {
                    Ok(_) => {}
                    Err(err) if err.code() == git2::ErrorCode::Applied => {}
                    Err(err) => return Err(err).context("Failed to commit rebased patch"),
                }
            }
            rebase.finish(Some(&sig)).context("Failed to finish rebase")?;
            Ok("Rebase completed successfully.".to_string())
        }
        RepositoryState::Merge => {
            let message = read_merge_msg(&repo).unwrap_or_else(|| "Merge commit".to_string());
            let oid = commit(
                repo_path,
                &GitCommitOptions {
                    message,
                    stage_all: false,
                    amend: false,
                    author_name: None,
                    author_email: None,
                },
            )?;
            Ok(format!("Completed merge commit {}", short_id_str(&oid)))
        }
        RepositoryState::CherryPick | RepositoryState::CherryPickSequence => {
            let message = read_merge_msg(&repo).unwrap_or_else(|| "Cherry-picked commit".to_string());
            let oid = commit(
                repo_path,
                &GitCommitOptions {
                    message,
                    stage_all: false,
                    amend: false,
                    author_name: None,
                    author_email: None,
                },
            )?;
            Ok(format!("Completed cherry-pick {}", short_id_str(&oid)))
        }
        RepositoryState::Revert | RepositoryState::RevertSequence => {
            let message = read_merge_msg(&repo).unwrap_or_else(|| "Revert commit".to_string());
            let oid = commit(
                repo_path,
                &GitCommitOptions {
                    message,
                    stage_all: false,
                    amend: false,
                    author_name: None,
                    author_email: None,
                },
            )?;
            Ok(format!("Completed revert {}", short_id_str(&oid)))
        }
        _ => bail!("No merge, rebase, cherry-pick, or revert is currently in progress"),
    }
}

/// Aborts an in-progress merge, rebase, cherry-pick, or revert.
///
/// # Errors
///
/// Returns an error if no operation is in progress or abort fails.
pub fn abort_operation(repo_path: &Path) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let state = repo.state();

    match state {
        RepositoryState::Rebase | RepositoryState::RebaseMerge | RepositoryState::RebaseInteractive => {
            let mut rebase = repo.open_rebase(None).context("Failed to open active rebase")?;
            rebase.abort().context("Failed to abort rebase")?;
            Ok("Rebase aborted.".to_string())
        }
        RepositoryState::Merge
        | RepositoryState::CherryPick
        | RepositoryState::CherryPickSequence
        | RepositoryState::Revert
        | RepositoryState::RevertSequence => {
            let head = repo
                .head()
                .context("Cannot abort: repository has no HEAD commit")?
                .peel(git2::ObjectType::Commit)?;
            repo.reset(&head, ResetType::Hard, None)
                .context("Failed to restore working tree")?;
            let _ = repo.cleanup_state();
            Ok("Operation aborted and working tree restored.".to_string())
        }
        _ => bail!("No merge, rebase, cherry-pick, or revert is currently in progress"),
    }
}

fn read_merge_msg(repo: &Repository) -> Option<String> {
    let path = repo.path().join("MERGE_MSG");
    std::fs::read_to_string(path)
        .ok()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
}

pub(crate) fn conflicted_paths(repo: &Repository) -> Vec<String> {
    let mut paths = Vec::new();
    if let Ok(statuses) = repo.statuses(None) {
        for entry in &statuses {
            if entry.status().intersects(Status::CONFLICTED)
                && let Ok(p) = entry.path()
            {
                paths.push(p.to_string());
            }
        }
    }
    paths.sort();
    paths.dedup();
    paths
}

pub(crate) fn collect_refs_by_commit(repo: &Repository) -> HashMap<Oid, Vec<String>> {
    let mut refs_by_commit: HashMap<Oid, Vec<String>> = HashMap::new();
    if let Ok(references) = repo.references() {
        for reference in references.flatten() {
            let Ok(name) = reference.shorthand() else {
                continue;
            };
            if name == "HEAD" {
                continue;
            }
            let target = reference
                .resolve()
                .and_then(|resolved| resolved.peel_to_commit());
            if let Ok(commit) = target {
                refs_by_commit
                    .entry(commit.id())
                    .or_default()
                    .push(name.to_string());
            }
        }
    }
    for refs in refs_by_commit.values_mut() {
        refs.sort();
        refs.dedup();
    }
    refs_by_commit
}

fn build_commit_info(
    commit: &git2::Commit<'_>,
    refs_by_commit: &HashMap<Oid, Vec<String>>,
) -> GitCommitInfo {
    let full_hash = commit.id().to_string();
    let id = short_id_str(&full_hash);
    let author = commit.author().name().ok().unwrap_or("Unknown").to_string();
    let email = commit.author().email().ok().unwrap_or("").to_string();
    let message = match commit.summary() {
        Ok(Some(summary)) => summary.to_string(),
        Ok(None) => String::new(),
        Err(_) => {
            String::from_utf8_lossy(commit.summary_bytes().unwrap_or_default()).into_owned()
        }
    };
    let body = match commit.body() {
        Ok(Some(b)) => b.trim().to_string(),
        Ok(None) => String::new(),
        Err(_) => {
            String::from_utf8_lossy(commit.body_bytes().unwrap_or_default())
                .trim()
                .to_string()
        }
    };
    let refs = refs_by_commit
        .get(&commit.id())
        .cloned()
        .unwrap_or_default();

    GitCommitInfo {
        id,
        full_hash,
        author,
        email,
        message,
        body,
        timestamp_secs: commit.time().seconds(),
        parents: commit.parent_ids().map(|p| p.to_string()).collect(),
        refs,
    }
}

pub(crate) fn short_id(oid: Oid) -> String {
    short_id_str(&oid.to_string())
}

pub(crate) fn short_id_str(full: &str) -> String {
    if full.len() >= 7 {
        full[..7].to_string()
    } else {
        full.to_string()
    }
}
