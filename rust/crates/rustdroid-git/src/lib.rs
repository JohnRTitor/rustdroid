pub mod commits;
pub mod config;
pub mod diff;
pub mod manager;
pub mod models;
pub mod refs;
pub mod remotes;
pub mod security;
pub mod staging;
pub mod stash;

pub use {
    config::ensure_default_gitconfig,
    diff::{
        GitDiff, GitDiffFile, GitDiffHunk, GitDiffLine, GitDiffLineKind, HunkRange, InlineSpan,
        diff_commit, diff_texts, diff_worktree,
    },
    manager::{GitManager, NETWORK_TIMEOUT},
    models::{
        GitBranch, GitChangeKind, GitCommitDetail, GitCommitFileStat, GitCommitInfo,
        GitCommitOptions, GitConflictStrategy, GitDiscardScope, GitFileEntry, GitHistoryQuery,
        GitHunkAction, GitPullMode, GitPullOutcome, GitPushOptions, GitRemote, GitRepoState,
        GitResetMode, GitStashEntry, GitStatus, GitTag,
    },
    stash::diff_stash,
};

/// Applies platform-specific `libgit2` configuration once per process.
///
/// On Android, shared storage (`/storage/emulated/0/...`) is exposed with a
/// UID that differs from the app's effective UID, causing `libgit2`'s ownership
/// validation to fail with `GIT_EOWNER`. This mirrors `ensure_default_gitconfig`
/// setting `safe.directory = "*"`.
pub fn configure_platform() {
    #[cfg(target_os = "android")]
    {
        static INIT: std::sync::Once = std::sync::Once::new();
        INIT.call_once(|| {
            // SAFETY: Executed once per process via `std::sync::Once`.
            let _ = unsafe { git2::opts::set_verify_owner_validation(false) };
        });
    }
}

#[cfg(test)]
mod tests {
    use {
        super::*,
        git2::{BranchType, Repository},
        std::{fs, path::Path},
        tempfile::tempdir,
    };

    fn commit_opts(msg: &str, stage_all: bool) -> GitCommitOptions {
        GitCommitOptions {
            message: msg.to_string(),
            stage_all,
            amend: false,
            author_name: Some("Tester".to_string()),
            author_email: Some("tester@example.com".to_string()),
        }
    }

    fn push_opts(remote: Option<&str>, pat: Option<&str>) -> GitPushOptions {
        GitPushOptions {
            remote: remote.map(str::to_string),
            branch: None,
            set_upstream: false,
            force_with_lease: false,
            push_tags: false,
            username: None,
            pat: pat.map(str::to_string),
        }
    }

    fn current_branch(repo_path: &Path) -> String {
        let repo = Repository::open(repo_path).expect("repo opens");
        repo.head()
            .expect("head exists")
            .shorthand()
            .expect("shorthand")
            .to_string()
    }

    #[test]
    fn test_stage_unstage_untracked_and_selective_commit() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();

        fs::write(repo_path.join("a.rs"), "fn a() {}\n").unwrap();
        fs::write(repo_path.join("b.rs"), "fn b() {}\n").unwrap();
        fs::create_dir_all(repo_path.join("sub")).unwrap();
        fs::write(repo_path.join("sub/c.rs"), "fn c() {}\n").unwrap();
        fs::write(repo_path.join(".gitignore"), "sub/ignored.log\n").unwrap();
        fs::write(repo_path.join("sub/ignored.log"), "noise").unwrap();

        let status = GitManager::get_status(repo_path).unwrap();
        assert!(status.is_unborn);
        assert!(status.untracked.iter().any(|e| e.path == "a.rs" && !e.is_dir));
        assert!(status.untracked.iter().any(|e| e.path == "sub/" && e.is_dir));

        // Stage only a.rs and sub/ (respecting .gitignore).
        let staged_count = GitManager::stage_paths(
            repo_path,
            &["a.rs".to_string(), "sub/".to_string()],
        )
        .unwrap();
        assert_eq!(staged_count, 2);

