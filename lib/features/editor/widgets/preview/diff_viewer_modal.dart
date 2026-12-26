import 'package:code_forge/code_forge.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/material_ui_localizations.dart';
import '../../../../src/rust/api/git.dart';

import '../../utils/editor_languages.dart';
import '../../utils/editor_themes.dart';

/// Helper to parse git patches and compute diff decorations for CodeForge.
class GitDiffParser {
  /// Parse a unified git diff format patch into visible text and decoration ranges.
  static ({
    String diffText,
    List<(int, int)> addedRanges,
    List<({int afterLine, String content})> removedRanges,
  })
  parsePatch(String rawPatch) {
    final lines = rawPatch.split('\n');
    final addedRanges = <(int, int)>[];
    final removedRanges = <({int afterLine, String content})>[];
    final visibleLines = <String>[];

    int? currentAddedStart;
    int? currentRemovedAfterLine;
    final removedBuffer = StringBuffer();

    void flushAdded() {
      if (currentAddedStart != null) {
        final end = visibleLines.length - 1;
        if (end >= currentAddedStart!) {
          addedRanges.add((currentAddedStart!, end));
        }
        currentAddedStart = null;
      }
    }

    void flushRemoved() {
      if (currentRemovedAfterLine != null && removedBuffer.isNotEmpty) {
        removedRanges.add((
          afterLine: currentRemovedAfterLine!,
          content: removedBuffer.toString(),
        ));
        currentRemovedAfterLine = null;
        removedBuffer.clear();
      }
    }

    for (final rawLine in lines) {
      if (rawLine.startsWith('diff --git') ||
          rawLine.startsWith('index ') ||
          rawLine.startsWith('--- ') ||
          rawLine.startsWith('+++ ')) {
        continue;
      }

      if (rawLine.startsWith('@@')) {
        flushAdded();
        flushRemoved();
        continue;
      }

      if (rawLine.startsWith('-')) {
        flushAdded();
        currentRemovedAfterLine ??= visibleLines.isEmpty
            ? 0
            : visibleLines.length - 1;
        if (removedBuffer.isNotEmpty) removedBuffer.write('\n');
        removedBuffer.write(rawLine.length > 1 ? rawLine.substring(1) : '');
        continue;
      }

      flushRemoved();

      final cleanLine = rawLine.startsWith('+')
          ? (rawLine.length > 1 ? rawLine.substring(1) : '')
          : (rawLine.startsWith(' ') && rawLine.length > 1
                ? rawLine.substring(1)
                : rawLine);

      if (rawLine.startsWith('+')) {
        currentAddedStart ??= visibleLines.length;
        visibleLines.add(cleanLine);
      } else {
        flushAdded();
        visibleLines.add(cleanLine);
      }
    }

    flushAdded();
    flushRemoved();

    return (
      diffText: visibleLines.join('\n'),
      addedRanges: addedRanges,
      removedRanges: removedRanges,
    );
  }

  /// Compute the line diff of [oldText] and [newText] with the Rust core.
  ///
  /// The line diff runs in Rust (`similar`, Patience algorithm): a greedy
  /// in-Dart scan is O(n·m) and misaligns duplicate lines.
  static Future<
    ({
      String diffText,
      List<(int, int)> addedRanges,
      List<({int afterLine, String content})> removedRanges,
    })
  >
  diffFromTexts(String oldText, String newText, {String path = 'file'}) async {
    final GitDiffFile file = await textDiff(
      oldText: oldText,
      newText: newText,
      path: path,
      context: 3,
    );
    return fromNewTextAndHunks(newText, file);
  }

