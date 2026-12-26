import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:terminal_view/terminal_view.dart' as tv;

import '../../../app/providers.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/terminal.dart' as terminal_api;
import '../../../src/rust/api/terminal.dart';
import '../../settings/controllers/settings_providers.dart';
import '../controllers/terminal_controller.dart';
import '../controllers/terminal_workspace_controller.dart';
import '../dialogs/ssh_connect_dialog.dart';
import '../dialogs/terminal_cwd_sheet.dart';
import '../dialogs/terminal_session_diagnostics_sheet.dart';
import '../dialogs/terminal_settings_dialog.dart';
import '../widgets/terminal_bottom_bar.dart';

/// Full-screen view of the persistent multi-tab PTY terminal workspace.
///
/// Pressing Back minimizes this screen while keeping every terminal session
/// running in the background (accessible from the integrated drawer). Long-press
/// any tab pill to inspect its diagnostics; swipe left on the extra-keys bar
/// to toggle the Termux-style command input bar.
class TerminalPage extends ConsumerStatefulWidget {
  final String cwd;
  final String title;
  final String? initialCommand;
  final Map<String, String> initialEnv;

  /// When `true`, shows the currently open workspace tabs without spawning an
  /// extra tab (used when maximizing from the bottom drawer).
  final bool reuseExisting;

  const TerminalPage({
    super.key,
    required this.cwd,
    this.title = 'Terminal',
    this.initialCommand,
    this.initialEnv = const <String, String>{},
    this.reuseExisting = false,
  });

