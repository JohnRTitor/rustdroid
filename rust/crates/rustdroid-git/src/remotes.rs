//! Remote management, fetch, pull (FF-only / Merge / Rebase), and push.

use std::{cell::RefCell, path::Path, rc::Rc};

use {
    anyhow::{Context, Result, anyhow, bail},
    git2::{FetchOptions, FetchPrune, PushOptions, Repository},
};

use crate::{
    commits::conflicted_paths,
    models::{GitPullMode, GitPullOutcome, GitPushOptions, GitRemote},
    refs::{fast_forward, head_branch_name, perform_merge, upstream_branch_name},
    security::{credential_callbacks, ensure_secure_remote, ensure_secure_url},
    staging::{open_repo, resolve_signature},
};

/// Lists all configured remotes with their fetch and optional push URLs.
///
/// # Errors
///
/// Returns an error when the repository cannot be opened or remotes cannot be read.
pub fn list_remotes(repo_path: &Path) -> Result<Vec<GitRemote>> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let names = repo.remotes().context("Failed to list remotes")?;
    let mut remotes = Vec::new();
    for name in names.iter().flatten() {
        if let Ok(remote) = repo.find_remote(name) {
            remotes.push(GitRemote {
                name: name.to_string(),
                fetch_url: remote.url().unwrap_or_default().to_string(),
                push_url: remote.pushurl().ok().flatten().map(str::to_string),
            });
        }
    }
    remotes.sort_by(|a, b| a.name.cmp(&b.name));
    Ok(remotes)
}

/// Adds a new remote after verifying the transport URL is secure.
///
/// # Errors
///
/// Returns an error when the remote name/URL is invalid, insecure, or already exists.
pub fn add_remote(repo_path: &Path, name: &str, url: &str) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let clean_name = name.trim();
    let clean_url = url.trim();
    if clean_name.is_empty() || clean_url.is_empty() {
        bail!("Remote name and URL are required");
    }
    ensure_secure_url(clean_name, clean_url)?;
    repo.remote(clean_name, clean_url)
        .with_context(|| format!("Failed to add remote '{clean_name}'"))?;
    Ok(())
}

/// Updates a remote's fetch URL and optional push URL.
///
/// # Errors
///
/// Returns an error when the remote does not exist or any URL is insecure.
pub fn update_remote(
    repo_path: &Path,
    name: &str,
    fetch_url: &str,
    push_url: Option<&str>,
) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let clean_name = name.trim();
    let clean_fetch = fetch_url.trim();
    if clean_fetch.is_empty() {
        bail!("Fetch URL cannot be empty");
    }
    ensure_secure_url(clean_name, clean_fetch)?;
    repo.remote_set_url(clean_name, clean_fetch)
        .with_context(|| format!("Failed to update URL for remote '{clean_name}'"))?;

    if let Some(push) = push_url.map(str::trim) {
        if push.is_empty() {
            let mut config = repo.config()?;
            let _ = config.remove(&format!("remote.{clean_name}.pushurl"));
        } else {
            ensure_secure_url(clean_name, push)?;
            repo.remote_set_pushurl(clean_name, Some(push))
                .with_context(|| format!("Failed to update push URL for '{clean_name}'"))?;
        }
    }
    Ok(())
}

/// Deletes a configured remote.
///
/// # Errors
///
/// Returns an error when the remote does not exist or cannot be deleted.
pub fn delete_remote(repo_path: &Path, name: &str) -> Result<()> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    repo.remote_delete(name.trim())
        .with_context(|| format!("Failed to delete remote '{name}'"))?;
    Ok(())
}

/// Fetches from one remote (or all remotes when `remote` is `None`).
///
/// # Errors
///
/// Returns an error when a remote is insecure, missing, or the fetch fails.
pub fn fetch(
    repo_path: &Path,
    remote: Option<&str>,
    prune: bool,
    username: Option<&str>,
    pat: Option<&str>,
) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;

    let remote_names: Vec<String> = if let Some(name) = remote.map(str::trim).filter(|s| !s.is_empty()) {
        vec![name.to_string()]
    } else {
        repo.remotes()?
            .iter()
            .flatten()
            .map(str::to_string)
            .collect()
    };

    if remote_names.is_empty() {
        bail!("No remotes are configured for this repository");
    }

    let mut fetched = Vec::new();
    for remote_name in remote_names {
        let mut handle = repo
            .find_remote(&remote_name)
            .with_context(|| format!("Remote '{remote_name}' is not configured for this repository"))?;
        ensure_secure_remote(&repo, &remote_name, &handle)?;

        let mut opts = FetchOptions::new();
        opts.remote_callbacks(credential_callbacks(username, pat));
        if prune {
            opts.prune(FetchPrune::On);
        }

        handle
            .fetch(&[] as &[&str], Some(&mut opts), None)
            .with_context(|| format!("Failed to fetch from remote '{remote_name}'"))?;
        fetched.push(remote_name);
    }

    Ok(format!("Fetched from {}", fetched.join(", ")))
}