  /// Builds the full [newText] view and derives decoration ranges from the
  /// 1-based hunk line numbers without requesting a giant context window.
  static ({
    String diffText,
    List<(int, int)> addedRanges,
    List<({int afterLine, String content})> removedRanges,
  })
  fromNewTextAndHunks(String newText, GitDiffFile file) {
    final List<String> newLines = newText.split('\n');
    final List<(int, int)> addedRanges = <(int, int)>[];
    final List<({int afterLine, String content})> removedRanges =
        <({int afterLine, String content})>[];

    for (final hunk in file.hunks) {
      int? addedStart;
      int? addedEnd;
      int lastNewLine0 = hunk.new_.start > 0 ? hunk.new_.start - 1 : 0;
      int? removedAfterLine;
      final removedBuffer = StringBuffer();

      void flushAdded() {
        if (addedStart != null && addedEnd != null) {
          addedRanges.add((addedStart!, addedEnd!));
          addedStart = null;
          addedEnd = null;
        }
      }

      void flushRemoved() {
        if (removedAfterLine != null && removedBuffer.isNotEmpty) {
          final int clamped = newLines.isEmpty
              ? 0
              : removedAfterLine!.clamp(0, newLines.length - 1);
          removedRanges.add((
            afterLine: clamped,
            content: removedBuffer.toString(),
          ));
          removedAfterLine = null;
          removedBuffer.clear();
        }
      }

      for (final line in hunk.lines) {
        switch (line.kind) {
          case GitDiffLineKind.context:
            flushAdded();
            flushRemoved();
            if (line.newLineno != null && line.newLineno! > 0) {
              lastNewLine0 = line.newLineno! - 1;
            }
          case GitDiffLineKind.added:
            flushRemoved();
            final int line0 = line.newLineno != null && line.newLineno! > 0
                ? line.newLineno! - 1
                : lastNewLine0;
            lastNewLine0 = line0;
            if (addedStart == null) {
              addedStart = line0;
              addedEnd = line0;
            } else if (line0 == addedEnd! + 1) {
              addedEnd = line0;
            } else {
              flushAdded();
              addedStart = line0;
              addedEnd = line0;
            }
          case GitDiffLineKind.removed:
            flushAdded();
            removedAfterLine ??= lastNewLine0;
            if (removedBuffer.isNotEmpty) removedBuffer.write('\n');
            removedBuffer.write(line.content);
        }
      }

      flushAdded();
      flushRemoved();
    }

    return (
      diffText: newText,
      addedRanges: addedRanges,
      removedRanges: removedRanges,
    );
  }

  /// Turns the structured Rust diff of a file into the text and the ranges
  /// the CodeForge decorations consume.
  static ({
    String diffText,
    List<(int, int)> addedRanges,
    List<({int afterLine, String content})> removedRanges,
  })
  fromRustDiff(GitDiffFile file) {
    final addedRanges = <(int, int)>[];
    final removedRanges = <({int afterLine, String content})>[];
    final visibleLines = <String>[];

    int? currentAddedStart;
    int? currentRemovedAfterLine;
    final removedBuffer = StringBuffer();

    void flushAdded() {
      if (currentAddedStart != null) {
        final end = visibleLines.length - 1;
        if (end >= currentAddedStart!) {
          addedRanges.add((currentAddedStart!, end));
        }
        currentAddedStart = null;
      }
    }

    void flushRemoved() {
      if (currentRemovedAfterLine != null && removedBuffer.isNotEmpty) {
        removedRanges.add((
          afterLine: currentRemovedAfterLine!,
          content: removedBuffer.toString(),
        ));
        currentRemovedAfterLine = null;
        removedBuffer.clear();
      }
    }

    for (final hunk in file.hunks) {
      for (final line in hunk.lines) {
        switch (line.kind) {
          case GitDiffLineKind.context:
            flushAdded();
            flushRemoved();
            visibleLines.add(line.content);
          case GitDiffLineKind.added:
            currentAddedStart ??= visibleLines.length;
            visibleLines.add(line.content);
          case GitDiffLineKind.removed:
            currentRemovedAfterLine ??= visibleLines.isEmpty
                ? 0
                : visibleLines.length - 1;
            if (removedBuffer.isNotEmpty) removedBuffer.write('\n');
            removedBuffer.write(line.content);
        }
      }
    }

    flushAdded();
    flushRemoved();

    return (
      diffText: visibleLines.join('\n'),
      addedRanges: addedRanges,
      removedRanges: removedRanges,
    );
  }
}

/// Modal dialog displaying Git Diff comparisons powered by CodeForge native editor.
class DiffViewerModal extends StatefulWidget {
  final String oldText;
  final String newText;
  final String filename;
  final String themeName;
  final double fontSize;
  final String? patchContent;

  /// Optional precomputed structured diff from the Rust core.
  final GitDiffFile? diffFile;

  /// Whether the raw patch is shown instead of the decorated editor view.
  final bool startWithRawPatch;

  /// Discards the shown changes, `null` when there is nothing to discard.
  ///
  /// The viewer asks for confirmation and closes after the callback ran.
  final Future<void> Function()? onDiscard;

  /// Whether the discarded path is untracked (the file is deleted).
  final bool discardDeletesFile;

  /// Whether the displayed file diff is from the staging index.
  final bool isStaged;

  /// Optional whole-file stage callback.
  final Future<void> Function()? onStage;

  /// Optional whole-file unstage callback.
  final Future<void> Function()? onUnstage;

  /// Optional per-hunk action callback (Stage / Unstage / Discard).
  final Future<bool> Function(int hunkIndex, GitHunkAction action)?
  onHunkAction;

