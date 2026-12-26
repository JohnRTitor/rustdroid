import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../src/rust/api/build.dart';
import 'crab_state.dart';

part 'crab_companion_controller.g.dart';

/// App-wide controller driving RustDroid's crab companion state machine.
///
/// Updates from real Rust Cargo [BuildEvent] phase emissions, user actions
/// (save feedback, `:crab` dance, `:captain` outfit, 7x logo tap), and an
/// optional quiet coffee-break idle state.
@Riverpod(keepAlive: true)
class CrabCompanionController extends _$CrabCompanionController {
  Timer? _settleTimer;
  Timer? _saveFlashTimer;
  Timer? _danceTimer;
  Timer? _tickleTimer;
  CrabState _preTickleState = CrabState.idle;
  bool _sawTestsPassed = false;

  @override
  CrabSnapshot build() {
    ref.onDispose(() {
      _settleTimer?.cancel();
      _saveFlashTimer?.cancel();
      _danceTimer?.cancel();
      _tickleTimer?.cancel();
    });
    return const CrabSnapshot();
  }

  /// Marks the start of a real Cargo invocation.
  void onBuildStarted(BuildCommand command) {
    _settleTimer?.cancel();
    _sawTestsPassed = false;
    final initialState = switch (command) {
      BuildCommand.check => CrabState.checking,
      BuildCommand.run => CrabState.running,
      BuildCommand.test => CrabState.checking,
      BuildCommand.clean => CrabState.checking,
      BuildCommand.build => CrabState.compiling,
    };
    state = state.copyWith(
      state: initialState,
      activeDetail: null,
      celebrationMilestone: null,
    );
  }

  /// Applies a real [BuildPhase] transition streamed from `rustdroid-build`.
  void onBuildPhase(BuildPhase phase, {String? detail, int? passedCount}) {
    _settleTimer?.cancel();
    if (phase == BuildPhase.testsPassed) {
      _sawTestsPassed = true;
      final unlocked = <CrabOutfit>{
        ...state.unlockedOutfits,
        if (passedCount != null && passedCount > 0) CrabOutfit.hardHat,
      };
      final firstTest = state.lastTestsPassed == null && (passedCount ?? 0) > 0;
      state = state.copyWith(
        state: CrabState.testsPassed,
        activeDetail: detail,
        lastTestsPassed: passedCount ?? state.lastTestsPassed,
        unlockedOutfits: unlocked,
        celebrationMilestone: firstTest ? 'First passing test suite!' : null,
      );
      return;
    }

    // Preserve a parsed `testsPassed` state when Cargo emits trailing `succeeded`.
    if (phase == BuildPhase.succeeded && _sawTestsPassed) {
      return;
    }

    state = state.copyWith(
      state: crabStateFromBuildPhase(phase),
      activeDetail: detail,
    );
  }

  /// Applies the final outcome of a Cargo build/check/run/test command.
  void onBuildFinished(
    BuildOutcome outcome, {
    required bool cancelled,
    BuildCommand? command,
  }) {
    _settleTimer?.cancel();
    final durationMs = outcome.durationMs.toInt();

    if (cancelled) {
      state = state.copyWith(
        state: CrabState.cancelled,
        activeDetail: null,
        lastBuildPassed: false,
        lastBuildDurationMs: durationMs,
      );
      _scheduleIdle(const Duration(seconds: 4));
      return;
    }

    if (outcome.success) {
      final nextCount = state.successfulBuilds + 1;
      final unlocked = <CrabOutfit>{
        ...state.unlockedOutfits,
        if (command == BuildCommand.run) CrabOutfit.hardHat,
        if (nextCount >= 5) CrabOutfit.captain,
      };
      String? milestone;
      if (state.successfulBuilds == 0) {
        milestone = 'First successful build!';
      } else if (nextCount == 5 &&
          !state.unlockedOutfits.contains(CrabOutfit.captain)) {
        milestone = 'Unlocked Cargo Captain hat!';
      }
      state = state.copyWith(
        state: _sawTestsPassed ? CrabState.testsPassed : CrabState.succeeded,
        activeDetail: _sawTestsPassed ? state.activeDetail : null,
        lastBuildPassed: true,
        lastBuildDurationMs: durationMs,
        successfulBuilds: nextCount,
        unlockedOutfits: unlocked,
        celebrationMilestone: milestone ?? state.celebrationMilestone,
      );
      _scheduleIdle(const Duration(seconds: 5));
    } else {
      state = state.copyWith(
        state: CrabState.failed,
        activeDetail: null,
        lastBuildPassed: false,
        lastBuildDurationMs: durationMs,
        celebrationMilestone: null,
      );
    }
  }

