import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm2/xterm.dart' as xterm;

import '../../../app/providers.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/terminal.dart' as terminal_api;
import '../../../src/rust/api/terminal.dart';
import '../controllers/terminal_controller.dart';
import '../controllers/terminal_workspace_controller.dart';
import '../dialogs/ssh_connect_dialog.dart';
import '../dialogs/terminal_settings_dialog.dart';
import '../widgets/terminal_extra_keys_bar.dart';

/// Full-screen view of the persistent multi-tab PTY terminal workspace.
///
/// Pressing Back minimizes this screen while keeping every terminal session
/// running in the background (accessible from the integrated drawer). Use the
/// **Kill Terminal** button (or tab close button) to terminate a session.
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
        workspace.openOrCreateLocalTab(
          cwd: widget.cwd,
          env: widget.initialEnv,
        );
      }
    });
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

  void _addNewTab() {
    ref
        .read(terminalWorkspaceControllerProvider.notifier)
        .createLocalTab(cwd: widget.cwd);
  }

  void _killTab(int tabId) {
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);
    final wasLast = ref.read(terminalWorkspaceControllerProvider).tabs.length <= 1;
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

  Future<void> _copySelection(
    xterm.Terminal terminal,
    xterm.TerminalController viewController,
  ) async {
    final selection = viewController.selectionFor(terminal.buffer);
    if (selection == null) return;
    final text = terminal.buffer.getText(selection, true);
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    viewController.clearSelection();
  }

  Future<void> _pasteClipboard(xterm.Terminal terminal) async {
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final workspace = ref.watch(terminalWorkspaceControllerProvider);
    final workspaceNotifier = ref.read(
      terminalWorkspaceControllerProvider.notifier,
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

    return Scaffold(
      backgroundColor: state.theme.background,
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Minimize (keep running)',
                onPressed: () => Navigator.of(context).pop(),
              )
            : null,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              switch (activeTab.args.target) {
                LocalTerminalTarget(:final String cwd) => formatShortPath(cwd),
                SshTerminalTarget(:final String label) => label,
              },
              style: monoStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (Navigator.of(context).canPop())
            IconButton(
              icon: const Icon(Icons.vertical_align_bottom_rounded, size: 19),
              tooltip: 'Dock to Drawer',
              onPressed: _dockToDrawer,
            ),
          IconButton(
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: colorScheme.error,
            ),
            tooltip: 'Kill Terminal',
            onPressed: () => _killTab(activeTab.tabId),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 20),
            onSelected: (val) {
              switch (val) {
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
                    (activeTab.args.target as LocalTerminalTarget).command !=
                        null,
                child: Row(
                  children: [
                    const Icon(Icons.repeat_rounded, size: 17),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        activeTab.args.target is LocalTerminalTarget &&
                                (activeTab.args.target as LocalTerminalTarget)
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
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(context.ui.tabBarHeight),
          child: Container(
            height: context.ui.tabBarHeight,
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border(
                top: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
            ),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              itemCount: workspace.tabs.length + 1,
              itemBuilder: (context, index) {
                if (index == workspace.tabs.length) {
                  return IconButton(
                    icon: Icon(Icons.add_rounded, size: context.ui.iconSize),
                    tooltip: 'Add Tab',
                    constraints: const BoxConstraints(minWidth: 42, minHeight: 36),
                    onPressed: _addNewTab,
                  );
                }

                final tab = workspace.tabs[index];
                final isSelected = tab.tabId == activeTab.tabId;
                final isRunning = ref.watch(
                  terminalControllerProvider(
                    tab.args,
                  ).select((s) => s.isRunning),
                );
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () => workspaceNotifier.selectTab(tab.tabId),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: EdgeInsets.only(
                        left: 12,
                        right: workspace.tabs.length > 1 ? 2 : 12,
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
                                  alpha: 0.5,
                                ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isRunning
                                  ? Colors.green
                                  : colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 7),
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
                          if (workspace.tabs.length > 1)
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _killTab(tab.tabId),
                              child: SizedBox(
                                width: 32,
                                height: 32,
                                child: Center(
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                    color: colorScheme.onSurfaceVariant,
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
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: xterm.TerminalView(
                  terminal,
                  controller: viewController,
                  theme: state.theme,
                  cursorBlink: state.cursorBlink,
                  textStyle: xterm.TerminalStyle(
                    fontSize: state.fontSize,
                    fontFamily: state.fontFamily,
                  ),
                  onCopy: (text) => Clipboard.setData(ClipboardData(text: text)),
                  onPaste: () => _pasteClipboard(terminal),
                ),
              ),
            ),
            if (state.showExtraKeys) TerminalExtraKeysBar(args: activeTab.args),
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
                  final sessions = snapshot.data ?? const <TerminalSessionInfo>[];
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
