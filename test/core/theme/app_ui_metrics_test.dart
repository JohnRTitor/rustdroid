import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/theme/app_ui_metrics.dart';

void main() {
  group('AppUiMetrics', () {
    test('defaults to comfortable right-handed splitSymbolsTop twoRow', () {
      final metrics = AppUiMetrics.fromSettings();
      expect(metrics.uiSize, AppUiSize.comfortable);
      expect(metrics.handedness, AppHandedness.right);
      expect(metrics.editorBarLayout, EditorBarLayout.splitSymbolsTop);
      expect(metrics.terminalKeysLayout, TerminalKeysLayout.twoRow);
      expect(metrics.statusFooterMode, StatusFooterMode.normal);
      expect(metrics.minTouchTarget, 48);
      expect(metrics.editorBarRowHeight, 48);
      expect(metrics.terminalBarRowHeight, 48);
      expect(metrics.showStatusFooter, isTrue);
    });

    test('presets scale touch targets monotonically', () {
      final compact = AppUiMetrics.compact;
      final comfortable = AppUiMetrics.comfortable;
      final large = AppUiMetrics.large;

      expect(compact.minTouchTarget, lessThan(comfortable.minTouchTarget));
      expect(comfortable.minTouchTarget, lessThan(large.minTouchTarget));
      expect(
        compact.baseSymbolBarRowHeight,
        lessThan(comfortable.baseSymbolBarRowHeight),
      );
      expect(
        comfortable.baseSymbolBarRowHeight,
        lessThan(large.baseSymbolBarRowHeight),
      );
      expect(compact.tabBarHeight, lessThan(comfortable.tabBarHeight));
      expect(comfortable.tabBarHeight, lessThan(large.tabBarHeight));
    });

    test('clamps explicit bar height overrides and treats 0 as auto', () {
      final auto = AppUiMetrics.fromSettings(
        uiSize: AppUiSize.large,
        editorBarHeightOverride: 0,
        terminalBarHeightOverride: 0,
      );
      expect(auto.editorBarRowHeight, 56);
      expect(auto.terminalBarRowHeight, 56);

      final tooLow = AppUiMetrics.fromSettings(
        editorBarHeightOverride: 10,
        terminalBarHeightOverride: 20,
      );
      expect(tooLow.editorBarRowHeight, AppUiMetrics.minBarHeight);
      expect(tooLow.terminalBarRowHeight, AppUiMetrics.minBarHeight);

      final tooHigh = AppUiMetrics.fromSettings(
        editorBarHeightOverride: 120,
        terminalBarHeightOverride: 99,
      );
      expect(tooHigh.editorBarRowHeight, AppUiMetrics.maxBarHeight);
      expect(tooHigh.terminalBarRowHeight, AppUiMetrics.maxBarHeight);
    });

    test('status footer hidden when mode is hidden or all toggles off', () {
      final hidden = AppUiMetrics.fromSettings(
        statusFooterMode: StatusFooterMode.hidden,
      );
      expect(hidden.showStatusFooter, isFalse);
      expect(hidden.statusFooterHeight, 0);

      final allOff = AppUiMetrics.fromSettings(
        footerShowDiagnostics: false,
        footerShowCursor: false,
        footerShowEncoding: false,
        footerShowLsp: false,
        footerShowLanguage: false,
      );
      expect(allOff.showStatusFooter, isFalse);
    });

    test('enum storage helpers round-trip and fall back safely', () {
      for (final value in AppUiSize.values) {
        expect(AppUiSize.fromStorage(value.storageKey), value);
      }
      expect(AppUiSize.fromStorage('unknown'), AppUiSize.comfortable);

      for (final value in EditorBarLayout.values) {
        expect(EditorBarLayout.fromStorage(value.storageKey), value);
      }
      expect(
        EditorBarLayout.fromStorage('unknown'),
        EditorBarLayout.splitSymbolsTop,
      );

      for (final value in TerminalKeysLayout.values) {
        expect(TerminalKeysLayout.fromStorage(value.storageKey), value);
      }
      expect(
        TerminalKeysLayout.fromStorage('unknown'),
        TerminalKeysLayout.twoRow,
      );

      for (final value in AppHandedness.values) {
        expect(AppHandedness.fromStorage(value.storageKey), value);
      }
      expect(AppHandedness.fromStorage('unknown'), AppHandedness.right);

      for (final value in StatusFooterMode.values) {
        expect(StatusFooterMode.fromStorage(value.storageKey), value);
      }
      expect(
        StatusFooterMode.fromStorage('unknown'),
        StatusFooterMode.normal,
      );
    });

    test('buildTheme attaches AppUiMetrics extension', () {
      final metrics = AppUiMetrics.fromSettings(uiSize: AppUiSize.large);
      final theme = AppThemes.buildTheme(
        AppThemes.githubDark,
        uiMetrics: metrics,
      );
      final resolved = theme.extension<AppUiMetrics>();
      expect(resolved, isNotNull);
      expect(resolved!.uiSize, AppUiSize.large);
      expect(theme.appBarTheme.toolbarHeight, metrics.appBarHeight);
      expect(theme.navigationBarTheme.height, metrics.bottomNavHeight);
      expect(resolved.minTouchTarget, 54);
    });

    test('lerp interpolates numeric tokens cleanly', () {
      final mid = AppUiMetrics.compact.lerp(AppUiMetrics.large, 0.5);
      expect(mid.minTouchTarget, closeTo(47, 0.01));
      expect(mid.baseSymbolBarRowHeight, closeTo(48, 0.01));
      expect(mid, isA<AppUiMetrics>());
    });
  });

  testWidgets('context.ui falls back to comfortable without extension', (
    tester,
  ) async {
    late AppUiMetrics resolved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            resolved = context.ui;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(resolved.uiSize, AppUiSize.comfortable);
    expect(resolved.minTouchTarget, 48);
  });
}
