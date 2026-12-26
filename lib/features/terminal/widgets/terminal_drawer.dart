import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm2/xterm.dart' as xterm;

import '../../../app/providers.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../controllers/terminal_controller.dart';
import '../controllers/terminal_workspace_controller.dart';
import '../dialogs/ssh_connect_dialog.dart';
import '../dialogs/terminal_session_diagnostics_sheet.dart';
import '../pages/terminal_page.dart';
import 'terminal_bottom_bar.dart';

/// Wraps a screen body with a VS Code-style persistent bottom terminal drawer.
///
/// When at least one terminal tab exists and the drawer is collapsed, a slim
/// status strip stays visible so backgrounded jobs can be resumed or killed
/// with one tap.
class TerminalDrawerHost extends ConsumerWidget {
  const TerminalDrawerHost({
    super.key,
    required this.child,
    required this.defaultCwd,
  });

  final Widget child;
  final String defaultCwd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(terminalWorkspaceControllerProvider);
    final hasTabs = workspace.tabs.isNotEmpty;

    if (!hasTabs) return child;

    return Column(
      children: [
        Expanded(child: child),
        if (workspace.isDrawerOpen)
          _TerminalDrawerPanel(defaultCwd: defaultCwd)
        else
          _MinimizedTerminalStrip(workspace: workspace),
      ],
    );
  }
}

class _MinimizedTerminalStrip extends ConsumerWidget {
  const _MinimizedTerminalStrip({required this.workspace});

