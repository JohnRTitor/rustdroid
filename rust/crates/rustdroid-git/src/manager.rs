use std::{path::Path, time::Duration};

use {
    anyhow::{Context, Result},
    git2::{DiffFormat, DiffOptions, Repository, RepositoryState, Status, StatusOptions, build::RepoBuilder},
};

use crate::{
    commits,
    models::{
        GitBranch, GitChangeKind, GitCommitDetail, GitCommitInfo, GitCommitOptions,
        GitConflictStrategy, GitDiscardScope, GitFileEntry, GitHistoryQuery, GitHunkAction,
        GitPullMode, GitPullOutcome, GitPushOptions, GitRemote, GitRepoState, GitResetMode,
        GitStashEntry, GitStatus, GitTag,
    },
    refs, remotes,
    security::{credential_callbacks, fetch_options},
    staging, stash,
};

/// The maximum time a network operation with a remote may take.
pub const NETWORK_TIMEOUT: Duration = Duration::from_mins(1);

pub struct GitManager;

impl GitManager {
    /// Initialize a new Git repository at the target path.
    ///
    /// # Errors
    ///
    /// Returns an error when the repository cannot be initialised.
    pub fn init(path: &Path) -> Result<()> {
        crate::configure_platform();
        Repository::init(path)
            .with_context(|| format!("Failed to init git repository at {}", path.display()))?;
        Ok(())
    }

    /// Clone a remote repository to the local path, with optional branch and PAT credentials.
    ///
    /// The personal access token is only sent to `https://github.com`.
    ///
    /// # Errors
    ///
    /// Returns an error when the repository cannot be cloned or the credentials are rejected.
    pub fn clone_repo(
        url: &str,
        target_path: &Path,
        branch: Option<&str>,
        username: Option<&str>,
        pat: Option<&str>,
    ) -> Result<()> {
        crate::configure_platform();
        let mut builder = RepoBuilder::new();

        if let Some(br) = branch {
            builder.branch(br)?;
        }

        if pat.is_some() {
            builder.fetch_options(fetch_options(credential_callbacks(username, pat)));
        }

        builder
            .clone(url, target_path)
            .with_context(|| format!("Failed to clone repository from {url}"))?;

        Ok(())
    }

    /// Query full repository status including branch, upstream, real ahead/behind,
    /// repo state, stash count, and typed staged/unstaged/untracked/conflicted entries.
    ///
    /// # Errors
    ///
    /// Returns an error when the repository cannot be opened or read.
    pub fn get_status(path: &Path) -> Result<GitStatus> {
        crate::configure_platform();
        let repo = staging::open_repo(path)?;

        let (branch, is_detached, is_unborn, head_oid, upstream, ahead, behind) =
            read_head_summary(&repo);
        let repo_state = map_repo_state(repo.state());

        let mut status_opts = StatusOptions::new();
        status_opts
            .include_untracked(true)
            .recurse_untracked_dirs(false)
            .renames_head_to_index(true)
            .renames_index_to_workdir(true);

        let statuses = repo.statuses(Some(&mut status_opts))?;

        let mut staged = Vec::new();
        let mut unstaged = Vec::new();
        let mut untracked = Vec::new();
        let mut conflicted = Vec::new();

        for entry in &statuses {
            let s = entry.status();
            let raw_path = entry.path().unwrap_or("unknown").to_string();

            if s.intersects(Status::CONFLICTED) {
                conflicted.push(GitFileEntry {
                    path: raw_path,
                    old_path: None,
                    kind: GitChangeKind::Conflicted,
                    is_dir: false,
                });
                continue;
            }

            if let Some(kind) = index_change_kind(s) {
                let (path_str, old_path) = if let Some(delta) = entry.head_to_index() {
                    let np = delta
                        .new_file()
                        .path()
                        .map_or_else(|| raw_path.clone(), |p| p.to_string_lossy().into_owned());
                    let op = if matches!(kind, GitChangeKind::Renamed | GitChangeKind::Copied) {
                        delta
                            .old_file()
                            .path()
                            .map(|p| p.to_string_lossy().into_owned())
                            .filter(|p| p != &np)
                    } else {
                        None
                    };
                    (np, op)
                } else {
                    (raw_path.clone(), None)
                };
                staged.push(GitFileEntry {
                    path: path_str,
                    old_path,
                    kind,
                    is_dir: false,
                });
            }

            if let Some(kind) = workdir_change_kind(s) {
                let (path_str, old_path) = if let Some(delta) = entry.index_to_workdir() {
                    let np = delta
                        .new_file()
                        .path()
                        .map_or_else(|| raw_path.clone(), |p| p.to_string_lossy().into_owned());
                    let op = if matches!(kind, GitChangeKind::Renamed | GitChangeKind::Copied) {
                        delta
                            .old_file()
                            .path()
                            .map(|p| p.to_string_lossy().into_owned())
                            .filter(|p| p != &np)
                    } else {
                        None
                    };
                    (np, op)
                } else {
                    (raw_path.clone(), None)
                };
                unstaged.push(GitFileEntry {
                    path: path_str,
                    old_path,
                    kind,
                    is_dir: false,
                });
            }

            if s.intersects(Status::WT_NEW) {
                let is_dir = raw_path.ends_with('/')
                    || repo
                        .workdir()
                        .is_some_and(|wd| wd.join(&raw_path).is_dir());
                untracked.push(GitFileEntry {
                    path: raw_path,
                    old_path: None,
                    kind: GitChangeKind::Untracked,
                    is_dir,
                });
            }
        }

        let stash_count = stash::count_stashes(path);
        let is_clean = staged.is_empty()
            && unstaged.is_empty()
            && untracked.is_empty()
            && conflicted.is_empty();

        Ok(GitStatus {
            branch,
            is_detached,
            is_unborn,
            head_oid,
            upstream,
            repo_state,
            is_clean,
            staged,
            unstaged,
            untracked,
            conflicted,
            ahead,
            behind,
            stash_count,
        })
    }

