import 'dart:async';
import 'dart:io';

import 'package:async/async.dart';
import 'package:code_forge/code_forge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../settings/controllers/settings_providers.dart';
import '../../../src/rust/api/editor.dart' as editor_api;
import '../../../src/rust/api/lsp.dart' as lsp_api;
import '../../../src/rust/editor/models.dart';
import '../../../src/rust/editor/workspace.dart';
import '../../../src/rust/api/lsp.dart';
import '../../../src/rust/api/runtime.dart';
import '../models/diagnostic_item.dart';
import '../models/editor_tab.dart';
import '../models/lsp_status.dart';

part 'editor_controller.freezed.dart';
part 'editor_controller.g.dart';

final Logger _log = appLogger('editor.controller');

/// The editor spelling of a language server severity.
String _severityName(LspDiagnosticSeverity severity) => switch (severity) {
  LspDiagnosticSeverity.error => 'error',
  LspDiagnosticSeverity.warning => 'warning',
  LspDiagnosticSeverity.information => 'info',
  LspDiagnosticSeverity.hint => 'hint',
};

/// The default toggles of the editor features.
const Map<String, bool> kDefaultEditorFeatures = <String, bool>{
  'lineNumbers': true,
  'codeFolding': true,
  'indentLineStatus': true,
  'lineWrap': false,
  'activeLine': true,
  'bracketMatching': true,
  'highlightWhitespace': true,
  'autocompletion': true,
  'autoCloseBrackets': true,
};

/// Removes dotfiles and dot-directories from a file tree.
List<FileEntry> _filterDotfiles(List<FileEntry> entries) {
  final List<FileEntry> result = <FileEntry>[];
  for (final FileEntry entry in entries) {
    if (entry.name.startsWith('.')) continue;
    switch (entry.kind) {
      case FileEntryKind_Dir(:final children):
        result.add(
          FileEntry(
            name: entry.name,
            path: entry.path,
            kind: FileEntryKind.dir(children: _filterDotfiles(children)),
          ),
        );
      case FileEntryKind_File():
        result.add(entry);
    }
  }
  return result;
}

/// The observable state of the editor subsystem.
///
/// The [EditorTab] entries of [openTabs] own the native CodeForge document of
/// an opened file; they are mutable, the state only holds the list they live
/// in. Every other field is a value the widgets rebuild on.
@freezed
abstract class EditorState with _$EditorState {
  const EditorState._();

  /// Creates the state of a fresh editor.
  ///
  /// The nullable fields are replaced by [copyWith] when they are passed:
  /// passing `null` for [lspErrorMessage] clears it.
  const factory EditorState({
    /// The workspace file tree as it was read from the disk.
    @Default(<FileEntry>[]) List<FileEntry> fileTree,

    /// Whether the file tree is being (re)loaded.
    @Default(false) bool isLoadingTree,

    /// The opened editor tabs, in display order.
    @Default(<EditorTab>[]) List<EditorTab> openTabs,

    /// The index of the active tab, `-1` when no file is open.
    @Default(-1) int activeTabIndex,

    /// Whether the active tab can undo its last edit.
    @Default(false) bool canUndo,

    /// Whether the active tab can redo its last undone edit.
    @Default(false) bool canRedo,

    /// The cursor line of the active tab (1-based).
    @Default(1) int cursorLine,

    /// The cursor column of the active tab (1-based).
    @Default(1) int cursorCol,

    /// The problems the language server or the compiler reported.
    @Default(<DiagnosticItem>[]) List<DiagnosticItem> diagnostics,

    /// Whether the Markdown live preview replaces the code editor.
    @Default(false) bool isMarkdownPreviewActive,

    /// The id of the active editor color theme.
    @Default('github_dark') String currentTheme,

    /// The font size of the editor in points.
    @Default(14.0) double fontSize,

    /// The Flutter font family of the editor text.
    @Default(kAppMonoFontFamily) String fontFamily,

    /// The toggles of the editor features (line numbers, folding, ...).
    @Default(kDefaultEditorFeatures) Map<String, bool> features,

    /// The status of the language server.
    @Default(LspStatus.stopped) LspStatus lspStatus,

    /// Whether a language server restart is currently in flight.
    @Default(false) bool isRestartingLsp,

    /// The message of the last failed language server operation.
    String? lspErrorMessage,

    /// Whether dotfiles are hidden in the file tree and the quick open list.
    @Default(true) bool hideDotfiles,

    /// The directories that are expanded in the file tree.
    ///
    /// It is part of the persisted workspace session, so a project reopens with
    /// the same folders expanded.
    @Default(<String>{}) Set<String> expandedFolders,

    /// Directories whose children are currently being fetched lazily.
    @Default(<String>{}) Set<String> loadingDirectories,

    /// A counter that changes whenever the controller notifies its listeners
    /// without changing a value.
    ///
    /// The tab entries of [openTabs] are mutable, so marking a tab dirty does
    /// not change the fields of the state. Riverpod drops an equal state, so
    /// the revision is bumped to make the notification observable.
    @Default(0) int revision,
  }) = _EditorState;

  /// The file tree that is shown: dotfiles are removed when [hideDotfiles] is
  /// set.
  List<FileEntry> get visibleFileTree =>
      hideDotfiles ? _filterDotfiles(fileTree) : fileTree;

  /// The active tab, `null` when no file is open.
  EditorTab? get activeTab =>
      (activeTabIndex >= 0 && activeTabIndex < openTabs.length)
      ? openTabs[activeTabIndex]
      : null;
}

/// Seam signature for loading one project's persisted workspace session.
typedef WorkspaceLoadFn = Future<WorkspaceState?> Function({
  required String projectRoot,
});

/// Seam signature for persisting one project's workspace session.
typedef WorkspaceSaveFn = Future<void> Function({
  required String projectRoot,
  required WorkspaceState state,
});

/// Seam signature for clearing one project's persisted workspace session.
typedef WorkspaceClearFn = Future<void> Function({required String projectRoot});

/// Seam signature for clearing every project's persisted workspace session.
typedef ClearAllWorkspacesFn = Future<BigInt> Function();

/// Injectable loader used by [EditorController.restoreWorkspace].
@Riverpod(keepAlive: true)
WorkspaceLoadFn workspaceLoadFn(Ref ref) => editor_api.loadWorkspace;

/// Injectable saver used by [EditorController.saveWorkspace].
@Riverpod(keepAlive: true)
WorkspaceSaveFn workspaceSaveFn(Ref ref) => editor_api.saveWorkspace;

/// Injectable clearer used by [EditorController.resetWorkspace].
@Riverpod(keepAlive: true)
WorkspaceClearFn workspaceClearFn(Ref ref) => editor_api.clearWorkspace;

/// Injectable master clearer used by Storage & Advanced settings.
@Riverpod(keepAlive: true)
ClearAllWorkspacesFn clearAllWorkspacesFn(Ref ref) =>
    editor_api.clearAllWorkspaces;

/// Monotonic counter bumped whenever all persisted workspace state is cleared.
///
/// Live keep-alive [EditorController] instances listen to this counter to
/// cancel pending save timers and avoid immediately re-writing cleared state
/// on dispose without silently discarding unsaved edits in open buffers.
@Riverpod(keepAlive: true)
class WorkspaceResetEpoch extends _$WorkspaceResetEpoch {
  @override
  int build() => 0;

  /// Notifies every active editor controller that saved sessions were wiped.
  void bump() => state += 1;
}

/// Deep value equality check for [WorkspaceState] snapshots.
///
/// The FRB-generated `WorkspaceState.==` uses reference equality for lists,
/// so snapshot deduplication compares list elements explicitly.
bool _sameWorkspaceState(WorkspaceState a, WorkspaceState b) =>
    a.activeFile == b.activeFile &&
    a.cursor.line == b.cursor.line &&
    a.cursor.column == b.cursor.column &&
    listEquals(a.openedFiles, b.openedFiles) &&
    listEquals(a.expandedFolders, b.expandedFolders);

/// State and logic controller for the RustDroid CodeForge Code Editor
/// subsystem.
///
/// The provider is a family keyed by the project root: every opened project
/// has its own editor session (tabs, cursor, diagnostics). It is kept alive
/// across the editor pages of a project, so reopening the editor restores the
/// in-memory session; the workspace file persists it across app runs.
///
/// The language server is not started by [build]: starting it touches the
/// state, and the state must not be modified while a widget builds. The
/// editor page starts it from a post frame callback ([initLsp]).
@Riverpod(keepAlive: true)
class EditorController extends _$EditorController {
  /// Debounce timer of the workspace session persistence.
  RestartableTimer? _workspaceSaveTimer;

  /// Debounce timers of the LSP `didChange` notifications, by file path.
  final Map<String, RestartableTimer> _lspChangeTimers =
      <String, RestartableTimer>{};

  /// The latest text of a pending LSP change, by file path.
  final Map<String, String> _pendingLspText = <String, String>{};

  /// The last observed document text per open tab, so cursor-only listener
  /// callbacks do not spam `didChange` or clear compiler diagnostics.
  final Map<String, String> _lastTabText = <String, String>{};

  /// Debounce timer for live Rust LSP completion requests.
  RestartableTimer? _completionTimer;

  /// Debounce timer for document highlight requests on cursor moves.
  RestartableTimer? _highlightTimer;

  /// Debounce timer for inlay hints and semantic token refreshes.
  RestartableTimer? _decorationsTimer;

  /// Sequence number for discarding stale async completion responses.
  int _completionRequestSeq = 0;

  /// The failure reason of the last [formatDocument] call, if any.
  String? _lastFormatError;

  /// Whether the last [formatDocument] call succeeded with no changes needed.
  bool _lastFormatUnchanged = false;

  /// In-flight LSP startup future so concurrent callers wait on one handshake.
  Future<void>? _lspInitFuture;

  /// Periodic status refresh timer while LSP is active.
  Timer? _lspPollTimer;

  /// The diagnostics stream of the current language server process.
  StreamSubscription<LspDiagnosticsUpdate>? _lspDiagnosticsSubscription;

  /// Identifies the current diagnostics subscription.
  ///
  /// A late `done` of a replaced stream must not clear the diagnostics of the
  /// new server.
  int _lspDiagnosticsGeneration = 0;

  /// The latest complete diagnostics snapshot of each file, keyed by project
  /// path.
  final Map<String, List<DiagnosticItem>> _lspDiagnostics =
      <String, List<DiagnosticItem>>{};

  /// The diagnostics of the last compiler build.
  List<DiagnosticItem> _compilerDiagnostics = const <DiagnosticItem>[];

  /// Whether the workspace session was restored already.
  bool _workspaceRestored = false;

  /// Whether [restoreWorkspace] is currently replaying saved tabs/selection.
  ///
  /// Suppresses redundant [_scheduleWorkspaceSave] calls during restore.
  bool _isRestoringWorkspace = false;

  /// Last snapshot known to be persisted in the central `redb` store.
  WorkspaceState? _lastPersistedSnapshot;

  /// Set after a global "Clear All Workspace State" action so exiting an
  /// already-open editor does not immediately repopulate cleared state until
  /// the user performs another structural editor action.
  bool _suppressNextFlush = false;

  /// Captured persistence seams so [ref.onDispose] never reads `ref`.
  WorkspaceLoadFn _loadWorkspaceFn = editor_api.loadWorkspace;
  WorkspaceSaveFn _saveWorkspaceFn = editor_api.saveWorkspace;
  WorkspaceClearFn _clearWorkspaceFn = editor_api.clearWorkspace;

