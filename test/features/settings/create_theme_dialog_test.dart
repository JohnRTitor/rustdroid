import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/settings/dialogs/create_theme_dialog.dart';

void main() {
  testWidgets('CreateThemeDialog opens flex_color_picker and returns palette', (
    tester,
  ) async {
    ThemePalette? created;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemes.buildTheme(AppThemes.githubDark),
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                created = await CreateThemeDialog.show(context);
              },
              child: const Text('New Theme'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('New Theme'));
    await tester.pumpAndSettle();

    expect(find.text('New Custom Theme'), findsOneWidget);
    await tester.tap(find.text('Custom…').first);
    await tester.pumpAndSettle();
    expect(find.byType(ColorPicker), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(created, isNotNull);
    expect(created!.name, 'My Theme');
  });
}
