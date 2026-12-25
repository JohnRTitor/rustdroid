use serde::{Deserialize, Serialize};

/// The kind of change represented by a file entry or diff file.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitChangeKind {
    Added,
    Modified,
    Deleted,
    Renamed,
    Copied,
    Typechange,
    Untracked,
    Conflicted,
}

/// A single changed entry reported by `git status`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitFileEntry {
    pub path: String,
    pub old_path: Option<String>,
    pub kind: GitChangeKind,
    pub is_dir: bool,
}

/// The active multi-step operation state of the repository.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitRepoState {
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

/// Full repository status including staged, unstaged, untracked, and conflicted entries.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitStatus {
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

/// A local or remote branch of the repository.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitBranch {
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

/// A lightweight or annotated tag.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitTag {
    pub name: String,
    pub target_id: String,
    pub target_full_hash: String,
    pub is_annotated: bool,
    pub tagger: Option<String>,
    pub message: Option<String>,
    pub timestamp_secs: Option<i64>,
}

/// A configured Git remote.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitRemote {
    pub name: String,
    pub fetch_url: String,
    pub push_url: Option<String>,
}

/// A saved stash entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitStashEntry {
    pub index: usize,
    pub message: String,
    pub oid: String,
    pub timestamp_secs: Option<i64>,
}

/// Summary metadata for a commit in history.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitCommitInfo {
    pub id: String,
    pub full_hash: String,
    pub author: String,
    pub email: String,
    pub message: String,
    pub body: String,
    pub timestamp_secs: i64,
    /// The full hashes of the parent commits, empty for the root commit.
    pub parents: Vec<String>,
    /// The branch and tag names that point at the commit.
    pub refs: Vec<String>,
}

/// Per-file change statistics inside a commit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitCommitFileStat {
    pub path: String,
    pub old_path: Option<String>,
    pub kind: GitChangeKind,
    pub added: u32,
    pub removed: u32,
    pub is_binary: bool,
}

/// Full details and file stats for a single commit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitCommitDetail {
    pub info: GitCommitInfo,
    pub files_changed: u32,
    pub insertions: u32,
    pub deletions: u32,
    pub files: Vec<GitCommitFileStat>,
}

/// Options for creating or amending a commit.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitCommitOptions {
    pub message: String,
    pub stage_all: bool,
    pub amend: bool,
    pub author_name: Option<String>,
    pub author_email: Option<String>,
}

/// Strategy used when pulling a remote branch into the current branch.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitPullMode {
    FastForwardOnly,
    Merge,
    Rebase,
}

/// Outcome of a pull, merge, revert, or cherry-pick operation.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitPullOutcome {
    pub succeeded: bool,
    pub summary: String,
    pub updated_oid: Option<String>,
    pub conflicts: Vec<String>,
}

/// Options for pushing a branch or tags to a remote.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitPushOptions {
    pub remote: Option<String>,
    pub branch: Option<String>,
    pub set_upstream: bool,
    pub force_with_lease: bool,
    pub push_tags: bool,
    pub username: Option<String>,
    pub pat: Option<String>,
}

/// Reset mode for `git reset`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitResetMode {
    Soft,
    Mixed,
    Hard,
}

/// Scope for discarding file changes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitDiscardScope {
    Unstaged,
    All,
}

/// Action applied to a single diff hunk.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitHunkAction {
    Stage,
    Unstage,
    Discard,
}

/// Strategy for resolving a merge/rebase conflict entry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum GitConflictStrategy {
    Ours,
    Theirs,
    MarkResolved,
}

/// Filtering and pagination parameters for commit history.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct GitHistoryQuery {
    pub limit: usize,
    pub skip: usize,
    pub all_refs: bool,
    pub ref_name: Option<String>,
    pub search: Option<String>,
}

impl Default for GitHistoryQuery {
    fn default() -> Self {
        Self {
            limit: 50,
            skip: 0,
            all_refs: false,
            ref_name: None,
            search: None,
        }
    }
}
