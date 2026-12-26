import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_ui_metrics.dart';
import '../controllers/terminal_controller.dart';
import 'terminal_command_bar.dart';
import 'terminal_extra_keys_bar.dart';

/// Termux-style bottom bar that lets users **swipe left** from the virtual
/// extra-keys strip to reveal the native Android command input textbox (and
/// swipe right to return to extra keys).
class TerminalBottomBar extends ConsumerStatefulWidget {
  const TerminalBottomBar({
    super.key,
    required this.args,
    this.showCommandInput = false,
    this.onCommandInputVisibilityChanged,
    this.commandFocusNode,
  });

  final TerminalArgs args;
  final bool showCommandInput;
  final ValueChanged<bool>? onCommandInputVisibilityChanged;
  final FocusNode? commandFocusNode;

  @override
  ConsumerState<TerminalBottomBar> createState() => _TerminalBottomBarState();
}

class _TerminalBottomBarState extends ConsumerState<TerminalBottomBar> {
  late final PageController _pageController;
  late bool _showingCommandBar;

  @override
  void initState() {
    super.initState();
    _showingCommandBar = widget.showCommandInput;
    _pageController = PageController(initialPage: _showingCommandBar ? 1 : 0);
  }

  @override
  void didUpdateWidget(covariant TerminalBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showCommandInput != widget.showCommandInput &&
        widget.showCommandInput != _showingCommandBar) {
      _animateTo(widget.showCommandInput);
    }
  }

  void _animateTo(bool showCommand) {
    _showingCommandBar = showCommand;
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        showCommand ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  double _twoRowHeight(AppUiMetrics ui) {
    final effectiveRowHeight = (ui.terminalBarRowHeight - 2).clamp(
      AppUiMetrics.minBarHeight,
      AppUiMetrics.maxBarHeight,
    );
    return (effectiveRowHeight * 2) + ui.keyGap + 11;
  }

  double _barHeight(BuildContext context) {
    final ui = context.ui;
    // Always give the command textbox the full two-row grid height in both
    // two-row and single-row modes so editing longer commands has room.
    if (_showingCommandBar) {
      return _twoRowHeight(ui);
    }
    if (ui.terminalKeysLayout == TerminalKeysLayout.singleRow) {
      return ui.terminalBarRowHeight;
    }
    return _twoRowHeight(ui);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(terminalControllerProvider(widget.args));
    final notifier = ref.read(terminalControllerProvider(widget.args).notifier);
    final isSsh = widget.args.target is SshTerminalTarget;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      height: _barHeight(context),
      child: PageView(
        controller: _pageController,
        physics: const ClampingScrollPhysics(),
        onPageChanged: (page) {
          final isCmd = page == 1;
          if (_showingCommandBar != isCmd) {
            setState(() => _showingCommandBar = isCmd);
            widget.onCommandInputVisibilityChanged?.call(isCmd);
          }
        },
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: TerminalExtraKeysBar(args: widget.args),
          ),
          TerminalCommandBar(
            isSsh: isSsh,
            isRunning: state.isRunning,
            history: state.commandHistory,
            focusNode: widget.commandFocusNode,
            onSend: notifier.sendCommandLine,
            onSwitchToExtraKeys: () {
              _animateTo(false);
              widget.onCommandInputVisibilityChanged?.call(false);
            },
          ),
        ],
      ),
    );
  }
}
