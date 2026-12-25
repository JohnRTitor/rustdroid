use std::path::Path;

pub use rustdroid_git::{
    GitBranch, GitChangeKind, GitCommitDetail, GitCommitFileStat, GitCommitInfo, GitCommitOptions,
    GitConflictStrategy, GitDiff, GitDiffFile, GitDiffHunk, GitDiffLine, GitDiffLineKind,
    GitDiscardScope, GitFileEntry, GitHistoryQuery, GitHunkAction, GitPullMode, GitPullOutcome,
    GitPushOptions, GitRemote, GitRepoState, GitResetMode, GitStashEntry, GitStatus, GitTag,
    HunkRange, InlineSpan,
};

use rustdroid_git::GitManager;

/// FRB mirror declarations for all `rustdroid-git` types.
#[flutter_rust_bridge::frb(mirror(GitChangeKind))]
pub enum _GitChangeKind {
    Added,
    Modified,
    Deleted,
    Renamed,
    Copied,
    Typechange,
    Untracked,
    Conflicted,
}

#[flutter_rust_bridge::frb(mirror(GitFileEntry))]
pub struct _GitFileEntry {
    pub path: String,
    pub old_path: Option<String>,
    pub kind: GitChangeKind,
    pub is_dir: bool,
}

#[flutter_rust_bridge::frb(mirror(GitRepoState))]
pub enum _GitRepoState {
    Clean,
    Merge,
    Revert,
    CherryPick,
    Bisect,
    Rebase,
    RebaseInteractive,
    RebaseMerge,
    ApplyMailbox,
    Other,
}

#[flutter_rust_bridge::frb(mirror(GitStatus))]
pub struct _GitStatus {
    pub branch: String,
    pub is_detached: bool,
    pub is_unborn: bool,
    pub head_oid: Option<String>,
    pub upstream: Option<String>,
    pub repo_state: GitRepoState,
    pub is_clean: bool,
    pub staged: Vec<GitFileEntry>,
    pub unstaged: Vec<GitFileEntry>,
    pub untracked: Vec<GitFileEntry>,
    pub conflicted: Vec<GitFileEntry>,
    pub ahead: usize,
    pub behind: usize,
    pub stash_count: usize,
}

#[flutter_rust_bridge::frb(mirror(GitBranch))]
pub struct _GitBranch {
    pub name: String,
    pub is_current: bool,
    pub is_remote: bool,
    pub remote_name: Option<String>,
    pub upstream: Option<String>,
    pub ahead: usize,
    pub behind: usize,
    pub target_short_id: Option<String>,
    pub last_commit_summary: Option<String>,
    pub last_commit_time_secs: Option<i64>,
}

#[flutter_rust_bridge::frb(mirror(GitTag))]
pub struct _GitTag {
    pub name: String,
    pub target_id: String,
    pub target_full_hash: String,
    pub is_annotated: bool,
    pub tagger: Option<String>,
    pub message: Option<String>,
    pub timestamp_secs: Option<i64>,
}

#[flutter_rust_bridge::frb(mirror(GitRemote))]
pub struct _GitRemote {
    pub name: String,
    pub fetch_url: String,
    pub push_url: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(GitStashEntry))]
pub struct _GitStashEntry {
    pub index: usize,
    pub message: String,
    pub oid: String,
    pub timestamp_secs: Option<i64>,
}

#[flutter_rust_bridge::frb(mirror(GitCommitInfo))]
pub struct _GitCommitInfo {
    pub id: String,
    pub full_hash: String,
    pub author: String,
    pub email: String,
    pub message: String,
    pub body: String,
    pub timestamp_secs: i64,
    pub parents: Vec<String>,
    pub refs: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(GitCommitFileStat))]
pub struct _GitCommitFileStat {
    pub path: String,
    pub old_path: Option<String>,
    pub kind: GitChangeKind,
    pub added: u32,
    pub removed: u32,
    pub is_binary: bool,
}

#[flutter_rust_bridge::frb(mirror(GitCommitDetail))]
pub struct _GitCommitDetail {
    pub info: GitCommitInfo,
    pub files_changed: u32,
    pub insertions: u32,
    pub deletions: u32,
    pub files: Vec<GitCommitFileStat>,
}

#[flutter_rust_bridge::frb(mirror(GitCommitOptions))]
pub struct _GitCommitOptions {
    pub message: String,
    pub stage_all: bool,
    pub amend: bool,
    pub author_name: Option<String>,
    pub author_email: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(GitPullMode))]
pub enum _GitPullMode {
    FastForwardOnly,
    Merge,
    Rebase,
}

