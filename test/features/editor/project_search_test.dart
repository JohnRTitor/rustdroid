import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/widgets/search/project_search_dialog.dart';
import 'package:rustdroid/src/rust/api/search.dart';

void main() {
  group('ProjectSearchDialog', () {
    /// A match of the fake searcher.
    SearchMatch match(String path, int line, String text) => SearchMatch(
      path: path,
      location: MatchLocation.line(line: line, column: 1),
      lineText: text,
    );

    testWidgets('searches the project and returns the selected match', (
      tester,
    ) async {
      ProjectSearchSelection? selection;
      final List<String> queries = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => TextButton(
                onPressed: () async {
                  selection = await ProjectSearchDialog.show(
                    context,
                    projectRoot: '/project',
                    searcher:
                        ({
                          required String root,
                          required String query,
                          required bool caseSensitive,
                        }) async {
                          queries.add('$root|$query|$caseSensitive');
                          return <SearchMatch>[
                            match('src/main.rs', 3, 'fn main() {}'),
                            match('src/lib.rs', 7, 'pub fn run() {}'),
                          ];
                        },
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'fn');
      // The query is debounced before the searcher runs.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(queries, <String>['/project|fn|false']);
      expect(find.text('src/main.rs:3'), findsOneWidget);
      expect(find.text('src/lib.rs:7'), findsOneWidget);

      await tester.tap(find.text('src/lib.rs:7'));
      await tester.pumpAndSettle();

      expect(selection, isNotNull);
      expect(selection!.path, '/project/src/lib.rs');
      expect(selection!.line, 7);
    });

    testWidgets('reports an empty result and a failed search', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) => Column(
                children: <Widget>[
                  TextButton(
                    onPressed: () => ProjectSearchDialog.show(
                      context,
                      projectRoot: '/project',
                      searcher: ({
                        required String root,
                        required String query,
                        required bool caseSensitive,
                      }) async => <SearchMatch>[],
                    ),
                    child: const Text('empty'),
                  ),
                  TextButton(
                    onPressed: () => ProjectSearchDialog.show(
                      context,
                      projectRoot: '/project',
                      searcher: ({
                        required String root,
                        required String query,
                        required bool caseSensitive,
                      }) async => throw StateError('boom'),
                    ),
                    child: const Text('failing'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('empty'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'nothing');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('No match in the project.'), findsOneWidget);

      // Close the dialog again.
      Navigator.of(tester.element(find.text('No match in the project.'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('failing'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'boom');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.textContaining('The search failed'), findsOneWidget);
    });
  });
}