  /// Shows a brief quiet `Saved` checkmark flash in the status footer.
  void triggerSavedFlash() {
    _saveFlashTimer?.cancel();
    state = state.copyWith(savedFlashVisible: true);
    _saveFlashTimer = Timer(const Duration(milliseconds: 1600), () {
      state = state.copyWith(savedFlashVisible: false);
    });
  }

  /// Plays the `:crab` dance easter egg in the IDE corner.
  void triggerDance() {
    _danceTimer?.cancel();
    state = state.copyWith(
      state: state.state.isBuilding ? state.state : CrabState.dancing,
      danceOverlayVisible: true,
    );
    _danceTimer = Timer(const Duration(milliseconds: 4200), () {
      state = state.copyWith(
        danceOverlayVisible: false,
        state: state.state == CrabState.dancing ? CrabState.idle : state.state,
      );
    });
  }

  /// Dismisses the `:crab` dance overlay early on tap.
  void dismissDance() {
    _danceTimer?.cancel();
    state = state.copyWith(
      danceOverlayVisible: false,
      state: state.state == CrabState.dancing ? CrabState.idle : state.state,
    );
  }

  /// Launches the 7x logo tap Space Crab flight and unlocks the helmet.
  void triggerSpaceCrab() {
    final unlocked = <CrabOutfit>{
      ...state.unlockedOutfits,
      CrabOutfit.astronaut,
    };
    state = state.copyWith(
      unlockedOutfits: unlocked,
      spaceCrabFlightId: state.spaceCrabFlightId + 1,
    );
  }

  /// Toggles the `:captain` Cargo Cult outfit.
  void toggleCaptainOutfit() {
    final next = state.outfit == CrabOutfit.captain
        ? CrabOutfit.none
        : CrabOutfit.captain;
    final unlocked = <CrabOutfit>{...state.unlockedOutfits, CrabOutfit.captain};
    state = state.copyWith(outfit: next, unlockedOutfits: unlocked);
  }

  /// Sets a specific outfit on the crab.
  void setOutfit(CrabOutfit outfit) {
    state = state.copyWith(outfit: outfit);
  }

  /// Plays a quick playful tickle animation when the user taps the hero crab.
  void tickle() {
    if (state.state.isBuilding) return;
    if (state.state != CrabState.tickled) {
      _preTickleState = state.state == CrabState.dancing
          ? CrabState.idle
          : state.state;
    }
    _tickleTimer?.cancel();
    state = state.copyWith(state: CrabState.tickled);
    _tickleTimer = Timer(const Duration(milliseconds: 1150), () {
      if (state.state == CrabState.tickled) {
        state = state.copyWith(state: _preTickleState);
      }
    });
  }

  /// Transitions an idle crab into its cozy coffee-break pose.
  void enterCoffeeBreak() {
    if (state.state != CrabState.idle) return;
    state = state.copyWith(state: CrabState.coffeeBreak);
  }

  /// Wakes the crab up from its coffee break when the user interacts.
  void markUserActivity() {
    if (state.state == CrabState.coffeeBreak) {
      state = state.copyWith(state: CrabState.idle);
    }
  }

  void _scheduleIdle(Duration delay) {
    _settleTimer?.cancel();
    _settleTimer = Timer(delay, () {
      if (state.state.isTerminal) {
        state = state.copyWith(
          state: CrabState.idle,
          activeDetail: null,
          celebrationMilestone: null,
        );
      }
    });
  }
}