#[flutter_rust_bridge::frb(mirror(GitPullOutcome))]
pub struct _GitPullOutcome {
    pub succeeded: bool,
    pub summary: String,
    pub updated_oid: Option<String>,
    pub conflicts: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(GitPushOptions))]
pub struct _GitPushOptions {
    pub remote: Option<String>,
    pub branch: Option<String>,
    pub set_upstream: bool,
    pub force_with_lease: bool,
    pub push_tags: bool,
    pub username: Option<String>,
    pub pat: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(GitResetMode))]
pub enum _GitResetMode {
    Soft,
    Mixed,
    Hard,
}

#[flutter_rust_bridge::frb(mirror(GitDiscardScope))]
pub enum _GitDiscardScope {
    Unstaged,
    All,
}

#[flutter_rust_bridge::frb(mirror(GitHunkAction))]
pub enum _GitHunkAction {
    Stage,
    Unstage,
    Discard,
}

#[flutter_rust_bridge::frb(mirror(GitConflictStrategy))]
pub enum _GitConflictStrategy {
    Ours,
    Theirs,
    MarkResolved,
}

#[flutter_rust_bridge::frb(mirror(GitHistoryQuery))]
pub struct _GitHistoryQuery {
    pub limit: usize,
    pub skip: usize,
    pub all_refs: bool,
    pub ref_name: Option<String>,
    pub search: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(GitDiffLineKind))]
pub enum _GitDiffLineKind {
    Context,
    Added,
    Removed,
}

#[flutter_rust_bridge::frb(mirror(InlineSpan))]
pub struct _InlineSpan {
    pub start: u32,
    pub end: u32,
}

#[flutter_rust_bridge::frb(mirror(GitDiffLine))]
pub struct _GitDiffLine {
    pub kind: GitDiffLineKind,
    pub old_lineno: Option<u32>,
    pub new_lineno: Option<u32>,
    pub content: String,
    pub inline_spans: Vec<InlineSpan>,
}

#[flutter_rust_bridge::frb(mirror(HunkRange))]
pub struct _HunkRange {
    pub start: u32,
    pub lines: u32,
}

#[flutter_rust_bridge::frb(mirror(GitDiffHunk))]
pub struct _GitDiffHunk {
    pub header: String,
    pub old: HunkRange,
    pub new: HunkRange,
    pub lines: Vec<GitDiffLine>,
}

#[flutter_rust_bridge::frb(mirror(GitDiffFile))]
pub struct _GitDiffFile {
    pub path: String,
    pub old_path: Option<String>,
    pub status: GitChangeKind,
    pub added: u32,
    pub removed: u32,
    pub is_binary: bool,
    pub hunks: Vec<GitDiffHunk>,
}

#[flutter_rust_bridge::frb(mirror(GitDiff))]
pub struct _GitDiff {
    pub files: Vec<GitDiffFile>,
    pub added: u32,
    pub removed: u32,
}

async fn run_git_blocking<T: Send + 'static>(
    work: impl FnOnce() -> anyhow::Result<T> + Send + 'static,
) -> Result<T, String> {
    match tokio::task::spawn_blocking(work).await {
        Ok(result) => result.map_err(|e| format!("{e:#}")),
        Err(error) => Err(format!("The Git task failed: {error}")),
    }
}

async fn run_git_network<T: Send + 'static>(
    operation: &'static str,
    work: impl FnOnce() -> anyhow::Result<T> + Send + 'static,
) -> Result<T, String> {
    run_git_network_with_timeout(operation, rustdroid_git::NETWORK_TIMEOUT, work).await
}

async fn run_git_network_with_timeout<T: Send + 'static>(
    operation: &'static str,
    timeout: std::time::Duration,
    work: impl FnOnce() -> anyhow::Result<T> + Send + 'static,
) -> Result<T, String> {
    match tokio::time::timeout(timeout, tokio::task::spawn_blocking(work)).await {
        Ok(join_result) => join_result
            .map_err(|error| format!("The '{operation}' task failed: {error}"))?
            .map_err(|error| format!("{error:#}")),
        Err(_) => Err(format!(
            "The '{operation}' operation timed out after {} seconds: the remote did not answer",
            timeout.as_secs()
        )),
    }
}

// --- Repository lifecycle & status ---

pub async fn git_init(path: String) -> Result<(), String> {
    run_git_blocking(move || GitManager::init(Path::new(&path))).await
}

pub async fn git_clone(
    url: String,
    target_path: String,
    branch: Option<String>,
    username: Option<String>,
    pat: Option<String>,
) -> Result<(), String> {
    run_git_network("clone", move || {
        GitManager::clone_repo(
            &url,
            Path::new(&target_path),
            branch.as_deref(),
            username.as_deref(),
            pat.as_deref(),
        )
    })
    .await
}