  /// Whether the controller was disposed; async work must not touch it
  /// afterwards.
  bool _isDisposed = false;

  /// The last published state.
  ///
  /// The cleanup in [ref.onDispose] cannot read the state of the notifier any
  /// more, so it works on this snapshot instead.
  EditorState? _lastState;

  /// The project root, mirrored for the cleanup in [ref.onDispose].
  String _projectRoot = '';

  @override
  EditorState build(String projectRoot) {
    // A kept alive provider can build again after it was invalidated, the
    // resources of the previous build are gone at that point.
    _projectRoot = projectRoot;
    _isDisposed = false;
    _workspaceRestored = false;
    _isRestoringWorkspace = false;
    _lastPersistedSnapshot = null;
    _suppressNextFlush = false;
    _workspaceSaveTimer?.cancel();
    _workspaceSaveTimer = null;
    _loadWorkspaceFn = ref.read(workspaceLoadFnProvider);
    _saveWorkspaceFn = ref.read(workspaceSaveFnProvider);
    _clearWorkspaceFn = ref.read(workspaceClearFnProvider);
    ref.listen<int>(workspaceResetEpochProvider, (_, _) {
      _workspaceSaveTimer?.cancel();
      _workspaceSaveTimer = null;
      _lastPersistedSnapshot = null;
      _suppressNextFlush = true;
    });
    ref.onDispose(_handleDispose);

    const EditorState initialState = EditorState();
    _lastState = initialState;
    return initialState;
  }

  // Getters mirroring the state, so the widgets and the page can read the
  // editor through the notifier without rebuilding on every field.

  /// The workspace file tree with the dotfile filtering applied.
  List<FileEntry> get fileTree => state.visibleFileTree;

  /// Whether the file tree is being (re)loaded.
  bool get isLoadingTree => state.isLoadingTree;

  /// The opened editor tabs, in display order.
  List<EditorTab> get openTabs => state.openTabs;

  /// The index of the active tab, `-1` when no file is open.
  int get activeTabIndex => state.activeTabIndex;

  /// The active tab, `null` when no file is open.
  EditorTab? get activeTab => state.activeTab;

  /// Whether the active tab can undo its last edit.
  bool get canUndo => state.canUndo;

  /// Whether the active tab can redo its last undone edit.
  bool get canRedo => state.canRedo;

  /// The cursor line of the active tab (1-based).
  int get cursorLine => state.cursorLine;

  /// The cursor column of the active tab (1-based).
  int get cursorCol => state.cursorCol;

  /// The problems the language server or the compiler reported.
  List<DiagnosticItem> get diagnostics => state.diagnostics;

  /// Whether the Markdown live preview replaces the code editor.
  bool get isMarkdownPreviewActive => state.isMarkdownPreviewActive;

  /// The id of the active editor color theme.
  String get currentTheme => state.currentTheme;

  /// The font size of the editor in points.
  double get fontSize => state.fontSize;

  /// The toggles of the editor features.
  Map<String, bool> get features => state.features;

  /// The status of the language server.
  LspStatus get lspStatus => state.lspStatus;

  /// Whether a language server restart is currently in flight.
  ///
  /// The UI uses this flag to disable the restart / stop commands and to show
  /// a progress indicator while the server is being replaced.
  bool get isRestartingLsp => state.isRestartingLsp;

  /// Message describing the last failed language server operation.
  ///
  /// It is `null` when the last operation succeeded. The message is meant to
  /// be shown to the user as-is.
  String? get lspErrorMessage => state.lspErrorMessage;

  /// Message describing why the last [formatDocument] call failed, if any.
  String? get lastFormatError => _lastFormatError;

  /// Whether the last [formatDocument] call succeeded because the file was
  /// already formatted.
  bool get lastFormatUnchanged => _lastFormatUnchanged;

  /// Applies [transform] to the current state and publishes the result.
  ///
  /// Async work can finish after the provider was disposed: the transform is
  /// skipped then, so it never reads the state of a disposed notifier.
  void _update(EditorState Function(EditorState state) transform) {
    if (_isDisposed) return;
    final EditorState next = transform(state);
    _lastState = next;
    state = next;
  }

  /// Notifies the listeners without changing a value.
  ///
  /// The revision is bumped: the state classes have value equality, so an
  /// otherwise identical state would be dropped by Riverpod.
  void _notify() =>
      _update((state) => state.copyWith(revision: state.revision + 1));

  /// The directories that are expanded in the file tree.
  Set<String> get expandedFolders => state.expandedFolders;

  /// Directories whose children have been loaded in the current session.
  final Set<String> _loadedDirectories = <String>{};

  /// The initial directory depth loaded by [loadFileTree].
  static const int _initialTreeDepth = 4;

  /// Marks [path] as expanded or collapsed in the file tree.
  ///
  /// The set is part of the persisted workspace session: the change is saved
  /// with the same debounce as the other editor interactions.
  void setFolderExpanded(String path, bool expanded) {
    if (state.expandedFolders.contains(path) == expanded) return;
    final Set<String> next = <String>{...state.expandedFolders};
    if (expanded) {
      next.add(path);
    } else {
      next.remove(path);
    }
    _update((state) => state.copyWith(expandedFolders: next));
    _scheduleWorkspaceSave();
    if (expanded && !_loadedDirectories.contains(path)) {
      unawaited(loadDirectoryChildren(path));
    }
  }

  /// Collapses every expanded directory in the file tree.
  void collapseAllFolders() {
    if (state.expandedFolders.isEmpty) return;
    _update((state) => state.copyWith(expandedFolders: const <String>{}));
    _scheduleWorkspaceSave();
  }

  /// Updates whether dotfiles are hidden in the file tree immediately.
  void setHideDotfiles(bool hide) {
    if (state.hideDotfiles == hide) return;
    _update((state) => state.copyWith(hideDotfiles: hide));
  }

  /// Selects all text in the active tab.
  void selectAll() {
    final tab = state.activeTab;
    if (tab == null || !tab.hasController) return;
    tab.controller.selectAll();
  }

  /// Initial load of the project workspace directory tree.
  Future<void> loadFileTree() async {
    _update((state) => state.copyWith(isLoadingTree: true));
    List<FileEntry>? entries;
    try {
      entries = await editor_api.listDirTree(
        dirPath: projectRoot,
        maxDepth: BigInt.from(_initialTreeDepth),
      );
      _loadedDirectories.clear();
      _recordLoadedDirs(entries, depth: 0, maxDepth: _initialTreeDepth);
    } catch (e) {
      _log.warning('Failed to load file tree: $e');
    } finally {
      _update(
        (state) => state.copyWith(
          fileTree: entries ?? state.fileTree,
          isLoadingTree: false,
        ),
      );
    }
  }

  void _recordLoadedDirs(
    List<FileEntry> entries, {
    required int depth,
    required int maxDepth,
  }) {
    if (depth >= maxDepth) return;
    for (final entry in entries) {
      if (entry.kind case FileEntryKind_Dir(:final children)) {
        _loadedDirectories.add(entry.path);
        _recordLoadedDirs(children, depth: depth + 1, maxDepth: maxDepth);
      }
    }
  }

  /// Lazily loads the children of [dirPath] when expanding past the initial
  /// tree depth, allowing arbitrarily deep codebases without truncation.
  Future<void> loadDirectoryChildren(String dirPath) async {
    if (state.loadingDirectories.contains(dirPath)) return;
    _update(
      (state) => state.copyWith(
        loadingDirectories: <String>{...state.loadingDirectories, dirPath},
      ),
    );
    try {
      final children = await editor_api.listDirTree(
        dirPath: dirPath,
        maxDepth: BigInt.from(1),
      );
      _loadedDirectories.add(dirPath);
      _recordLoadedDirs(children, depth: 0, maxDepth: 1);
      final updated = _replaceDirectoryChildren(
        state.fileTree,
        dirPath,
        children,
      );
      _update((state) => state.copyWith(fileTree: updated));
    } catch (e) {
      _log.warning('Failed to load directory $dirPath: $e');
    } finally {
      final nextLoading = <String>{...state.loadingDirectories}
        ..remove(dirPath);
      _update((state) => state.copyWith(loadingDirectories: nextLoading));
    }
  }

  List<FileEntry> _replaceDirectoryChildren(
    List<FileEntry> entries,
    String targetPath,
    List<FileEntry> newChildren,
  ) {
    return entries
        .map((entry) {
          if (entry.kind case FileEntryKind_Dir(:final children)) {
            if (entry.path == targetPath) {
              return FileEntry(
                name: entry.name,
                path: entry.path,
                kind: FileEntryKind.dir(children: newChildren),
              );
            }
            if (targetPath.startsWith('${entry.path}/')) {
              return FileEntry(
                name: entry.name,
                path: entry.path,
                kind: FileEntryKind.dir(
                  children: _replaceDirectoryChildren(
                    children,
                    targetPath,
                    newChildren,
                  ),
                ),
              );
            }
          }
          return entry;
        })
        .toList(growable: false);
  }

  /// Restore the persisted editor session of the project.
  ///
  /// Reopens the saved tabs (skipping files that no longer exist), selects the
  /// saved active file and restores the cursor position. Returns `true` when
  /// at least one file was reopened, so the caller can fall back to opening a
  /// default file for a project without a session.
  Future<bool> restoreWorkspace() async {
    if (_workspaceRestored) return state.openTabs.isNotEmpty;
    _workspaceRestored = true;
    _isRestoringWorkspace = true;
    try {
      final WorkspaceState? workspace = await _loadWorkspaceFn(
        projectRoot: projectRoot,
      );
      if (workspace == null) return false;

      // Normalize expanded folders to match what `_persistWorkspace` stores so
      // an unchanged restored session is skipped on save.
      final List<String> sortedFolders = <String>[...workspace.expandedFolders]
        ..sort();
      _lastPersistedSnapshot = WorkspaceState(
        openedFiles: List<String>.of(workspace.openedFiles),
        activeFile: workspace.activeFile,
        cursor: workspace.cursor,
        expandedFolders: sortedFolders,
      );

      // The folders come back even when no file could be reopened: the tree
      // of the project is still the one the user left.
      _update(
        (state) => state.copyWith(expandedFolders: sortedFolders.toSet()),
      );

      var restored = 0;
      for (final String path in workspace.openedFiles) {
        if (!File(path).existsSync()) continue;
        await openFile(path);
        restored++;
      }
      if (restored == 0) return false;

      final String? activeFile = workspace.activeFile;
      if (activeFile != null) {
        final int index = state.openTabs.indexWhere(
          (tab) => tab.path == activeFile,
        );
        if (index != -1) switchTab(index);
      }
      if (workspace.cursor.line > 0) {
        _update(
          (state) => state.copyWith(
            cursorLine: workspace.cursor.line,
            cursorCol: workspace.cursor.column,
          ),
        );
        goToLine(workspace.cursor.line);
      }
      _notify();
      return true;
    } catch (e) {
      _log.warning('Failed to restore workspace: $e');
      return false;
    } finally {
      _isRestoringWorkspace = false;
    }
  }

  /// Flushes the editor session of the project if it changed since the last
  /// persisted snapshot.
  Future<void> saveWorkspace() async {
    if (_isDisposed) return;
    _workspaceSaveTimer?.cancel();
    _workspaceSaveTimer = null;
    await _persistWorkspace(projectRoot, state);
  }

