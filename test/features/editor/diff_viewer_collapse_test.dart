import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/editor/widgets/preview/diff_viewer_modal.dart';

void main() {
  const patch = '''
diff --git a/src/main.rs b/src/main.rs
index 1111111..2222222 100644
--- a/src/main.rs
+++ b/src/main.rs
@@ -1,12 +1,12 @@
 fn main() {
-    println!("old");
+    println!("new");
     let a = 1;
     let b = 2;
     let c = 3;
     let d = 4;
     let e = 5;
     let f = 6;
     let g = 7;
     let h = 8;
     let i = 9;
     let j = 10;
     let k = 11;
 }
''';

  testWidgets('patch diff collapses unchanged context and expands gap', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DiffViewerModal(
            filename: 'main.rs',
            patchContent: patch,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('unchanged lines'), findsOneWidget);
    expect(find.textContaining('println!("new");'), findsOneWidget);

    await tester.tap(find.textContaining('unchanged lines').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('let e = 5;'), findsWidgets);
  });

  testWidgets('next change expands collapsed unified view before scrolling', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DiffViewerModal(
            filename: 'main.rs',
            patchContent: patch,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Collapsed by default in unified/patch view; next change should not throw.
    // CodeForge animates a blinking cursor and schedules a font relayout once
    // expanded, so pump bounded frames and unmount cleanly.
    await tester.tap(find.byTooltip('Next change'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(tester.takeException(), isNull);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