  @override
  ConsumerState<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends ConsumerState<TerminalPage> {
  bool _showCommandInput = false;
  final FocusNode _commandFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final workspace = ref.read(terminalWorkspaceControllerProvider.notifier);
      final current = ref.read(terminalWorkspaceControllerProvider);
      if (widget.reuseExisting && current.tabs.isNotEmpty) {
        return;
      }
      if (widget.initialCommand != null && widget.initialCommand!.isNotEmpty) {
        workspace.createLocalTab(
          cwd: widget.cwd,
          title: widget.title == 'Terminal' ? null : widget.title,
          command: widget.initialCommand,
          env: widget.initialEnv,
        );
      } else {
        workspace.openOrCreateLocalTab(cwd: widget.cwd, env: widget.initialEnv);
      }
    });
  }

  @override
  void dispose() {
    _commandFocusNode.dispose();
    super.dispose();
  }

  Future<void> _addSshTab() async {
    SettingsStore? settings;
    try {
      settings = ref.read(settingsStoreProvider);
    } catch (_) {
      settings = null;
    }
    final connection = await SshConnectDialog.show(context, store: settings);
    if (connection == null || !mounted) return;
    ref
        .read(terminalWorkspaceControllerProvider.notifier)
        .createSshTab(connection, fallbackCwd: widget.cwd);
  }

  void _addNewTab({String? cwd}) {
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);
    final targetCwd = cwd ?? notifier.resolveDefaultCwd(widget.cwd);
    notifier.createLocalTab(cwd: targetCwd);
  }

  void _killTab(int tabId) {
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);
    final wasLast =
        ref.read(terminalWorkspaceControllerProvider).tabs.length <= 1;
    notifier.closeAndKillTab(tabId);
    if (wasLast && mounted && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _dockToDrawer() {
    ref.read(terminalWorkspaceControllerProvider.notifier).openDrawer();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _showDiagnostics(TerminalTabEntry tab) {
    HapticFeedback.mediumImpact();
    TerminalSessionDiagnosticsSheet.show(
      context,
      tab: tab,
      onKill: () => _killTab(tab.tabId),
    );
  }

  void _openCwdSheet(TerminalTabEntry activeTab, TerminalState state) {
    final currentCwd = switch (activeTab.args.target) {
      LocalTerminalTarget(:final String cwd) => state.currentCwd ?? cwd,
      SshTerminalTarget() => null,
    };
    TerminalCwdSheet.show(
      context,
      currentCwd: currentCwd,
      onJump: activeTab.isSsh
          ? null
          : (path) {
              ref
                  .read(terminalControllerProvider(activeTab.args).notifier)
                  .jumpToDirectory(path);
              ref
                  .read(terminalWorkspaceControllerProvider.notifier)
                  .updateTabCwd(activeTab.tabId, path);
            },
      onOpenNewTab: (path) => _addNewTab(cwd: path),
    );
  }

  Future<void> _copySelection(
    tv.Terminal terminal,
    tv.TerminalController viewController,
  ) async {
    final selection = viewController.selection;
    if (selection == null) return;
    final text = terminal.buffer.getText(selection);
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    viewController.clearSelection();
  }

  Future<void> _pasteClipboard(tv.Terminal terminal) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) {
      terminal.paste(text);
    }
  }

  Future<void> _showActiveSessions() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _ActiveSessionsSheet(),
    );
  }

  void _toggleCommandInput([bool? value]) {
    final next = value ?? !_showCommandInput;
    setState(() => _showCommandInput = next);
    if (next) {
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted && _showCommandInput) {
          _commandFocusNode.requestFocus();
        }
      });
    } else {
      _commandFocusNode.unfocus();
    }
  }

  String _shellBadgeLabel(TerminalTabEntry activeTab, TerminalState state) {
    if (activeTab.isSsh) return 'ssh';
    final cmd = state.resolvedCommand;
    if (cmd == null || cmd.isEmpty) return 'shell';
    final base = cmd.split('/').last.toLowerCase();
    if (base.contains('bash')) return 'bash';
    if (base.contains('busybox')) return 'ash';
    if (base.contains('zsh')) return 'zsh';
    return base.isEmpty ? 'shell' : base;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final workspace = ref.watch(terminalWorkspaceControllerProvider);
    final workspaceNotifier = ref.read(
      terminalWorkspaceControllerProvider.notifier,
    );
    final showPathStrip = ref.watch(
      terminalSettingsProvider.select((s) => s.showPathStrip),
    );
    final activeTab = workspace.activeTab;

    if (activeTab == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final provider = terminalControllerProvider(activeTab.args);
    final state = ref.watch(provider);
    final terminal = ref.read(provider.notifier).terminal;
    final viewController = workspaceNotifier.viewControllerFor(activeTab.tabId);
    final pathDisplay = switch (activeTab.args.target) {
      LocalTerminalTarget(:final String cwd) => formatShortPath(
        state.currentCwd ?? cwd,
      ),
      SshTerminalTarget(:final String label) => label,
    };

    return Scaffold(
      backgroundColor: state.theme.background,
      body: SafeArea(
        child: Column(
          children: [
            // Unified compact 48dp top bar (Option A & Option B)
            Container(
              height: 48,
              decoration: BoxDecoration(
                color: colorScheme.surface,
                border: Border(
                  bottom: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
              ),
              child: Row(
                children: [
                  if (Navigator.of(context).canPop())
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded, size: 20),
                      tooltip: 'Minimize (keep running)',
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.of(context).pop(),
                    )
                  else
                    const SizedBox(width: 8),
                  Expanded(
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 7,
                      ),
                      itemCount: workspace.tabs.length + 1,
                      itemBuilder: (context, index) {
                        if (index == workspace.tabs.length) {
                          return IconButton(
                            icon: Icon(
                              Icons.add_rounded,
                              size: context.ui.iconSize,
                            ),
                            tooltip: 'Add Tab',
                            constraints: const BoxConstraints(
                              minWidth: 34,
                              minHeight: 34,
                            ),
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            onPressed: _addNewTab,
                          );
                        }

                        final tab = workspace.tabs[index];
                        final isSelected = tab.tabId == activeTab.tabId;
                        final isRunning = ref.watch(
                          terminalControllerProvider(tab.args)
                              .select((s) => s.isRunning),
                        );
                        final showClose = workspace.tabs.length > 1;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () => workspaceNotifier.selectTab(tab.tabId),
                            onLongPress: () => _showDiagnostics(tab),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: EdgeInsets.only(
                                left: 10,
                                right: showClose ? 2 : 10,
                              ),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? colorScheme.surfaceContainerHigh
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? colorScheme.primary
                                      : colorScheme.outlineVariant.withValues(
                                          alpha: 0.45,
                                        ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isRunning
                                          ? Colors.green
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    tab.title,
                                    style: TextStyle(
                                      fontSize: context.ui.labelFontSize,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: isSelected
                                          ? colorScheme.onSurface
                                          : colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (showClose)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => _killTab(tab.tabId),
                                      child: const SizedBox(
                                        width: 26,
                                        height: 26,
                                        child: Center(
                                          child: Icon(
                                            Icons.close_rounded,
                                            size: 14,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (Navigator.of(context).canPop())
                    IconButton(
                      icon: const Icon(
                        Icons.vertical_align_bottom_rounded,
                        size: 19,
                      ),
                      tooltip: 'Dock to Drawer',
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      onPressed: _dockToDrawer,
                    ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert_rounded, size: 20),
                    constraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    padding: EdgeInsets.zero,
                    onSelected: (val) {
                      switch (val) {
                        case 'cwd':
                          _openCwdSheet(activeTab, state);
                        case 'toggle_strip':
                          ref
                              .read(terminalSettingsProvider.notifier)
                              .setShowPathStrip(!showPathStrip);
                        case 'toggle_command_bar':
                          _toggleCommandInput();
                        case 'info':
                          _showDiagnostics(activeTab);
                        case 'ssh':
                          _addSshTab();
                        case 'settings':
                          TerminalSettingsDialog.show(context, activeTab.args);
                        case 'copy':
                          _copySelection(terminal, viewController);
                        case 'paste':
                          _pasteClipboard(terminal);
                        case 'sessions':
                          _showActiveSessions();
                        case 'rerun_command':
                          ref.read(provider.notifier).rerunLastCommand();
                        case 'restart':
                          ref.read(provider.notifier).restartSession();
                        case 'stop':
                          ref.read(provider.notifier).stopSession();
                        case 'close':
                          _killTab(activeTab.tabId);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'cwd',
                        child: Row(
                          children: [
                            Icon(Icons.folder_open_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Directory & Presets'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'toggle_strip',
                        child: Row(
                          children: [
                            Icon(
                              showPathStrip
                                  ? Icons.view_headline_rounded
                                  : Icons.view_stream_rounded,
                              size: 17,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              showPathStrip
                                  ? 'Compact Header (Hide Strip)'
                                  : 'Show Path Strip',
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'toggle_command_bar',
                        child: Row(
                          children: [
                            const Icon(Icons.input_rounded, size: 17),
                            const SizedBox(width: 10),
                            Text(
                              _showCommandInput
                                  ? 'Show Extra Keys'
                                  : 'Command Input Bar',
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'info',
                        child: Row(
                          children: [
                            Icon(Icons.info_outline_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Session Info'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'ssh',
                        child: Row(
                          children: [
                            Icon(Icons.dns_outlined, size: 17),
                            SizedBox(width: 10),
                            Text('New SSH Tab'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'settings',
                        child: Row(
                          children: [
                            Icon(Icons.tune_rounded, size: 17),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Terminal Settings',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'copy',
                        child: Row(
                          children: [
                            Icon(Icons.copy_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Copy Selection'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'paste',
                        child: Row(
                          children: [
                            Icon(Icons.paste_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Paste'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'sessions',
                        child: Row(
                          children: [
                            Icon(Icons.list_alt_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Active Sessions'),
                          ],
                        ),
                      ),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                        value: 'rerun_command',
                        enabled:
                            activeTab.args.target is LocalTerminalTarget &&
                            (activeTab.args.target as LocalTerminalTarget)
                                    .command !=
                                null,
                        child: Row(
                          children: [
                            const Icon(Icons.repeat_rounded, size: 17),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                activeTab.args.target is LocalTerminalTarget &&
                                        (activeTab.args.target
                                                    as LocalTerminalTarget)
                                                .command !=
                                            null
                                    ? 'Re-run last command'
                                    : 'Re-run last command (none)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'restart',
                        child: Row(
                          children: [
                            Icon(Icons.replay_rounded, size: 17),
                            SizedBox(width: 10),
                            Text('Restart Session'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'stop',
                        enabled: state.isRunning,
                        child: const Row(
                          children: [
                            Icon(Icons.stop_circle_outlined, size: 17),
                            SizedBox(width: 10),
                            Text('Stop Process'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'close',
                        child: Row(
                          children: [
                            Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Kill & Close Tab',
                                style: TextStyle(color: colorScheme.error),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Slim 28dp path / shell / command-bar strip (Option A)
            if (showPathStrip)
              Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.7),
                  border: Border(
                    bottom: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => _openCwdSheet(activeTab, state),
                        borderRadius: BorderRadius.circular(4),
                        child: Row(
                          children: [
                            Icon(
                              activeTab.isSsh
                                  ? Icons.dns_outlined
                                  : Icons.folder_outlined,
                              size: 13.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                pathDisplay,
                                style: monoStyle(
                                  fontSize: 11,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.arrow_drop_down_rounded,
                              size: 15,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => _showDiagnostics(activeTab),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          _shellBadgeLabel(activeTab, state),
                          style: monoStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: _toggleCommandInput,
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        child: Tooltip(
                          message: _showCommandInput
                              ? 'Switch to Extra Keys'
                              : 'Switch to Command Input (or swipe left)',
                          child: Icon(
                            _showCommandInput
                                ? Icons.keyboard_command_key_rounded
                                : Icons.code_rounded,
                            size: 15,
                            color: _showCommandInput
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: tv.TerminalView(
                  terminal,
                  controller: viewController,
                  theme: state.theme,
                  blinkInterval: state.cursorBlink
                      ? const Duration(milliseconds: 530)
                      : null,
                  deleteDetection: true,
                  glyphAtlas: true,
                  resizeSettleDelay: const Duration(milliseconds: 80),
                  textStyle: tv.TerminalStyle(
                    fontSize: state.fontSize,
                    fontFamily: state.fontFamily,
                  ),
                ),
              ),
            ),
            if (state.showExtraKeys)
              TerminalBottomBar(
                args: activeTab.args,
                showCommandInput: _showCommandInput,
                commandFocusNode: _commandFocusNode,
                onCommandInputVisibilityChanged: (visible) {
                  if (mounted && _showCommandInput != visible) {
                    setState(() => _showCommandInput = visible);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// A compact list of the live terminal sessions with a kill action.
class _ActiveSessionsSheet extends StatefulWidget {
  const _ActiveSessionsSheet();

  @override
  State<_ActiveSessionsSheet> createState() => _ActiveSessionsSheetState();
}

class _ActiveSessionsSheetState extends State<_ActiveSessionsSheet> {
  late Future<List<TerminalSessionInfo>> _sessions;

  @override
  void initState() {
    super.initState();
    _sessions = _load();
  }

  Future<List<TerminalSessionInfo>> _load() async {
    return terminal_api.listTerminalSessions();
  }

  void _reload() {
    setState(() {
      _sessions = _load();
    });
  }

  Future<void> _kill(TerminalSessionInfo info) async {
    try {
      await terminal_api.killTerminal(sessionId: info.id);
    } catch (_) {
      // A session that already exited is already gone from the list.
    }
    if (!mounted) return;
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Active Sessions',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                  tooltip: 'Refresh',
                  onPressed: _reload,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Flexible(
              child: FutureBuilder<List<TerminalSessionInfo>>(
                future: _sessions,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'Could not read the terminal sessions.',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    );
                  }
                  final sessions =
                      snapshot.data ?? const <TerminalSessionInfo>[];
                  if (sessions.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          'No active terminal sessions.',
                          style: TextStyle(color: colorScheme.onSurfaceVariant),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: sessions.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final info = sessions[index];
                      final isAlive = terminal_api.isTerminalAlive(
                        sessionId: info.id,
                      );
                      final cwd = info.cwd;
                      final showCwd = cwd.isNotEmpty && cwd != info.label;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        leading: Icon(
                          Icons.terminal_rounded,
                          size: 20,
                          color: isAlive
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                info.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            AppStatusBadge(
                              isAlive ? 'ALIVE' : 'ENDED',
                              tone: isAlive
                                  ? AppBadgeTone.success
                                  : AppBadgeTone.neutral,
                            ),
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showCwd)
                              Text(
                                cwd,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(
                                  fontSize: 11,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            Text(
                              info.command,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: monoStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        trailing: IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 19,
                            color: isAlive
                                ? colorScheme.error
                                : colorScheme.onSurfaceVariant,
                          ),
                          tooltip: 'Kill Session',
                          onPressed: isAlive ? () => _kill(info) : null,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
