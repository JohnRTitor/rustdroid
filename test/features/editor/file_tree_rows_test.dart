import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/widgets/navigation/file_tree_rows.dart';
import 'package:rustdroid/src/rust/editor/models.dart';

FileEntry _file(String path) => FileEntry(
  name: path.split('/').last,
  path: path,
  kind: FileEntryKind.file(sizeBytes: BigInt.from(42)),
);

FileEntry _dir(String path, List<FileEntry> children) => FileEntry(
  name: path.split('/').last,
  path: path,
  kind: FileEntryKind.dir(children: children),
);

void main() {
  const root = '/proj';

  group('flattenFileTree', () {
    test('compacts single-child directory chains into a single row', () {
      final tree = [
        _dir('/proj/src', [
          _dir('/proj/src/features', [
            _dir('/proj/src/features/auth', [
              _file('/proj/src/features/auth/mod.rs'),
            ]),
          ]),
        ]),
      ];

      final collapsed = flattenFileTree(
        tree,
        projectRoot: root,
        expandedDirs: const <String>{},
      );
      expect(collapsed, hasLength(1));
      expect(collapsed.single.displayName, 'src/features/auth');
      expect(collapsed.single.entry.path, '/proj/src/features/auth');
      expect(collapsed.single.isExpanded, isFalse);

      final expanded = flattenFileTree(
        tree,
        projectRoot: root,
        expandedDirs: const <String>{'/proj/src/features/auth'},
      );
      expect(expanded, hasLength(2));
      expect(expanded[0].displayName, 'src/features/auth');
      expect(expanded[0].isExpanded, isTrue);
      expect(expanded[1].displayName, 'mod.rs');
      expect(expanded[1].depth, 1);
    });

    test(
      'clamps visualDepth for deeply nested trees while preserving depth',
      () {
        FileEntry node = _file('/proj/d12/leaf.rs');
        final expanded = <String>{};
        for (var i = 12; i >= 1; i--) {
          final dirPath =
              '/proj/${List.generate(i, (j) => 'd${j + 1}').join('/')}';
          expanded.add(dirPath);
          node = _dir(dirPath, [node, _file('$dirPath/sibling_$i.rs')]);
        }

        final rows = flattenFileTree(
          [node],
          projectRoot: root,
          expandedDirs: expanded,
        );
        final leaf = rows.firstWhere((r) => r.entry.name == 'leaf.rs');
        expect(leaf.depth, 12);
        expect(leaf.visualDepth, FileTreeRow.maxVisualDepth);
        expect(leaf.isIndentClamped, isTrue);
      },
    );

    test('marks directories currently loading children', () {
      final tree = [_dir('/proj/deep', const <FileEntry>[])];
      final rows = flattenFileTree(
        tree,
        projectRoot: root,
        expandedDirs: const <String>{'/proj/deep'},
        loadingDirs: const <String>{'/proj/deep'},
      );
      expect(rows.single.isLoadingChildren, isTrue);
    });
  });
}