  /// Builds the normalized persistence snapshot of [snapshot].
  WorkspaceState _snapshotOf(EditorState snapshot) => WorkspaceState(
    openedFiles: snapshot.openTabs.map((tab) => tab.path).toList(),
    activeFile: snapshot.activeTab?.path,
    cursor: TextPosition(line: snapshot.cursorLine, column: snapshot.cursorCol),
    expandedFolders: snapshot.expandedFolders.toList()..sort(),
  );

  /// Writes [snapshot] as the session of the project at [projectRoot] when it
  /// differs from [_lastPersistedSnapshot].
  ///
  /// It does not touch the notifier, so it is safe to run from the cleanup in
  /// [ref.onDispose].
  Future<void> _persistWorkspace(
    String projectRoot,
    EditorState snapshot,
  ) async {
    if (_suppressNextFlush) return;
    final WorkspaceState candidate = _snapshotOf(snapshot);
    final WorkspaceState? previous = _lastPersistedSnapshot;
    if (previous != null && _sameWorkspaceState(previous, candidate)) {
      return;
    }
    try {
      await _saveWorkspaceFn(projectRoot: projectRoot, state: candidate);
      _lastPersistedSnapshot = candidate;
    } catch (e) {
      _log.warning('Failed to save workspace: $e');
    }
  }

  /// Debounce duration for coalescing bursts of structural workspace changes.
  static const Duration _workspaceSaveDebounce = Duration(seconds: 2);

  /// Schedule a debounced workspace save for structural changes (tabs,
  /// expanded folders, renames).
  ///
  /// Cursor-only moves and keystrokes do not call this; the latest cursor is
  /// flushed alongside structural saves, page disposal, and app lifecycle
  /// pause/inactive/detach events.
  void _scheduleWorkspaceSave() {
    if (_isDisposed || _isRestoringWorkspace) return;
    _suppressNextFlush = false;
    final RestartableTimer? timer = _workspaceSaveTimer;
    if (timer != null && timer.isActive) {
      timer.reset();
      return;
    }
    _workspaceSaveTimer = RestartableTimer(_workspaceSaveDebounce, () {
      if (_isDisposed) return;
      unawaited(saveWorkspace());
    });
  }

  /// Sends the document change after the typing settled.
  ///
  /// One notification per keystroke would flood the language server with
  /// full-document changes; the latest text is sent once the user paused.
  void _scheduleLspChange(String path, String text) {
    if (_isDisposed) return;
    _pendingLspText[path] = text;
    final RestartableTimer? timer = _lspChangeTimers[path];
    if (timer != null && timer.isActive) {
      timer.reset();
      return;
    }
    _lspChangeTimers[path] = RestartableTimer(
      const Duration(milliseconds: 250),
      () => unawaited(_flushLspChange(path)),
    );
  }

  /// Sends the pending change of [path] now, if there is one.
  ///
  /// The returned future completes when the notification was handed to the
  /// bridge: a save or a close awaits it, so the server never sees the close
  /// before the last change.
  Future<void> _flushLspChange(String path) async {
    _lspChangeTimers.remove(path)?.cancel();
    final String? text = _pendingLspText.remove(path);
    if (text == null) return;
    try {
      await lsp_api.lspDidChange(filePath: path, text: text);
    } catch (error) {
      _log.warning(
        'Could not send the change of $path to the language server: $error',
      );
    }
  }

  /// Subscribes to the diagnostics of the current server process.
  ///
  /// The stream ends when that server stops or crashes. Every new process
  /// needs a new subscription, so this is called after each start.
  void _subscribeLspDiagnostics() {
    final StreamSubscription<LspDiagnosticsUpdate>? previous =
        _lspDiagnosticsSubscription;
    _lspDiagnosticsSubscription = null;
    if (previous != null) unawaited(previous.cancel());
    final int generation = ++_lspDiagnosticsGeneration;
    _lspDiagnosticsSubscription = lsp_api.streamLspDiagnostics().listen(
      (LspDiagnosticsUpdate update) {
        if (_isDisposed || generation != _lspDiagnosticsGeneration) return;
        _applyLspDiagnostics(update);
      },
      onError: (Object _) => _endLspDiagnostics(generation),
      onDone: () => _endLspDiagnostics(generation),
      cancelOnError: true,
    );
  }

  /// Cancels the diagnostics stream and optionally forgets its snapshots.
  void _unsubscribeLspDiagnostics({bool clear = true}) {
    _lspDiagnosticsGeneration++;
    final StreamSubscription<LspDiagnosticsUpdate>? subscription =
        _lspDiagnosticsSubscription;
    _lspDiagnosticsSubscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (clear && _lspDiagnostics.isNotEmpty) {
      _lspDiagnostics.clear();
      _recomputeDiagnostics();
    }
  }

  void _endLspDiagnostics(int generation) {
    if (_isDisposed || generation != _lspDiagnosticsGeneration) return;
    _lspDiagnosticsSubscription = null;
    _lspDiagnosticsGeneration++;
    _lspDiagnostics.clear();
    _recomputeDiagnostics();
  }

  void _applyLspDiagnostics(LspDiagnosticsUpdate update) {
    final String path = _resolveProjectPath(update.filePath);
    _lspDiagnostics[path] = update.diagnostics
        .map(
          (LspDiagnostic i) => DiagnosticItem(
            fromLine: i.range.start.line,
            toLine: i.range.end.line,
            fromCol: i.range.start.column,
            toCol: i.range.end.column,
            severity: _severityName(i.severity),
            message: i.message,
            filePath: path,
            source: i.source,
            code: i.code,
          ),
        )
        .toList(growable: false);
    _recomputeDiagnostics();
  }

  /// Merges the compiler and language server diagnostics into the state.
  void _recomputeDiagnostics() {
    final List<DiagnosticItem> merged = <DiagnosticItem>[
      ..._compilerDiagnostics,
      for (final List<DiagnosticItem> items in _lspDiagnostics.values) ...items,
    ];
    final EditorTab? tab = state.activeTab;
    if (tab != null) _applyDiagnosticsToTab(tab, merged);
    _update(
      (state) => state.copyWith(
        diagnostics: List<DiagnosticItem>.unmodifiable(merged),
      ),
    );
  }

