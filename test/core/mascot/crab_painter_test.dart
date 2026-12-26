import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rustdroid/core/mascot/crab_aquarium_sheet.dart';
import 'package:rustdroid/core/mascot/crab_painter.dart';
import 'package:rustdroid/core/mascot/crab_state.dart';

void main() {
  group('CrabMascot', () {
    testWidgets('paints every state and outfit cleanly with animations off', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Wrap(
                children: [
                  for (final state in CrabState.values)
                    CrabMascot(state: state, size: 28),
                  for (final outfit in CrabOutfit.values)
                    CrabMascot(
                      state: CrabState.idle,
                      outfit: outfit,
                      size: 28,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      // pumpAndSettle completes immediately when no animation ticker is active.
      await tester.pumpAndSettle();
      expect(find.byType(CrabMascot), findsWidgets);
    });

    testWidgets('aquarium sheet renders cleanly with reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: CrabAquariumSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Crab Aquarium'), findsOneWidget);
    });
  });
}
