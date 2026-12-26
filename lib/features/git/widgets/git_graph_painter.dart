import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/git.dart';

/// One row of the commit graph.
class GitGraphRow {
  /// Creates the row.
  const GitGraphRow({
    required this.lane,
    required this.parentLanes,
    required this.lanes,
  });

  /// The lane the commit is drawn in.
  final int lane;

  /// The lanes its parents are drawn to.
  final List<int> parentLanes;

  /// The commit hashes expected in each lane right after this row.
  final List<String?> lanes;
}

/// Lays the commits of a history out on a lane grid.
///
/// The commits are expected in the order of a `git log` (newest first): a
/// commit is drawn in the lane that already waits for it, and its parents
/// inherit the lane (the first parent) or get a new one (a merge).
List<GitGraphRow> computeGitGraphRows(List<GitCommitInfo> commits) {
  final List<String?> lanes = <String?>[];
  final List<GitGraphRow> rows = <GitGraphRow>[];

  for (final GitCommitInfo commit in commits) {
    int lane = lanes.indexOf(commit.fullHash);
    if (lane == -1) {
      // A lane that was freed by an ended branch is reused before the graph
      // grows.
      final int hole = lanes.indexOf(null);
      if (hole != -1) {
        lanes[hole] = commit.fullHash;
        lane = hole;
      } else {
        lanes.add(commit.fullHash);
        lane = lanes.length - 1;
      }
    }
    // The other lanes that waited for the same commit merge into this one.
    for (int other = 0; other < lanes.length; other++) {
      if (other != lane && lanes[other] == commit.fullHash) {
        lanes[other] = null;
      }
    }

    final List<int> parentLanes = <int>[];
    if (commit.parents.isEmpty) {
      lanes[lane] = null;
    } else {
      // The first parent continues the lane of the commit.
      lanes[lane] = commit.parents.first;
      parentLanes.add(lane);
      for (final String parent in commit.parents.skip(1)) {
        int parentLane = lanes.indexOf(parent);
        if (parentLane == -1) {
          lanes.add(parent);
          parentLane = lanes.length - 1;
        }
        parentLanes.add(parentLane);
      }
    }

    rows.add(
      GitGraphRow(
        lane: lane,
        parentLanes: parentLanes,
        lanes: List<String?>.of(lanes),
      ),
    );

    // The trailing empty lanes are not part of the next row.
    while (lanes.isNotEmpty && lanes.last == null) {
      lanes.removeLast();
    }
  }

  return rows;
}

/// Paints one row of the commit graph.
///
/// The row is drawn in a cell of the list: the lines leave the cell at its
/// bottom edge and continue in the cell below, so the graph reads as one
/// picture.
class GitGraphPainter extends CustomPainter {
  /// Creates the painter of the row at [index] of [rows].
  GitGraphPainter({
    required this.rows,
    required this.index,
    required this.palette,
  });

  /// The rows of the whole graph.
  final List<GitGraphRow> rows;

  /// The index of the painted row.
  final int index;

  /// The colors of the lanes.
  final List<Color> palette;

  /// The width of one lane.
  static const double laneWidth = 14;

  Color _colorOf(int lane) => palette[lane % palette.length];

  @override
  void paint(Canvas canvas, Size size) {
    // A row never paints outside its cell, however wide the graph is.
    canvas.clipRect(Offset.zero & size);

    final row = rows[index];
    final bool hasNext = index + 1 < rows.length;
    final double centerY = size.height / 2;
    final double bottom = size.height;
    double xOf(int lane) => lane * laneWidth + laneWidth / 2;

    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;

    // The lines that pass the row: every lane that is still active.
    for (int lane = 0; lane < row.lanes.length; lane++) {
      if (row.lanes[lane] == null) continue;
      if (lane == row.lane) continue;
      if (row.parentLanes.contains(lane)) continue;
      stroke.color = _colorOf(lane).withValues(alpha: 0.55);
      canvas.drawLine(Offset(xOf(lane), 0), Offset(xOf(lane), bottom), stroke);
    }

    // The edges to the parents.
    for (final int parentLane in row.parentLanes) {
      stroke.color = _colorOf(parentLane);
      if (parentLane == row.lane) {
        canvas.drawLine(
          Offset(xOf(row.lane), centerY),
          Offset(xOf(row.lane), hasNext ? bottom : centerY),
          stroke,
        );
      } else {
        final Path path = Path()
          ..moveTo(xOf(row.lane), centerY)
          ..cubicTo(
            xOf(row.lane),
            centerY + (bottom - centerY) / 2,
            xOf(parentLane),
            centerY + (bottom - centerY) / 2,
            xOf(parentLane),
            hasNext ? bottom : centerY,
          );
        canvas.drawPath(path, stroke);
      }
    }

    // The node of the commit.
    final Color nodeColor = _colorOf(row.lane);
    canvas.drawCircle(
      Offset(xOf(row.lane), centerY),
      4,
      Paint()..color = nodeColor,
    );
    canvas.drawCircle(
      Offset(xOf(row.lane), centerY),
      4,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(covariant GitGraphPainter oldDelegate) {
    return oldDelegate.index != index ||
        oldDelegate.rows != rows ||
        oldDelegate.palette != palette;
  }
}

/// The graph cell of one commit row.
class GitGraph extends StatelessWidget {
  /// Creates the cell of the row at [index] of [rows].
  const GitGraph({
    super.key,
    required this.rows,
    required this.index,
    this.height = 52,
  });

  /// The rows of the whole graph.
  final List<GitGraphRow> rows;

  /// The index of the row.
  final int index;

  /// The height of the cell.
  final double height;

  @override
  Widget build(BuildContext context) {
    final semantics = context.semantics;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final List<Color> laneColors = <Color>[
      semantics.info,
      semantics.added,
      semantics.purple,
      semantics.modified,
      semantics.deleted,
      scheme.secondary,
    ];
    final int lanes = rows[index].lanes.length.clamp(1, 8);
    return SizedBox(
      width: lanes * GitGraphPainter.laneWidth,
      height: height,
      child: CustomPaint(
        painter: GitGraphPainter(rows: rows, index: index, palette: laneColors),
      ),
    );
  }
}
