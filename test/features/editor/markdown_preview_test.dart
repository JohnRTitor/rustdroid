import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:rustdroid/features/editor/widgets/preview/markdown_preview_view.dart';

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  group('MarkdownPreviewView Widget Tests', () {
    testWidgets('renders empty placeholder when content is blank', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MarkdownPreviewView(content: '', themeName: 'GitHub Dark'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Empty Markdown file'), findsOneWidget);
    });

    testWidgets(
      'renders markdown headings and content natively without WebView',
      (tester) async {
        const markdown = '''
# RustDroid IDE
A modern mobile IDE for Rust.

## Features
- Native code editor
- Rust-analyzer LSP
- Git diff & split viewer
''';

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: MarkdownPreviewView(
                content: markdown,
                themeName: 'One Dark Pro',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('RustDroid IDE'), findsOneWidget);
        expect(find.text('Features'), findsOneWidget);
        expect(find.text('Empty Markdown file'), findsNothing);
      },
    );

    testWidgets('renders in light theme without errors', (tester) async {
      const markdown = '# Hello World\nTesting markdown in light theme';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MarkdownPreviewView(
              content: markdown,
              themeName: 'GitHub Light',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hello World'), findsOneWidget);
    });
  });
}