    /// Generate unified diff patch of working directory against HEAD or index.
    ///
    /// # Errors
    ///
    /// Returns an error when the repository cannot be opened or the diff cannot be produced.
    pub fn diff(path: &Path, file_path: Option<&str>) -> Result<String> {
        crate::configure_platform();
        let repo = staging::open_repo(path)?;
        let mut diff_opts = DiffOptions::new();

        if let Some(fp) = file_path {
            diff_opts.pathspec(fp)?.disable_pathspec_match(true);
        }

        let diff = match repo.head().and_then(|h| h.peel_to_tree()) {
            Ok(head_tree) => {
                repo.diff_tree_to_workdir_with_index(Some(&head_tree), Some(&mut diff_opts))?
            }
            Err(_) => repo.diff_index_to_workdir(None, Some(&mut diff_opts))?,
        };

        let mut diff_text = String::new();
        diff.print(DiffFormat::Patch, |_delta, _hunk, line| {
            if let Ok(content) = std::str::from_utf8(line.content()) {
                diff_text.push(line.origin());
                diff_text.push_str(content);
            }
            true
        })?;

        Ok(diff_text)
    }

    // --- Staging & workdir delegation ---

    /// Stages the specified relative paths (files, deletions, or untracked directories).
    /// # Errors
    /// Returns an error when staging fails.
    pub fn stage_paths(repo_path: &Path, paths: &[String]) -> Result<u32> {
        staging::stage_paths(repo_path, paths)
    }

    /// Stages all changes (modified, deleted, untracked).
    /// # Errors
    /// Returns an error when staging fails.
    pub fn stage_all(repo_path: &Path) -> Result<u32> {
        staging::stage_all(repo_path)
    }

    /// Unstages the specified relative paths.
    /// # Errors
    /// Returns an error when unstaging fails.
    pub fn unstage_paths(repo_path: &Path, paths: &[String]) -> Result<u32> {
        staging::unstage_paths(repo_path, paths)
    }

    /// Unstages all staged entries.
    /// # Errors
    /// Returns an error when unstaging fails.
    pub fn unstage_all(repo_path: &Path) -> Result<u32> {
        staging::unstage_all(repo_path)
    }

    /// Discards working tree (and optionally staged) changes for `paths`.
    /// # Errors
    /// Returns an error when discarding fails.
    pub fn discard_paths(repo_path: &Path, paths: &[String], scope: GitDiscardScope) -> Result<u32> {
        staging::discard_paths(repo_path, paths, scope)
    }

    /// Applies a single hunk action (`Stage`, `Unstage`, or `Discard`).
    /// # Errors
    /// Returns an error when patching fails.
    pub fn apply_hunk(
        repo_path: &Path,
        file_path: &str,
        hunk_index: usize,
        action: GitHunkAction,
    ) -> Result<()> {
        staging::apply_hunk(repo_path, file_path, hunk_index, action)
    }

    /// Resolves a conflicted path.
    /// # Errors
    /// Returns an error when resolution fails.
    pub fn resolve_conflict(
        repo_path: &Path,
        file_path: &str,
        strategy: GitConflictStrategy,
    ) -> Result<()> {
        staging::resolve_conflict(repo_path, file_path, strategy)
    }