  final TerminalWorkspaceState workspace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final ui = context.ui;
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);

    var runningCount = 0;
    for (final tab in workspace.tabs) {
      final isRunning = ref.watch(
        terminalControllerProvider(tab.args).select((s) => s.isRunning),
      );
      if (isRunning) runningCount++;
    }

    final totalCount = workspace.tabs.length;
    final label = runningCount > 0
        ? (runningCount == 1
              ? '1 terminal running'
              : '$runningCount terminals running')
        : (totalCount == 1 ? '1 terminal open' : '$totalCount terminals open');

    return Material(
      color: colorScheme.surfaceContainerHigh,
      child: InkWell(
        onTap: notifier.openDrawer,
        child: Container(
          constraints: BoxConstraints(
            minHeight: ui.minTouchTarget.clamp(42.0, 56.0),
          ),
          padding: const EdgeInsets.only(left: 14, right: 4),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: colorScheme.outlineVariant, width: 1),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: runningCount > 0
                      ? semantics.success
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.terminal_rounded,
                size: ui.iconSize - 2,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: ui.labelFontSize + 1,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: ui.iconSize + 2,
                ),
                tooltip: 'Expand Terminal Drawer',
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                onPressed: notifier.openDrawer,
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: ui.iconSize,
                  color: colorScheme.error,
                ),
                tooltip: 'Kill All Terminals',
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                onPressed: notifier.killAllTabs,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TerminalDrawerPanel extends ConsumerWidget {
  const _TerminalDrawerPanel({required this.defaultCwd});

  final String defaultCwd;

  Future<void> _pasteClipboard(xterm.Terminal terminal) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) {
      terminal.paste(text);
    }
  }

  Future<void> _addSshTab(BuildContext context, WidgetRef ref) async {
    SettingsStore? store;
    try {
      store = ref.read(settingsStoreProvider);
    } catch (_) {}
    final connection = await SshConnectDialog.show(context, store: store);
    if (connection == null) return;
    ref
        .read(terminalWorkspaceControllerProvider.notifier)
        .createSshTab(connection, fallbackCwd: defaultCwd, openDrawer: true);
  }

  void _maximize(BuildContext context, WidgetRef ref, TerminalTabEntry tab) {
    ref.read(terminalWorkspaceControllerProvider.notifier).closeDrawer();
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => TerminalPage(cwd: tab.cwd, reuseExisting: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(terminalWorkspaceControllerProvider);
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);
    final activeTab = workspace.activeTab;
    if (activeTab == null) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final ui = context.ui;
    final provider = terminalControllerProvider(activeTab.args);
    final state = ref.watch(provider);
    final terminal = ref.read(provider.notifier).terminal;
    final viewController = notifier.viewControllerFor(activeTab.tabId);

    final mediaSize = MediaQuery.sizeOf(context);
    final mediaHeight = mediaSize.height;
    final isNarrow = mediaSize.width < 430;
    final drawerHeight = (mediaHeight * workspace.drawerHeightFraction).clamp(
      200.0,
      mediaHeight * 0.82,
    );

    return Container(
      height: drawerHeight,
      decoration: BoxDecoration(
        color: state.theme.background,
        border: Border(
          top: BorderSide(color: colorScheme.outlineVariant, width: 1.2),
        ),
      ),
      child: Column(
        children: [
          // Drag handle to resize drawer height vertically.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragUpdate: (details) {
              if (mediaHeight <= 0) return;
              final deltaFraction = -details.delta.dy / mediaHeight;
              notifier.setDrawerHeightFraction(
                workspace.drawerHeightFraction + deltaFraction,
              );
            },
            child: Container(
              height: ui.drawerHandleHeight,
              color: colorScheme.surface,
              alignment: Alignment.center,
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
          // VS Code-style tab & action bar.
          Container(
            height: ui.tabBarHeight,
            color: colorScheme.surface,
            padding: const EdgeInsets.only(left: 6, right: 2),
            child: Row(
              children: [
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: workspace.tabs.length,
                    itemBuilder: (context, index) {
                      final tab = workspace.tabs[index];
                      final isSelected = tab.tabId == activeTab.tabId;
                      final isRunning = ref.watch(
                        terminalControllerProvider(tab.args)
                            .select((s) => s.isRunning),
                      );
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        child: InkWell(
                          onTap: () => notifier.selectTab(tab.tabId),
                          onLongPress: () {
                            HapticFeedback.mediumImpact();
                            TerminalSessionDiagnosticsSheet.show(
                              context,
                              tab: tab,
                              onKill: () => notifier.closeAndKillTab(tab.tabId),
                            );
                          },
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.only(left: 10, right: 2),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? colorScheme.surfaceContainerHigh
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? colorScheme.primary
                                    : Colors.transparent,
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
                                        ? semantics.success
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  tab.title,
                                  style: TextStyle(
                                    fontSize: ui.labelFontSize,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: isSelected
                                        ? colorScheme.onSurface
                                        : colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () =>
                                      notifier.closeAndKillTab(tab.tabId),
                                  child: const SizedBox(
                                    width: 30,
                                    height: 30,
                                    child: Center(
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 15,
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
                IconButton(
                  icon: Icon(Icons.add_rounded, size: ui.iconSize),
                  tooltip: 'New Terminal',
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  onPressed: () => notifier.createLocalTab(
                    cwd: notifier.resolveDefaultCwd(defaultCwd),
                    openDrawer: true,
                  ),
                ),
                if (isNarrow)
                  PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert_rounded, size: ui.iconSize),
                    tooltip: 'Terminal actions',
                    onSelected: (val) {
                      switch (val) {
                        case 'ssh':
                          _addSshTab(context, ref);
                        case 'maximize':
                          _maximize(context, ref, activeTab);
                        case 'kill':
                          notifier.closeAndKillTab(activeTab.tabId);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'ssh',
                        child: Row(
                          children: [
                            Icon(Icons.dns_outlined, size: 18),
                            SizedBox(width: 10),
                            Text('New SSH Tab'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'maximize',
                        child: Row(
                          children: [
                            Icon(Icons.open_in_full_rounded, size: 18),
                            SizedBox(width: 10),
                            Text('Maximize Terminal'),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: 'kill',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Kill Terminal',
                              style: TextStyle(color: colorScheme.error),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  IconButton(
                    icon: Icon(Icons.dns_outlined, size: ui.iconSize - 1),
                    tooltip: 'New SSH Tab',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    onPressed: () => _addSshTab(context, ref),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: ui.iconSize,
                      color: colorScheme.error,
                    ),
                    tooltip: 'Kill Terminal',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    onPressed: () => notifier.closeAndKillTab(activeTab.tabId),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.open_in_full_rounded,
                      size: ui.iconSize - 1,
                    ),
                    tooltip: 'Maximize Terminal',
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    onPressed: () => _maximize(context, ref, activeTab),
                  ),
                ],
                IconButton(
                  icon: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: ui.iconSize + 2,
                  ),
                  tooltip: 'Hide Drawer (keep running)',
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  onPressed: notifier.closeDrawer,
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(6),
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
          if (state.showExtraKeys) TerminalBottomBar(args: activeTab.args),
        ],
      ),
    );
  }
}
