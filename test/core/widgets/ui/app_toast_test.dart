import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/core/widgets/ui/app_toast.dart';
import 'package:toastification/toastification.dart';

import '../../../helpers/toast_test_helper.dart';

void main() {
  tearDown(resetToasts);

  Future<BuildContext> pumpHost(
    WidgetTester tester, {
    ThemePalette? palette,
  }) async {
    late BuildContext hostContext;
    await tester.pumpWidget(
      ToastificationWrapper(
        config: const ToastificationConfig(
          alignment: Alignment.bottomCenter,
          maxToastLimit: 3,
          animationDuration: Duration(milliseconds: 200),
        ),
        child: MaterialApp(
          theme: AppThemes.buildTheme(palette ?? AppThemes.githubDark),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return hostContext;
  }

  testWidgets('shows a themed toast message and auto-dismisses', (
    tester,
  ) async {
    final context = await pumpHost(tester);

    AppToast.success(context, 'Saved successfully');
    await pumpToast(tester);

    expect(find.text('Saved successfully'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Saved successfully'), findsNothing);
  });

  testWidgets('runs action callback and dismisses toast on tap', (
    tester,
  ) async {
    final context = await pumpHost(tester);
    var actionTapped = false;

    AppToast.warning(
      context,
      'rust-analyzer is not installed.',
      actionLabel: 'Install',
      onAction: () => actionTapped = true,
    );
    await pumpToast(tester);

    expect(find.text('rust-analyzer is not installed.'), findsOneWidget);
    await tester.tap(find.text('Install'));
    await tester.pumpAndSettle();

    expect(actionTapped, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('rust-analyzer is not installed.'), findsNothing);
  });

  testWidgets('replace dismisses previous toasts', (tester) async {
    final context = await pumpHost(tester);

    AppToast.info(context, 'First toast');
    await pumpToast(tester);
    expect(find.text('First toast'), findsOneWidget);

    AppToast.error(context, 'Second toast', replace: true);
    await pumpToast(tester);

    expect(find.text('First toast'), findsNothing);
    expect(find.text('Second toast'), findsOneWidget);
    resetToasts();
  });
}
