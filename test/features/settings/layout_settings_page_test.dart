import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';
import 'package:rustdroid/features/settings/controllers/settings_providers.dart';
import 'package:rustdroid/features/settings/pages/layout_settings_page.dart';

void main() {
  testWidgets(
    'LayoutSettingsPage updates UI size, layout, handedness, footer',
    (tester) async {
      final store = SettingsStore(InMemorySettingsBackend());
      final container = ProviderContainer(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppThemes.buildTheme(AppThemes.githubDark),
            home: const LayoutSettingsPage(),
          ),
        ),
      );

      expect(find.text('Layout & Sizing'), findsOneWidget);
      expect(find.text('LIVE BAR PREVIEW'), findsOneWidget);

      // Switch Global UI Size to Large
      await tester.tap(find.text('Large'));
      await tester.pump();
      expect(container.read(layoutSettingsProvider).uiSize, AppUiSize.large);
      expect(store.layoutUiSize, 'large');

      // Switch Handedness to Left
      await tester.tap(find.text('Left'));
      await tester.pump();
      expect(
        container.read(layoutSettingsProvider).handedness,
        AppHandedness.left,
      );
      expect(store.layoutHandedness, 'left');

      // Switch Editor Bar Layout to Thumb Dock
      await tester.scrollUntilVisible(
        find.text('Thumb Dock'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thumb Dock'));
      await tester.pump();
      expect(
        container.read(layoutSettingsProvider).editorBarLayout,
        EditorBarLayout.thumbDock,
      );
      expect(store.layoutEditorBarLayout, 'thumb_dock');

      // Toggle Status Footer Mode to Hidden
      await tester.scrollUntilVisible(
        find.text('Hidden'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hidden'));
      await tester.pump();
      expect(
        container.read(layoutSettingsProvider).statusFooterMode,
        StatusFooterMode.hidden,
      );
      expect(store.layoutStatusFooterMode, 'hidden');

      // Reset restores defaults
      await tester.tap(find.text('Reset'));
      await tester.pump();
      final reset = container.read(layoutSettingsProvider);
      expect(reset.uiSize, AppUiSize.comfortable);
      expect(reset.handedness, AppHandedness.right);
      expect(reset.editorBarLayout, EditorBarLayout.splitSymbolsTop);
      expect(reset.statusFooterMode, StatusFooterMode.normal);
    },
  );
}