  const DiffViewerModal({
    super.key,
    this.oldText = '',
    this.newText = '',
    required this.filename,
    this.themeName = 'github_dark',
    this.fontSize = 14.0,
    this.patchContent,
    this.diffFile,
    this.startWithRawPatch = false,
    this.onDiscard,
    this.discardDeletesFile = false,
    this.isStaged = false,
    this.onStage,
    this.onUnstage,
    this.onHunkAction,
  });

  static Future<void> show({
    required BuildContext context,
    required String oldText,
    required String newText,
    required String filename,
    String themeName = 'github_dark',
    double fontSize = 14.0,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => DiffViewerModal(
        oldText: oldText,
        newText: newText,
        filename: filename,
        themeName: themeName,
        fontSize: fontSize,
      ),
    );
  }

  /// Displays a structured [GitDiffFile] computed by `git_worktree_diff`.
  static Future<void> showDiffFile({
    required BuildContext context,
    required GitDiffFile diffFile,
    required String title,
    String themeName = 'github_dark',
    double fontSize = 14.0,
    Future<void> Function()? onDiscard,
    bool discardDeletesFile = false,
    bool isStaged = false,
    Future<void> Function()? onStage,
    Future<void> Function()? onUnstage,
    Future<bool> Function(int hunkIndex, GitHunkAction action)? onHunkAction,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => DiffViewerModal(
        filename: title,
        diffFile: diffFile,
        themeName: themeName,
        fontSize: fontSize,
        onDiscard: onDiscard,
        discardDeletesFile: discardDeletesFile,
        isStaged: isStaged,
        onStage: onStage,
        onUnstage: onUnstage,
        onHunkAction: onHunkAction,
      ),
    );
  }

  static Future<void> showPatch({
    required BuildContext context,
    required String patchContent,
    required String title,
    String themeName = 'github_dark',
    double fontSize = 14.0,
    Future<void> Function()? onDiscard,
    bool discardDeletesFile = false,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => DiffViewerModal(
        filename: title,
        patchContent: patchContent,
        themeName: themeName,
        fontSize: fontSize,
        onDiscard: onDiscard,
        discardDeletesFile: discardDeletesFile,
      ),
    );
  }

  @override
  State<DiffViewerModal> createState() => _DiffViewerModalState();
}

class _DiffViewerModalState extends State<DiffViewerModal> {
  bool _isUnified = true;
  bool _showRawPatch = false;
  bool _showHunksView = false;
  bool _hunkBusy = false;
  bool _collapseUnchanged = true;
  final Set<int> _expandedGaps = <int>{};
  List<String>? _cachedUnifiedLines;
  String? _cachedUnifiedText;
  List<_DiffDisplayRow>? _cachedUnifiedRows;
  String? _cachedUnifiedRowsKey;
  List<String>? _cachedPatchLines;
  String? _cachedPatchText;
  List<_DiffDisplayRow>? _cachedPatchRows;
  String? _cachedPatchRowsKey;

  /// The 0-based line indices of the changed lines, in document order.
  List<int> _changeLines = const <int>[];
  int _changeIndex = -1;
  int _addedCount = 0;
  int _removedCount = 0;

  CodeForgeController? _unifiedController;
  CodeForgeController? _oldController;
  CodeForgeController? _newController;

