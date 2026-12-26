import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/mascot/crab_companion_controller.dart';
import 'package:rustdroid/core/mascot/crab_state.dart';
import 'package:rustdroid/src/rust/api/build.dart';

void main() {
  group('CrabCompanionController', () {
    ProviderContainer makeContainer() {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      return container;
    }

    test('maps real BuildPhase events without inventing percentages', () {
      final container = makeContainer();
      final ctrl = container.read(crabCompanionControllerProvider.notifier);

      ctrl.onBuildStarted(BuildCommand.build);
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.compiling,
      );

      ctrl.onBuildPhase(BuildPhase.resolvingDependencies, detail: 'crates.io');
      var snap = container.read(crabCompanionControllerProvider);
      expect(snap.state, CrabState.resolvingDependencies);
      expect(snap.activeDetail, 'crates.io');

      ctrl.onBuildPhase(BuildPhase.downloading, detail: 'tokio');
      snap = container.read(crabCompanionControllerProvider);
      expect(snap.state, CrabState.downloading);
      expect(snap.activeDetail, 'tokio');
      expect(
        snap.state.shortLabel(detail: snap.activeDetail),
        'Downloading tokio…',
      );

      ctrl.onBuildPhase(BuildPhase.linking);
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.linking,
      );
    });

    test('preserves testsPassed state when Cargo emits trailing succeeded', () {
      final container = makeContainer();
      final ctrl = container.read(crabCompanionControllerProvider.notifier);

      ctrl.onBuildStarted(BuildCommand.test);
      ctrl.onBuildPhase(
        BuildPhase.testsPassed,
        detail: '24 passed',
        passedCount: 24,
      );
      ctrl.onBuildPhase(BuildPhase.succeeded);

      final snap = container.read(crabCompanionControllerProvider);
      expect(snap.state, CrabState.testsPassed);
      expect(snap.lastTestsPassed, 24);
      expect(snap.celebrationMilestone, 'First passing test suite!');
    });

    test('tracks build completion, cancellation, and captain milestone', () {
      final container = makeContainer();
      final ctrl = container.read(crabCompanionControllerProvider.notifier);
      final ok = BuildOutcome(
        success: true,
        exitCode: 0,
        durationMs: BigInt.from(1200),
      );
      final fail = BuildOutcome(
        success: false,
        exitCode: 101,
        durationMs: BigInt.from(800),
      );

      ctrl.onBuildStarted(BuildCommand.run);
      ctrl.onBuildFinished(ok, cancelled: false, command: BuildCommand.run);
      var snap = container.read(crabCompanionControllerProvider);
      expect(snap.state, CrabState.succeeded);
      expect(snap.successfulBuilds, 1);
      expect(snap.unlockedOutfits, contains(CrabOutfit.hardHat));
      expect(snap.celebrationMilestone, 'First successful build!');

      for (var i = 0; i < 4; i++) {
        ctrl.onBuildStarted(BuildCommand.build);
        ctrl.onBuildFinished(ok, cancelled: false, command: BuildCommand.build);
      }
      snap = container.read(crabCompanionControllerProvider);
      expect(snap.successfulBuilds, 5);
      expect(snap.unlockedOutfits, contains(CrabOutfit.captain));

      ctrl.onBuildStarted(BuildCommand.build);
      ctrl.onBuildFinished(fail, cancelled: true);
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.cancelled,
      );

      ctrl.onBuildStarted(BuildCommand.build);
      ctrl.onBuildFinished(fail, cancelled: false);
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.failed,
      );
    });

    test('handles dance, captain toggle, space crab, and coffee break', () {
      final container = makeContainer();
      final ctrl = container.read(crabCompanionControllerProvider.notifier);

      ctrl.enterCoffeeBreak();
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.coffeeBreak,
      );
      ctrl.markUserActivity();
      expect(
        container.read(crabCompanionControllerProvider).state,
        CrabState.idle,
      );

      ctrl.toggleCaptainOutfit();
      expect(
        container.read(crabCompanionControllerProvider).outfit,
        CrabOutfit.captain,
      );
      ctrl.toggleCaptainOutfit();
      expect(
        container.read(crabCompanionControllerProvider).outfit,
        CrabOutfit.none,
      );

      ctrl.triggerDance();
      expect(
        container.read(crabCompanionControllerProvider).danceOverlayVisible,
        isTrue,
      );
      ctrl.dismissDance();
      expect(
        container.read(crabCompanionControllerProvider).danceOverlayVisible,
        isFalse,
      );

      ctrl.triggerSpaceCrab();
      final snap = container.read(crabCompanionControllerProvider);
      expect(snap.spaceCrabFlightId, 1);
      expect(snap.unlockedOutfits, contains(CrabOutfit.astronaut));
    });
  });
}