    /// Adds a pattern to `.gitignore`.
    /// # Errors
    /// Returns an error when `.gitignore` cannot be updated.
    pub fn add_to_gitignore(repo_path: &Path, pattern: &str) -> Result<()> {
        staging::add_to_gitignore(repo_path, pattern)
    }

    // --- Commit & history delegation ---

    /// Creates or amends a commit.
    /// # Errors
    /// Returns an error when committing fails.
    pub fn commit(repo_path: &Path, opts: &GitCommitOptions) -> Result<String> {
        commits::commit(repo_path, opts)
    }

    /// Walks commit history with optional search, branch scope, and pagination.
    /// # Errors
    /// Returns an error when walking history fails.
    pub fn get_history(repo_path: &Path, query: &GitHistoryQuery) -> Result<Vec<GitCommitInfo>> {
        commits::get_history(repo_path, query)
    }

    /// Loads detailed metadata and per-file stats for a single commit.
    /// # Errors
    /// Returns an error when loading the commit fails.
    pub fn get_commit_detail(repo_path: &Path, oid_str: &str) -> Result<GitCommitDetail> {
        commits::get_commit_detail(repo_path, oid_str)
    }

    /// Resets HEAD to `target_ref`.
    /// # Errors
    /// Returns an error when resetting fails.
    pub fn reset(repo_path: &Path, target_ref: &str, mode: GitResetMode) -> Result<()> {
        commits::reset(repo_path, target_ref, mode)
    }

    /// Reverts a commit.
    /// # Errors
    /// Returns an error when reverting fails.
    pub fn revert_commit(repo_path: &Path, oid_str: &str) -> Result<GitPullOutcome> {
        commits::revert_commit(repo_path, oid_str)
    }

    /// Cherry-picks a commit onto HEAD.
    /// # Errors
    /// Returns an error when cherry-picking fails.
    pub fn cherry_pick_commit(repo_path: &Path, oid_str: &str) -> Result<GitPullOutcome> {
        commits::cherry_pick_commit(repo_path, oid_str)
    }

    /// Continues an in-progress merge, rebase, cherry-pick, or revert.
    /// # Errors
    /// Returns an error when continuing fails.
    pub fn continue_operation(repo_path: &Path) -> Result<String> {
        commits::continue_operation(repo_path)
    }

    /// Aborts an in-progress merge, rebase, cherry-pick, or revert.
    /// # Errors
    /// Returns an error when aborting fails.
    pub fn abort_operation(repo_path: &Path) -> Result<String> {
        commits::abort_operation(repo_path)
    }

    // --- Branches & tags delegation ---

    /// Lists local and remote branches.
    /// # Errors
    /// Returns an error when listing branches fails.
    pub fn list_branches(repo_path: &Path) -> Result<Vec<GitBranch>> {
        refs::list_branches(repo_path)
    }

    /// Creates a branch at `target_ref` (or HEAD).
    /// # Errors
    /// Returns an error when branch creation fails.
    pub fn create_branch(
        repo_path: &Path,
        name: &str,
        target_ref: Option<&str>,
        checkout: bool,
    ) -> Result<String> {
        refs::create_branch(repo_path, name, target_ref, checkout)
    }

    /// Checks out a local, remote (tracking), or newly created branch.
    /// # Errors
    /// Returns an error when checkout fails.
    pub fn checkout_branch(repo_path: &Path, branch: &str, create: bool) -> Result<String> {
        refs::checkout_branch(repo_path, branch, create)
    }

    /// Checks out a commit/ref in detached HEAD state.
    /// # Errors
    /// Returns an error when detached checkout fails.
    pub fn checkout_detached(repo_path: &Path, target_ref: &str) -> Result<String> {
        refs::checkout_detached(repo_path, target_ref)
    }

    /// Renames a local branch.
    /// # Errors
    /// Returns an error when renaming fails.
    pub fn rename_branch(repo_path: &Path, old_name: &str, new_name: &str) -> Result<String> {
        refs::rename_branch(repo_path, old_name, new_name)
    }

    /// Deletes a local branch.
    /// # Errors
    /// Returns an error when deleting fails.
    pub fn delete_branch(repo_path: &Path, name: &str, force: bool) -> Result<()> {
        refs::delete_branch(repo_path, name, force)
    }

    /// Sets or clears a branch's upstream tracking ref.
    /// # Errors
    /// Returns an error when setting upstream fails.
    pub fn set_branch_upstream(
        repo_path: &Path,
        branch_name: &str,
        upstream: Option<&str>,
    ) -> Result<()> {
        refs::set_branch_upstream(repo_path, branch_name, upstream)
    }