pub async fn git_status(repo_path: String) -> Result<GitStatus, String> {
    run_git_blocking(move || GitManager::get_status(Path::new(&repo_path))).await
}

// --- Staging, unstaging, discarding, hunk patching, conflicts, ignore ---

pub async fn git_stage_paths(repo_path: String, paths: Vec<String>) -> Result<u32, String> {
    run_git_blocking(move || GitManager::stage_paths(Path::new(&repo_path), &paths)).await
}

pub async fn git_stage_all(repo_path: String) -> Result<u32, String> {
    run_git_blocking(move || GitManager::stage_all(Path::new(&repo_path))).await
}

pub async fn git_unstage_paths(repo_path: String, paths: Vec<String>) -> Result<u32, String> {
    run_git_blocking(move || GitManager::unstage_paths(Path::new(&repo_path), &paths)).await
}

pub async fn git_unstage_all(repo_path: String) -> Result<u32, String> {
    run_git_blocking(move || GitManager::unstage_all(Path::new(&repo_path))).await
}

pub async fn git_discard_paths(
    repo_path: String,
    paths: Vec<String>,
    scope: GitDiscardScope,
) -> Result<u32, String> {
    run_git_blocking(move || GitManager::discard_paths(Path::new(&repo_path), &paths, scope)).await
}

pub async fn git_apply_hunk(
    repo_path: String,
    file_path: String,
    hunk_index: u32,
    action: GitHunkAction,
) -> Result<(), String> {
    run_git_blocking(move || {
        GitManager::apply_hunk(Path::new(&repo_path), &file_path, hunk_index as usize, action)
    })
    .await
}

pub async fn git_resolve_conflict(
    repo_path: String,
    file_path: String,
    strategy: GitConflictStrategy,
) -> Result<(), String> {
    run_git_blocking(move || {
        GitManager::resolve_conflict(Path::new(&repo_path), &file_path, strategy)
    })
    .await
}

pub async fn git_add_to_gitignore(repo_path: String, pattern: String) -> Result<(), String> {
    run_git_blocking(move || GitManager::add_to_gitignore(Path::new(&repo_path), &pattern)).await
}

// --- Commits, history, diffs, undo/state ops ---

pub async fn git_commit(repo_path: String, opts: GitCommitOptions) -> Result<String, String> {
    run_git_blocking(move || GitManager::commit(Path::new(&repo_path), &opts)).await
}

pub async fn git_history(
    repo_path: String,
    query: GitHistoryQuery,
) -> Result<Vec<GitCommitInfo>, String> {
    run_git_blocking(move || GitManager::get_history(Path::new(&repo_path), &query)).await
}

pub async fn git_commit_detail(
    repo_path: String,
    oid: String,
) -> Result<GitCommitDetail, String> {
    run_git_blocking(move || GitManager::get_commit_detail(Path::new(&repo_path), &oid)).await
}

pub async fn git_diff(repo_path: String, file_path: Option<String>) -> Result<String, String> {
    run_git_blocking(move || GitManager::diff(Path::new(&repo_path), file_path.as_deref())).await
}

pub async fn git_worktree_diff(
    repo_path: String,
    staged: bool,
    file_path: Option<String>,
    context: u32,
    ignore_whitespace: bool,
) -> Result<GitDiff, String> {
    run_git_blocking(move || {
        rustdroid_git::diff::diff_worktree(
            Path::new(&repo_path),
            staged,
            file_path.as_deref(),
            context as usize,
            ignore_whitespace,
        )
    })
    .await
}

pub async fn git_commit_diff(
    repo_path: String,
    oid: String,
    file_path: Option<String>,
    context: u32,
    ignore_whitespace: bool,
) -> Result<GitDiff, String> {
    run_git_blocking(move || {
        rustdroid_git::diff::diff_commit(
            Path::new(&repo_path),
            &oid,
            file_path.as_deref(),
            context as usize,
            ignore_whitespace,
        )
    })
    .await
}

pub async fn git_stash_diff(
    repo_path: String,
    index: usize,
    context: u32,
) -> Result<GitDiff, String> {
    run_git_blocking(move || {
        rustdroid_git::stash::diff_stash(Path::new(&repo_path), index, context as usize)
    })
    .await
}

#[must_use]
pub fn text_diff(old_text: String, new_text: String, path: String, context: u32) -> GitDiffFile {
    rustdroid_git::diff::diff_texts(&old_text, &new_text, &path, context as usize)
}