        let st = GitManager::get_status(repo_path).unwrap();
        assert!(st.staged.iter().any(|e| e.path == "a.rs"));
        assert!(st.staged.iter().any(|e| e.path == "sub/c.rs"));
        assert!(!st.staged.iter().any(|e| e.path == "sub/ignored.log"));
        assert!(st.untracked.iter().any(|e| e.path == "b.rs"));

        // Unstage a.rs on unborn HEAD.
        GitManager::unstage_paths(repo_path, &["a.rs".to_string()]).unwrap();
        let st = GitManager::get_status(repo_path).unwrap();
        assert!(!st.staged.iter().any(|e| e.path == "a.rs"));
        assert!(st.staged.iter().any(|e| e.path == "sub/c.rs"));

        // Commit ONLY what is staged (sub/c.rs).
        GitManager::commit(repo_path, &commit_opts("Add sub\n\nDetailed body", false)).unwrap();
        let st = GitManager::get_status(repo_path).unwrap();
        assert!(st.staged.is_empty());
        assert!(st.untracked.iter().any(|e| e.path == "a.rs"));
        assert!(st.untracked.iter().any(|e| e.path == "b.rs"));

        let hist = GitManager::get_history(repo_path, &GitHistoryQuery::default()).unwrap();
        assert_eq!(hist.len(), 1);
        assert_eq!(hist[0].message, "Add sub");
        assert_eq!(hist[0].body, "Detailed body");

        // Staged-only commit with nothing staged must error cleanly.
        assert!(GitManager::commit(repo_path, &commit_opts("Empty", false)).is_err());

        // Amend HEAD with a.rs staged.
        GitManager::stage_paths(repo_path, &["a.rs".to_string()]).unwrap();
        let mut amend = commit_opts("Add sub and a", false);
        amend.amend = true;
        GitManager::commit(repo_path, &amend).unwrap();

        let hist = GitManager::get_history(repo_path, &GitHistoryQuery::default()).unwrap();
        assert_eq!(hist.len(), 1);
        assert_eq!(hist[0].message, "Add sub and a");