    /// Merges `source_branch` into the current branch.
    /// # Errors
    /// Returns an error when merging fails.
    pub fn merge_branch(repo_path: &Path, source_branch: &str) -> Result<GitPullOutcome> {
        refs::merge_branch(repo_path, source_branch)
    }

    /// Lists all tags.
    /// # Errors
    /// Returns an error when listing tags fails.
    pub fn list_tags(repo_path: &Path) -> Result<Vec<GitTag>> {
        refs::list_tags(repo_path)
    }

    /// Creates a lightweight or annotated tag.
    /// # Errors
    /// Returns an error when tag creation fails.
    pub fn create_tag(
        repo_path: &Path,
        name: &str,
        target_ref: Option<&str>,
        message: Option<&str>,
        author_name: Option<&str>,
        author_email: Option<&str>,
    ) -> Result<String> {
        refs::create_tag(repo_path, name, target_ref, message, author_name, author_email)
    }

    /// Deletes a local tag.
    /// # Errors
    /// Returns an error when tag deletion fails.
    pub fn delete_tag(repo_path: &Path, name: &str) -> Result<()> {
        refs::delete_tag(repo_path, name)
    }

    // --- Remotes & sync delegation ---

    /// Lists configured remotes.
    /// # Errors
    /// Returns an error when listing remotes fails.
    pub fn list_remotes(repo_path: &Path) -> Result<Vec<GitRemote>> {
        remotes::list_remotes(repo_path)
    }

    /// Adds a remote.
    /// # Errors
    /// Returns an error when adding the remote fails.
    pub fn add_remote(repo_path: &Path, name: &str, url: &str) -> Result<()> {
        remotes::add_remote(repo_path, name, url)
    }

    /// Updates a remote's URLs.
    /// # Errors
    /// Returns an error when updating the remote fails.
    pub fn update_remote(
        repo_path: &Path,
        name: &str,
        fetch_url: &str,
        push_url: Option<&str>,
    ) -> Result<()> {
        remotes::update_remote(repo_path, name, fetch_url, push_url)
    }

    /// Deletes a remote.
    /// # Errors
    /// Returns an error when deleting the remote fails.
    pub fn delete_remote(repo_path: &Path, name: &str) -> Result<()> {
        remotes::delete_remote(repo_path, name)
    }

    /// Fetches from one or all remotes.
    /// # Errors
    /// Returns an error when fetching fails.
    pub fn fetch(
        repo_path: &Path,
        remote: Option<&str>,
        prune: bool,
        username: Option<&str>,
        pat: Option<&str>,
    ) -> Result<String> {
        remotes::fetch(repo_path, remote, prune, username, pat)
    }

    /// Pushes branch and optionally tags to a remote.
    /// # Errors
    /// Returns an error when pushing fails.
    pub fn push(repo_path: &Path, opts: &GitPushOptions) -> Result<String> {
        remotes::push(repo_path, opts)
    }

    /// Pushes a single tag to a remote.
    /// # Errors
    /// Returns an error when pushing the tag fails.
    pub fn push_tag(
        repo_path: &Path,
        remote: Option<&str>,
        tag_name: &str,
        username: Option<&str>,
        pat: Option<&str>,
    ) -> Result<String> {
        remotes::push_tag(repo_path, remote, tag_name, username, pat)
    }

    /// Pulls using the specified [`GitPullMode`].
    /// # Errors
    /// Returns an error when pulling fails.
    pub fn pull(
        repo_path: &Path,
        remote: Option<&str>,
        branch: Option<&str>,
        mode: GitPullMode,
        username: Option<&str>,
        pat: Option<&str>,
    ) -> Result<GitPullOutcome> {
        remotes::pull(repo_path, remote, branch, mode, username, pat)
    }

    // --- Stashes delegation ---

    /// Lists stashes.
    /// # Errors
    /// Returns an error when listing stashes fails.
    pub fn list_stashes(repo_path: &Path) -> Result<Vec<GitStashEntry>> {
        stash::list_stashes(repo_path)
    }

    /// Saves a new stash.
    /// # Errors
    /// Returns an error when saving fails.
    pub fn save_stash(
        repo_path: &Path,
        message: Option<&str>,
        include_untracked: bool,
        keep_index: bool,
        author_name: Option<&str>,
        author_email: Option<&str>,
    ) -> Result<String> {
        stash::save_stash(
            repo_path,
            message,
            include_untracked,
            keep_index,
            author_name,
            author_email,
        )
    }

