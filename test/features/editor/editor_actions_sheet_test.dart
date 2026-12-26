import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/editor/widgets/navigation/editor_actions_sheet.dart';

void main() {
  group('EditorActionsSheet', () {
    test('switches between 2 columns and 1 column responsively', () {
      expect(
        EditorActionsSheet.shouldUseTwoColumns(
          maxWidth: 380,
          maxHeight: 720,
          textScale: 1.0,
        ),
        isTrue,
      );
      expect(
        EditorActionsSheet.shouldUseTwoColumns(
          maxWidth: 280,
          maxHeight: 720,
          textScale: 1.0,
        ),
        isFalse,
      );
      expect(
        EditorActionsSheet.shouldUseTwoColumns(
          maxWidth: 400,
          maxHeight: 720,
          textScale: 1.5,
        ),
        isFalse,
      );
    });

    testWidgets('renders quick actions, grid actions, and toggles', (
      tester,
    ) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: Scaffold(
            body: EditorActionsSheet(
              quickActions: const [
                EditorSheetAction(
                  id: 'save',
                  icon: Icons.save_outlined,
                  label: 'Save',
                ),
                EditorSheetAction(
                  id: 'save_all',
                  icon: Icons.save_as_outlined,
                  label: 'Save All',
                ),
              ],
              actions: const [
                EditorSheetAction(
                  id: 'select_all',
                  icon: Icons.select_all_rounded,
                  label: 'Select All',
                ),
                EditorSheetAction(
                  id: 'go_to_line',
                  icon: Icons.format_list_numbered_rounded,
                  label: 'Go to Line',
                ),
              ],
              toggles: const [
                EditorSheetAction(
                  id: 'toggle_lines',
                  icon: Icons.format_list_numbered_rounded,
                  label: 'Line Numbers',
                  isSelected: true,
                ),
                EditorSheetAction(
                  id: 'toggle_word_wrap',
                  icon: Icons.wrap_text_rounded,
                  label: 'Word Wrap',
                  isSelected: false,
                ),
              ],
              onSelected: (id) => picked = id,
            ),
          ),
        ),
      );

      expect(find.text('Save'), findsOneWidget);
      expect(find.text('Save All'), findsOneWidget);
      expect(find.text('Select All'), findsOneWidget);
      expect(find.text('Go to Line'), findsOneWidget);
      expect(find.text('Line Numbers'), findsOneWidget);
      expect(find.text('Word Wrap'), findsOneWidget);

      await tester.tap(find.text('Word Wrap'));
      await tester.pump();
      expect(picked, 'toggle_word_wrap');
    });
  });
}