  /// Starts periodic status refresh while the server is active.
  void _startLspPolling() {
    _lspPollTimer?.cancel();
    _lspPollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_isDisposed) {
        _lspPollTimer?.cancel();
        return;
      }
      unawaited(_refreshLspHealthAndDiagnostics());
    });
  }

  void _stopLspPolling() {
    _lspPollTimer?.cancel();
    _lspPollTimer = null;
  }

  Future<void> _refreshLspHealthAndDiagnostics() async {
    if (_isDisposed) return;
    final previous = state.lspStatus;
    final current = await _queryLspStatus(previous);
    if (_isDisposed) return;
    if (current != previous) {
      _update((state) => state.copyWith(lspStatus: current));
      if (current == LspStatus.ready) {
        await _reopenRustDocuments();
      } else if (current == LspStatus.stopped || current == LspStatus.crashed) {
        _stopLspPolling();
        _unsubscribeLspDiagnostics();
      }
    }
  }

  /// Sends the last change and closes [path] in the language server.
  Future<void> _closeLspDocument(String path) async {
    await _flushLspChange(path);
    try {
      await lsp_api.lspDidClose(filePath: path);
    } catch (_) {}
  }

  /// Cancels every pending change (the documents are closed).
  void _cancelLspChanges() {
    for (final RestartableTimer timer in _lspChangeTimers.values) {
      timer.cancel();
    }
    _lspChangeTimers.clear();
    _pendingLspText.clear();
  }

  /// Apply live editor settings directly from [EditorSettingsState], avoiding
  /// any stale read from an in-flight asynchronous [SettingsStore] write.
  void applyEditorSettings(EditorSettingsState settings) {
    _update(
      (state) => state.copyWith(
        features: Map<String, bool>.unmodifiable(<String, bool>{
          ...state.features,
          'lineNumbers': settings.lineNumbers,
          'codeFolding': settings.codeFolding,
          'indentLineStatus': settings.indentGuides,
          'lineWrap': settings.wordWrap,
          'activeLine': settings.activeLine,
          'bracketMatching': settings.bracketMatching,
          'highlightWhitespace': settings.highlightWhitespace,
          'autocompletion': settings.autocomplete,
          'autoCloseBrackets': settings.autoCloseBrackets,
        }),
        hideDotfiles: settings.hideDotfiles,
      ),
    );
  }

  /// Apply live appearance settings (theme, font size, font family).
  void applyAppearanceSettings({
    required String themeId,
    required double fontSize,
    required String fontFamily,
  }) {
    _update(
      (state) => state.copyWith(
        currentTheme: themeId,
        fontSize: fontSize,
        fontFamily: monoFamilyFor(fontFamily),
      ),
    );
  }

  /// Apply live rust-analyzer decoration toggles.
  void applyRustAnalyzerFeatures({
    required bool inlayHints,
    required bool semanticTokens,
  }) {
    _update(
      (state) => state.copyWith(
        features: Map<String, bool>.unmodifiable(<String, bool>{
          ...state.features,
          'inlayHints': inlayHints,
          'semanticTokens': semanticTokens,
        }),
      ),
    );
  }

  /// Apply the persisted editor preferences to the feature toggles.
  void applyPersistedFeatures(SettingsStore store) {
    applyEditorSettings(
      EditorSettingsState(
        lineNumbers: store.lineNumbers,
        codeFolding: store.codeFolding,
        indentGuides: store.indentGuides,
        bracketMatching: store.bracketMatching,
        highlightWhitespace: store.highlightWhitespace,
        wordWrap: store.wordWrap,
        autocomplete: store.autocomplete,
        hideDotfiles: store.hideDotfiles,
        activeLine: store.activeLine,
        autoCloseBrackets: store.autoCloseBrackets,
      ),
    );
    applyRustAnalyzerFeatures(
      inlayHints: store.raInlayHintsEnable,
      semanticTokens: store.raSemanticTokensEnable,
    );
    _update(
      (state) => state.copyWith(
        fontSize: store.editorFontSize,
        fontFamily: monoFamilyFor(store.fontFamily),
      ),
    );
  }

  /// Open a file at [filePath] into the editor.
  Future<void> openFile(String filePath) async {
    final existingIndex = state.openTabs.indexWhere(
      (tab) => tab.path == filePath,
    );
    if (existingIndex != -1) {
      switchTab(existingIndex);
      return;
    }

    try {
      final content = await editor_api.readFile(filePath: filePath);
      final filename = filePath.split('/').last;
      final language = editor_api.detectLanguage(fileName: filename);

      final newTab = EditorTab(
        path: filePath,
        filename: filename,
        content: content,
        language: language,
      );

      _lastTabText[newTab.path] = newTab.content;
      _attachTabListeners(newTab);

      _update(
        (state) => state.copyWith(
          openTabs: List<EditorTab>.unmodifiable(<EditorTab>[
            ...state.openTabs,
            newTab,
          ]),
          activeTabIndex: state.openTabs.length,
          cursorLine: 1,
          cursorCol: 1,
          isMarkdownPreviewActive: false,
          canUndo: newTab.undoRedoController.canUndo,
          canRedo: newTab.undoRedoController.canRedo,
        ),
      );

      if (newTab.isRust && state.lspStatus.isReady) {
        try {
          await lsp_api.lspDidOpen(filePath: newTab.path, text: newTab.content);
        } catch (_) {}
      }

      _notify();
      _scheduleWorkspaceSave();
    } catch (e) {
      _log.warning('Failed to open file $filePath: $e');
    }
  }

  void _attachTabListeners(EditorTab tab) {
    if (tab.hasController) {
      tab.controller.addListener(() {
        if (_isDisposed) return;
        int cursorOffset = 0;
        try {
          final length = tab.controller.length;
          cursorOffset = tab.controller.selection.extentOffset.clamp(0, length);
          final line = tab.controller.getLineAtOffset(cursorOffset);
          final lineStartOffset = tab.controller.findLineStart(cursorOffset);
          final col = cursorOffset - lineStartOffset;
          onCursorMoved(line + 1, col + 1);
        } catch (_) {}

        final currentText = tab.controller.text;
        final previousText = _lastTabText[tab.path];
        if (previousText == currentText) {
          return;
        }
        _lastTabText[tab.path] = currentText;

        final isDirtyNow = currentText != tab.originalContent;
        if (tab.isDirty != isDirtyNow) {
          tab.isDirty = isDirtyNow;
          _notify();
        }

        if (tab.isRust) {
          // Editing invalidates stale compiler build diagnostics for this file.
          clearCompilerDiagnosticsForFile(tab.path);
          _scheduleLspChange(tab.path, currentText);
          _scheduleLiveCompletions(
            tab,
            currentText,
            previousText ?? '',
            cursorOffset,
          );
          if (currentText.length > (previousText?.length ?? 0) &&
              cursorOffset > 0) {
            final ch = currentText[cursorOffset - 1];
            if (ch == '(' || ch == ',') {
              unawaited(refreshSignatureHelp(tab, currentText, cursorOffset));
            } else if (ch == ')') {
              try {
                tab.controller.signatureNotifier.value = null;
              } catch (_) {}
            }
          }
          _scheduleDecorationsRefresh(tab);
        }
      });
    }

    tab.undoRedoController.addListener(() {
      _syncUndoRedoState(tab);
    });
  }

  void _syncUndoRedoState(EditorTab? tab) {
    _update(
      (state) => state.copyWith(
        canUndo: tab?.undoRedoController.canUndo ?? false,
        canRedo: tab?.undoRedoController.canRedo ?? false,
      ),
    );
  }

  /// Switch the active tab to [index].
  void switchTab(int index) {
    if (index < 0 || index >= state.openTabs.length) return;
    if (index == state.activeTabIndex) return;

    _clearActiveSuggestions();
    final tab = state.openTabs[index];
    _update(
      (state) => state.copyWith(
        activeTabIndex: index,
        cursorLine: tab.cursorLine,
        cursorCol: tab.cursorCol,
        isMarkdownPreviewActive: false,
      ),
    );
    _syncUndoRedoState(tab);

    _applyDiagnosticsToTab(tab, state.diagnostics);
    _notify();
    _scheduleWorkspaceSave();
  }

  /// Close the tab at [index].
  void closeTab(int index) {
    if (index < 0 || index >= state.openTabs.length) return;

    final closedTab = state.openTabs[index];
    _lastTabText.remove(closedTab.path);
    if (index == state.activeTabIndex) _clearActiveSuggestions();
    final bool hadLspDiagnostics =
        _lspDiagnostics.remove(_resolveProjectPath(closedTab.path)) != null;
    if (closedTab.isRust) {
      // The last change is sent before the document is closed; the order is
      // awaited inside the helper.
      unawaited(_closeLspDocument(closedTab.path));
    }
    closedTab.dispose();

    final remaining = <EditorTab>[...state.openTabs]..removeAt(index);
    var activeIndex = state.activeTabIndex;
    var cursorLine = state.cursorLine;
    var cursorCol = state.cursorCol;
    var markdownPreview = state.isMarkdownPreviewActive;
    EditorTab? current;
    var syncUndoRedo = false;

    if (remaining.isEmpty) {
      activeIndex = -1;
      cursorLine = 1;
      cursorCol = 1;
      markdownPreview = false;
      syncUndoRedo = true;
    } else if (index < activeIndex) {
      // Closing a tab before the active tab shifts the active tab left by one.
      activeIndex -= 1;
      current = remaining[activeIndex];
      cursorLine = current.cursorLine;
      cursorCol = current.cursorCol;
      syncUndoRedo = true;
    } else if (activeIndex >= remaining.length) {
      activeIndex = remaining.length - 1;
      current = remaining[activeIndex];
      cursorLine = current.cursorLine;
      cursorCol = current.cursorCol;
      markdownPreview = false;
      syncUndoRedo = true;
    } else if (index == activeIndex) {
      current = remaining[activeIndex];
      cursorLine = current.cursorLine;
      cursorCol = current.cursorCol;
      markdownPreview = false;
      syncUndoRedo = true;
    }

    _update(
      (state) => state.copyWith(
        openTabs: List<EditorTab>.unmodifiable(remaining),
        activeTabIndex: activeIndex,
        cursorLine: cursorLine,
        cursorCol: cursorCol,
        isMarkdownPreviewActive: markdownPreview,
      ),
    );
    if (syncUndoRedo) _syncUndoRedoState(current);
    if (hadLspDiagnostics) _recomputeDiagnostics();
    if (current != null) _applyDiagnosticsToTab(current, state.diagnostics);
    _notify();
    _scheduleWorkspaceSave();
  }

  /// Save the current active file to disk.
  ///
  /// Returns `true` when the file was written successfully.
  Future<bool> saveCurrentFile() async {
    final tab = state.activeTab;
    if (tab == null) return false;

    try {
      final textToSave = tab.content;
      await editor_api.writeFile(filePath: tab.path, content: textToSave);
      tab.originalContent = textToSave;
      tab.isDirty = false;
      if (tab.isRust) {
        await _flushLspChange(tab.path);
        await lsp_api.lspDidSave(filePath: tab.path);
      }
      _notify();
      return true;
    } catch (e) {
      _log.warning('Failed to save file ${tab.path}: $e');
      return false;
    }
  }

  /// Save all dirty opened files to disk.
  ///
  /// Returns `true` when every dirty file was saved successfully.
  Future<bool> saveAllFiles() async {
    var allSaved = true;
    for (final tab in state.openTabs) {
      if (tab.isDirty) {
        try {
          final textToSave = tab.content;
          await editor_api.writeFile(filePath: tab.path, content: textToSave);
          tab.originalContent = textToSave;
          tab.isDirty = false;
          if (tab.isRust) {
            await _flushLspChange(tab.path);
            await lsp_api.lspDidSave(filePath: tab.path);
          }
        } catch (e) {
          allSaved = false;
          _log.warning('Failed to save file ${tab.path}: $e');
        }
      }
    }
    _notify();
    return allSaved;
  }

  /// Handle external text change.
  void onTextChanged(String filename, String newText) {
    final tab = state.activeTab;
    if (tab != null &&
        (tab.filename == filename || tab.path.endsWith(filename))) {
      tab.content = newText;
      tab.isDirty = true;
      if (tab.isRust) {
        _scheduleLspChange(tab.path, newText);
      }
      _notify();
    }
  }

  // --- LSP Client Integrations ---

  /// Start the language server for the current project.
  ///
  /// The native bridge is not reachable in every environment (unit tests for
  /// example), therefore failures never propagate out of this method: they
  /// are reported through [lspErrorMessage] and reflected by [lspStatus].
  ///
  /// Concurrent calls share the same in-flight startup future so tabs are
  /// reopened once after the handshake completes.
  Future<void> initLsp() {
    final inFlight = _lspInitFuture;
    if (inFlight != null) return inFlight;

    final future = _runInitLsp();
    _lspInitFuture = future;
    return future.whenComplete(() {
      if (identical(_lspInitFuture, future)) {
        _lspInitFuture = null;
      }
    });
  }

  Future<void> _runInitLsp() async {
    try {
      await lsp_api.startLspServer(projectRoot: projectRoot);
      _subscribeLspDiagnostics();
      final status = await _queryLspStatus(LspStatus.starting);
      _update(
        (state) => state.copyWith(lspStatus: status, lspErrorMessage: null),
      );
      if (status == LspStatus.ready) {
        await _reopenRustDocuments();
        _startLspPolling();
      } else if (status == LspStatus.starting) {
        _startLspPolling();
      } else {
        _unsubscribeLspDiagnostics();
      }
    } catch (e) {
      _log.warning('Failed to initialize LSP: $e');
      _unsubscribeLspDiagnostics();
      // The native error is kept: it names the missing component and the
      // place that installs it, which the generic message would lose.
      final cleaned = _cleanBridgeError(e);
      _update(
        (state) => state.copyWith(
          lspErrorMessage: 'Failed to start the language server: $cleaned',
          lspStatus: LspStatus.crashed,
        ),
      );
    }
  }

  /// Restart the language server for the current project.
  ///
  /// The restart is implemented in Dart as "stop, then start" because the
  /// frozen FRB surface only exposes [lsp_api.startLspServer] and
  /// [lsp_api.stopLspServer]. The documents that are currently open are
  /// re-published to the freshly started server so code intelligence keeps
  /// working after the restart.
  ///
  /// Returns `true` when the server was restarted and `false` when the
  /// operation failed. This method never throws: failures are reported through
  /// [lspErrorMessage] and reflected by [lspStatus].
  Future<bool> restartLspServer() async {
    if (state.isRestartingLsp) return false;

    _update(
      (state) => state.copyWith(
        isRestartingLsp: true,
        lspErrorMessage: null,
        lspStatus: LspStatus.starting,
      ),
    );

    try {
      await lsp_api.stopLspServer();
      _unsubscribeLspDiagnostics();
      _update((state) => state.copyWith(lspStatus: LspStatus.stopped));

      await lsp_api.startLspServer(projectRoot: projectRoot);
      _subscribeLspDiagnostics();
      final status = await _queryLspStatus(LspStatus.starting);
      _update((state) => state.copyWith(lspStatus: status));
      if (status == LspStatus.crashed || status == LspStatus.stopped) {
        _stopLspPolling();
        _unsubscribeLspDiagnostics();
        _update(
          (state) => state.copyWith(
            lspErrorMessage:
                'The language server failed to start (status: ${status.name}).',
          ),
        );
        return false;
      }
      await _reopenRustDocuments();
      _startLspPolling();
      return true;
    } catch (e) {
      _stopLspPolling();
      _unsubscribeLspDiagnostics();
      _log.warning('Failed to restart the language server: $e');
      _update(
        (state) => state.copyWith(
          lspErrorMessage: 'Failed to restart the language server: $e',
          lspStatus: LspStatus.crashed,
        ),
      );
      return false;
    } finally {
      _update((state) => state.copyWith(isRestartingLsp: false));
    }
  }

  /// Stop the language server.
  ///
  /// Returns `true` when the server was stopped and `false` when the
  /// operation failed. This method never throws: failures are reported through
  /// [lspErrorMessage] and reflected by [lspStatus].
  Future<bool> stopLspServer() async {
    if (state.isRestartingLsp) return false;

    _stopLspPolling();
    _unsubscribeLspDiagnostics();
    _update((state) => state.copyWith(lspErrorMessage: null));
    try {
      await lsp_api.stopLspServer();
      final status = await _queryLspStatus(LspStatus.stopped);
      _update((state) => state.copyWith(lspStatus: status));
      return status == LspStatus.stopped;
    } catch (e) {
      _log.warning('Failed to stop the language server: $e');
      _update(
        (state) => state.copyWith(
          lspErrorMessage: 'Failed to stop the language server.',
          lspStatus: LspStatus.crashed,
        ),
      );
      return false;
    }
  }

  /// Query the native language server status.
  ///
  /// Falls back to [fallback] when the native bridge is unavailable, which
  /// happens for example in unit tests where the Rust library is not loaded.
  Future<LspStatus> _queryLspStatus(LspStatus fallback) async {
    try {
      final status = await lsp_api.getLspStatus();
      return status.isEmpty ? fallback : LspStatus.fromNative(status);
    } catch (e) {
      _log.warning('Failed to query the language server status: $e');
      return fallback;
    }
  }

  /// Re-publish the open Rust documents to a freshly started server.
  ///
  /// The native client keeps the list of open documents in memory, so a
  /// restart drops it and the documents have to be opened again.
  Future<void> _reopenRustDocuments() async {
    for (final tab in state.openTabs) {
      if (!tab.isRust) continue;
      try {
        await lsp_api.lspDidOpen(filePath: tab.path, text: tab.content);
      } catch (e) {
        _log.warning('Failed to reopen ${tab.path} in the language server: $e');
      }
    }
  }

  Future<List<LspCompletionItem>> fetchCompletions(int line, int col) async {
    final tab = state.activeTab;
    if (tab == null) return [];
    try {
      if (tab.isRust) {
        await _flushLspChange(tab.path);
      }
      return await lsp_api.lspRequestCompletions(
        filePath: tab.path,
        line: line,
        col: col,
      );
    } catch (e) {
      return [];
    }
  }

  /// Requests LSP completions at the active tab's current cursor position.
  Future<List<LspCompletionItem>> requestCompletionsAtCursor() =>
      fetchCompletions(state.cursorLine, state.cursorCol);

  /// Requests live LSP completions at the current cursor and pushes them into
  /// the active editor tab's suggestion popup.
  Future<void> triggerCompletionsAtCursor() async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !tab.hasController) return;
    if (!(state.features['autocompletion'] ?? true)) return;
    if (!state.lspStatus.isReady) return;
    final text = tab.controller.text;
    final cursor = tab.controller.selection.extentOffset.clamp(0, text.length);
    final prefix = _wordPrefixBefore(text, cursor);
    await _runLiveCompletionRequest(tab, text, cursor, prefix);
  }

  /// Clears any active completion popup on the current tab and cancels pending
  /// completion requests.
  void _clearActiveSuggestions() {
    _completionTimer?.cancel();
    _completionRequestSeq++;
    final tab = state.activeTab;
    if (tab != null && tab.hasController) {
      try {
        if (tab.controller.suggestionsNotifier.value != null) {
          tab.controller.suggestionsNotifier.value = null;
        }
      } catch (_) {}
    }
  }

  /// Schedules a debounced LSP completion lookup after a text insertion on a
  /// Rust tab.
  void _scheduleLiveCompletions(
    EditorTab tab,
    String currentText,
    String previousText,
    int cursorOffset,
  ) {
    if (!(state.features['autocompletion'] ?? true) ||
        !state.lspStatus.isReady ||
        !identical(state.activeTab, tab)) {
      return;
    }

    // Only auto-trigger when text was inserted (not deleted).
    if (currentText.length <= previousText.length || cursorOffset <= 0) {
      _clearActiveSuggestions();
      return;
    }

    final triggerChar = currentText[cursorOffset - 1];
    final isTrigger = _isLspCompletionTrigger(triggerChar);
    final prefix = _wordPrefixBefore(currentText, cursorOffset);
    if (!isTrigger && prefix.isEmpty) {
      _clearActiveSuggestions();
      return;
    }

    final timer = _completionTimer;
    if (timer != null && timer.isActive) {
      timer.reset();
    } else {
      _completionTimer = RestartableTimer(
        const Duration(milliseconds: 120),
        () {
          if (_isDisposed || !identical(state.activeTab, tab)) return;
          if (!tab.hasController) return;
          final liveText = tab.controller.text;
          final liveCursor = tab.controller.selection.extentOffset.clamp(
            0,
            liveText.length,
          );
          final livePrefix = _wordPrefixBefore(liveText, liveCursor);
          if (liveCursor <= 0) {
            _clearActiveSuggestions();
            return;
          }
          final lastChar = liveText[liveCursor - 1];
          if (!_isLspCompletionTrigger(lastChar) && livePrefix.isEmpty) {
            _clearActiveSuggestions();
            return;
          }
          unawaited(
            _runLiveCompletionRequest(tab, liveText, liveCursor, livePrefix),
          );
        },
      );
    }
  }

  Future<void> _runLiveCompletionRequest(
    EditorTab tab,
    String text,
    int cursorOffset,
    String prefix,
  ) async {
    final seq = ++_completionRequestSeq;
    final (line, col) = _lineColForOffset(text, cursorOffset);
    final items = await fetchCompletions(line, col);
    if (_isDisposed || seq != _completionRequestSeq) return;
    if (!identical(state.activeTab, tab) || !tab.hasController) return;

    final mapped = buildCodeForgeCompletions(items, prefix);
    try {
      tab.controller.suggestionsNotifier.value = mapped.isEmpty ? null : mapped;
    } catch (_) {}
  }

  /// Inserts a completion item at the current cursor position, replacing any
  /// identifier prefix immediately before the caret while preserving undo
  /// history.
  void insertCompletion(LspCompletionItem item) {
    final tab = state.activeTab;
    if (tab == null) return;
    final cleaned = cleanCompletionInsertText(item);
    if (cleaned.isEmpty) return;
    if (!tab.hasController) return;
    try {
      final ctrl = tab.controller;
      final text = ctrl.text;
      final cursor = ctrl.selection.extentOffset.clamp(0, text.length);
      var start = cursor;
      while (start > 0 && _isIdentChar(text.codeUnitAt(start - 1))) {
        start--;
      }
      ctrl.replaceRange(start, cursor, cleaned);
      _lastTabText[tab.path] = ctrl.text;
      tab.isDirty = ctrl.text != tab.originalContent;
      if (tab.isRust) {
        clearCompilerDiagnosticsForFile(tab.path);
        _scheduleLspChange(tab.path, ctrl.text);
      }
      _notify();
    } catch (_) {
      insertSymbol(cleaned);
    }
  }

  /// Converts Rust-side [LspCompletionItem]s into `code_forge` [LspCompletion]
  /// entries filtered and ranked by [prefix].
  ///
  /// [LspCompletion.label] holds the display label from rust-analyzer, while
  /// `completionItem['insertText']` holds the clean insertable text used by
  /// `RustDroidCodeForgeController.acceptSuggestion`.
  @visibleForTesting
  static List<LspCompletion> buildCodeForgeCompletions(
    List<LspCompletionItem> items,
    String prefix, {
    int maxItems = 40,
  }) {
    final lowerPrefix = prefix.toLowerCase();
    final scored = <(int rank, int len, String key, LspCompletion entry)>[];
    final seen = <String>{};

    for (final item in items) {
      final insertText = cleanCompletionInsertText(item);
      if (insertText.isEmpty) continue;
      final rawLabel = item.label;
      final lowerInsert = insertText.toLowerCase();
      final lowerLabel = rawLabel.toLowerCase();

      int rank;
      if (lowerPrefix.isEmpty) {
        rank = 0;
      } else if (insertText.startsWith(prefix)) {
        rank = 0;
      } else if (lowerInsert.startsWith(lowerPrefix)) {
        rank = 1;
      } else if (lowerLabel.startsWith(lowerPrefix)) {
        rank = 2;
      } else if (lowerInsert.contains(lowerPrefix)) {
        rank = 3;
      } else if (lowerLabel.contains(lowerPrefix)) {
        rank = 4;
      } else {
        continue;
      }

      // Skip suggesting the exact word already typed unless it expands to
      // something richer (e.g. a macro/function with parens).
      if (lowerPrefix.isNotEmpty && insertText == prefix) continue;

      final dedupeKey = '$rawLabel|$insertText';
      if (!seen.add(dedupeKey)) continue;

      scored.add((
        rank,
        insertText.length,
        lowerInsert,
        LspCompletion(
          label: rawLabel,
          itemType: _toCodeForgeCompletionType(item.kind),
          completionItem: <String, dynamic>{
            'detail': item.detail,
            'documentation': item.documentation,
            'insertText': insertText,
          },
        ),
      ));
    }

    scored.sort((a, b) {
      final byRank = a.$1.compareTo(b.$1);
      if (byRank != 0) return byRank;
      final byLen = a.$2.compareTo(b.$2);
      if (byLen != 0) return byLen;
      return a.$3.compareTo(b.$3);
    });

    return scored.take(maxItems).map((e) => e.$4).toList(growable: false);
  }

  /// Extracts clean, plain insertable text from an [LspCompletionItem].
  @visibleForTesting
  static String cleanCompletionInsertText(LspCompletionItem item) {
    final raw = (item.insertText != null && item.insertText!.isNotEmpty)
        ? item.insertText!
        : item.label
              .replaceAll(RegExp(r'\(…\)$'), '()')
              .replaceAll(RegExp(r'\(\.\.\.\)$'), '()');
    return raw
        .replaceAll(RegExp(r'\$\{\d+:([^}]*)\}'), r'$1')
        .replaceAll(RegExp(r'\$\d+'), '');
  }

  static CompletionItemType _toCodeForgeCompletionType(
    LspCompletionKind kind,
  ) => switch (kind) {
    LspCompletionKind.text => CompletionItemType.text,
    LspCompletionKind.method => CompletionItemType.method,
    LspCompletionKind.function => CompletionItemType.function,
    LspCompletionKind.constructor => CompletionItemType.constructor,
    LspCompletionKind.field => CompletionItemType.field,
    LspCompletionKind.variable => CompletionItemType.variable,
    LspCompletionKind.class_ => CompletionItemType.class_,
    LspCompletionKind.interface_ => CompletionItemType.interface,
    LspCompletionKind.module => CompletionItemType.module,
    LspCompletionKind.property => CompletionItemType.property,
    LspCompletionKind.unit => CompletionItemType.unit,
    LspCompletionKind.value => CompletionItemType.value_,
    LspCompletionKind.enum_ => CompletionItemType.enum_,
    LspCompletionKind.keyword => CompletionItemType.keyword,
    LspCompletionKind.snippet => CompletionItemType.snippet,
    LspCompletionKind.color => CompletionItemType.color,
    LspCompletionKind.file => CompletionItemType.file,
    LspCompletionKind.reference => CompletionItemType.reference,
    LspCompletionKind.folder => CompletionItemType.folder,
    LspCompletionKind.enumMember => CompletionItemType.enumMember,
    LspCompletionKind.constant => CompletionItemType.constant,
    LspCompletionKind.struct => CompletionItemType.struct,
    LspCompletionKind.event => CompletionItemType.event,
    LspCompletionKind.operator_ => CompletionItemType.operator,
    LspCompletionKind.typeParameter => CompletionItemType.typeParameter,
  };

  static bool _isLspCompletionTrigger(String ch) =>
      ch == '.' ||
      ch == ':' ||
      ch == '(' ||
      ch == "'" ||
      _isIdentChar(ch.codeUnitAt(0));

  static String _wordPrefixBefore(String text, int cursorOffset) {
    final safeCursor = cursorOffset.clamp(0, text.length);
    var start = safeCursor;
    while (start > 0 && _isIdentChar(text.codeUnitAt(start - 1))) {
      start--;
    }
    return text.substring(start, safeCursor);
  }

  static (int line, int col) _lineColForOffset(String text, int offset) {
    final safe = offset.clamp(0, text.length);
    var line = 1;
    var lastNewline = -1;
    for (var i = 0; i < safe; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        lastNewline = i;
      }
    }
    return (line, (safe - lastNewline));
  }

  static bool _isIdentChar(int unit) =>
      (unit >= 0x30 && unit <= 0x39) || // 0-9
      (unit >= 0x41 && unit <= 0x5A) || // A-Z
      (unit >= 0x61 && unit <= 0x7A) || // a-z
      unit == 0x5F; // _

  static String _cleanBridgeError(Object error) {
    final text = error.toString();
    return text.replaceFirst(RegExp(r'^AnyhowException\((.*)\)$'), r'$1');
  }

  Future<String> fetchFormatting() async {
    final tab = state.activeTab;
    if (tab == null) return '';
    try {
      if (tab.isRust) {
        await _flushLspChange(tab.path);
      }
      return await lsp_api.lspRequestFormatting(filePath: tab.path);
    } catch (e) {
      _lastFormatError = _cleanBridgeError(e);
      return '';
    }
  }

  /// Returns all diagnostics on the active tab overlapping 1-based `(line, col)`,
  /// including normalized zero-width end-of-line syntax error ranges.
  List<DiagnosticItem> diagnosticsAtPosition(int line, int col) {
    final tab = state.activeTab;
    if (tab == null) return const <DiagnosticItem>[];
    final lines = tab.hasController
        ? tab.controller.text.split('\n')
        : tab.content.split('\n');
    return findDiagnosticsAtPosition(
      state.diagnostics,
      tab.path,
      lines,
      line,
      col,
    );
  }

  /// Pure helper matching diagnostics against a 1-based `(line, col)` position
  /// using the same normalized ranges drawn by `code_forge`.
  @visibleForTesting
  List<DiagnosticItem> findDiagnosticsAtPosition(
    List<DiagnosticItem> all,
    String tabPath,
    List<String> lines,
    int line,
    int col,
  ) {
    final targetLine = line - 1;
    final targetCol = col - 1;
    final hits = <DiagnosticItem>[];
    for (final diag in all) {
      if (diag.filePath != null && !_samePath(diag.filePath!, tabPath)) {
        continue;
      }
      final range = normalizeDiagnosticRangeForEditor(diag, lines);
      final start = range['start'] as Map<String, int>;
      final end = range['end'] as Map<String, int>;
      final sl = start['line']!;
      final sc = start['character']!;
      final el = end['line']!;
      final ec = end['character']!;
      if (targetLine < sl || targetLine > el) continue;
      if (sl == el) {
        if (targetCol >= sc && targetCol <= ec) hits.add(diag);
      } else if (targetLine == sl) {
        if (targetCol >= sc) hits.add(diag);
      } else if (targetLine == el) {
        if (targetCol <= ec) hits.add(diag);
      } else {
        hits.add(diag);
      }
    }
    return hits;
  }

  /// Fetches hover markdown at 1-based `(line, col)` on the active Rust tab.
  Future<LspHoverInfo?> fetchHover(int line, int col) async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) return null;
    try {
      await _flushLspChange(tab.path);
      return await lsp_api.lspRequestHover(
        filePath: tab.path,
        line: line,
        col: col,
      );
    } catch (_) {
      return null;
    }
  }

  /// Fetches quick fixes/refactors for [diags] around 1-based `(line, col)`.
  Future<List<LspCodeAction>> fetchCodeActions(
    List<DiagnosticItem> diags,
    int line,
    int col,
  ) async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) {
      return const <LspCodeAction>[];
    }
    try {
      await _flushLspChange(tab.path);
      final range = diags.isNotEmpty
          ? TextRange(
              start: TextPosition(
                line: diags.first.fromLine,
                column: diags.first.fromCol,
              ),
              end: TextPosition(
                line: diags.first.toLine,
                column: diags.first.toCol,
              ),
            )
          : TextRange(
              start: TextPosition(line: line, column: col),
              end: TextPosition(line: line, column: col),
            );
      final lspDiags = diags
          .map(
            (d) => LspDiagnostic(
              filePath: tab.path,
              range: TextRange(
                start: TextPosition(line: d.fromLine, column: d.fromCol),
                end: TextPosition(line: d.toLine, column: d.toCol),
              ),
              severity: d.isError
                  ? LspDiagnosticSeverity.error
                  : (d.isWarning
                        ? LspDiagnosticSeverity.warning
                        : LspDiagnosticSeverity.information),
              message: d.message,
              source: d.source,
              code: d.code,
            ),
          )
          .toList(growable: false);
      return await lsp_api.lspRequestCodeActions(
        filePath: tab.path,
        range: range,
        diagnostics: lspDiags,
      );
    } catch (_) {
      return const <LspCodeAction>[];
    }
  }

  /// Applies a code action's workspace edits cleanly across open tabs & disk.
  Future<bool> applyCodeAction(LspCodeAction action) =>
      applyWorkspaceEdits(action.edits);

  /// Applies reverse-sorted [LspFileEdit]s across open tabs (preserving undo)
  /// and unopened files on disk.
  Future<bool> applyWorkspaceEdits(List<LspFileEdit> fileEdits) async {
    if (fileEdits.isEmpty) return false;
    var applied = false;
    for (final fileEdit in fileEdits) {
      if (fileEdit.edits.isEmpty) continue;
      final targetPath = _resolveProjectPath(fileEdit.filePath);
      final openIdx = state.openTabs.indexWhere(
        (t) => _samePath(t.path, targetPath),
      );
      if (openIdx != -1) {
        final tab = state.openTabs[openIdx];
        final baseText = tab.hasController ? tab.controller.text : tab.content;
        final updated = applyLspTextEditsToString(baseText, fileEdit.edits);
        if (updated == null || updated == baseText) continue;
        if (tab.hasController) {
          final ctrl = tab.controller;
          final prevSel = ctrl.selection;
          ctrl.replaceRange(0, ctrl.length, updated);
          ctrl.selection = TextSelection(
            baseOffset: prevSel.baseOffset.clamp(0, ctrl.length),
            extentOffset: prevSel.extentOffset.clamp(0, ctrl.length),
          );
          _lastTabText[tab.path] = updated;
        } else {
          tab.content = updated;
          _lastTabText[tab.path] = updated;
        }
        tab.isDirty = updated != tab.originalContent;
        if (tab.isRust) {
          clearCompilerDiagnosticsForFile(tab.path);
          _scheduleLspChange(tab.path, updated);
        }
        applied = true;
      } else {
        try {
          final diskText = await editor_api.readFile(filePath: targetPath);
          final updated = applyLspTextEditsToString(diskText, fileEdit.edits);
          if (updated != null && updated != diskText) {
            await editor_api.writeFile(filePath: targetPath, content: updated);
            applied = true;
          }
        } catch (e) {
          _log.warning('Failed to apply edit to $targetPath: $e');
        }
      }
    }
    if (applied) _notify();
    return applied;
  }

  /// Applies 1-based LSP [edits] to [original] in reverse order.
  @visibleForTesting
  static String? applyLspTextEditsToString(
    String original,
    List<LspTextEdit> edits,
  ) {
    int? offsetOf(int line1, int col1) {
      var line = 1;
      var offset = 0;
      while (line < line1) {
        final nl = original.indexOf('\n', offset);
        if (nl == -1) return null;
        offset = nl + 1;
        line++;
      }
      final nextNl = original.indexOf('\n', offset);
      final lineEnd = nextNl == -1 ? original.length : nextNl;
      return (offset + (col1 - 1)).clamp(offset, lineEnd);
    }

    final resolved = <(int start, int end, String text)>[];
    for (final e in edits) {
      final s = offsetOf(e.range.start.line, e.range.start.column);
      final end = offsetOf(e.range.end.line, e.range.end.column);
      if (s == null || end == null || s > end) return null;
      resolved.add((s, end, e.newText));
    }
    resolved.sort((a, b) {
      final byStart = b.$1.compareTo(a.$1);
      return byStart != 0 ? byStart : b.$2.compareTo(a.$2);
    });
    var out = original;
    for (final edit in resolved) {
      out = out.replaceRange(edit.$1, edit.$2, edit.$3);
    }
    return out;
  }

  /// Requests go-to-definition locations at 1-based `(line, col)`.
  Future<List<LspLocation>> fetchDefinitions(int line, int col) async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) {
      return const <LspLocation>[];
    }
    try {
      await _flushLspChange(tab.path);
      return await lsp_api.lspRequestDefinition(
        filePath: tab.path,
        line: line,
        col: col,
      );
    } catch (_) {
      return const <LspLocation>[];
    }
  }

  /// Requests find-references locations at 1-based `(line, col)`.
  Future<List<LspLocation>> fetchReferences(
    int line,
    int col, {
    bool includeDeclaration = true,
  }) async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) {
      return const <LspLocation>[];
    }
    try {
      await _flushLspChange(tab.path);
      return await lsp_api.lspRequestReferences(
        filePath: tab.path,
        line: line,
        col: col,
        includeDeclaration: includeDeclaration,
      );
    } catch (_) {
      return const <LspLocation>[];
    }
  }

  /// Renames the symbol at 1-based `(line, col)` to [newName].
  Future<bool> renameSymbol(int line, int col, String newName) async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) return false;
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return false;
    try {
      await _flushLspChange(tab.path);
      final edits = await lsp_api.lspRequestRename(
        filePath: tab.path,
        line: line,
        col: col,
        newName: trimmed,
      );
      return await applyWorkspaceEdits(edits);
    } catch (_) {
      return false;
    }
  }

  /// Requests outline symbols for the active Rust file.
  Future<List<LspDocumentSymbol>> fetchDocumentSymbols() async {
    final tab = state.activeTab;
    if (tab == null || !tab.isRust || !state.lspStatus.isReady) {
      return const <LspDocumentSymbol>[];
    }
    try {
      await _flushLspChange(tab.path);
      return await lsp_api.lspRequestDocumentSymbols(filePath: tab.path);
    } catch (_) {
      return const <LspDocumentSymbol>[];
    }
  }

  /// Opens [loc] and moves the cursor to its start position.
  Future<void> openLocation(LspLocation loc) async {
    final path = _resolveProjectPath(loc.filePath);
    if (state.activeTab?.path != path) {
      await openFile(path);
    }
    goToLine(loc.range.start.line, column: loc.range.start.column);
  }

  /// Requests signature help at [cursorOffset] and updates `signatureNotifier`.
  Future<void> refreshSignatureHelp(
    EditorTab tab,
    String text,
    int cursorOffset,
  ) async {
    if (!tab.isRust || !tab.hasController || !state.lspStatus.isReady) return;
    try {
      await _flushLspChange(tab.path);
      final (line, col) = _lineColForOffset(text, cursorOffset);
      final sig = await lsp_api.lspRequestSignatureHelp(
        filePath: tab.path,
        line: line,
        col: col,
      );
      if (_isDisposed || !identical(state.activeTab, tab)) return;
      tab.controller.signatureNotifier.value = sig == null
          ? null
          : LspSignatureHelps(
              activeParameter: sig.activeParameter ?? 0,
              activeSignature: 0,
              documentation: sig.documentation ?? '',
              label: sig.label,
              parameters: sig.parameters
                  .map((p) => <String, dynamic>{'label': p})
                  .toList(growable: false),
            );
    } catch (_) {}
  }

  /// Schedules debounced document occurrence highlights for the active tab.
  void _scheduleHighlightsRefresh() {
    final tab = state.activeTab;
    if (tab == null ||
        !tab.isRust ||
        !tab.hasController ||
        !state.lspStatus.isReady) {
      return;
    }
    final timer = _highlightTimer;
    if (timer != null && timer.isActive) {
      timer.reset();
      return;
    }
    _highlightTimer = RestartableTimer(
      const Duration(milliseconds: 300),
      () async {
        final active = state.activeTab;
        if (_isDisposed ||
            active == null ||
            !active.isRust ||
            !active.hasController ||
            !state.lspStatus.isReady) {
          return;
        }
        try {
          final highlights = await lsp_api.lspRequestDocumentHighlights(
            filePath: active.path,
            line: state.cursorLine,
            col: state.cursorCol,
          );
          if (_isDisposed || !identical(state.activeTab, active)) return;
          active.controller.setDocumentHighlights(
            highlights
                .map(
                  (h) => DocumentHighlight(
                    startLine: (h.range.start.line - 1).clamp(0, 999999),
                    startColumn: (h.range.start.column - 1).clamp(0, 999999),
                    endLine: (h.range.end.line - 1).clamp(0, 999999),
                    endColumn: (h.range.end.column - 1).clamp(0, 999999),
                  ),
                )
                .toList(growable: false),
          );
        } catch (_) {}
      },
    );
  }

  /// Schedules optional semantic tokens & inlay hints refreshes when enabled.
  void _scheduleDecorationsRefresh(EditorTab tab) {
    final wantHints = state.features['inlayHints'] ?? false;
    final wantTokens = state.features['semanticTokens'] ?? false;
    if (!wantHints && !wantTokens) return;
    final timer = _decorationsTimer;
    if (timer != null && timer.isActive) {
      timer.reset();
      return;
    }
    _decorationsTimer = RestartableTimer(
      const Duration(milliseconds: 450),
      () async {
        if (_isDisposed ||
            !identical(state.activeTab, tab) ||
            !tab.hasController ||
            !state.lspStatus.isReady) {
          return;
        }
        if (wantTokens) {
          try {
            final res = await lsp_api.lspRequestSemanticTokens(
              filePath: tab.path,
            );
            if (res != null &&
                !_isDisposed &&
                identical(state.activeTab, tab)) {
              tab.controller.publishSemanticTokens(
                res.tokens
                    .map(
                      (t) => LspSemanticToken(
                        line: t.line,
                        start: t.startChar,
                        length: t.length,
                        typeIndex: t.tokenType,
                        modifierBitmask: t.tokenModifiers,
                        tokenTypeName: t.tokenType < res.legendTypes.length
                            ? res.legendTypes[t.tokenType]
                            : null,
                      ),
                    )
                    .toList(growable: false),
              );
            }
          } catch (_) {}
        }
        if (wantHints) {
          try {
            final lineCount = tab.controller.text.split('\n').length;
            final hints = await lsp_api.lspRequestInlayHints(
              filePath: tab.path,
              startLine: 1,
              endLine: lineCount.clamp(1, 500),
            );
            if (!_isDisposed && identical(state.activeTab, tab)) {
              tab.controller.setInlayHints(
                hints
                    .map(
                      (h) => InlayHint(
                        line: h.position.line - 1,
                        column: h.position.column - 1,
                        text: h.label,
                        kind: h.kind == 2
                            ? InlayHintKind.parameter
                            : InlayHintKind.type,
                      ),
                    )
                    .toList(growable: false),
              );
            }
          } catch (_) {}
        }
      },
    );
  }

  /// Triggers an on-demand `rust-analyzer/runFlycheck`.
  Future<bool> runFlycheck() async {
    if (!state.lspStatus.isReady) return false;
    try {
      await lsp_api.lspRunFlycheck(filePath: state.activeTab?.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  void setDocumentText(String text) {
    final tab = state.activeTab;
    if (tab != null) {
      tab.content = text;
      _notify();
    }
  }

  bool _samePath(String a, String b) {
    final normA = _resolveProjectPath(a);
    final normB = _resolveProjectPath(b);
    return normA == normB;
  }

  String _resolveProjectPath(String filePath) {
    if (filePath.startsWith('/')) return filePath;
    final cleanRoot = projectRoot.endsWith('/')
        ? projectRoot.substring(0, projectRoot.length - 1)
        : projectRoot;
    final cleanRel = filePath.startsWith('./')
        ? filePath.substring(2)
        : filePath;
    return '$cleanRoot/$cleanRel';
  }

  /// Opens the file for [diag] (if known) and jumps to its line and column.
  Future<void> openDiagnostic(DiagnosticItem diag) async {
    final rawPath = diag.filePath;
    if (rawPath != null && rawPath.isNotEmpty) {
      final targetPath = _resolveProjectPath(rawPath);
      if (state.activeTab?.path != targetPath) {
        await openFile(targetPath);
      }
    }
    goToLine(diag.fromLine, column: diag.fromCol);
  }

  /// Handle cursor moved callback.
  ///
  /// Cursor position stays in memory and is persisted on tab switch,
  /// structural workspace saves, page disposal, or app pause/inactive/detach.
  void onCursorMoved(int line, int col) {
    if (_isDisposed) return;
    final tab = state.activeTab;
    if (tab != null) {
      tab.cursorLine = line;
      tab.cursorCol = col;
    }
    _update((state) => state.copyWith(cursorLine: line, cursorCol: col));
    _scheduleHighlightsRefresh();
  }

  /// Handle undo/redo state change callback.
  void onUndoRedoStateChanged(bool canUndo, bool canRedo) {
    _update((state) => state.copyWith(canUndo: canUndo, canRedo: canRedo));
  }

  /// Toggle markdown live preview mode for .md files.
  void toggleMarkdownPreview() {
    _update(
      (state) => state.copyWith(
        isMarkdownPreviewActive: !state.isMarkdownPreviewActive,
      ),
    );
  }

  /// Insert symbol/character into active editor caret.
  void insertSymbol(String symbol) {
    final tab = state.activeTab;
    if (tab == null) return;
    if (tab.hasController) {
      try {
        tab.controller.insertAtCurrentCursor(symbol);
      } catch (_) {}
    }
  }

  /// Trigger Undo action.
  void undo() {
    final tab = state.activeTab;
    if (tab == null || !state.canUndo) return;
    try {
      tab.undoRedoController.undo();
      _syncUndoRedoState(tab);
    } catch (_) {}
  }

  /// Trigger Redo action.
  void redo() {
    final tab = state.activeTab;
    if (tab == null || !state.canRedo) return;
    try {
      tab.undoRedoController.redo();
      _syncUndoRedoState(tab);
    } catch (_) {}
  }

  /// Trigger Code Formatting (LSP / rustfmt).
  ///
  /// Returns `true` when formatting succeeded (including when the document was
  /// already formatted — check [lastFormatUnchanged]). Failures set
  /// [lastFormatError] with the specific cause.
  Future<bool> formatDocument() async {
    _lastFormatError = null;
    _lastFormatUnchanged = false;

    final tab = state.activeTab;
    if (tab == null) {
      _lastFormatError = 'No file is open.';
      return false;
    }
    if (!tab.isRust) {
      _lastFormatError = 'Formatting is only available for Rust files.';
      return false;
    }
    if (!state.lspStatus.isReady) {
      _lastFormatError = 'The language server is not ready.';
      return false;
    }

    final formatted = await fetchFormatting();
    if (formatted.isEmpty) {
      _lastFormatError ??= 'The document could not be formatted.';
      return false;
    }
    if (formatted == tab.content) {
      _lastFormatUnchanged = true;
      return true;
    }

    if (tab.hasController) {
      final ctrl = tab.controller;
      final previousSelection = ctrl.selection;
      ctrl.replaceRange(0, ctrl.length, formatted);
      final maxOffset = ctrl.length;
      ctrl.selection = TextSelection(
        baseOffset: previousSelection.baseOffset.clamp(0, maxOffset),
        extentOffset: previousSelection.extentOffset.clamp(0, maxOffset),
      );
      _lastTabText[tab.path] = formatted;
    } else {
      tab.content = formatted;
      _lastTabText[tab.path] = formatted;
    }
    tab.isDirty = formatted != tab.originalContent;
    _notify();
    return true;
  }

  /// Open Search & Replace panel.
  void openSearch() {
    final tab = state.activeTab;
    if (tab == null) return;
    tab.findController?.toggleActive();
    _notify();
  }

  /// Jump to specified 1-based [line] (and optional 1-based [column]),
  /// scrolling the viewport and moving the caret.
  void goToLine(int line, {int column = 1}) {
    final tab = state.activeTab;
    if (tab == null || !tab.hasController) return;
    try {
      final ctrl = tab.controller;
      final targetLineZero = (line - 1).clamp(0, 999999);
      final targetColZero = (column - 1).clamp(0, 999999);
      // Compute the byte/UTF-16 offset of the target line start.
      final text = ctrl.text;
      var lineIndex = 0;
      var offset = 0;
      while (lineIndex < targetLineZero && offset < text.length) {
        final nextNewline = text.indexOf('\n', offset);
        if (nextNewline == -1) {
          offset = text.length;
          break;
        }
        offset = nextNewline + 1;
        lineIndex++;
      }
      final lineEnd = text.indexOf('\n', offset);
      final maxLineOffset = lineEnd == -1 ? text.length : lineEnd;
      final caretOffset = (offset + targetColZero).clamp(offset, maxLineOffset);
      ctrl.selection = TextSelection.collapsed(offset: caretOffset);
      ctrl.scrollToLine(lineIndex);
      onCursorMoved(lineIndex + 1, (caretOffset - offset) + 1);
    } catch (_) {}
  }

  /// Update active theme across editor.
  void setTheme(String themeName) {
    _update((state) => state.copyWith(currentTheme: themeName));
  }

  /// Update font size across editor.
  void setFontSize(double size) {
    _update((state) => state.copyWith(fontSize: size));
  }

  /// Toggle an editor feature (e.g. lineNumbers, codeFolding, etc.).
  void toggleFeature(String featureName, bool isEnabled) {
    _update(
      (state) => state.copyWith(
        features: Map<String, bool>.unmodifiable(<String, bool>{
          ...state.features,
          featureName: isEnabled,
        }),
      ),
    );
  }

  /// Set diagnostics reported by a compiler build.
  ///
  /// Language server diagnostics are kept separately and merged into the
  /// state, so a build and a server can both contribute without clearing each
  /// other.
  void setDiagnostics(List<DiagnosticItem> items) {
    if (_isDisposed) return;
    _compilerDiagnostics = List<DiagnosticItem>.unmodifiable(items);
    _recomputeDiagnostics();
  }

  /// Drops stale compiler build diagnostics for [filePath] after the user edits
  /// the file.
  void clearCompilerDiagnosticsForFile(String filePath) {
    if (_isDisposed || _compilerDiagnostics.isEmpty) return;
    final filtered = _compilerDiagnostics
        .where(
          (diag) =>
              diag.filePath == null || !_samePath(diag.filePath!, filePath),
        )
        .toList(growable: false);
    if (filtered.length == _compilerDiagnostics.length) return;
    _compilerDiagnostics = List<DiagnosticItem>.unmodifiable(filtered);
    _recomputeDiagnostics();
  }

  /// Normalizes a 1-based [DiagnosticItem] range into a 0-based LSP range map
  /// that `code_forge` will always paint.
  ///
  /// `code_forge` skips drawing a diagnostic when `start.character >= line.length`,
  /// which drops end-of-line zero-width syntax errors such as
  /// `Syntax Error: expected SEMICOLON`. Shifting those back by one character
  /// makes the squiggly visible right where the token is missing.
  @visibleForTesting
  static Map<String, dynamic> normalizeDiagnosticRangeForEditor(
    DiagnosticItem diag,
    List<String> lines,
  ) {
    final maxLine = lines.isEmpty ? 0 : lines.length - 1;
    final startLine = (diag.fromLine - 1).clamp(0, maxLine);
    final endLine = (diag.toLine - 1).clamp(startLine, maxLine);

    final startLineText = lines.isEmpty ? '' : lines[startLine];
    final endLineText = lines.isEmpty ? '' : lines[endLine];

    var startChar = (diag.fromCol - 1).clamp(0, startLineText.length);
    var endChar = (diag.toCol - 1).clamp(0, endLineText.length);

    if (startLine == endLine && startChar >= endChar) {
      if (startLineText.isNotEmpty) {
        if (startChar >= startLineText.length) {
          startChar = startLineText.length - 1;
          endChar = startLineText.length;
        } else {
          endChar = startChar + 1;
        }
      } else {
        startChar = 0;
        endChar = 0;
      }
    }

    return <String, dynamic>{
      'start': <String, int>{'line': startLine, 'character': startChar},
      'end': <String, int>{'line': endLine, 'character': endChar},
    };
  }

  /// Applies only diagnostics belonging to [tab] onto its editor overlay.
  void _applyDiagnosticsToTab(EditorTab tab, List<DiagnosticItem> items) {
    if (!tab.hasController) return;
    try {
      final lines = tab.controller.text.split('\n');
      final matching = items.where(
        (diag) =>
            (diag.isError || diag.isWarning) &&
            (diag.filePath == null || _samePath(diag.filePath!, tab.path)),
      );
      final lspErrors = matching.map((diag) {
        final sev = diag.isError ? 1 : 2;
        return LspErrors(
          severity: sev,
          range: normalizeDiagnosticRangeForEditor(diag, lines),
          message: diag.message,
        );
      }).toList();

      tab.controller.diagnosticsNotifier.value = lspErrors;
    } catch (_) {}
  }

  // --- File Tree Operations ---

  /// Create a new file in [parentDirPath].
  Future<bool> createNewFile(String parentDirPath, String fileName) async {
    final fullPath = '$parentDirPath/$fileName';
    try {
      await editor_api.createFile(filePath: fullPath);
      await loadFileTree();
      await openFile(fullPath);
      return true;
    } catch (e) {
      _log.warning('Failed to create file $fullPath: $e');
      return false;
    }
  }

  /// Create a new directory in [parentDirPath].
  Future<bool> createNewDirectory(String parentDirPath, String dirName) async {
    final fullPath = '$parentDirPath/$dirName';
    try {
      await editor_api.createDirectory(dirPath: fullPath);
      await loadFileTree();
      return true;
    } catch (e) {
      _log.warning('Failed to create directory $fullPath: $e');
      return false;
    }
  }

  /// Rename a path from [oldPath] to [newName].
  Future<bool> renameItem(String oldPath, String newName) async {
    final parts = oldPath.split('/');
    parts.removeLast();
    final newPath = [...parts, newName].join('/');
    try {
      await editor_api.renamePath(oldPath: oldPath, newPath: newPath);
      _rewriteTabPaths(oldPath, newPath);
      await loadFileTree();
      _notify();
      return true;
    } catch (e) {
      _log.warning('Failed to rename $oldPath to $newPath: $e');
      return false;
    }
  }

  /// Move a file or directory [oldPath] into the directory [targetDir].
  Future<bool> moveItem(String oldPath, String targetDir) async {
    final name = oldPath.split('/').last;
    final newPath = '$targetDir/$name';
    if (newPath == oldPath) return true;
    // A directory cannot be moved into itself or one of its descendants.
    if (targetDir == oldPath || targetDir.startsWith('$oldPath/')) {
      return false;
    }
    try {
      await editor_api.renamePath(oldPath: oldPath, newPath: newPath);
      _rewriteTabPaths(oldPath, newPath);
      await loadFileTree();
      _notify();
      return true;
    } catch (e) {
      _log.warning('Failed to move $oldPath to $newPath: $e');
      return false;
    }
  }

  /// Rewrite the open tabs after [oldPath] was renamed or moved to [newPath].
  ///
  /// A tab of the path itself and every tab below it (a moved directory) are
  /// recreated with the new path; the language server is told about the
  /// change for Rust documents.
  void _rewriteTabPaths(String oldPath, String newPath) {
    final tabs = <EditorTab>[...state.openTabs];
    for (int i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      final String? updatedPath;
      if (tab.path == oldPath) {
        updatedPath = newPath;
      } else if (tab.path.startsWith('$oldPath/')) {
        updatedPath = newPath + tab.path.substring(oldPath.length);
      } else {
        updatedPath = null;
      }
      if (updatedPath == null) continue;

      final content = tab.content;
      final isDirty = tab.isDirty;
      final line = tab.cursorLine;
      final col = tab.cursorCol;
      final isRust = tab.isRust;
      final oldTabPath = tab.path;
      _lastTabText.remove(oldTabPath);
      tab.dispose();

      final newName = updatedPath.split('/').last;
      final updatedTab = EditorTab(
        path: updatedPath,
        filename: newName,
        content: content,
        isDirty: isDirty,
        cursorLine: line,
        cursorCol: col,
        language: editor_api.detectLanguage(fileName: newName),
      );
      _lastTabText[updatedPath] = content;
      _attachTabListeners(updatedTab);
      tabs[i] = updatedTab;

      if (isRust) {
        _lspChangeTimers.remove(oldTabPath)?.cancel();
        _pendingLspText.remove(oldTabPath);
        unawaited(_reopenRenamedDocument(oldTabPath, updatedPath, content));
      }
    }
    _update(
      (state) => state.copyWith(openTabs: List<EditorTab>.unmodifiable(tabs)),
    );
    _scheduleWorkspaceSave();
  }

  Future<void> _reopenRenamedDocument(
    String oldPath,
    String newPath,
    String content,
  ) async {
    try {
      await lsp_api.lspDidClose(filePath: oldPath);
    } catch (_) {}
    if (!state.lspStatus.isReady) return;
    try {
      await lsp_api.lspDidOpen(filePath: newPath, text: content);
    } catch (_) {}
  }

  /// Delete a file or directory at [targetPath].
  Future<bool> deleteItem(String targetPath) async {
    try {
      await editor_api.deletePath(path: targetPath);
      final remaining = <EditorTab>[...state.openTabs];
      var activeIndex = state.activeTabIndex;
      final normalizedTarget = targetPath.endsWith('/')
          ? targetPath.substring(0, targetPath.length - 1)
          : targetPath;
      for (var i = remaining.length - 1; i >= 0; i--) {
        final tab = remaining[i];
        final isMatch =
            tab.path == normalizedTarget ||
            tab.path.startsWith('$normalizedTarget/');
        if (!isMatch) continue;
        _lastTabText.remove(tab.path);
        if (tab.isRust) {
          _lspChangeTimers.remove(tab.path)?.cancel();
          _pendingLspText.remove(tab.path);
          unawaited(_closeLspDocument(tab.path));
        }
        tab.dispose();
        remaining.removeAt(i);
        if (i < activeIndex) {
          activeIndex--;
        }
      }
      if (remaining.isEmpty) {
        activeIndex = -1;
      } else if (activeIndex >= remaining.length) {
        activeIndex = remaining.length - 1;
      }
      final current = (activeIndex >= 0 && activeIndex < remaining.length)
          ? remaining[activeIndex]
          : null;
      _update(
        (state) => state.copyWith(
          openTabs: List<EditorTab>.unmodifiable(remaining),
          activeTabIndex: activeIndex,
          cursorLine: current?.cursorLine ?? 1,
          cursorCol: current?.cursorCol ?? 1,
          isMarkdownPreviewActive: current?.isMarkdown == true
              ? state.isMarkdownPreviewActive
              : false,
        ),
      );
      _syncUndoRedoState(current);
      if (current != null) _applyDiagnosticsToTab(current, state.diagnostics);
      await loadFileTree();
      _notify();
      return true;
    } catch (e) {
      _log.warning('Failed to delete $targetPath: $e');
      return false;
    }
  }

  /// Resets the persisted editor session and closes all open tabs.
  Future<bool> resetWorkspace() async {
    _workspaceSaveTimer?.cancel();
    _workspaceSaveTimer = null;
    _lastPersistedSnapshot = null;
    _suppressNextFlush = false;
    _clearActiveSuggestions();
    for (final tab in state.openTabs) {
      _lastTabText.remove(tab.path);
      if (tab.isRust) {
        _lspChangeTimers.remove(tab.path)?.cancel();
        _pendingLspText.remove(tab.path);
        unawaited(_closeLspDocument(tab.path));
      }
      tab.dispose();
    }
    _lspDiagnostics.clear();
    _update(
      (state) => state.copyWith(
        openTabs: const <EditorTab>[],
        activeTabIndex: -1,
        expandedFolders: const <String>{},
        canUndo: false,
        canRedo: false,
        cursorLine: 1,
        cursorCol: 1,
        isMarkdownPreviewActive: false,
        diagnostics: List<DiagnosticItem>.unmodifiable(_compilerDiagnostics),
      ),
    );
    try {
      await _clearWorkspaceFn(projectRoot: projectRoot);
      return true;
    } catch (e) {
      _log.warning('Failed to clear workspace of $projectRoot: $e');
      return false;
    }
  }

  /// Releases the resources of the editor when the provider is disposed.
  ///
  /// This runs inside `ref.onDispose`, where `ref` and `state` must not be
  /// used anymore, so it only touches the mirrored snapshot. It keeps the
  /// cleanup semantics of the previous implementation: the pending debounced
  /// save is flushed and the open tabs are disposed.
  void _handleDispose() {
    _isDisposed = true;
    _workspaceSaveTimer?.cancel();
    _workspaceSaveTimer = null;
    _completionTimer?.cancel();
    _completionTimer = null;
    _highlightTimer?.cancel();
    _highlightTimer = null;
    _decorationsTimer?.cancel();
    _decorationsTimer = null;
    _stopLspPolling();
    _unsubscribeLspDiagnostics(clear: false);
    _cancelLspChanges();
    _lastTabText.clear();

    final EditorState? snapshot = _lastState;
    _lastState = null;
    if (snapshot == null) return;

    unawaited(_persistWorkspace(_projectRoot, snapshot));
    for (final tab in snapshot.openTabs) {
      tab.dispose();
    }
  }
}
