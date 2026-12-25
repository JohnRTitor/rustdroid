import 'dart:typed_data';

import 'package:characters/characters.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../../../core/theme/app_fonts.dart';
import '../../../../src/rust/api/search.dart';

/// Quick Open (Ctrl+P) dialog: fuzzy-search a project file by its relative
/// path and return the selected absolute path.
///
/// The file list comes from the Rust core: it is `.gitignore`-aware and has no
/// depth limit. The ranking is the fuzzy matcher of Helix (`nucleo-matcher`),
/// also running in Rust.
class QuickOpenDialog extends StatefulWidget {
  /// Absolute path of the project root.
  final String projectRoot;

  /// Whether files and directories whose name starts with a dot are hidden.
  final bool hideDotfiles;

  const QuickOpenDialog({
    super.key,
    required this.projectRoot,
    this.hideDotfiles = true,
  });

  /// The maximum number of rows the dialog renders at once.
  static const int maxVisibleResults = 200;

  /// The maximum number of files that is indexed.
  static const int maxIndexedFiles = 50000;

  /// Show the dialog. Resolves to the selected file path or `null`.
  static Future<String?> show(
    BuildContext context, {
    required String projectRoot,
    bool hideDotfiles = true,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) =>
          QuickOpenDialog(projectRoot: projectRoot, hideDotfiles: hideDotfiles),
    );
  }

  @override
  State<QuickOpenDialog> createState() => _QuickOpenDialogState();
}

class _QuickOpenDialogState extends State<QuickOpenDialog> {
  final TextEditingController _query = TextEditingController();

  /// The relative paths of the project, `null` while they are indexed.
  List<String>? _files;
  String? _error;
  List<FuzzyMatch> _results = const <FuzzyMatch>[];

  @override
  void initState() {
    super.initState();
    _indexProject();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  /// Indexes the project files through the Rust core.
  Future<void> _indexProject() async {
    try {
      final List<String> files = await listProjectFiles(
        root: widget.projectRoot,
        limit: QuickOpenDialog.maxIndexedFiles,
      );
      if (!mounted) return;
      setState(() {
        _files = widget.hideDotfiles
            ? files.where((file) => !_hasDotSegment(file)).toList()
            : files;
        _results = _rank(_query.text);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not list the project files: $error');
    }
  }

  /// Ranks the indexed files for [query].
  List<FuzzyMatch> _rank(String query) {
    final List<String>? files = _files;
    if (files == null) return const <FuzzyMatch>[];
    try {
      return fuzzyRankFiles(
        candidates: files,
        query: query,
        limit: QuickOpenDialog.maxVisibleResults,
      );
    } catch (error) {
      // The native ranking is unavailable (for example before the Rust core
      // was initialized): a plain substring filter keeps the dialog usable.
      final String needle = query.trim().toLowerCase();
      return files
          .where((file) => file.toLowerCase().contains(needle))
          .take(QuickOpenDialog.maxVisibleResults)
          .map(
            (file) => FuzzyMatch(path: file, score: 0, indices: Uint32List(0)),
          )
          .toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 48),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _query,
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Go to file…',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _results = _rank(value)),
              ),
            ),
            Flexible(child: _buildBody(theme)),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Ctrl+P to open · Esc to close',
                  style: TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    final String? error = _error;
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      );
    }
    if (_files == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: CircularProgressIndicator(),
      );
    }
    if (_results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No matching files',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      itemCount: _results.length,
      itemBuilder: (context, index) {
        final FuzzyMatch match = _results[index];
        final String absolute = p.join(widget.projectRoot, match.path);
        return ListTile(
          leading: const Icon(Icons.description_outlined, size: 20),
          title: _HighlightedPath(path: match.path, indices: match.indices),
          subtitle: Text(
            p.dirname(match.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall,
          ),
          onTap: () => Navigator.of(context).pop(absolute),
        );
      },
    );
  }
}

/// Whether any segment of the relative [path] starts with a dot.
///
/// The file tree hides a dotfile and everything below a dot-directory, so
/// Quick Open hides the same entries when the setting is enabled.
bool _hasDotSegment(String path) {
  return path.split('/').any((segment) => segment.startsWith('.'));
}

/// A relative path whose matched characters are highlighted.
class _HighlightedPath extends StatelessWidget {
  const _HighlightedPath({required this.path, required this.indices});

  final String path;
  final List<int> indices;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle base = monoStyle(fontSize: 13);
    final TextStyle highlighted = base.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w700,
    );
    final Set<int> matched = indices.toSet();
    // The native matcher returns grapheme indices: a path is split into
    // graphemes so an emoji or a combining mark counts as one.
    final List<String> graphemes = path.characters.toList();

    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          for (int index = 0; index < graphemes.length; index++)
            TextSpan(
              text: graphemes[index],
              style: matched.contains(index) ? highlighted : base,
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
