import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/app_logger.dart';
import '../../../src/rust/api/git.dart';

part 'git_controller.freezed.dart';
part 'git_controller.g.dart';

final Logger _log = appLogger('git.controller');

/// The immutable state of the Git controller.
@freezed
abstract class GitState with _$GitState {
  const GitState._();

  const factory GitState({
    /// The status of the open repository.
    GitStatus? status,

    /// Loaded commits matching the active history query.
    @Default(<GitCommitInfo>[]) List<GitCommitInfo> history,

    /// Whether additional commits can be fetched via pagination.
    @Default(false) bool hasMoreHistory,

    /// Search query applied to commit history.
    @Default('') String historyQuery,

    /// Whether history walks all refs instead of only HEAD / a single ref.
    @Default(false) bool historyAllRefs,

    /// Specific branch or ref filter for history, when not using HEAD or all refs.
    String? historyRefName,

    /// Full commit details for the currently inspected commit.
    GitCommitDetail? selectedCommitDetail,

    /// All local and remote branches of the repository.
    @Default(<GitBranch>[]) List<GitBranch> branches,

    /// All lightweight and annotated tags.
    @Default(<GitTag>[]) List<GitTag> tags,

    /// All configured remotes.
    @Default(<GitRemote>[]) List<GitRemote> remotes,

    /// All saved stashes.
    @Default(<GitStashEntry>[]) List<GitStashEntry> stashes,

    /// Last loaded raw unified diff.
    String? currentDiff,

    /// Last loaded structured working tree, index, commit, or stash diff.
    GitDiff? worktreeDiff,

    /// Preferred pull mode (`fastForwardOnly`, `merge`, or `rebase`).
    @Default(GitPullMode.merge) GitPullMode pullMode,

    /// Scoped loading flags so background refreshes never blank the UI.
    @Default(false) bool isLoadingStatus,
    @Default(false) bool isLoadingHistory,
    @Default(false) bool isLoadingBranches,
    @Default(false) bool isLoadingManage,
    @Default(false) bool isLoadingCommitDetail,
    @Default(false) bool isOperating,
    @Default(false) bool isSyncing,

    /// Scoped error messages so unrelated refreshes never clobber each other.
    String? errorMessage,
    String? statusError,
    String? branchesError,
    String? historyError,
    String? manageError,
  }) = _GitState;

  /// Convenience flag when any operation is in flight.
  bool get isLoading =>
      isLoadingStatus ||
      isLoadingHistory ||
      isLoadingBranches ||
      isLoadingManage ||
      isOperating ||
      isSyncing;

  /// Total number of changed entries in the working tree/index.
  int get totalChanges {
    final s = status;
    if (s == null) return 0;
    return s.conflicted.length +
        s.staged.length +
        s.unstaged.length +
        s.untracked.length;
  }

  /// Active current branch metadata, if known.
  GitBranch? get currentBranch {
    for (final b in branches) {
      if (b.isCurrent) return b;
    }
    return null;
  }
}

/// Controller managing full `git2` repository workflows.
@Riverpod(keepAlive: true)
class GitController extends _$GitController {
  static const int _historyPageSize = 40;

  @override
  GitState build() => const GitState();

  /// Updates the active pull strategy (`fastForwardOnly`, `merge`, `rebase`).
  void setPullMode(GitPullMode mode) {
    state = state.copyWith(pullMode: mode);
  }

  // --- Repository lifecycle & status ---

  Future<bool> initRepo(String repoPath) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitInit(path: repoPath);
      await refreshAll(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to initialize repository: $e',
      );
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<void> refreshStatus(String repoPath) async {
    state = state.copyWith(isLoadingStatus: true, statusError: null);
    try {
      final status = await gitStatus(repoPath: repoPath);
      state = state.copyWith(status: status, statusError: null);
    } catch (e) {
      state = state.copyWith(
        statusError: 'Failed to get git status: $e',
        errorMessage: 'Failed to get git status: $e',
        status: null,
      );
    } finally {
      state = state.copyWith(isLoadingStatus: false);
    }
  }

  /// Refreshes status, branches, history, remotes, stashes, and tags in parallel.
  Future<void> refreshAll(String repoPath) async {
    await Future.wait<void>([
      refreshStatus(repoPath),
      loadBranches(repoPath),
      loadHistory(repoPath: repoPath, reset: true),
      loadManageData(repoPath),
    ]);
  }