    /// Applies a stash without dropping it.
    /// # Errors
    /// Returns an error when applying fails.
    pub fn apply_stash(repo_path: &Path, index: usize) -> Result<()> {
        stash::apply_stash(repo_path, index)
    }

    /// Applies and drops a stash.
    /// # Errors
    /// Returns an error when popping fails.
    pub fn pop_stash(repo_path: &Path, index: usize) -> Result<()> {
        stash::pop_stash(repo_path, index)
    }

    /// Drops a stash.
    /// # Errors
    /// Returns an error when dropping fails.
    pub fn drop_stash(repo_path: &Path, index: usize) -> Result<()> {
        stash::drop_stash(repo_path, index)
    }
}

fn read_head_summary(
    repo: &Repository,
) -> (String, bool, bool, Option<String>, Option<String>, usize, usize) {
    let head = match repo.head() {
        Ok(h) => h,
        Err(err)
            if err.code() == git2::ErrorCode::UnbornBranch
                || err.code() == git2::ErrorCode::NotFound =>
        {
            return (
                "main (unborn)".to_string(),
                false,
                true,
                None,
                None,
                0,
                0,
            );
        }
        Err(_) => {
            return (
                "HEAD".to_string(),
                false,
                true,
                None,
                None,
                0,
                0,
            );
        }
    };

    let is_detached = repo.head_detached().unwrap_or(false);
    let head_oid_raw = head.target();
    let head_oid = head_oid_raw.map(|o| o.to_string());

    let branch = if is_detached {
        head_oid
            .as_deref()
            .map_or_else(|| "HEAD (detached)".to_string(), |h| {
                format!("detached@{}", commits::short_id_str(h))
            })
    } else {
        head.shorthand()
            .ok()
            .unwrap_or("HEAD")
            .to_string()
    };

    let (upstream, ahead, behind) = if is_detached {
        (None, 0, 0)
    } else if let Ok(local) = repo.find_branch(&branch, git2::BranchType::Local)
        && let Ok(up) = local.upstream()
    {
        let up_name = up.name().ok().map(refs::short_reference_name);
        let (a, b) = match (head_oid_raw, up.get().target()) {
            (Some(lo), Some(ro)) => repo.graph_ahead_behind(lo, ro).unwrap_or((0, 0)),
            _ => (0, 0),
        };
        (up_name, a, b)
    } else {
        (None, 0, 0)
    };

    (branch, is_detached, false, head_oid, upstream, ahead, behind)
}

fn index_change_kind(s: Status) -> Option<GitChangeKind> {
    if s.intersects(Status::INDEX_NEW) {
        Some(GitChangeKind::Added)
    } else if s.intersects(Status::INDEX_MODIFIED) {
        Some(GitChangeKind::Modified)
    } else if s.intersects(Status::INDEX_DELETED) {
        Some(GitChangeKind::Deleted)
    } else if s.intersects(Status::INDEX_RENAMED) {
        Some(GitChangeKind::Renamed)
    } else if s.intersects(Status::INDEX_TYPECHANGE) {
        Some(GitChangeKind::Typechange)
    } else {
        None
    }
}

fn workdir_change_kind(s: Status) -> Option<GitChangeKind> {
    if s.intersects(Status::WT_MODIFIED) {
        Some(GitChangeKind::Modified)
    } else if s.intersects(Status::WT_DELETED) {
        Some(GitChangeKind::Deleted)
    } else if s.intersects(Status::WT_RENAMED) {
        Some(GitChangeKind::Renamed)
    } else if s.intersects(Status::WT_TYPECHANGE) {
        Some(GitChangeKind::Typechange)
    } else {
        None
    }
}

fn map_repo_state(state: RepositoryState) -> GitRepoState {
    match state {
        RepositoryState::Clean => GitRepoState::Clean,
        RepositoryState::Merge => GitRepoState::Merge,
        RepositoryState::Revert | RepositoryState::RevertSequence => GitRepoState::Revert,
        RepositoryState::CherryPick | RepositoryState::CherryPickSequence => {
            GitRepoState::CherryPick
        }
        RepositoryState::Bisect => GitRepoState::Bisect,
        RepositoryState::Rebase => GitRepoState::Rebase,
        RepositoryState::RebaseInteractive => GitRepoState::RebaseInteractive,
        RepositoryState::RebaseMerge => GitRepoState::RebaseMerge,
        RepositoryState::ApplyMailbox | RepositoryState::ApplyMailboxOrRebase => {
            GitRepoState::ApplyMailbox
        }
    }
}