pub async fn git_reset(
    repo_path: String,
    target_ref: String,
    mode: GitResetMode,
) -> Result<(), String> {
    run_git_blocking(move || GitManager::reset(Path::new(&repo_path), &target_ref, mode)).await
}

pub async fn git_revert_commit(
    repo_path: String,
    oid: String,
) -> Result<GitPullOutcome, String> {
    run_git_blocking(move || GitManager::revert_commit(Path::new(&repo_path), &oid)).await
}

pub async fn git_cherry_pick_commit(
    repo_path: String,
    oid: String,
) -> Result<GitPullOutcome, String> {
    run_git_blocking(move || GitManager::cherry_pick_commit(Path::new(&repo_path), &oid)).await
}

pub async fn git_continue_operation(repo_path: String) -> Result<String, String> {
    run_git_blocking(move || GitManager::continue_operation(Path::new(&repo_path))).await
}

pub async fn git_abort_operation(repo_path: String) -> Result<String, String> {
    run_git_blocking(move || GitManager::abort_operation(Path::new(&repo_path))).await
}

// --- Branches & tags ---

pub async fn git_branches(repo_path: String) -> Result<Vec<GitBranch>, String> {
    run_git_blocking(move || GitManager::list_branches(Path::new(&repo_path))).await
}

pub async fn git_create_branch(
    repo_path: String,
    name: String,
    target_ref: Option<String>,
    checkout: bool,
) -> Result<String, String> {
    run_git_blocking(move || {
        GitManager::create_branch(Path::new(&repo_path), &name, target_ref.as_deref(), checkout)
    })
    .await
}

pub async fn git_checkout_branch(
    repo_path: String,
    branch: String,
    create: bool,
) -> Result<String, String> {
    run_git_blocking(move || GitManager::checkout_branch(Path::new(&repo_path), &branch, create))
        .await
}

pub async fn git_checkout_detached(
    repo_path: String,
    target_ref: String,
) -> Result<String, String> {
    run_git_blocking(move || GitManager::checkout_detached(Path::new(&repo_path), &target_ref))
        .await
}

pub async fn git_rename_branch(
    repo_path: String,
    old_name: String,
    new_name: String,
) -> Result<String, String> {
    run_git_blocking(move || GitManager::rename_branch(Path::new(&repo_path), &old_name, &new_name))
        .await
}

pub async fn git_delete_branch(
    repo_path: String,
    name: String,
    force: bool,
) -> Result<(), String> {
    run_git_blocking(move || GitManager::delete_branch(Path::new(&repo_path), &name, force)).await
}

pub async fn git_set_branch_upstream(
    repo_path: String,
    branch_name: String,
    upstream: Option<String>,
) -> Result<(), String> {
    run_git_blocking(move || {
        GitManager::set_branch_upstream(
            Path::new(&repo_path),
            &branch_name,
            upstream.as_deref(),
        )
    })
    .await
}

pub async fn git_merge_branch(
    repo_path: String,
    source_branch: String,
) -> Result<GitPullOutcome, String> {
    run_git_blocking(move || GitManager::merge_branch(Path::new(&repo_path), &source_branch)).await
}

pub async fn git_tags(repo_path: String) -> Result<Vec<GitTag>, String> {
    run_git_blocking(move || GitManager::list_tags(Path::new(&repo_path))).await
}

pub async fn git_create_tag(
    repo_path: String,
    name: String,
    target_ref: Option<String>,
    message: Option<String>,
    author_name: Option<String>,
    author_email: Option<String>,
) -> Result<String, String> {
    run_git_blocking(move || {
        GitManager::create_tag(
            Path::new(&repo_path),
            &name,
            target_ref.as_deref(),
            message.as_deref(),
            author_name.as_deref(),
            author_email.as_deref(),
        )
    })
    .await
}

pub async fn git_delete_tag(repo_path: String, name: String) -> Result<(), String> {
    run_git_blocking(move || GitManager::delete_tag(Path::new(&repo_path), &name)).await
}

// --- Remotes & sync ---

pub async fn git_remotes(repo_path: String) -> Result<Vec<GitRemote>, String> {
    run_git_blocking(move || GitManager::list_remotes(Path::new(&repo_path))).await
}

pub async fn git_add_remote(
    repo_path: String,
    name: String,
    url: String,
) -> Result<(), String> {
    run_git_blocking(move || GitManager::add_remote(Path::new(&repo_path), &name, &url)).await
}

