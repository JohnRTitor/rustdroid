import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../core/mascot/crab_painter.dart';
import '../../../../core/mascot/crab_state.dart';
import '../../../../core/theme/app_fonts.dart';
import '../../../../core/widgets/ui/app_empty_state.dart';
import '../../../../src/rust/api/search.dart';

/// A file position the project search opened.
class ProjectSearchSelection {
  /// Creates the selection.
  const ProjectSearchSelection({
    required this.path,
    required this.line,
    required this.column,
  });

  /// The absolute path of the file.
  final String path;

  /// The 1-based line of the match.
  final int line;

  /// The 1-based column of the match.
  final int column;
}

/// The searcher the dialog runs: the Rust project grep by default.
typedef ProjectSearcher = Future<List<SearchMatch>> Function({
  required String root,
  required String query,
  required bool caseSensitive,
});

/// Searches a query in every file of a project.
///
/// The walk and the matching run in the Rust core (`ignore` aware of the
/// `.gitignore`), the dialog only debounces the query and shows the result.
class ProjectSearchDialog extends StatefulWidget {
  /// Creates the dialog of [projectRoot].
  const ProjectSearchDialog({
    super.key,
    required this.projectRoot,
    this.searcher,
    this.maxResults = 500,
  });

  /// The absolute path of the project root.
  final String projectRoot;

  /// The searcher to run, the Rust project grep when it is null.
  ///
  /// It is injectable so the widget tests can answer without the native
  /// core.
  final ProjectSearcher? searcher;

  /// The maximum number of matches that are requested.
  final int maxResults;

  /// Shows the dialog and resolves with the selected match, `null` when the
  /// dialog was closed without one.
  static Future<ProjectSearchSelection?> show(
    BuildContext context, {
    required String projectRoot,
    ProjectSearcher? searcher,
  }) {
    return showDialog<ProjectSearchSelection>(
      context: context,
      builder: (ctx) =>
          ProjectSearchDialog(projectRoot: projectRoot, searcher: searcher),
    );
  }

  @override
  State<ProjectSearchDialog> createState() => _ProjectSearchDialogState();
}

class _ProjectSearchDialogState extends State<ProjectSearchDialog> {
  /// The debounce of the query.
  static const Duration _debounce = Duration(milliseconds: 300);

  final TextEditingController _query = TextEditingController();
  Timer? _debounceTimer;

  /// The id of the running search, so a stale answer is dropped.
  int _request = 0;

  bool _caseSensitive = false;
  bool _isSearching = false;
  String? _error;
  List<SearchMatch> _results = const <SearchMatch>[];

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _query.dispose();
    super.dispose();
  }

  /// Runs the search of the current query.
  Future<void> _search() async {
    final String query = _query.text;
    final int request = ++_request;
    if (query.isEmpty) {
      setState(() {
        _results = const <SearchMatch>[];
        _isSearching = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _error = null;
    });
    try {
      final ProjectSearcher searcher = widget.searcher ?? _rustSearcher;
      final List<SearchMatch> results = await searcher(
        root: widget.projectRoot,
        query: query,
        caseSensitive: _caseSensitive,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _results = results;
        _isSearching = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = 'The search failed: $error';
        _isSearching = false;
      });
    }
  }

  Future<List<SearchMatch>> _rustSearcher({
    required String root,
    required String query,
    required bool caseSensitive,
  }) {
    return grepProject(
      root: root,
      query: query,
      caseSensitive: caseSensitive,
      limit: widget.maxResults,
    );
  }

  void _onQueryChanged(String _) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, _search);
  }

  void _toggleCaseSensitive() {
    setState(() => _caseSensitive = !_caseSensitive);
    unawaited(_search());
  }

  void _open(SearchMatch match) {
    final MatchLocation_Line location = switch (match.location) {
      MatchLocation_Line(:final line, :final column) => MatchLocation_Line(
        line: line,
        column: column,
      ),
      MatchLocation_File() => const MatchLocation_Line(line: 1, column: 1),
    };
    Navigator.of(context).pop(
      ProjectSearchSelection(
        path: '${widget.projectRoot}/${match.path}',
        line: location.line,
        column: location.column,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      autofocus: true,
                      onChanged: _onQueryChanged,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.manage_search_rounded),
                        hintText: 'Search in project…',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Match Case',
                    onPressed: _toggleCaseSensitive,
                    isSelected: _caseSensitive,
                    icon: const Icon(Icons.text_fields_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (_isSearching) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _error!,
                  style: TextStyle(color: colorScheme.error),
                ),
              )
            else if (!_isSearching &&
                _query.text.isNotEmpty &&
                _results.isEmpty)
              const AppEmptyState(
                icon: Icons.search_off_rounded,
                illustration: CrabMascot(
                  state: CrabState.failed,
                  size: 46,
                  animate: false,
                ),
                title: 'No match in the project.',
                subtitle: 'The crab checked under every crate.',
              ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _results.length,
                itemBuilder: (BuildContext context, int index) {
                  final SearchMatch match = _results[index];
                  return ListTile(
                    leading: const Icon(Icons.description_outlined, size: 20),
                    title: Text(
                      '${match.path}${switch (match.location) {
                        MatchLocation_Line(:final line) => ':$line',
                        MatchLocation_File() => '',
                      }}',
                      style: monoStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      match.lineText.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () => _open(match),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  '${_results.length} match(es)',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
