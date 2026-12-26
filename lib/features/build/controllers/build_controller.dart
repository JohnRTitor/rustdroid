import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/mascot/crab_companion_controller.dart';
import '../../../core/services/foreground_service_bridge.dart';
import '../../../src/rust/api/build.dart' as build_api;
import '../../../src/rust/api/build.dart';
import '../../../src/rust/api/runtime.dart';
import '../../editor/models/diagnostic_item.dart';

part 'build_controller.freezed.dart';
part 'build_controller.g.dart';

/// The state of the cargo build controller.
@freezed
abstract class BuildState with _$BuildState {
  /// Creates the state of a fresh controller.
  const factory BuildState({
    /// Whether a cargo command is running.
    @Default(false) bool isBuilding,

    /// The result of the last finished command.
    BuildResult? lastResult,

    /// The command that is running, if any.
    BuildCommand? activeCommand,

    /// The profile the next command runs with.
    @Default(BuildProfile.debug) BuildProfile profile,
  }) = _BuildState;
}

/// Controller managing Cargo compilation runs, compiler diagnostics, and
/// toolchain status.
@Riverpod(keepAlive: true)
class BuildController extends _$BuildController {
  @override
  BuildState build() => const BuildState();

  /// Selects the profile of the next command.
  void setProfile(BuildProfile p) {
    state = state.copyWith(profile: p);
  }

  /// Execute a Cargo command on the given project path.
  Future<BuildResult> runCargo({
    required String projectPath,
    required BuildCommand command,
    BuildProfile? profileOverride,
    List<String> extraArgs = const [],
  }) async {
    state = state.copyWith(isBuilding: true, activeCommand: command);
    final crab = ref.read(crabCompanionControllerProvider.notifier);
    crab.onBuildStarted(command);
    final int session = await ForegroundServiceBridge.begin(
      label: 'Cargo ${command.name.toLowerCase()} running',
    );

    try {
      final BuildResult result = await build_api.buildProject(
        projectPath: projectPath,
        command: command,
        profile: profileOverride ?? state.profile,
        extraArgs: extraArgs,
      );
      state = state.copyWith(lastResult: result);
      crab.onBuildFinished(result.outcome, cancelled: false, command: command);
      return result;
    } catch (e) {
      final BuildResult errorResult = BuildResult(
        outcome: BuildOutcome(
          success: false,
          exitCode: -1,
          durationMs: BigInt.zero,
        ),
        messages: [
          CompilerMessage(
            level: CompilerLevel.error,
            message: 'Build execution error: $e',
            range: const TextRange(
              start: TextPosition(line: 1, column: 1),
              end: TextPosition(line: 1, column: 1),
            ),
            rendered: 'Error: $e\n',
          ),
        ],
        rawOutput: 'Failed to run cargo: $e',
      );
      state = state.copyWith(lastResult: errorResult);
      crab.onBuildFinished(
        errorResult.outcome,
        cancelled: false,
        command: command,
      );
      return errorResult;
    } finally {
      state = state.copyWith(isBuilding: false);
      await ForegroundServiceBridge.end(session);
    }
  }

  /// Executes a Cargo command and streams its events while it runs.
  ///
  /// The foreground session is held for the whole build and the controller
  /// reports the building state to its watchers.
  Stream<BuildEvent> streamCargo({
    required String projectPath,
    required BuildCommand command,
    BuildProfile? profileOverride,
    List<String> extraArgs = const [],
  }) async* {
    state = state.copyWith(isBuilding: true, activeCommand: command);
    final crab = ref.read(crabCompanionControllerProvider.notifier);
    crab.onBuildStarted(command);
    final int session = await ForegroundServiceBridge.begin(
      label: 'Cargo ${command.name.toLowerCase()} running',
    );

    bool cancelled = false;
    try {
      await for (final event in build_api.streamCargoBuildEvents(
        projectPath: projectPath,
        command: command,
        profile: profileOverride ?? state.profile,
        extraArgs: extraArgs,
      )) {
        switch (event) {
          case BuildEvent_Phase(
            :final phase,
            :final detail,
            :final passedCount,
          ):
            if (phase == BuildPhase.cancelled) cancelled = true;
            crab.onBuildPhase(phase, detail: detail, passedCount: passedCount);
          case BuildEvent_Finished(:final outcome):
            crab.onBuildFinished(
              outcome,
              cancelled: cancelled,
              command: command,
            );
          case BuildEvent_Output():
          case BuildEvent_Diagnostic():
          case BuildEvent_ToolMissing():
            break;
        }
        yield event;
      }
    } finally {
      state = state.copyWith(isBuilding: false);
      await ForegroundServiceBridge.end(session);
    }
  }

  /// Convert compiler messages into editor DiagnosticItem format.
  List<DiagnosticItem> toEditorDiagnostics(List<CompilerMessage> messages) {
    return messages
        .where((m) => m.filePath != null)
        .map(
          (m) => DiagnosticItem(
            fromLine: m.range.start.line,
            toLine: m.range.end.line,
            fromCol: m.range.start.column,
            toCol: m.range.end.column,
            severity: _compilerLevelName(m.level),
            message: m.message,
            filePath: m.filePath,
          ),
        )
        .toList();
  }

  /// The editor spelling of a compiler level.
  String _compilerLevelName(CompilerLevel level) => switch (level) {
    CompilerLevel.error => 'error',
    CompilerLevel.warning => 'warning',
    CompilerLevel.note => 'note',
    CompilerLevel.help => 'help',
    CompilerLevel.failureNote => 'failure-note',
    CompilerLevel.ice => 'error: internal compiler error',
  };
}