  final UndoRedoController _undoController = UndoRedoController();
  final UndoRedoController _oldUndoController = UndoRedoController();
  final UndoRedoController _newUndoController = UndoRedoController();

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _showRawPatch = widget.startWithRawPatch;
    _showHunksView = widget.diffFile != null && widget.onHunkAction != null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _initControllers(context.semantics);
  }

  void _initControllers(AppSemanticColors semantics) {
    try {
      if (widget.diffFile != null) {
        final parsed = GitDiffParser.fromRustDiff(widget.diffFile!);
        _unifiedController = _decoratedController(
          parsed.diffText,
          parsed,
          semantics,
        );
      } else if (widget.patchContent != null) {
        final parsed = GitDiffParser.parsePatch(widget.patchContent!);
        _unifiedController = _decoratedController(
          parsed.diffText,
          parsed,
          semantics,
        );
      } else {
        // The line diff runs in the Rust core, so it is awaited: the body
        // shows the raw text until the decorated controller is ready.
        _initFromTexts(semantics);

        final oldCtrl = CodeForgeController();
        oldCtrl.readOnly = true;
        oldCtrl.text = widget.oldText;
        _oldController = oldCtrl;

        final newCtrl = CodeForgeController();
        newCtrl.readOnly = true;
        newCtrl.text = widget.newText;
        _newController = newCtrl;
      }
    } catch (_) {
      // Handles uninitialized native bridge in test runner
    }
  }

  Future<void> _initFromTexts(AppSemanticColors semantics) async {
    try {
      final parsed = await GitDiffParser.diffFromTexts(
        widget.oldText,
        widget.newText,
        path: widget.filename,
      );
      if (!mounted) return;
      setState(() {
        _unifiedController = _decoratedController(
          parsed.diffText,
          parsed,
          semantics,
        );
      });
    } catch (_) {
      // Handles uninitialized native bridge in test runner or a failed diff.
    }
  }

  /// A read-only controller with the Git diff decorations of [parsed].
  ///
  /// The controller is disposed when the decorations fail: it would never be
  /// reachable from the widget and would leak.
  CodeForgeController _decoratedController(
    String text,
    parsed,
    AppSemanticColors semantics,
  ) {
    final CodeForgeController controller = CodeForgeController();
    try {
      controller.readOnly = true;
      controller.text = text;
      controller.setGitDiffDecorations(
        addedRanges: parsed.addedRanges,
        removedRanges: parsed.removedRanges,
        addedColor: semantics.added,
        removedColor: semantics.deleted,
        modifiedColor: semantics.info,
      );
      _collectChanges(parsed);
      return controller;
    } catch (_) {
      controller.dispose();
      rethrow;
    }
  }

  /// Collects the navigation lines and the counters of [parsed].
  void _collectChanges(dynamic parsed) {
    final Set<int> lines = <int>{};
    int added = 0;
    for (final (int start, int end) in parsed.addedRanges as List<(int, int)>) {
      added += end - start + 1;
      for (int line = start; line <= end; line++) {
        lines.add(line);
      }
    }
    int removed = 0;
    for (final entry
        in parsed.removedRanges as List<({int afterLine, String content})>) {
      removed += entry.content.split('\n').length;
      lines.add(entry.afterLine + 1);
    }
    _changeLines = lines.toList()..sort();
    _changeIndex = -1;
    _addedCount = added;
    _removedCount = removed;
  }

  /// Jumps to the next (`delta` 1) or previous (`delta` -1) change.
  void _jumpChange(int delta) {
    final CodeForgeController? controller = _unifiedController;
    if (controller == null || _changeLines.isEmpty) return;
    final next = (_changeIndex + delta).clamp(0, _changeLines.length - 1);
    // Collapsed unified mode renders a plain ListView (not CodeForge), so
    // expand to the rich view before scrolling to the change.
    if (_collapseUnchanged && _isUnified && !_showRawPatch && !_showHunksView) {
      setState(() {
        _collapseUnchanged = false;
        _changeIndex = next;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          controller.scrollToLine(_changeLines[next]);
        } catch (_) {}
      });
      return;
    }
    setState(() => _changeIndex = next);
    try {
      controller.scrollToLine(_changeLines[next]);
    } catch (_) {
      // The editor is not mounted yet: the jump is best effort.
    }
  }

  /// Asks for confirmation and discards the shown changes.
  Future<void> _discard() async {
    final Future<void> Function()? onDiscard = widget.onDiscard;
    if (onDiscard == null) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard the changes?'),
        content: Text(
          widget.discardDeletesFile
              ? 'The untracked file ${widget.filename} is deleted. '
                    'This cannot be undone.'
              : 'The staged and unstaged changes of ${widget.filename} are '
                    'discarded. This cannot be undone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await onDiscard();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _unifiedController?.dispose();
    _oldController?.dispose();
    _newController?.dispose();
    _undoController.dispose();
    _oldUndoController.dispose();
    _newUndoController.dispose();
    super.dispose();
  }

  void _toggleUnified() {
    setState(() {
      _isUnified = !_isUnified;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final isNarrow = MediaQuery.sizeOf(context).width < 600;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.filename,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                _changeLines.isNotEmpty
                    ? '+$_addedCount −$_removedCount'
                    : 'Git Diff Comparison',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            if (_changeLines.isNotEmpty) ...<Widget>[
              IconButton(
                tooltip: 'Previous change',
                icon: const Icon(Icons.keyboard_arrow_up_rounded),
                onPressed: () => _jumpChange(-1),
              ),
              IconButton(
                tooltip: 'Next change',
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed: () => _jumpChange(1),
              ),
            ],
            if (widget.diffFile != null && widget.onHunkAction != null)
              IconButton(
                tooltip: _showHunksView ? 'Editor View' : 'Hunks View',
                icon: Icon(
                  _showHunksView
                      ? Icons.code_rounded
                      : Icons.view_stream_outlined,
                ),
                onPressed: () =>
                    setState(() => _showHunksView = !_showHunksView),
              ),
            if (!isNarrow) ...[
              if (widget.patchContent != null)
                TextButton.icon(
                  icon: Icon(
                    _showRawPatch
                        ? Icons.auto_awesome_rounded
                        : Icons.data_object_rounded,
                    size: 18,
                  ),
                  label: Text(_showRawPatch ? 'Decorated View' : 'Raw Patch'),
                  onPressed: () =>
                      setState(() => _showRawPatch = !_showRawPatch),
                ),
              if (widget.patchContent == null && widget.diffFile == null)
                TextButton.icon(
                  icon: Icon(
                    _isUnified
                        ? Icons.view_column_rounded
                        : Icons.view_agenda_rounded,
                    size: 18,
                  ),
                  label: Text(_isUnified ? 'Split View' : 'Unified View'),
                  onPressed: _toggleUnified,
                ),
              if (!_showHunksView)
                TextButton.icon(
                  icon: Icon(
                    _collapseUnchanged
                        ? Icons.unfold_more_rounded
                        : Icons.unfold_less_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _collapseUnchanged ? 'Show context' : 'Collapse context',
                  ),
                  onPressed: () => setState(() {
                    _collapseUnchanged = !_collapseUnchanged;
                    _expandedGaps.clear();
                  }),
                ),
              if (widget.onStage != null)
                TextButton.icon(
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: const Text('Stage'),
                  onPressed: () async {
                    await widget.onStage!();
                    if (mounted) Navigator.of(this.context).pop();
                  },
                ),
              if (widget.onUnstage != null)
                TextButton.icon(
                  icon: const Icon(
                    Icons.remove_circle_outline_rounded,
                    size: 18,
                  ),
                  label: const Text('Unstage'),
                  onPressed: () async {
                    await widget.onUnstage!();
                    if (mounted) Navigator.of(this.context).pop();
                  },
                ),
              if (widget.onDiscard != null)
                TextButton.icon(
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Discard'),
                  onPressed: _discard,
                ),
            ] else ...[
              if (widget.patchContent != null)
                IconButton(
                  tooltip: _showRawPatch ? 'Decorated View' : 'Raw Patch',
                  icon: Icon(
                    _showRawPatch
                        ? Icons.auto_awesome_rounded
                        : Icons.data_object_rounded,
                  ),
                  onPressed: () =>
                      setState(() => _showRawPatch = !_showRawPatch),
                ),
              if (widget.patchContent == null && widget.diffFile == null)
                IconButton(
                  tooltip: _isUnified ? 'Split View' : 'Unified View',
                  icon: Icon(
                    _isUnified
                        ? Icons.view_column_rounded
                        : Icons.view_agenda_rounded,
                  ),
                  onPressed: _toggleUnified,
                ),
              if (!_showHunksView)
                IconButton(
                  tooltip: _collapseUnchanged
                      ? 'Show full context'
                      : 'Collapse unchanged context',
                  icon: Icon(
                    _collapseUnchanged
                        ? Icons.unfold_more_rounded
                        : Icons.unfold_less_rounded,
                  ),
                  onPressed: () => setState(() {
                    _collapseUnchanged = !_collapseUnchanged;
                    _expandedGaps.clear();
                  }),
                ),
              if (widget.onStage != null)
                IconButton(
                  tooltip: 'Stage',
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  onPressed: () async {
                    await widget.onStage!();
                    if (mounted) Navigator.of(this.context).pop();
                  },
                ),
              if (widget.onUnstage != null)
                IconButton(
                  tooltip: 'Unstage',
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                  onPressed: () async {
                    await widget.onUnstage!();
                    if (mounted) Navigator.of(this.context).pop();
                  },
                ),
              if (widget.onDiscard != null)
                IconButton(
                  tooltip: 'Discard',
                  icon: Icon(Icons.undo_rounded, color: colorScheme.error),
                  onPressed: _discard,
                ),
            ],
          ],
        ),
        body: MaterialUiLocalizations(child: _buildBody(context)),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_showHunksView && widget.diffFile != null) {
      return _buildInteractiveHunksView(context, widget.diffFile!);
    }

    // If user requested raw patch view, or controllers not yet initialized
    if (widget.patchContent != null &&
        (_showRawPatch || _unifiedController == null)) {
      return _buildPatchView(context, widget.patchContent!);
    }

    if (_unifiedController == null) {
      return _buildPatchView(
        context,
        '--- a/${widget.filename}\n+++ b/${widget.filename}\n${widget.newText}',
      );
    }

    if (!_isUnified && _oldController != null && _newController != null) {
      return _buildSplitView(context);
    }

    return _buildUnifiedView(context);
  }

  Widget _buildInteractiveHunksView(BuildContext context, GitDiffFile file) {
    final semantics = context.semantics;
    final colorScheme = Theme.of(context).colorScheme;
    if (file.isBinary) {
      return const Center(
        child: Text('Binary file — diff preview unavailable.'),
      );
    }
    if (file.hunks.isEmpty) {
      return const Center(child: Text('No textual hunks in this diff.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: file.hunks.length,
      itemBuilder: (context, hunkIndex) {
        final hunk = file.hunks[hunkIndex];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(10),
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Text(
                      hunk.header,
                      style: monoStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: semantics.info,
                      ),
                    ),
                    if (widget.onHunkAction != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!widget.isStaged) ...[
                            TextButton(
                              onPressed: _hunkBusy
                                  ? null
                                  : () async {
                                      setState(() => _hunkBusy = true);
                                      final ok = await widget.onHunkAction!(
                                        hunkIndex,
                                        GitHunkAction.discard,
                                      );
                                      if (!mounted) return;
                                      setState(() => _hunkBusy = false);
                                      if (ok) Navigator.of(this.context).pop();
                                    },
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: semantics.deleted,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              child: const Text(
                                'Discard Hunk',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            FilledButton.tonal(
                              onPressed: _hunkBusy
                                  ? null
                                  : () async {
                                      setState(() => _hunkBusy = true);
                                      final ok = await widget.onHunkAction!(
                                        hunkIndex,
                                        GitHunkAction.stage,
                                      );
                                      if (!mounted) return;
                                      setState(() => _hunkBusy = false);
                                      if (ok) Navigator.of(this.context).pop();
                                    },
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              child: const Text(
                                'Stage Hunk',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ] else
                            FilledButton.tonal(
                              onPressed: _hunkBusy
                                  ? null
                                  : () async {
                                      setState(() => _hunkBusy = true);
                                      final ok = await widget.onHunkAction!(
                                        hunkIndex,
                                        GitHunkAction.unstage,
                                      );
                                      if (!mounted) return;
                                      setState(() => _hunkBusy = false);
                                      if (ok) Navigator.of(this.context).pop();
                                    },
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              child: const Text(
                                'Unstage Hunk',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in hunk.lines)
                      Container(
                        constraints: const BoxConstraints(minWidth: 320),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 1.5,
                        ),
                        color: switch (line.kind) {
                          GitDiffLineKind.added => semantics.added.withValues(
                            alpha: 0.14,
                          ),
                          GitDiffLineKind.removed =>
                            semantics.deleted.withValues(alpha: 0.14),
                          GitDiffLineKind.context => Colors.transparent,
                        },
                        child: Text(
                          '${switch (line.kind) {
                            GitDiffLineKind.added => '+',
                            GitDiffLineKind.removed => '-',
                            GitDiffLineKind.context => ' ',
                          }}${line.content}',
                          style: monoStyle(
                            fontSize: widget.fontSize - 1.5,
                            color: switch (line.kind) {
                              GitDiffLineKind.added => semantics.added,
                              GitDiffLineKind.removed => semantics.deleted,
                              GitDiffLineKind.context => colorScheme.onSurface,
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUnifiedView(BuildContext context) {
    if (_collapseUnchanged &&
        _changeLines.isNotEmpty &&
        _unifiedController != null) {
      return _buildCollapsedUnifiedText(context);
    }
    final languageMode = EditorLanguages.getLanguageMode(
      filename: widget.filename,
      language: 'rust',
    );
    final editorTheme = EditorThemes.getTheme(widget.themeName);

    return Container(
      color: EditorThemes.getBackgroundColor(widget.themeName),
      child: CodeForge(
        key: const ValueKey('diff-unified-view'),
        controller: _unifiedController!,
        undoController: _undoController,
        language: languageMode,
        editorTheme: editorTheme,
        tabSize: 4,
        codeForgeFeatures: const CodeForgeFeatures(
          lineWrap: false,
          enableFolding: true,
          enableGuideLines: true,
        ),
        codeForgeStyling: CodeForgeStyling(
          textStyle: monoStyle(fontSize: widget.fontSize),
        ),
      ),
    );
  }

  Widget _buildCollapsedUnifiedText(BuildContext context) {
    final text = _unifiedController!.text;
    if (_cachedUnifiedText != text) {
      _cachedUnifiedText = text;
      _cachedUnifiedLines = text.split('\n');
      _cachedUnifiedRows = null;
      _cachedUnifiedRowsKey = null;
    }
    final lines = _cachedUnifiedLines!;
    final semantics = context.semantics;
    final colorScheme = Theme.of(context).colorScheme;
    final key =
        '${identityHashCode(_cachedUnifiedLines)}:${_changeLines.join(',')}:${_collapseUnchanged ? 1 : 0}:${(_expandedGaps.toList()..sort()).join(',')}';
    final changeSet = _changeLines.toSet();
    if (_cachedUnifiedRowsKey != key || _cachedUnifiedRows == null) {
      final displayRows = <_DiffDisplayRow>[];
      if (_collapseUnchanged && lines.isNotEmpty && changeSet.isNotEmpty) {
        final keep = List<bool>.filled(lines.length, false);
        for (final idx in changeSet) {
          if (idx < 0 || idx >= lines.length) continue;
          final start = (idx - 3).clamp(0, lines.length - 1);
          final end = (idx + 3).clamp(0, lines.length - 1);
          for (var j = start; j <= end; j++) {
            keep[j] = true;
          }
        }
        var i = 0;
        var gapId = 0;
        while (i < lines.length) {
          if (keep[i]) {
            displayRows.add(_DiffDisplayRow.line(i, lines[i]));
            i++;
            continue;
          }
          final start = i;
          while (i < lines.length && !keep[i]) {
            i++;
          }
          final count = i - start;
          final id = gapId++;
          if (_expandedGaps.contains(id) || count <= 7) {
            for (var j = start; j < i; j++) {
              displayRows.add(_DiffDisplayRow.line(j, lines[j]));
            }
          } else {
            displayRows.add(_DiffDisplayRow.gap(id, count, start, i - 1));
          }
        }
      } else {
        for (var i = 0; i < lines.length; i++) {
          displayRows.add(_DiffDisplayRow.line(i, lines[i]));
        }
      }
      _cachedUnifiedRows = displayRows;
      _cachedUnifiedRowsKey = key;
    }
    final displayRows = _cachedUnifiedRows!;

    return Container(
      color: EditorThemes.getBackgroundColor(widget.themeName),
      width: double.infinity,
      height: double.infinity,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: displayRows.length,
        itemBuilder: (context, index) {
          final row = displayRows[index];
          if (row.isGap) {
            return InkWell(
              onTap: () => setState(() => _expandedGaps.add(row.gapId!)),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.unfold_more_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Show ${row.gapCount} unchanged lines',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          final lineIndex = row.lineIndex ?? -1;
          final isChanged = changeSet.contains(lineIndex);
          return Container(
            color: isChanged ? semantics.info.withValues(alpha: 0.12) : null,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Text(
              row.text ?? '',
              style: monoStyle(
                fontSize: widget.fontSize,
                color: isChanged ? semantics.info : colorScheme.onSurface,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSplitView(BuildContext context) {
    final languageMode = EditorLanguages.getLanguageMode(
      filename: widget.filename,
      language: 'rust',
    );
    final editorTheme = EditorThemes.getTheme(widget.themeName);
    final theme = Theme.of(context);

    final semantics = context.semantics;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 700;

        final oldPane = Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: semantics.deleted.withValues(alpha: 0.14),
              child: Text(
                'Original (Baseline)',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: semantics.deleted,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Expanded(
              child: CodeForge(
                key: const ValueKey('diff-old-view'),
                controller: _oldController!,
                undoController: _oldUndoController,
                language: languageMode,
                editorTheme: editorTheme,
                tabSize: 4,
                codeForgeFeatures: const CodeForgeFeatures(
                  lineWrap: false,
                  enableFolding: true,
                  enableGuideLines: true,
                ),
                codeForgeStyling: CodeForgeStyling(
                  textStyle: monoStyle(fontSize: widget.fontSize),
                ),
              ),
            ),
          ],
        );

        final newPane = Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: semantics.added.withValues(alpha: 0.14),
              child: Text(
                'Modified (Working Tree)',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: semantics.added,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Expanded(
              child: CodeForge(
                key: const ValueKey('diff-new-view'),
                controller: _newController!,
                undoController: _newUndoController,
                language: languageMode,
                editorTheme: editorTheme,
                tabSize: 4,
                codeForgeFeatures: const CodeForgeFeatures(
                  lineWrap: false,
                  enableFolding: true,
                  enableGuideLines: true,
                ),
                codeForgeStyling: CodeForgeStyling(
                  textStyle: monoStyle(fontSize: widget.fontSize),
                ),
              ),
            ),
          ],
        );

        if (isWide) {
          return Row(
            children: [
              Expanded(child: oldPane),
              const VerticalDivider(width: 1),
              Expanded(child: newPane),
            ],
          );
        } else {
          return Column(
            children: [
              Expanded(child: oldPane),
              const Divider(height: 1),
              Expanded(child: newPane),
            ],
          );
        }
      },
    );
  }

  List<_DiffDisplayRow> _collapsedRows(
    List<String> lines,
    bool Function(String line) isInteresting, {
    int context = 3,
  }) {
    if (!_collapseUnchanged || lines.isEmpty) {
      return <_DiffDisplayRow>[
        for (var i = 0; i < lines.length; i++)
          _DiffDisplayRow.line(i, lines[i]),
      ];
    }
    final keep = List<bool>.filled(lines.length, false);
    for (var i = 0; i < lines.length; i++) {
      if (!isInteresting(lines[i])) continue;
      final start = (i - context).clamp(0, lines.length - 1);
      final end = (i + context).clamp(0, lines.length - 1);
      for (var j = start; j <= end; j++) {
        keep[j] = true;
      }
    }
    // If nothing is interesting, keep everything (small/unknown diff).
    if (!keep.any((v) => v)) {
      return <_DiffDisplayRow>[
        for (var i = 0; i < lines.length; i++)
          _DiffDisplayRow.line(i, lines[i]),
      ];
    }

    final rows = <_DiffDisplayRow>[];
    var i = 0;
    var gapId = 0;
    while (i < lines.length) {
      if (keep[i]) {
        rows.add(_DiffDisplayRow.line(i, lines[i]));
        i++;
        continue;
      }
      final start = i;
      while (i < lines.length && !keep[i]) {
        i++;
      }
      final count = i - start;
      final id = gapId++;
      if (_expandedGaps.contains(id) || count <= (context * 2 + 1)) {
        for (var j = start; j < i; j++) {
          rows.add(_DiffDisplayRow.line(j, lines[j]));
        }
      } else {
        rows.add(_DiffDisplayRow.gap(id, count, start, i - 1));
      }
    }
    return rows;
  }

  Widget _buildPatchView(BuildContext context, String patch) {
    if (_cachedPatchText != patch) {
      _cachedPatchText = patch;
      _cachedPatchLines = patch.split('\n');
      _cachedPatchRows = null;
      _cachedPatchRowsKey = null;
    }
    final lines = _cachedPatchLines!;
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;

    if (lines.isEmpty || patch.trim().isEmpty) {
      return Container(
        color: colorScheme.surfaceContainerLowest,
        width: double.infinity,
        height: double.infinity,
        child: Center(
          child: Text(
            'No changes detected in working tree.',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    final key =
        '${identityHashCode(_cachedPatchLines)}:${_collapseUnchanged ? 1 : 0}:${(_expandedGaps.toList()..sort()).join(',')}';
    if (_cachedPatchRowsKey != key || _cachedPatchRows == null) {
      _cachedPatchRows = _collapsedRows(
        lines,
        (line) =>
            (line.startsWith('+') && !line.startsWith('+++')) ||
            (line.startsWith('-') && !line.startsWith('---')) ||
            line.startsWith('@@') ||
            line.startsWith('diff --git'),
      );
      _cachedPatchRowsKey = key;
    }
    final rows = _cachedPatchRows!;

    return Container(
      color: colorScheme.surfaceContainerLowest,
      width: double.infinity,
      height: double.infinity,
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final row = rows[index];
          if (row.isGap) {
            return InkWell(
              onTap: () => setState(() => _expandedGaps.add(row.gapId!)),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.unfold_more_rounded,
                      size: 16,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Show ${row.gapCount} unchanged lines',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          final line = row.text ?? '';
          Color textColor = colorScheme.onSurface;
          Color? bgColor;

          if (line.startsWith('+') && !line.startsWith('+++')) {
            textColor = semantics.added;
            bgColor = semantics.added.withValues(alpha: 0.12);
          } else if (line.startsWith('-') && !line.startsWith('---')) {
            textColor = semantics.deleted;
            bgColor = semantics.deleted.withValues(alpha: 0.12);
          } else if (line.startsWith('@@')) {
            textColor = semantics.info;
            bgColor = semantics.info.withValues(alpha: 0.1);
          } else if (line.startsWith('diff --git') ||
              line.startsWith('index ')) {
            textColor = semantics.purple;
          }

          return Container(
            color: bgColor,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            child: Text(
              line,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: textColor,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DiffDisplayRow {
  const _DiffDisplayRow._({
    required this.isGap,
    this.lineIndex,
    this.text,
    this.gapId,
    this.gapCount = 0,
  });

  factory _DiffDisplayRow.line(int index, String text) =>
      _DiffDisplayRow._(isGap: false, lineIndex: index, text: text);

  factory _DiffDisplayRow.gap(int id, int count, int start, int end) =>
      _DiffDisplayRow._(isGap: true, gapId: id, gapCount: count);

  final bool isGap;
  final int? lineIndex;
  final String? text;
  final int? gapId;
  final int gapCount;
}
