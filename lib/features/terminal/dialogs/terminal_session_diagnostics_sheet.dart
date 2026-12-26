import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/terminal.dart' as terminal_api;
import '../controllers/terminal_controller.dart';
import '../controllers/terminal_workspace_controller.dart';

/// Diagnostics sheet shown when long-pressing a terminal tab (or choosing
/// "Session Info" from the overflow menu). Keeps startup noise out of the
/// terminal viewport while keeping session details one long-press away.
class TerminalSessionDiagnosticsSheet extends ConsumerStatefulWidget {
  const TerminalSessionDiagnosticsSheet({
    super.key,
    required this.tab,
    required this.onKill,
  });

  final TerminalTabEntry tab;
  final VoidCallback onKill;

  static Future<void> show(
    BuildContext context, {
    required TerminalTabEntry tab,
    required VoidCallback onKill,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => TerminalSessionDiagnosticsSheet(tab: tab, onKill: onKill),
    );
  }

  @override
  ConsumerState<TerminalSessionDiagnosticsSheet> createState() =>
      _TerminalSessionDiagnosticsSheetState();
}

class _TerminalSessionDiagnosticsSheetState
    extends ConsumerState<TerminalSessionDiagnosticsSheet> {
  String? _liveCommand;

  @override
  void initState() {
    super.initState();
    _loadLiveInfo();
  }

  void _loadLiveInfo() {
    final sessionId = ref
        .read(terminalControllerProvider(widget.tab.args))
        .sessionId;
    if (sessionId == null) return;
    try {
      for (final info in terminal_api.listTerminalSessions()) {
        if (info.id == sessionId) {
          if (mounted) setState(() => _liveCommand = info.command);
          break;
        }
      }
    } catch (_) {}
  }

  String _formatUptime(DateTime? startedAt) {
    if (startedAt == null) return '—';
    final diff = DateTime.now().difference(startedAt);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s';
    if (diff.inMinutes < 60) {
      return '${diff.inMinutes}m ${diff.inSeconds % 60}s';
    }
    return '${diff.inHours}h ${diff.inMinutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final state = ref.watch(terminalControllerProvider(widget.tab.args));
    final notifier = ref.read(
      terminalControllerProvider(widget.tab.args).notifier,
    );
    final target = widget.tab.args.target;
    final isSsh = target is SshTerminalTarget;
    final command = _liveCommand ?? state.resolvedCommand ?? '—';
    final cwd = state.currentCwd ?? widget.tab.cwd;
    final envCount = target is LocalTerminalTarget ? target.env.length : 0;
    final cols = notifier.cols;
    final rows = notifier.rows;

    final statusLabel = state.isRunning
        ? 'RUNNING'
        : (state.lastError != null
              ? 'ERROR'
              : (state.lastExitCode != null
                    ? 'EXIT ${state.lastExitCode}'
                    : 'ENDED'));
    final statusTone = state.isRunning
        ? AppBadgeTone.success
        : (state.lastError != null ? AppBadgeTone.error : AppBadgeTone.neutral);

    String summaryText() => [
      'Tab: ${widget.tab.title}',
      'Status: $statusLabel',
      if (state.sessionId != null) 'Session: #${state.sessionId}',
      'Type: ${isSsh ? 'SSH' : 'Local PTY'}',
      'Shell/Command: $command',
      if (!isSsh) 'Working Dir: $cwd',
      'Grid: ${cols}x$rows',
      if (state.startedAt != null) 'Uptime: ${_formatUptime(state.startedAt)}',
      if (state.lastError != null) 'Error: ${state.lastError}',
    ].join('\n');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  isSsh ? Icons.dns_outlined : Icons.terminal_rounded,
                  size: 20,
                  color: colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.tab.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                AppStatusBadge(statusLabel, tone: statusTone),
              ],
            ),
            const SizedBox(height: 12),
            AppGroupedCard(
              children: [
                _diagRow(
                  'Session',
                  state.sessionId != null ? '#${state.sessionId}' : 'None',
                ),
                _diagRow('Type', isSsh ? 'SSH Session' : 'Local PTY'),
                _diagRow('Shell / Cmd', command, mono: true),
                if (!isSsh) _diagRow('Working Dir', cwd, mono: true),
                _diagRow('Grid Size', '$cols × $rows', mono: true),
                _diagRow('Uptime', _formatUptime(state.startedAt)),
                if (!isSsh && envCount > 0)
                  _diagRow('Custom Env Vars', '$envCount keys'),
                if (state.lastExitCode != null)
                  _diagRow(
                    'Last Exit Code',
                    '${state.lastExitCode}',
                    mono: true,
                  ),
                if (state.lastError != null)
                  _diagRow('Last Error', state.lastError!, isError: true),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: summaryText()));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Diagnostics copied.')),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    notifier.restartSession();
                  },
                  icon: const Icon(Icons.replay_rounded, size: 16),
                  label: const Text('Restart'),
                ),
                if (state.isRunning)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      notifier.stopSession();
                    },
                    icon: const Icon(Icons.stop_circle_outlined, size: 16),
                    label: const Text('Stop'),
                  ),
                FilledButton.tonalIcon(
                  onPressed: () {
                    Navigator.pop(context);
                    widget.onKill();
                  },
                  style: FilledButton.styleFrom(
                    foregroundColor: colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Kill Tab'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _diagRow(
    String label,
    String value, {
    bool mono = false,
    bool isError = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: mono
                  ? monoStyle(
                      fontSize: 11.5,
                      color: isError
                          ? colorScheme.error
                          : colorScheme.onSurface,
                    )
                  : TextStyle(
                      fontSize: 12,
                      color: isError
                          ? colorScheme.error
                          : colorScheme.onSurface,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
