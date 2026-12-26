import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terminal_view/terminal_view.dart' as tv;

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
    final hasTabs = ref.watch(
      terminalWorkspaceControllerProvider.select((s) => s.tabs.isNotEmpty),
    );
    if (!hasTabs) return child;

    final isDrawerOpen = ref.watch(
      terminalWorkspaceControllerProvider.select((s) => s.isDrawerOpen),
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return Column(
      children: [
        Expanded(child: RepaintBoundary(child: child)),
        AnimatedSwitcher(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (widget, anim) =>
              FadeTransition(opacity: anim, child: widget),
          child: isDrawerOpen
              ? _TerminalDrawerPanel(
                  key: const ValueKey('drawer-open'),
                  defaultCwd: defaultCwd,
                )
              : const _MinimizedTerminalStrip(
                  key: ValueKey('drawer-minimized'),
                ),
        ),
      ],
    );
  }
}

class _MinimizedTerminalStrip extends ConsumerWidget {
  const _MinimizedTerminalStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final workspace = ref.watch(terminalWorkspaceControllerProvider);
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

class _TerminalDrawerPanel extends ConsumerStatefulWidget {
  const _TerminalDrawerPanel({super.key, required this.defaultCwd});

  final String defaultCwd;

  @override
  ConsumerState<_TerminalDrawerPanel> createState() =>
      _TerminalDrawerPanelState();
}

class _TerminalDrawerPanelState extends ConsumerState<_TerminalDrawerPanel> {
  static const double _minFraction = 0.2;
  static const double _maxFraction = 0.85;
  static const double _dismissFlingVelocity = 650.0;

  late final ValueNotifier<double> _heightFraction;
  bool _isDragging = false;
  bool _hitBoundHaptic = false;

  @override
  void initState() {
    super.initState();
    final initial = ref
        .read(terminalWorkspaceControllerProvider)
        .drawerHeightFraction;
    _heightFraction = ValueNotifier<double>(initial);
  }

  @override
  void dispose() {
    _heightFraction.dispose();
    super.dispose();
  }

  Future<void> _addSshTab(BuildContext context) async {
    SettingsStore? store;
    try {
      store = ref.read(settingsStoreProvider);
    } catch (_) {}
    final connection = await SshConnectDialog.show(context, store: store);
    if (connection == null) return;
    ref
        .read(terminalWorkspaceControllerProvider.notifier)
        .createSshTab(
          connection,
          fallbackCwd: widget.defaultCwd,
          openDrawer: true,
        );
  }

  void _maximize(BuildContext context, TerminalTabEntry tab) {
    ref.read(terminalWorkspaceControllerProvider.notifier).closeDrawer();
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => TerminalPage(cwd: tab.cwd, reuseExisting: true),
      ),
    );
  }

  void _onDragStart(DragStartDetails _) {
    _isDragging = true;
    _hitBoundHaptic = false;
    HapticFeedback.selectionClick();
    if (mounted) setState(() {});
  }

  void _onDragUpdate(DragUpdateDetails details, double mediaHeight) {
    if (mediaHeight <= 0) return;
    final raw = _heightFraction.value - (details.delta.dy / mediaHeight);
    final clamped = raw.clamp(_minFraction, _maxFraction);
    final atBound =
        (clamped == _minFraction || clamped == _maxFraction) && raw != clamped;
    if (atBound && !_hitBoundHaptic) {
      _hitBoundHaptic = true;
      HapticFeedback.selectionClick();
    } else if (!atBound) {
      _hitBoundHaptic = false;
    }
    // Update only the local ValueNotifier so dragging never rebuilds the
    // background page, tab bar, or Riverpod tree on every pixel.
    _heightFraction.value = clamped;
  }

  void _onDragEnd(DragEndDetails details) {
    _isDragging = false;
    _hitBoundHaptic = false;
    final notifier = ref.read(terminalWorkspaceControllerProvider.notifier);
    final velocityY = details.velocity.pixelsPerSecond.dy;
    if (velocityY > _dismissFlingVelocity) {
      HapticFeedback.lightImpact();
      notifier.closeDrawer();
      return;
    }
    notifier.setDrawerHeightFraction(_heightFraction.value);
    if (mounted) setState(() {});
  }

  void _onDragCancel() {
    _isDragging = false;
    _hitBoundHaptic = false;
    ref
        .read(terminalWorkspaceControllerProvider.notifier)
        .setDrawerHeightFraction(_heightFraction.value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<double>(
      terminalWorkspaceControllerProvider.select((s) => s.drawerHeightFraction),
      (_, next) {
        if (!_isDragging && (_heightFraction.value - next).abs() > 0.001) {
          _heightFraction.value = next;
        }
      },
    );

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
    final handleHeight = math.max(ui.drawerHandleHeight, 36.0);

    final innerContent = Column(
      children: [
        // Generous drag handle isolated from heavy rebuilds.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: _onDragStart,
          onVerticalDragUpdate: (d) => _onDragUpdate(d, mediaHeight),
          onVerticalDragEnd: _onDragEnd,
          onVerticalDragCancel: _onDragCancel,
          child: Container(
            height: handleHeight,
            color: colorScheme.surface,
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              width: _isDragging ? 58 : 44,
              height: _isDragging ? 5 : 4,
              decoration: BoxDecoration(
                color: _isDragging
                    ? colorScheme.primary
                    : colorScheme.outlineVariant,
                borderRadius: BorderRadius.circular(3),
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
                                    child: Icon(Icons.close_rounded, size: 15),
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
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onPressed: () => notifier.createLocalTab(
                  cwd: notifier.resolveDefaultCwd(widget.defaultCwd),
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
                        _addSshTab(context);
                      case 'maximize':
                        _maximize(context, activeTab);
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
                  onPressed: () => _addSshTab(context),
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
                  onPressed: () => _maximize(context, activeTab),
                ),
              ],
              IconButton(
                icon: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: ui.iconSize + 2,
                ),
                tooltip: 'Hide Drawer (keep running)',
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onPressed: notifier.closeDrawer,
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: tv.TerminalView(
              terminal,
              controller: viewController,
              theme: state.theme,
              blinkInterval: state.cursorBlink
                  ? const Duration(milliseconds: 530)
                  : null,
              deleteDetection: true,
              glyphAtlas: true,
              resizeSettleDelay: const Duration(milliseconds: 120),
              textStyle: tv.TerminalStyle(
                fontSize: state.fontSize,
                fontFamily: state.fontFamily,
              ),
            ),
          ),
        ),
        if (state.showExtraKeys) TerminalBottomBar(args: activeTab.args),
      ],
    );

    return ValueListenableBuilder<double>(
      valueListenable: _heightFraction,
      child: innerContent,
      builder: (context, fraction, child) {
        final drawerHeight = (mediaHeight * fraction).clamp(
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
          child: child,
        );
      },
    );
  }
}
