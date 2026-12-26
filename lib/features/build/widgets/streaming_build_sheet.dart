import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/mascot/crab_painter.dart';
import '../../../core/mascot/crab_state.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/build.dart' as build_api;
import '../../../src/rust/api/build.dart';

/// Bottom sheet that follows a Cargo build while it runs.
///
/// It consumes the [BuildEvent] stream of the Rust core, shows the output and
/// the compiler diagnostics live and resolves with the assembled
/// [BuildResult] when the build is finished (or `null` when the user closed
/// the sheet first). A running build can be cancelled from the sheet.
class StreamingBuildSheet extends StatefulWidget {
  /// Creates the sheet of [events].
  const StreamingBuildSheet({
    super.key,
    required this.events,
    required this.commandName,
    required this.onFinished,
    this.onSelectMessage,
    this.closeOnSuccess = false,
    this.stopBuild = build_api.stopCargoBuild,
    this.onInstallToolchain,
  });

  /// The events of the build.
  final Stream<BuildEvent> events;

  /// The command that is shown in the header.
  final String commandName;

  /// Called once with the assembled result of the build.
  final ValueChanged<BuildResult> onFinished;

  /// Called when a diagnostic is tapped.
  final ValueChanged<CompilerMessage>? onSelectMessage;

  /// Whether the sheet closes itself when the build succeeded.
  final bool closeOnSuccess;

  /// Stops the running build.
  ///
  /// Defaults to the Rust core. Widget tests inject a no-op: the native
  /// library is not loaded there.
  final VoidCallback stopBuild;

  /// Opens the toolchain manager, offered when Cargo could not be started.
  ///
  /// `null` hides the entry: a sheet that was opened from somewhere without a
  /// toolchain context only reports the failure.
  final VoidCallback? onInstallToolchain;

  /// Shows the sheet and resolves with the result of the build.
  ///
  /// The future resolves to `null` when the sheet is closed before the build
  /// ended.
  static Future<BuildResult?> show(
    BuildContext context, {
    required Stream<BuildEvent> events,
    required String commandName,
    ValueChanged<CompilerMessage>? onSelectMessage,
    bool closeOnSuccess = false,
    VoidCallback stopBuild = build_api.stopCargoBuild,
    VoidCallback? onInstallToolchain,
  }) {
    final Completer<BuildResult?> completer = Completer<BuildResult?>();
    final Future<void> closed = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StreamingBuildSheet(
        events: events,
        commandName: commandName,
        onSelectMessage: onSelectMessage,
        closeOnSuccess: closeOnSuccess,
        stopBuild: stopBuild,
        onInstallToolchain: onInstallToolchain,
        onFinished: (result) {
          if (!completer.isCompleted) completer.complete(result);
        },
      ),
    );
    unawaited(
      closed.whenComplete(() {
        if (!completer.isCompleted) completer.complete(null);
      }),
    );
    return completer.future;
  }

  @override
  State<StreamingBuildSheet> createState() => _StreamingBuildSheetState();
}