  /// Loads remotes, stashes, and tags in parallel.
  Future<void> loadManageData(String repoPath) async {
    state = state.copyWith(isLoadingManage: true, manageError: null);
    try {
      final results = await Future.wait<Object>([
        gitRemotes(repoPath: repoPath),
        gitStashes(repoPath: repoPath),
        gitTags(repoPath: repoPath),
      ]);
      state = state.copyWith(
        remotes: results[0] as List<GitRemote>,
        stashes: results[1] as List<GitStashEntry>,
        tags: results[2] as List<GitTag>,
        manageError: null,
      );
    } catch (e) {
      state = state.copyWith(
        manageError: 'Failed to load repository metadata: $e',
      );
    } finally {
      state = state.copyWith(isLoadingManage: false);
    }
  }

  // --- Staging, unstaging, discarding, hunk patching, conflicts, ignore ---

  Future<bool> stagePaths(String repoPath, List<String> paths) async {
    if (paths.isEmpty) return true;
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitStagePaths(repoPath: repoPath, paths: paths);
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to stage files: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> stageAll(String repoPath) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitStageAll(repoPath: repoPath);
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to stage all changes: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> unstagePaths(String repoPath, List<String> paths) async {
    if (paths.isEmpty) return true;
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitUnstagePaths(repoPath: repoPath, paths: paths);
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to unstage files: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> unstageAll(String repoPath) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitUnstageAll(repoPath: repoPath);
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to unstage all changes: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<int> discardPaths(
    String repoPath,
    List<String> paths, {
    GitDiscardScope scope = GitDiscardScope.all,
  }) async {
    if (paths.isEmpty) return 0;
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final int discarded = await gitDiscardPaths(
        repoPath: repoPath,
        paths: paths,
        scope: scope,
      );
      await refreshStatus(repoPath);
      return discarded;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to discard changes: $e');
      return 0;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> applyHunk({
    required String repoPath,
    required String filePath,
    required int hunkIndex,
    required GitHunkAction action,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitApplyHunk(
        repoPath: repoPath,
        filePath: filePath,
        hunkIndex: hunkIndex,
        action: action,
      );
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to apply hunk: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> resolveConflict({
    required String repoPath,
    required String filePath,
    required GitConflictStrategy strategy,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitResolveConflict(
        repoPath: repoPath,
        filePath: filePath,
        strategy: strategy,
      );
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to resolve conflict: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> addToGitignore(String repoPath, String pattern) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitAddToGitignore(repoPath: repoPath, pattern: pattern);
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update .gitignore: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  // --- Commits, history, details, undo/state ops ---

  Future<String?> commit({
    required String repoPath,
    required String message,
    bool stageAll = false,
    bool amend = false,
    String? authorName,
    String? authorEmail,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final hash = await gitCommit(
        repoPath: repoPath,
        opts: GitCommitOptions(
          message: message,
          stageAll: stageAll,
          amend: amend,
          authorName: _optional(authorName),
          authorEmail: _optional(authorEmail),
        ),
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
        loadBranches(repoPath),
      ]);
      return hash;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to commit: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<void> loadHistory({
    required String repoPath,
    int limit = _historyPageSize,
    bool reset = false,
    String? search,
    bool? allRefs,
    String? refName,
    bool clearRefName = false,
  }) async {
    final nextSearch = search ?? state.historyQuery;
    final nextAllRefs = allRefs ?? state.historyAllRefs;
    final nextRefName = clearRefName ? null : (refName ?? state.historyRefName);
    final skip = reset ? 0 : state.history.length;

    state = state.copyWith(
      isLoadingHistory: true,
      historyError: null,
      historyQuery: nextSearch,
      historyAllRefs: nextAllRefs,
      historyRefName: nextRefName,
    );

    try {
      final page = await gitHistory(
        repoPath: repoPath,
        query: GitHistoryQuery(
          limit: BigInt.from(limit),
          skip: BigInt.from(skip),
          allRefs: nextAllRefs,
          refName: _optional(nextRefName),
          search: _optional(nextSearch),
        ),
      );
      final combined = reset
          ? page
          : <GitCommitInfo>[...state.history, ...page];
      state = state.copyWith(
        history: combined,
        hasMoreHistory: page.length >= limit,
        historyError: null,
      );
    } catch (e) {
      state = state.copyWith(
        historyError: 'Failed to load history: $e',
        errorMessage: 'Failed to load history: $e',
      );
    } finally {
      state = state.copyWith(isLoadingHistory: false);
    }
  }

  Future<GitCommitDetail?> loadCommitDetail(String repoPath, String oid) async {
    state = state.copyWith(isLoadingCommitDetail: true, errorMessage: null);
    try {
      final detail = await gitCommitDetail(repoPath: repoPath, oid: oid);
      state = state.copyWith(selectedCommitDetail: detail);
      return detail;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to load commit details: $e');
      return null;
    } finally {
      state = state.copyWith(isLoadingCommitDetail: false);
    }
  }

  Future<bool> resetTo(
    String repoPath,
    String targetRef,
    GitResetMode mode,
  ) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitReset(repoPath: repoPath, targetRef: targetRef, mode: mode);
      await refreshAll(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to reset: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<GitPullOutcome?> revertCommit(String repoPath, String oid) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final outcome = await gitRevertCommit(repoPath: repoPath, oid: oid);
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
      ]);
      return outcome;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to revert commit: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<GitPullOutcome?> cherryPickCommit(String repoPath, String oid) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final outcome = await gitCherryPickCommit(repoPath: repoPath, oid: oid);
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
      ]);
      return outcome;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to cherry-pick commit: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<String?> continueOperation(String repoPath) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final summary = await gitContinueOperation(repoPath: repoPath);
      await refreshAll(repoPath);
      return summary;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to continue operation: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<String?> abortOperation(String repoPath) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final summary = await gitAbortOperation(repoPath: repoPath);
      await refreshAll(repoPath);
      return summary;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to abort operation: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  // --- Diffs ---

  Future<void> loadDiff({required String repoPath, String? filePath}) async {
    state = state.copyWith(errorMessage: null);
    try {
      final diff = await gitDiff(repoPath: repoPath, filePath: filePath);
      state = state.copyWith(currentDiff: diff);
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to load diff: $e',
        currentDiff: null,
      );
    }
  }

  Future<GitDiff?> loadWorktreeDiff({
    required String repoPath,
    bool staged = false,
    String? filePath,
    int context = 3,
    bool ignoreWhitespace = false,
  }) async {
    state = state.copyWith(errorMessage: null);
    try {
      final diff = await gitWorktreeDiff(
        repoPath: repoPath,
        staged: staged,
        filePath: _optional(filePath),
        context: context,
        ignoreWhitespace: ignoreWhitespace,
      );
      state = state.copyWith(worktreeDiff: diff);
      return diff;
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to load diff: $e',
        worktreeDiff: null,
      );
      return null;
    }
  }

  Future<GitDiff?> loadCommitDiff({
    required String repoPath,
    required String oid,
    String? filePath,
    int context = 3,
    bool ignoreWhitespace = false,
  }) async {
    state = state.copyWith(errorMessage: null);
    try {
      final diff = await gitCommitDiff(
        repoPath: repoPath,
        oid: oid,
        filePath: _optional(filePath),
        context: context,
        ignoreWhitespace: ignoreWhitespace,
      );
      state = state.copyWith(worktreeDiff: diff);
      return diff;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to load commit diff: $e');
      return null;
    }
  }

  Future<GitDiff?> loadStashDiff({
    required String repoPath,
    required int index,
    int context = 3,
  }) async {
    state = state.copyWith(errorMessage: null);
    try {
      final diff = await gitStashDiff(
        repoPath: repoPath,
        index: BigInt.from(index),
        context: context,
      );
      state = state.copyWith(worktreeDiff: diff);
      return diff;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to load stash diff: $e');
      return null;
    }
  }

  // --- Branches & tags ---

  Future<List<GitBranch>> loadBranches(String repoPath) async {
    state = state.copyWith(isLoadingBranches: true, branchesError: null);
    try {
      final branches = await gitBranches(repoPath: repoPath);
      state = state.copyWith(branches: branches, branchesError: null);
      return List<GitBranch>.unmodifiable(branches);
    } catch (e) {
      state = state.copyWith(
        branchesError: 'Failed to load branches: $e',
        errorMessage: 'Failed to load branches: $e',
        branches: const <GitBranch>[],
      );
      return const <GitBranch>[];
    } finally {
      state = state.copyWith(isLoadingBranches: false);
    }
  }

  Future<bool> createBranch(
    String repoPath,
    String name, {
    String? targetRef,
    bool checkout = true,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(errorMessage: 'Branch name cannot be empty');
      return false;
    }
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitCreateBranch(
        repoPath: repoPath,
        name: trimmed,
        targetRef: _optional(targetRef),
        checkout: checkout,
      );
      await refreshAll(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to create branch: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> checkoutBranch(
    String repoPath,
    String branch, {
    bool create = false,
  }) async {
    final branchName = branch.trim();
    if (branchName.isEmpty) {
      state = state.copyWith(
        errorMessage: 'Failed to check out branch: the branch name is empty',
      );
      return false;
    }
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitCheckoutBranch(
        repoPath: repoPath,
        branch: branchName,
        create: create,
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadBranches(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to check out branch: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> checkoutDetached(String repoPath, String targetRef) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitCheckoutDetached(repoPath: repoPath, targetRef: targetRef);
      await refreshAll(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to check out commit: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> renameBranch(
    String repoPath,
    String oldName,
    String newName,
  ) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitRenameBranch(
        repoPath: repoPath,
        oldName: oldName,
        newName: newName,
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadBranches(repoPath),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to rename branch: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> deleteBranch(
    String repoPath,
    String name, {
    bool force = false,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitDeleteBranch(repoPath: repoPath, name: name, force: force);
      await loadBranches(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to delete branch: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> setBranchUpstream(
    String repoPath,
    String branchName,
    String? upstream,
  ) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitSetBranchUpstream(
        repoPath: repoPath,
        branchName: branchName,
        upstream: _optional(upstream),
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadBranches(repoPath),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to set upstream: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<GitPullOutcome?> mergeBranch(
    String repoPath,
    String sourceBranch,
  ) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      final outcome = await gitMergeBranch(
        repoPath: repoPath,
        sourceBranch: sourceBranch,
      );
      await refreshAll(repoPath);
      return outcome;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to merge branch: $e');
      return null;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> createTag(
    String repoPath, {
    required String name,
    String? targetRef,
    String? message,
    String? authorName,
    String? authorEmail,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitCreateTag(
        repoPath: repoPath,
        name: name,
        targetRef: _optional(targetRef),
        message: _optional(message),
        authorName: _optional(authorName),
        authorEmail: _optional(authorEmail),
      );
      await Future.wait<void>([
        loadManageData(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to create tag: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> deleteTag(String repoPath, String name) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitDeleteTag(repoPath: repoPath, name: name);
      await Future.wait<void>([
        loadManageData(repoPath),
        loadHistory(repoPath: repoPath, reset: true),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to delete tag: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  // --- Remotes & network sync ---

  Future<bool> cloneRepo({
    required String url,
    required String targetPath,
    String? branch,
    String? username,
    String? pat,
  }) async {
    state = state.copyWith(isSyncing: true, errorMessage: null);
    try {
      await gitClone(
        url: url,
        targetPath: targetPath,
        branch: _optional(branch),
        username: _optional(username),
        pat: _optional(pat),
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        errorMessage: 'Failed to clone repository: ${_redact('$e', pat)}',
      );
      return false;
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<bool> addRemote(String repoPath, String name, String url) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitAddRemote(repoPath: repoPath, name: name, url: url);
      await loadManageData(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to add remote: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> updateRemote(
    String repoPath,
    String name,
    String fetchUrl, {
    String? pushUrl,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitUpdateRemote(
        repoPath: repoPath,
        name: name,
        fetchUrl: fetchUrl,
        pushUrl: pushUrl,
      );
      await loadManageData(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to update remote: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> deleteRemote(String repoPath, String name) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitDeleteRemote(repoPath: repoPath, name: name);
      await loadManageData(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to delete remote: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<String?> fetch(
    String repoPath, {
    String? remote,
    bool prune = false,
    String? username,
    String? pat,
  }) async {
    state = state.copyWith(isSyncing: true, errorMessage: null);
    try {
      final summary = await gitFetch(
        repoPath: repoPath,
        remote: _optional(remote),
        prune: prune,
        username: _optional(username),
        pat: _optional(pat),
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadBranches(repoPath),
        loadManageData(repoPath),
      ]);
      return summary;
    } catch (e) {
      final message = _redact('$e', pat);
      state = state.copyWith(errorMessage: 'Failed to fetch: $message');
      _log.warning('Git fetch failed: $message');
      return null;
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<String?> push(
    String repoPath, {
    String? remote,
    String? branch,
    bool setUpstream = false,
    bool forceWithLease = false,
    bool pushTags = false,
    String? username,
    String? pat,
  }) async {
    state = state.copyWith(isSyncing: true, errorMessage: null);
    try {
      final summary = await gitPush(
        repoPath: repoPath,
        opts: GitPushOptions(
          remote: _optional(remote),
          branch: _optional(branch),
          setUpstream: setUpstream,
          forceWithLease: forceWithLease,
          pushTags: pushTags,
          username: _optional(username),
          pat: _optional(pat),
        ),
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadBranches(repoPath),
      ]);
      return summary;
    } catch (e) {
      final message = _redact('$e', pat);
      state = state.copyWith(errorMessage: 'Failed to push: $message');
      _log.warning('Git push failed: $message');
      return null;
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<String?> pushTag(
    String repoPath, {
    String? remote,
    required String tagName,
    String? username,
    String? pat,
  }) async {
    state = state.copyWith(isSyncing: true, errorMessage: null);
    try {
      return await gitPushTag(
        repoPath: repoPath,
        remote: _optional(remote),
        tagName: tagName,
        username: _optional(username),
        pat: _optional(pat),
      );
    } catch (e) {
      final message = _redact('$e', pat);
      state = state.copyWith(errorMessage: 'Failed to push tag: $message');
      _log.warning('Git push tag failed: $message');
      return null;
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  Future<GitPullOutcome?> pull(
    String repoPath, {
    String? remote,
    String? branch,
    GitPullMode? mode,
    String? username,
    String? pat,
  }) async {
    state = state.copyWith(isSyncing: true, errorMessage: null);
    try {
      final outcome = await gitPull(
        repoPath: repoPath,
        remote: _optional(remote),
        branch: _optional(branch),
        mode: mode ?? state.pullMode,
        username: _optional(username),
        pat: _optional(pat),
      );
      await refreshAll(repoPath);
      return outcome;
    } catch (e) {
      final message = _redact('$e', pat);
      state = state.copyWith(errorMessage: 'Failed to pull: $message');
      _log.warning('Git pull failed: $message');
      return null;
    } finally {
      state = state.copyWith(isSyncing: false);
    }
  }

  // --- Stashes ---

  Future<bool> saveStash(
    String repoPath, {
    String? message,
    bool includeUntracked = true,
    bool keepIndex = false,
    String? authorName,
    String? authorEmail,
  }) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitSaveStash(
        repoPath: repoPath,
        message: _optional(message),
        includeUntracked: includeUntracked,
        keepIndex: keepIndex,
        authorName: _optional(authorName),
        authorEmail: _optional(authorEmail),
      );
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadManageData(repoPath),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to save stash: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> applyStash(String repoPath, int index) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitApplyStash(repoPath: repoPath, index: BigInt.from(index));
      await refreshStatus(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to apply stash: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> popStash(String repoPath, int index) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitPopStash(repoPath: repoPath, index: BigInt.from(index));
      await Future.wait<void>([
        refreshStatus(repoPath),
        loadManageData(repoPath),
      ]);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to pop stash: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  Future<bool> dropStash(String repoPath, int index) async {
    state = state.copyWith(isOperating: true, errorMessage: null);
    try {
      await gitDropStash(repoPath: repoPath, index: BigInt.from(index));
      await loadManageData(repoPath);
      return true;
    } catch (e) {
      state = state.copyWith(errorMessage: 'Failed to drop stash: $e');
      return false;
    } finally {
      state = state.copyWith(isOperating: false);
    }
  }

  String? _optional(String? value) =>
      (value == null || value.isEmpty) ? null : value;

  String _redact(String message, String? secret) {
    if (secret == null || secret.isEmpty) return message;
    return message.replaceAll(secret, '***');
  }
}