/// Pushes the current branch (or `opts.branch`) and optionally tags to a remote.
///
/// # Errors
///
/// Returns an error when the remote is insecure, credentials are rejected, or push fails.
pub fn push(repo_path: &Path, opts: &GitPushOptions) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;

    let remote_name = opts.remote.as_deref().unwrap_or("origin").trim().to_string();
    let mut remote_handle = repo
        .find_remote(&remote_name)
        .with_context(|| format!("Remote '{remote_name}' is not configured for this repository"))?;

    ensure_secure_remote(&repo, &remote_name, &remote_handle)?;

    let branch_name = match opts.branch.as_deref() {
        Some(name) if !name.trim().is_empty() => name.trim().to_string(),
        _ => head_branch_name(&repo).ok_or_else(|| {
            anyhow!("Cannot push: HEAD is detached or the repository has no commit yet")
        })?,
    };

    let prefix = if opts.force_with_lease { "+" } else { "" };
    let mut refspecs = vec![format!(
        "{prefix}refs/heads/{branch_name}:refs/heads/{branch_name}"
    )];
    if opts.push_tags {
        refspecs.push("refs/tags/*:refs/tags/*".to_string());
    }

    let pushed_refs = Rc::new(RefCell::new(Vec::<String>::new()));
    let collector = Rc::clone(&pushed_refs);
    let reported_remote = remote_name.clone();

    let mut callbacks = credential_callbacks(opts.username.as_deref(), opts.pat.as_deref());
    callbacks.push_update_reference(move |name: &str, message: Option<&str>| {
        if let Some(reason) = message {
            Err(git2::Error::from_str(&format!(
                "Remote '{reported_remote}' rejected the update of '{name}': {reason}"
            )))
        } else {
            collector.borrow_mut().push(name.to_string());
            Ok(())
        }
    });

    let mut push_options = PushOptions::new();
    push_options.remote_callbacks(callbacks);

    let spec_refs: Vec<&str> = refspecs.iter().map(String::as_str).collect();
    remote_handle
        .push(&spec_refs, Some(&mut push_options))
        .with_context(|| format!("Failed to push '{branch_name}' to remote '{remote_name}'"))?;

    if opts.set_upstream
        && let Ok(mut local) = repo.find_branch(&branch_name, git2::BranchType::Local)
    {
        let _ = local.set_upstream(Some(&format!("{remote_name}/{branch_name}")));
    }

    let refs = pushed_refs.borrow().clone();
    if refs.is_empty() {
        Ok(format!(
            "'{branch_name}' is already up to date on '{remote_name}'"
        ))
    } else {
        Ok(format!(
            "Pushed '{}' to '{}' ({})",
            branch_name,
            remote_name,
            refs.join(", ")
        ))
    }
}

/// Pushes a single tag to `remote` (default `origin`).
///
/// # Errors
///
/// Returns an error when the remote is insecure, tag is missing, or push fails.
pub fn push_tag(
    repo_path: &Path,
    remote: Option<&str>,
    tag_name: &str,
    username: Option<&str>,
    pat: Option<&str>,
) -> Result<String> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;
    let remote_name = remote.unwrap_or("origin").trim().to_string();
    let tag = tag_name.trim();
    if tag.is_empty() {
        bail!("Tag name cannot be empty");
    }

    let mut remote_handle = repo
        .find_remote(&remote_name)
        .with_context(|| format!("Remote '{remote_name}' is not configured for this repository"))?;
    ensure_secure_remote(&repo, &remote_name, &remote_handle)?;

    let refspec = format!("refs/tags/{tag}:refs/tags/{tag}");
    let mut callbacks = credential_callbacks(username, pat);
    callbacks.push_update_reference(move |name: &str, message: Option<&str>| {
        if let Some(reason) = message {
            Err(git2::Error::from_str(&format!(
                "Remote rejected tag '{name}': {reason}"
            )))
        } else {
            Ok(())
        }
    });

    let mut push_options = PushOptions::new();
    push_options.remote_callbacks(callbacks);
    remote_handle
        .push(&[refspec.as_str()], Some(&mut push_options))
        .with_context(|| format!("Failed to push tag '{tag}' to '{remote_name}'"))?;
    Ok(format!("Pushed tag '{tag}' to '{remote_name}'"))
}