class _StreamingBuildSheetState extends State<StreamingBuildSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(
    length: 2,
    vsync: this,
  );
  final ScrollController _outputScroll = ScrollController();
  StreamSubscription<BuildEvent>? _subscription;

  final List<String> _lines = <String>[];
  final List<CompilerMessage> _messages = <CompilerMessage>[];

  bool _finished = false;
  bool _success = false;
  bool _cancelling = false;
  bool _reported = false;
  CrabState _crabState = CrabState.checking;
  String? _phaseDetail;

  /// The tool the build could not start, if any.
  String? _missingTool;
  int _exitCode = 0;
  BigInt _durationMs = BigInt.zero;

  @override
  void initState() {
    super.initState();
    _subscription = widget.events.listen(
      _onEvent,
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _finished = true;
          _success = false;
          _lines.add('error: $error');
        });
        _finish();
      },
      onDone: _finish,
    );
  }

  @override
  void dispose() {
    // A build that is still running is stopped when the sheet goes away:
    // its stream would have no reader left.
    if (!_finished) {
      widget.stopBuild();
    }
    unawaited(_subscription?.cancel());
    _tabController.dispose();
    _outputScroll.dispose();
    super.dispose();
  }

  /// Applies one event of the build.
  void _onEvent(BuildEvent event) {
    if (!mounted) return;
    setState(() {
      switch (event) {
        case BuildEvent_Output(:final line):
          _lines.add(line);
        case BuildEvent_Diagnostic(:final message):
          _messages.add(message);
          _lines.add(message.rendered ?? message.message);
        case BuildEvent_Phase(:final phase, :final detail):
          if (phase == BuildPhase.cancelled) {
            _cancelling = true;
          }
          _crabState = crabStateFromBuildPhase(phase);
          _phaseDetail = detail;
        case BuildEvent_ToolMissing(:final tool, :final message):
          _missingTool = tool;
          _crabState = CrabState.failed;
          _phaseDetail = tool;
          _lines.add('error: $message');
          _lines.add(
            'hint: $tool could not be started - install the Rust toolchain '
            'in the Toolchain manager.',
          );
        case BuildEvent_Finished(:final outcome):
          _finished = true;
          _success = outcome.success;
          _exitCode = outcome.exitCode;
          _durationMs = outcome.durationMs;
          if (_cancelling) {
            _crabState = CrabState.cancelled;
          } else if (_crabState != CrabState.testsPassed) {
            _crabState = outcome.success
                ? CrabState.succeeded
                : CrabState.failed;
          }
      }
    });
    if (event is BuildEvent_Finished) _finish();
    _scrollToBottom();
  }

  /// Reports the assembled result exactly once.
  void _finish() {
    if (_reported) return;
    _reported = true;
    HapticFeedback.lightImpact();
    final BuildResult result = BuildResult(
      outcome: BuildOutcome(
        success: _success && !_cancelling,
        exitCode: _exitCode,
        durationMs: _durationMs,
      ),
      messages: _messages,
      rawOutput: _lines.join('\n'),
    );
    widget.onFinished(result);
    if (widget.closeOnSuccess && result.outcome.success && mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Requests the cancellation of the running build.
  void _cancel() {
    if (_finished || _cancelling) return;
    setState(() {
      _cancelling = true;
      _crabState = CrabState.cancelled;
    });
    widget.stopBuild();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_outputScroll.hasClients) {
        _outputScroll.jumpTo(_outputScroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colorScheme = theme.colorScheme;
    final AppSemanticColors semantics = context.semantics;

    final String status = _finished
        ? (_success && !_cancelling ? 'SUCCESS' : 'FAILED')
        : (_cancelling ? 'CANCELLING' : 'RUNNING');
    final Color statusColor = switch (status) {
      'SUCCESS' => semantics.success,
      'FAILED' => semantics.error,
      'CANCELLING' => semantics.warning,
      _ => semantics.info,
    };

    return SafeArea(
      child: Container(
        height: MediaQuery.of(context).size.height * 0.65,
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  CrabMascot(
                    state: _crabState,
                    size: 28,
                    accentColor: statusColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.commandName,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (!_finished || _phaseDetail != null)
                          Text(
                            _crabState.shortLabel(detail: _phaseDetail),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      status,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: statusColor,
                      ),
                    ),
                  ),
                  if (_finished) ...[
                    const SizedBox(width: 8),
                    Text(
                      '$_durationMs ms',
                      style: monoStyle(
                        color: colorScheme.outline,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (!_finished)
                    TextButton.icon(
                      onPressed: _cancel,
                      icon: const Icon(Icons.stop_rounded, size: 16),
                      label: const Text('Stop'),
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
            ),
            TabBar(
              controller: _tabController,
              tabs: [
                Tab(
                  icon: const Icon(Icons.terminal_rounded, size: 18),
                  text: 'Output (${_lines.length})',
                ),
                Tab(
                  icon: const Icon(Icons.bug_report_outlined, size: 18),
                  text: 'Messages (${_messages.length})',
                ),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [_buildOutput(context), _buildMessages(context)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether the install action can be offered for the missing tool.
  bool get _toolInstallActionAvailable =>
      _missingTool != null && widget.onInstallToolchain != null;

  /// The live console output.
  Widget _buildOutput(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final Widget output = _lines.isEmpty
        ? Center(
            child: Text(
              'Waiting for the build output…',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          )
        : ListView.builder(
            controller: _outputScroll,
            padding: const EdgeInsets.all(14),
            itemCount: _lines.length,
            itemBuilder: (context, index) {
              final String line = _lines[index];
              final bool isError = line.toLowerCase().contains('error');
              return Text(
                line,
                style: monoStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: isError ? semantics.error : colorScheme.onSurface,
                ),
              );
            },
          );

    return Container(
      color: colorScheme.surfaceContainerLowest,
      width: double.infinity,
      child: !_toolInstallActionAvailable
          ? output
          : Column(
              children: [
                Expanded(child: output),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        // The sheet has no reason to stay: the toolchain
                        // manager is where the failure is fixed.
                        Navigator.pop(context);
                        widget.onInstallToolchain!();
                      },
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('Install toolchain'),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// The compiler diagnostics, tappable to jump to the source.
  Widget _buildMessages(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    if (_messages.isEmpty) {
      return Center(
        child: Text(
          _finished ? 'No errors or warnings emitted.' : 'No diagnostics yet.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: _messages.length,
      itemBuilder: (context, index) {
        final CompilerMessage message = _messages[index];
        final bool isError = message.level == CompilerLevel.error;
        final Color messageColor = isError
            ? context.semantics.error
            : context.semantics.warning;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: messageColor.withValues(alpha: 0.08),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: messageColor.withValues(alpha: 0.25)),
            ),
            child: ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: Icon(
                isError ? Icons.error_rounded : Icons.warning_amber_rounded,
                color: messageColor,
              ),
              title: Text(
                message.message,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                '${message.filePath ?? "unknown"}:${message.range.start.line}:${message.range.start.column}',
                style: monoStyle(
                  fontSize: 11,
                  color: theme.colorScheme.outline,
                ),
              ),
              onTap: () {
                Navigator.pop(context);
                widget.onSelectMessage?.call(message);
              },
            ),
          ),
        );
      },
    );
  }
}