        // Commit detail reports stats.
        let detail = GitManager::get_commit_detail(repo_path, &hist[0].full_hash).unwrap();
        assert_eq!(detail.files_changed, 2);
        assert_eq!(detail.insertions, 2);
    }

    #[test]
    fn test_hunk_stage_unstage_and_discard() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();

        let original = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\n14\n";
        let modified = "ONE\n2\n3\n4\n5\n6\n7\n8\n9\n10\n11\n12\n13\nFOURTEEN\n";
        fs::write(repo_path.join("nums.txt"), original).unwrap();
        GitManager::commit(repo_path, &commit_opts("initial", true)).unwrap();

        fs::write(repo_path.join("nums.txt"), modified).unwrap();
        let diff = diff_worktree(repo_path, false, Some("nums.txt"), 2, false).unwrap();
        assert_eq!(diff.files[0].hunks.len(), 2);

        // Stage ONLY hunk 0 (top change).
        GitManager::apply_hunk(repo_path, "nums.txt", 0, GitHunkAction::Stage).unwrap();
        let staged = diff_worktree(repo_path, true, Some("nums.txt"), 2, false).unwrap();
        let unstaged = diff_worktree(repo_path, false, Some("nums.txt"), 2, false).unwrap();
        assert_eq!(staged.files[0].hunks.len(), 1);
        assert_eq!(unstaged.files[0].hunks.len(), 1);
        assert_eq!(staged.added, 1);
        assert_eq!(unstaged.added, 1);

        // Discard remaining unstaged hunk (bottom change).
        GitManager::apply_hunk(repo_path, "nums.txt", 0, GitHunkAction::Discard).unwrap();
        let content = fs::read_to_string(repo_path.join("nums.txt")).unwrap();
        assert!(content.starts_with("ONE\n"));
        assert!(content.ends_with("14\n"));

        // Unstage hunk 0.
        GitManager::apply_hunk(repo_path, "nums.txt", 0, GitHunkAction::Unstage).unwrap();
        let staged = diff_worktree(repo_path, true, Some("nums.txt"), 2, false).unwrap();
        assert!(staged.files.is_empty());
    }

    #[test]
    fn test_discard_unstaged_preserves_staged() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("f.txt"), "v1\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("init", true)).unwrap();

        fs::write(repo_path.join("f.txt"), "v2-staged\n").unwrap();
        GitManager::stage_paths(repo_path, &["f.txt".to_string()]).unwrap();
        fs::write(repo_path.join("f.txt"), "v3-unstaged\n").unwrap();

        GitManager::discard_paths(
            repo_path,
            &["f.txt".to_string()],
            GitDiscardScope::Unstaged,
        )
        .unwrap();
        assert_eq!(fs::read_to_string(repo_path.join("f.txt")).unwrap(), "v2-staged\n");

        GitManager::discard_paths(repo_path, &["f.txt".to_string()], GitDiscardScope::All).unwrap();
        assert_eq!(fs::read_to_string(repo_path.join("f.txt")).unwrap(), "v1\n");
    }

    #[test]
    fn test_add_to_gitignore_deduplicates_and_updates_status() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("secret.env"), "KEY=VAL\n").unwrap();

        GitManager::add_to_gitignore(repo_path, "secret.env").unwrap();
        GitManager::add_to_gitignore(repo_path, "secret.env").unwrap();

        let gi = fs::read_to_string(repo_path.join(".gitignore")).unwrap();
        assert_eq!(gi.lines().filter(|l| *l == "secret.env").count(), 1);
        let st = GitManager::get_status(repo_path).unwrap();
        assert!(!st.untracked.iter().any(|e| e.path == "secret.env"));
    }

    #[test]
    fn test_branches_merge_rename_delete_and_tags() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("main.rs"), "fn main() {}\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("init", true)).unwrap();
        let base = current_branch(repo_path);

        GitManager::checkout_branch(repo_path, "feat", true).unwrap();
        fs::write(repo_path.join("feat.rs"), "pub fn f() {}\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("add feat", true)).unwrap();

        GitManager::rename_branch(repo_path, "feat", "feature-x").unwrap();
        assert_eq!(current_branch(repo_path), "feature-x");

        GitManager::checkout_branch(repo_path, &base, false).unwrap();
        assert!(GitManager::delete_branch(repo_path, "feature-x", false).is_err());

        let outcome = GitManager::merge_branch(repo_path, "feature-x").unwrap();
        assert!(outcome.succeeded);
        assert!(repo_path.join("feat.rs").exists());

        GitManager::delete_branch(repo_path, "feature-x", false).unwrap();
        assert!(!GitManager::list_branches(repo_path)
            .unwrap()
            .iter()
            .any(|b| b.name == "feature-x"));

        // Tags: lightweight + annotated + delete.
        GitManager::create_tag(repo_path, "v0.1.0", None, None, None, None).unwrap();
        GitManager::create_tag(
            repo_path,
            "v1.0.0",
            None,
            Some("First release"),
            Some("Tester"),
            Some("t@e.com"),
        )
        .unwrap();
        let tags = GitManager::list_tags(repo_path).unwrap();
        assert_eq!(tags.len(), 2);
        assert!(tags.iter().any(|t| t.name == "v1.0.0" && t.is_annotated));
        GitManager::delete_tag(repo_path, "v0.1.0").unwrap();
        assert_eq!(GitManager::list_tags(repo_path).unwrap().len(), 1);
    }

    #[test]
    fn test_push_fetch_ahead_behind_and_pull_modes() {
        let dir = tempdir().unwrap();
        let bare_path = dir.path().join("remote.git");
        let work_path = dir.path().join("work");
        let clone_path = dir.path().join("clone");

        Repository::init_bare(&bare_path).unwrap();
        GitManager::init(&work_path).unwrap();
        fs::write(work_path.join("main.rs"), "fn main() {}\n").unwrap();
        GitManager::commit(&work_path, &commit_opts("init", true)).unwrap();
        let branch = current_branch(&work_path);

        GitManager::add_remote(
            &work_path,
            "origin",
            bare_path.to_string_lossy().as_ref(),
        )
        .unwrap();
        let mut p = push_opts(None, None);
        p.set_upstream = true;
        GitManager::push(&work_path, &p).unwrap();

        let bare = Repository::open_bare(&bare_path).unwrap();
        assert!(bare.find_branch(&branch, BranchType::Local).is_ok());

        Repository::clone(bare_path.to_string_lossy().as_ref(), &clone_path).unwrap();

        // Create diverged commit on work and clone.
        fs::write(work_path.join("remote.rs"), "pub fn r() {}\n").unwrap();
        GitManager::commit(&work_path, &commit_opts("remote commit", true)).unwrap();
        GitManager::push(&work_path, &push_opts(None, None)).unwrap();

        fs::write(clone_path.join("local.rs"), "pub fn l() {}\n").unwrap();
        GitManager::commit(&clone_path, &commit_opts("local commit", true)).unwrap();

        // Fetch updates ahead/behind!
        GitManager::fetch(&clone_path, Some("origin"), true, None, None).unwrap();
        let st = GitManager::get_status(&clone_path).unwrap();
        assert_eq!(st.ahead, 1);
        assert_eq!(st.behind, 1);

        // FF-only must fail cleanly.
        assert!(
            GitManager::pull(
                &clone_path,
                None,
                None,
                GitPullMode::FastForwardOnly,
                None,
                None
            )
            .is_err()
        );

        // Merge pull mode succeeds with merge commit.
        let outcome = GitManager::pull(&clone_path, None, None, GitPullMode::Merge, None, None)
            .unwrap();
        assert!(outcome.succeeded);
        assert!(clone_path.join("remote.rs").exists());
        assert!(clone_path.join("local.rs").exists());

        // Test rebase pull mode on a fresh divergence.
        fs::write(work_path.join("remote2.rs"), "pub fn r2() {}\n").unwrap();
        GitManager::commit(&work_path, &commit_opts("remote 2", true)).unwrap();
        GitManager::push(&work_path, &push_opts(None, None)).unwrap();

        fs::write(clone_path.join("local2.rs"), "pub fn l2() {}\n").unwrap();
        GitManager::commit(&clone_path, &commit_opts("local 2", true)).unwrap();

        let rb = GitManager::pull(&clone_path, None, None, GitPullMode::Rebase, None, None)
            .unwrap();
        assert!(rb.succeeded);
        assert!(clone_path.join("remote2.rs").exists());
        assert!(clone_path.join("local2.rs").exists());
    }

    #[test]
    fn test_conflict_resolution_and_abort() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("shared.txt"), "base\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("base", true)).unwrap();
        let base_branch = current_branch(repo_path);

        GitManager::checkout_branch(repo_path, "side", true).unwrap();
        fs::write(repo_path.join("shared.txt"), "theirs\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("side change", true)).unwrap();

        GitManager::checkout_branch(repo_path, &base_branch, false).unwrap();
        fs::write(repo_path.join("shared.txt"), "ours\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("main change", true)).unwrap();

        let outcome = GitManager::merge_branch(repo_path, "side").unwrap();
        assert!(!outcome.succeeded);
        assert_eq!(outcome.conflicts, vec!["shared.txt"]);
        let st = GitManager::get_status(repo_path).unwrap();
        assert_eq!(st.repo_state, GitRepoState::Merge);
        assert_eq!(st.conflicted.len(), 1);

        GitManager::resolve_conflict(repo_path, "shared.txt", GitConflictStrategy::Theirs).unwrap();
        assert_eq!(fs::read_to_string(repo_path.join("shared.txt")).unwrap(), "theirs\n");
        let summary = GitManager::continue_operation(repo_path).unwrap();
        assert!(summary.contains("Completed merge"));
        assert_eq!(GitManager::get_status(repo_path).unwrap().repo_state, GitRepoState::Clean);
    }

    #[test]
    fn test_stash_save_list_diff_pop_drop() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("app.rs"), "fn main() {}\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("init", true)).unwrap();

        fs::write(repo_path.join("app.rs"), "fn main() { println!(\"wip\"); }\n").unwrap();
        fs::write(repo_path.join("tmp.txt"), "untracked\n").unwrap();

        GitManager::save_stash(repo_path, Some("my wip"), true, false, None, None).unwrap();
        let stashes = GitManager::list_stashes(repo_path).unwrap();
        assert_eq!(stashes.len(), 1);
        assert!(stashes[0].message.contains("my wip"));
        assert!(GitManager::get_status(repo_path).unwrap().is_clean);

        let diff = diff_stash(repo_path, 0, 3).unwrap();
        assert!(!diff.files.is_empty());

        GitManager::pop_stash(repo_path, 0).unwrap();
        assert!(GitManager::list_stashes(repo_path).unwrap().is_empty());
        assert!(fs::read_to_string(repo_path.join("app.rs")).unwrap().contains("wip"));
    }

    #[test]
    fn test_revert_cherry_pick_reset_and_history_search() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("a.txt"), "1\n").unwrap();
        let c1 = GitManager::commit(repo_path, &commit_opts("first commit", true)).unwrap();
        fs::write(repo_path.join("a.txt"), "2\n").unwrap();
        let c2 = GitManager::commit(repo_path, &commit_opts("second feature", true)).unwrap();

        let filtered = GitManager::get_history(
            repo_path,
            &GitHistoryQuery {
                search: Some("feature".to_string()),
                ..GitHistoryQuery::default()
            },
        )
        .unwrap();
        assert_eq!(filtered.len(), 1);
        assert_eq!(filtered[0].full_hash, c2);

        let rev = GitManager::revert_commit(repo_path, &c2).unwrap();
        assert!(rev.succeeded);
        assert_eq!(fs::read_to_string(repo_path.join("a.txt")).unwrap(), "1\n");

        let cp = GitManager::cherry_pick_commit(repo_path, &c2).unwrap();
        assert!(cp.succeeded);
        assert_eq!(fs::read_to_string(repo_path.join("a.txt")).unwrap(), "2\n");

        GitManager::reset(repo_path, &c1, GitResetMode::Hard).unwrap();
        assert_eq!(fs::read_to_string(repo_path.join("a.txt")).unwrap(), "1\n");
    }

    #[test]
    fn test_remotes_crud_and_security_refusals() {
        let dir = tempdir().unwrap();
        let repo_path = dir.path();
        GitManager::init(repo_path).unwrap();
        fs::write(repo_path.join("main.rs"), "fn main() {}\n").unwrap();
        GitManager::commit(repo_path, &commit_opts("init", true)).unwrap();

        assert!(GitManager::add_remote(repo_path, "bad", "ssh://git@github.com/a/b.git").is_err());
        GitManager::add_remote(repo_path, "origin", "https://github.com/a/b.git").unwrap();
        GitManager::update_remote(
            repo_path,
            "origin",
            "https://github.com/a/c.git",
            Some("https://github.com/a/c.git"),
        )
        .unwrap();
        let rems = GitManager::list_remotes(repo_path).unwrap();
        assert_eq!(rems.len(), 1);
        assert_eq!(rems[0].fetch_url, "https://github.com/a/c.git");

        let err = GitManager::push(repo_path, &push_opts(Some("missing"), Some("ghp_secret")))
            .unwrap_err();
        assert!(!err.to_string().contains("ghp_secret"));

        GitManager::delete_remote(repo_path, "origin").unwrap();
        assert!(GitManager::list_remotes(repo_path).unwrap().is_empty());
    }
}
