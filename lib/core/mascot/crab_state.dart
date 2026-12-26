import 'package:flutter/foundation.dart';

import '../../src/rust/api/build.dart';

/// State machine driving RustDroid's crab companion mascot.
///
/// Build-time states are driven strictly by real [BuildPhase] events emitted
/// from the Rust Cargo runner—never invented percentages.
enum CrabState {
  idle,
  coffeeBreak,
  checking,
  resolvingDependencies,
  downloading,
  compiling,
  linking,
  running,
  testsPassed,
  succeeded,
  failed,
  cancelled,
  dancing,
  floatingSpace,
  tickled,
}

/// Optional cosmetic outfits the crab can wear without changing core UX.
enum CrabOutfit { none, hardHat, captain, astronaut, coffeeMug }

/// Immutable snapshot of the crab companion's current state and history.
@immutable
class CrabSnapshot {
  const CrabSnapshot({
    this.state = CrabState.idle,
    this.activeDetail,
    this.outfit = CrabOutfit.none,
    this.unlockedOutfits = const <CrabOutfit>{CrabOutfit.none},
    this.lastBuildPassed,
    this.lastBuildDurationMs,
    this.lastTestsPassed,
    this.successfulBuilds = 0,
    this.celebrationMilestone,
    this.savedFlashVisible = false,
    this.spaceCrabFlightId = 0,
    this.danceOverlayVisible = false,
  });

  final CrabState state;

  /// Current crate, binary target, or short summary emitted by Cargo.
  final String? activeDetail;

  final CrabOutfit outfit;
  final Set<CrabOutfit> unlockedOutfits;

  final bool? lastBuildPassed;
  final int? lastBuildDurationMs;
  final int? lastTestsPassed;
  final int successfulBuilds;

  /// Short milestone label shown on first build / first passing test suite.
  final String? celebrationMilestone;

  /// Brief quiet indicator toggled after a file saves successfully.
  final bool savedFlashVisible;

  /// Incremented each time the 7x logo tap launches the space crab flight.
  final int spaceCrabFlightId;

  /// Whether the corner `:crab` dance overlay is currently visible.
  final bool danceOverlayVisible;

  static const Object _unset = Object();

  CrabSnapshot copyWith({
    CrabState? state,
    Object? activeDetail = _unset,
    CrabOutfit? outfit,
    Set<CrabOutfit>? unlockedOutfits,
    Object? lastBuildPassed = _unset,
    Object? lastBuildDurationMs = _unset,
    Object? lastTestsPassed = _unset,
    int? successfulBuilds,
    Object? celebrationMilestone = _unset,
    bool? savedFlashVisible,
    int? spaceCrabFlightId,
    bool? danceOverlayVisible,
  }) {
    return CrabSnapshot(
      state: state ?? this.state,
      activeDetail: activeDetail == _unset
          ? this.activeDetail
          : activeDetail as String?,
      outfit: outfit ?? this.outfit,
      unlockedOutfits: unlockedOutfits ?? this.unlockedOutfits,
      lastBuildPassed: lastBuildPassed == _unset
          ? this.lastBuildPassed
          : lastBuildPassed as bool?,
      lastBuildDurationMs: lastBuildDurationMs == _unset
          ? this.lastBuildDurationMs
          : lastBuildDurationMs as int?,
      lastTestsPassed: lastTestsPassed == _unset
          ? this.lastTestsPassed
          : lastTestsPassed as int?,
      successfulBuilds: successfulBuilds ?? this.successfulBuilds,
      celebrationMilestone: celebrationMilestone == _unset
          ? this.celebrationMilestone
          : celebrationMilestone as String?,
      savedFlashVisible: savedFlashVisible ?? this.savedFlashVisible,
      spaceCrabFlightId: spaceCrabFlightId ?? this.spaceCrabFlightId,
      danceOverlayVisible: danceOverlayVisible ?? this.danceOverlayVisible,
    );
  }
}

/// Maps a Rust-emitted [BuildPhase] into its matching [CrabState].
CrabState crabStateFromBuildPhase(BuildPhase phase) => switch (phase) {
  BuildPhase.checking => CrabState.checking,
  BuildPhase.resolvingDependencies => CrabState.resolvingDependencies,
  BuildPhase.downloading => CrabState.downloading,
  BuildPhase.compiling => CrabState.compiling,
  BuildPhase.linking => CrabState.linking,
  BuildPhase.running => CrabState.running,
  BuildPhase.testsPassed => CrabState.testsPassed,
  BuildPhase.succeeded => CrabState.succeeded,
  BuildPhase.failed => CrabState.failed,
  BuildPhase.cancelled => CrabState.cancelled,
};

/// Human-friendly labels and helpers for [CrabState].
extension CrabStateX on CrabState {
  bool get isBuilding => switch (this) {
    CrabState.checking ||
    CrabState.resolvingDependencies ||
    CrabState.downloading ||
    CrabState.compiling ||
    CrabState.linking ||
    CrabState.running => true,
    _ => false,
  };

  bool get isTerminal => switch (this) {
    CrabState.testsPassed ||
    CrabState.succeeded ||
    CrabState.failed ||
    CrabState.cancelled => true,
    _ => false,
  };

  String shortLabel({String? detail}) {
    final suffix = (detail != null && detail.isNotEmpty) ? ' $detail' : '';
    return switch (this) {
      CrabState.idle => 'Ready',
      CrabState.coffeeBreak => 'Coffee break',
      CrabState.checking => 'Checking$suffix…',
      CrabState.resolvingDependencies => 'Resolving$suffix…',
      CrabState.downloading => 'Downloading$suffix…',
      CrabState.compiling => 'Compiling$suffix…',
      CrabState.linking => 'Linking…',
      CrabState.running => 'Running$suffix…',
      CrabState.testsPassed =>
        (detail != null && detail.isNotEmpty)
            ? 'Tests passed ($detail)'
            : 'Tests passed',
      CrabState.succeeded => 'Build succeeded',
      CrabState.failed => 'Build failed',
      CrabState.cancelled => 'Cancelled',
      CrabState.dancing => 'Crab dance!',
      CrabState.floatingSpace => 'Space crab!',
      CrabState.tickled => 'Hehe!',
    };
  }

  String get moodLabel => switch (this) {
    CrabState.idle => 'Ready',
    CrabState.coffeeBreak => 'Sipping coffee',
    CrabState.checking ||
    CrabState.resolvingDependencies ||
    CrabState.downloading ||
    CrabState.compiling ||
    CrabState.linking ||
    CrabState.running => 'Busy',
    CrabState.testsPassed || CrabState.succeeded => 'Happy',
    CrabState.failed => 'Curious',
    CrabState.cancelled => 'Relaxed',
    CrabState.dancing => 'Vibing',
    CrabState.floatingSpace => 'Zero-G',
    CrabState.tickled => 'Ticklish',
  };
}

/// Display metadata for cosmetic [CrabOutfit] items.
extension CrabOutfitX on CrabOutfit {
  String get label => switch (this) {
    CrabOutfit.none => 'Classic',
    CrabOutfit.hardHat => 'Hard hat',
    CrabOutfit.captain => 'Cargo captain',
    CrabOutfit.astronaut => 'Space crab',
    CrabOutfit.coffeeMug => 'Coffee break',
  };
}
