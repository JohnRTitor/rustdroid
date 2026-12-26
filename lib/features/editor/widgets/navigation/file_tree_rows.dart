import '../../../../src/rust/editor/models.dart';

/// A single flattened row rendered inside the virtualized file explorer tree.
class FileTreeRow {
  const FileTreeRow({
    required this.entry,
    required this.segments,
    required this.depth,
    required this.isExpanded,
    required this.isLoadingChildren,
  });

  /// Maximum visual indentation depth before indent clamps so filenames always
  /// stay readable on narrow mobile drawers.
  static const int maxVisualDepth = 8;

  /// The leaf entry represented by this row (for compacted directory chains,
  /// this is the deepest folder in the chain).
  final FileEntry entry;

  /// Path segments shown on this row. A normal row has 1 segment; a compacted
  /// single-child folder chain has multiple segments (e.g. `['src', 'features']`).
  final List<String> segments;

  /// Logical nesting depth starting at `0` for root children.
  final int depth;

  /// Whether this directory row is currently expanded.
  final bool isExpanded;

  /// Whether this directory row is lazily fetching deeper children.
  final bool isLoadingChildren;

  bool get isDirectory => entry.kind is FileEntryKind_Dir;

  /// Indentation depth clamped to [maxVisualDepth].
  int get visualDepth => depth > maxVisualDepth ? maxVisualDepth : depth;

  /// Whether logical depth exceeds the visual indent clamp.
  bool get isIndentClamped => depth > maxVisualDepth;

  /// Full display label joined by `/`.
  String get displayName => segments.join('/');
}

/// Flattens a hierarchical [FileEntry] tree into a virtualized row list.
///
/// Features:
/// - Applies compact folder chains (e.g. `a/b/c`) when a directory contains
///   only a single child directory and no files.
/// - Tracks logical [depth] separately from clamped [FileTreeRow.visualDepth].
/// - Only emits children of directories present in [expandedDirs] (or
///   [projectRoot]), enabling O(visible rows) scrolling via `ListView.builder`.
List<FileTreeRow> flattenFileTree(
  List<FileEntry> entries, {
  required String projectRoot,
  required Set<String> expandedDirs,
  Set<String> loadingDirs = const <String>{},
  bool compactFolders = true,
}) {
  final rows = <FileTreeRow>[];

  void visit(List<FileEntry> level, int depth) {
    for (final entry in level) {
      if (entry.kind case FileEntryKind_Dir(:final children)) {
        var current = entry;
        var currentChildren = children;
        final segments = <String>[entry.name];
        var isLoading = loadingDirs.contains(current.path);

        if (compactFolders && current.path != projectRoot) {
          while (!isLoading &&
              currentChildren.length == 1 &&
              currentChildren.first.kind is FileEntryKind_Dir) {
            final onlyChild = currentChildren.first;
            final childKind = onlyChild.kind as FileEntryKind_Dir;
            segments.add(onlyChild.name);
            current = onlyChild;
            currentChildren = childKind.children;
            isLoading = loadingDirs.contains(current.path);
          }
        }

        final isExpanded =
            current.path == projectRoot || expandedDirs.contains(current.path);

        rows.add(
          FileTreeRow(
            entry: current,
            segments: segments,
            depth: depth,
            isExpanded: isExpanded,
            isLoadingChildren: isLoading,
          ),
        );

        if (isExpanded && currentChildren.isNotEmpty) {
          visit(currentChildren, depth + 1);
        }
      } else {
        rows.add(
          FileTreeRow(
            entry: entry,
            segments: <String>[entry.name],
            depth: depth,
            isExpanded: false,
            isLoadingChildren: false,
          ),
        );
      }
    }
  }

  visit(entries, 0);
  return rows;
}
