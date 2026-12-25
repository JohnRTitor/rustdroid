import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/git/widgets/git_graph_painter.dart';
import 'package:rustdroid/src/rust/api/git.dart';

/// Builds a commit of the graph test.
GitCommitInfo commit(String hash, {List<String> parents = const <String>[]}) {
  return GitCommitInfo(
    id: hash.substring(0, 7),
    fullHash: hash,
    author: 'Tester',
    email: 'tester@example.com',
    message: 'Commit $hash',
    body: '',
    timestampSecs: 0,
    parents: parents,
    refs: const <String>[],
  );
}

void main() {
  group('computeGitGraphRows', () {
    test('a linear history stays in one lane', () {
      final rows = computeGitGraphRows(<GitCommitInfo>[
        commit('aaaaaaa1', parents: <String>['aaaaaaa2']),
        commit('aaaaaaa2', parents: <String>['aaaaaaa3']),
        commit('aaaaaaa3'),
      ]);

      expect(rows, hasLength(3));
      for (final GitGraphRow row in rows) {
        expect(row.lane, 0);
        expect(row.lanes.whereType<String>(), hasLength(lessThanOrEqualTo(1)));
      }
      expect(rows[0].parentLanes, <int>[0]);
      // The root commit closes its lane.
      expect(rows[2].parentLanes, isEmpty);
      expect(rows[2].lanes.whereType<String>(), isEmpty);
    });

    test('a merge opens a second lane', () {
      final rows = computeGitGraphRows(<GitCommitInfo>[
        // The merge of the feature branch into main.
        commit('merge001', parents: <String>['main0001', 'feat0001']),
        commit('main0001', parents: <String>['base0001']),
        commit('feat0001', parents: <String>['base0001']),
        commit('base0001'),
      ]);

      expect(rows[0].lane, 0);
      expect(rows[0].parentLanes, <int>[0, 1]);
      // The feature commit is drawn in the lane that waits for it.
      expect(rows[2].lane, 1);
      // Both branches end in the same base commit: the lane is reused.
      expect(rows[3].lane, 0);
      expect(rows[3].lanes.whereType<String>(), isEmpty);
    });

    test('an octopus merge opens a lane per parent', () {
      final rows = computeGitGraphRows(<GitCommitInfo>[
        commit('merge001', parents: <String>['a000001', 'b000001', 'c000001']),
        commit('a000001'),
        commit('b000001'),
        commit('c000001'),
      ]);

      expect(rows[0].parentLanes, <int>[0, 1, 2]);
      expect(rows[1].lane, 0);
      expect(rows[2].lane, 1);
      expect(rows[3].lane, 2);
    });

    test('a lane is reused when a branch ends', () {
      final rows = computeGitGraphRows(<GitCommitInfo>[
        commit('start01', parents: <String>['left001', 'right01']),
        commit('left001'),
        commit('right01'),
        commit('next001'),
      ]);

      // After the two branches ended, the next commit starts in lane 0.
      expect(rows[3].lane, 0);
    });

    test('a freed lane is reused', () {
      final rows = computeGitGraphRows(<GitCommitInfo>[
        // Two branches open from the merge.
        commit('merge001', parents: <String>['left001', 'right001']),
        // The left branch ends: lane 0 is free, the right branch keeps lane 1.
        commit('left001'),
        commit('right001', parents: <String>['next001']),
        // A new tip arrives while lane 0 is free: it reuses the hole instead
        // of appending a third lane.
        commit('detour01', parents: <String>['next001']),
      ]);

      expect(rows[3].lane, 0);
    });

    test('an empty history has no rows', () {
      expect(computeGitGraphRows(const <GitCommitInfo>[]), isEmpty);
    });
  });
}