pub async fn git_update_remote(
    repo_path: String,
    name: String,
    fetch_url: String,
    push_url: Option<String>,
) -> Result<(), String> {
    run_git_blocking(move || {
        GitManager::update_remote(
            Path::new(&repo_path),
            &name,
            &fetch_url,
            push_url.as_deref(),
        )
    })
    .await
}

pub async fn git_delete_remote(repo_path: String, name: String) -> Result<(), String> {
    run_git_blocking(move || GitManager::delete_remote(Path::new(&repo_path), &name)).await
}

pub async fn git_fetch(
    repo_path: String,
    remote: Option<String>,
    prune: bool,
    username: Option<String>,
    pat: Option<String>,
) -> Result<String, String> {
    run_git_network("fetch", move || {
        GitManager::fetch(
            Path::new(&repo_path),
            remote.as_deref(),
            prune,
            username.as_deref(),
            pat.as_deref(),
        )
    })
    .await
}

pub async fn git_push(repo_path: String, opts: GitPushOptions) -> Result<String, String> {
    run_git_network("push", move || GitManager::push(Path::new(&repo_path), &opts)).await
}

pub async fn git_push_tag(
    repo_path: String,
    remote: Option<String>,
    tag_name: String,
    username: Option<String>,
    pat: Option<String>,
) -> Result<String, String> {
    run_git_network("push tag", move || {
        GitManager::push_tag(
            Path::new(&repo_path),
            remote.as_deref(),
            &tag_name,
            username.as_deref(),
            pat.as_deref(),
        )
    })
    .await
}

pub async fn git_pull(
    repo_path: String,
    remote: Option<String>,
    branch: Option<String>,
    mode: GitPullMode,
    username: Option<String>,
    pat: Option<String>,
) -> Result<GitPullOutcome, String> {
    run_git_network("pull", move || {
        GitManager::pull(
            Path::new(&repo_path),
            remote.as_deref(),
            branch.as_deref(),
            mode,
            username.as_deref(),
            pat.as_deref(),
        )
    })
    .await
}

// --- Stashes ---

pub async fn git_stashes(repo_path: String) -> Result<Vec<GitStashEntry>, String> {
    run_git_blocking(move || GitManager::list_stashes(Path::new(&repo_path))).await
}

pub async fn git_save_stash(
    repo_path: String,
    message: Option<String>,
    include_untracked: bool,
    keep_index: bool,
    author_name: Option<String>,
    author_email: Option<String>,
) -> Result<String, String> {
    run_git_blocking(move || {
        GitManager::save_stash(
            Path::new(&repo_path),
            message.as_deref(),
            include_untracked,
            keep_index,
            author_name.as_deref(),
            author_email.as_deref(),
        )
    })
    .await
}

pub async fn git_apply_stash(repo_path: String, index: usize) -> Result<(), String> {
    run_git_blocking(move || GitManager::apply_stash(Path::new(&repo_path), index)).await
}

pub async fn git_pop_stash(repo_path: String, index: usize) -> Result<(), String> {
    run_git_blocking(move || GitManager::pop_stash(Path::new(&repo_path), index)).await
}

pub async fn git_drop_stash(repo_path: String, index: usize) -> Result<(), String> {
    run_git_blocking(move || GitManager::drop_stash(Path::new(&repo_path), index)).await
}

#[cfg(test)]
mod tests {
    use std::{thread, time::Duration};

    use super::*;

    #[tokio::test]
    async fn test_a_network_operation_that_does_not_finish_times_out() {
        let error = run_git_network_with_timeout("clone", Duration::from_millis(50), || {
            thread::sleep(Duration::from_millis(500));
            Ok(())
        })
        .await
        .expect_err("the operation has to time out");

        assert!(error.contains("timed out"), "{error}");
        assert!(error.contains("clone"), "{error}");
    }

    #[tokio::test]
    async fn test_a_failing_network_task_reports_its_own_error() {
        let error = run_git_network_with_timeout(
            "push",
            Duration::from_secs(5),
            || -> anyhow::Result<()> { anyhow::bail!("the remote refused the credentials") },
        )
        .await
        .expect_err("the task fails");

        assert!(
            error.contains("the remote refused the credentials"),
            "{error}"
        );
    }

    #[tokio::test]
    async fn test_cloning_a_missing_local_remote_reports_an_error() {
        let dir = tempfile::tempdir().expect("a temporary directory");
        let target = dir.path().join("target");

        let error = git_clone(
            format!("file://{}", dir.path().join("missing").to_string_lossy()),
            target.to_string_lossy().to_string(),
            None,
            None,
            None,
        )
        .await
        .expect_err("the remote does not exist");

        assert!(!error.is_empty(), "the failure is reported");
    }
}