/// Pulls `remote`/`branch` into the current branch using the chosen [`GitPullMode`].
///
/// # Errors
///
/// Returns an error when the remote is insecure, credentials are rejected, or FF-only pull diverges.
pub fn pull(
    repo_path: &Path,
    remote: Option<&str>,
    branch: Option<&str>,
    mode: GitPullMode,
    username: Option<&str>,
    pat: Option<&str>,
) -> Result<GitPullOutcome> {
    crate::configure_platform();
    let repo = open_repo(repo_path)?;

    let remote_name = remote.unwrap_or("origin").trim().to_string();
    let mut remote_handle = repo
        .find_remote(&remote_name)
        .with_context(|| format!("Remote '{remote_name}' is not configured for this repository"))?;

    ensure_secure_remote(&repo, &remote_name, &remote_handle)?;

    let current_branch = head_branch_name(&repo).ok_or_else(|| {
        anyhow!("Cannot pull: HEAD is detached or the repository has no commit yet")
    })?;

    let remote_branch = match branch {
        Some(name) if !name.trim().is_empty() => name.trim().to_string(),
        _ => upstream_branch_name(&repo, &current_branch).unwrap_or_else(|| current_branch.clone()),
    };

    let refspec = format!("refs/heads/{remote_branch}:refs/remotes/{remote_name}/{remote_branch}");
    let mut fetch_options = FetchOptions::new();
    fetch_options.remote_callbacks(credential_callbacks(username, pat));

    remote_handle
        .fetch(&[refspec.as_str()], Some(&mut fetch_options), None)
        .with_context(|| {
            format!("Failed to fetch '{remote_branch}' from remote '{remote_name}'")
        })?;

    let tracking_ref_name = format!("refs/remotes/{remote_name}/{remote_branch}");
    let tracking_ref = repo.find_reference(&tracking_ref_name).with_context(|| {
        format!("Remote branch '{tracking_ref_name}' was not found after fetching")
    })?;
    let remote_commit = tracking_ref.peel_to_commit().with_context(|| {
        format!("Remote branch '{tracking_ref_name}' does not point at a commit")
    })?;
    let annotated = repo
        .find_annotated_commit(remote_commit.id())
        .with_context(|| format!("Failed to inspect commit {}", remote_commit.id()))?;

    let source_label = format!("{remote_name}/{remote_branch}");

    match mode {
        GitPullMode::FastForwardOnly => {
            let (analysis, _pref) = repo.merge_analysis(&[&annotated])?;
            if analysis.is_up_to_date() {
                return Ok(GitPullOutcome {
                    succeeded: true,
                    summary: format!(
                        "'{current_branch}' is already up to date with '{source_label}'"
                    ),
                    updated_oid: None,
                    conflicts: Vec::new(),
                });
            }
            if !analysis.is_fast_forward() {
                bail!(
                    "'{current_branch}' cannot be fast-forwarded with '{source_label}', resolve the conflict manually or switch pull mode"
                );
            }
            fast_forward(&repo, &current_branch, &remote_commit)?;
            Ok(GitPullOutcome {
                succeeded: true,
                summary: format!(
                    "Fast-forwarded '{}' to {} ('{}')",
                    current_branch,
                    remote_commit.id(),
                    source_label
                ),
                updated_oid: Some(remote_commit.id().to_string()),
                conflicts: Vec::new(),
            })
        }
        GitPullMode::Merge => perform_merge(&repo, &current_branch, &source_label, &annotated),
        GitPullMode::Rebase => perform_rebase(&repo, &current_branch, &source_label, &annotated),
    }
}

fn perform_rebase(
    repo: &Repository,
    current_branch: &str,
    source_label: &str,
    upstream_annotated: &git2::AnnotatedCommit<'_>,
) -> Result<GitPullOutcome> {
    let (analysis, _pref) = repo.merge_analysis(&[upstream_annotated])?;
    if analysis.is_up_to_date() {
        return Ok(GitPullOutcome {
            succeeded: true,
            summary: format!("'{current_branch}' is already up to date with '{source_label}'"),
            updated_oid: None,
            conflicts: Vec::new(),
        });
    }
    if analysis.is_fast_forward() {
        let target_commit = repo.find_commit(upstream_annotated.id())?;
        fast_forward(repo, current_branch, &target_commit)?;
        return Ok(GitPullOutcome {
            succeeded: true,
            summary: format!(
                "Fast-forwarded '{}' to {} ('{}')",
                current_branch,
                target_commit.id(),
                source_label
            ),
            updated_oid: Some(target_commit.id().to_string()),
            conflicts: Vec::new(),
        });
    }

    let sig = resolve_signature(repo, None, None)?;
    let mut rebase = repo
        .rebase(None, Some(upstream_annotated), None, None)
        .with_context(|| format!("Failed to start rebase onto '{source_label}'"))?;

    while let Some(op_res) = rebase.next() {
        op_res.context("Failed to apply commit during rebase")?;
        let conflicts = conflicted_paths(repo);
        if !conflicts.is_empty() {
            return Ok(GitPullOutcome {
                succeeded: false,
                summary: format!(
                    "Rebase onto '{source_label}' paused with {} conflict(s). Resolve them and continue or abort.",
                    conflicts.len()
                ),
                updated_oid: None,
                conflicts,
            });
        }
        match rebase.commit(None, &sig, None) {
            Ok(_) => {}
            Err(err) if err.code() == git2::ErrorCode::Applied => {}
            Err(err) => return Err(err).context("Failed to commit rebased patch"),
        }
    }

    rebase
        .finish(Some(&sig))
        .context("Failed to finalize rebase")?;

    let head_oid = repo.head().ok().and_then(|h| h.target()).map(|o| o.to_string());
    Ok(GitPullOutcome {
        succeeded: true,
        summary: format!("Rebased '{current_branch}' onto '{source_label}'"),
        updated_oid: head_oid,
        conflicts: Vec::new(),
    })
}
