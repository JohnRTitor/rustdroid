import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_ui_metrics.dart';

/// Termux-style native Android command input bar that allows full IME editing,
/// selection, cursor dragging, autocorrect, paste, and command history before
/// sending a line to the active PTY session.
class TerminalCommandBar extends StatefulWidget {
  const TerminalCommandBar({
    super.key,
    required this.isSsh,
    required this.isRunning,
    required this.history,
    required this.onSend,
    this.onSwitchToExtraKeys,
    this.focusNode,
  });

  final bool isSsh;
  final bool isRunning;
  final List<String> history;
  final ValueChanged<String> onSend;
  final VoidCallback? onSwitchToExtraKeys;
  final FocusNode? focusNode;

  @override
  State<TerminalCommandBar> createState() => _TerminalCommandBarState();
}

class _TerminalCommandBarState extends State<TerminalCommandBar> {
  final TextEditingController _controller = TextEditingController();
  late FocusNode _focusNode;
  bool _ownsFocusNode = false;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode != null) {
      _focusNode = widget.focusNode!;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
    _controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant TerminalCommandBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      if (_ownsFocusNode) {
        _focusNode.dispose();
        _ownsFocusNode = false;
      }
      if (widget.focusNode != null) {
        _focusNode = widget.focusNode!;
      } else {
        _focusNode = FocusNode();
        _ownsFocusNode = true;
      }
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    if (_ownsFocusNode) {
      _focusNode.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!widget.isRunning) return;
    final text = _controller.text;
    HapticFeedback.lightImpact();
    widget.onSend(text);
    _controller.clear();
    _focusNode.requestFocus();
  }

  Future<void> _showHistoryMenu(BuildContext buttonContext) async {
    final items = widget.history;
    if (items.isEmpty) return;

    final selected = await showModalBottomSheet<String>(
      context: buttonContext,
      showDragHandle: true,
      builder: (ctx) {
        final colorScheme = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.5,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    'Command History',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (ctx, index) {
                      final cmd = items[items.length - 1 - index];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.history_rounded,
                          size: 16,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          cmd,
                          style: monoStyle(fontSize: 12.5),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => Navigator.pop(ctx, cmd),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    _controller.value = TextEditingValue(
      text: selected,
      selection: TextSelection.collapsed(offset: selected.length),
    );
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    final hasText = _controller.text.isNotEmpty;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: ui.barHorizontalPadding,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onSwitchToExtraKeys != null)
            Align(
              alignment: Alignment.bottomCenter,
              child: IconButton(
                icon: Icon(
                  Icons.keyboard_command_key_rounded,
                  size: ui.iconSize - 2,
                ),
                tooltip: 'Switch to Extra Keys',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                padding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                onPressed: widget.onSwitchToExtraKeys,
              ),
            ),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              enabled: widget.isRunning,
              expands: true,
              minLines: null,
              maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _submit(),
              autocorrect: false,
              enableSuggestions: true,
              style: monoStyle(fontSize: 13.5, color: colorScheme.onSurface),
              decoration: InputDecoration(
                prefixText: widget.isSsh ? '> ' : r'$ ',
                prefixStyle: monoStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: widget.isRunning
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                hintText: widget.isRunning ? 'Enter command…' : 'Session ended',
                hintStyle: monoStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
                filled: true,
                fillColor: colorScheme.surfaceContainerHigh,
                contentPadding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colorScheme.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: colorScheme.outlineVariant),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: colorScheme.primary,
                    width: 1.2,
                  ),
                ),
                suffixIcon: hasText
                    ? Align(
                        alignment: Alignment.topCenter,
                        widthFactor: 1,
                        child: IconButton(
                          icon: const Icon(Icons.close_rounded, size: 16),
                          tooltip: 'Clear',
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          onPressed: _controller.clear,
                        ),
                      )
                    : null,
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 32,
                  minHeight: 32,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Column(
            mainAxisAlignment: MainAxisAlignment.end,
            mainAxisSize: MainAxisSize.max,
            children: [
              if (widget.history.isNotEmpty)
                IconButton(
                  icon: Icon(
                    Icons.history_rounded,
                    size: ui.iconSize - 1,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  tooltip: 'Command History',
                  constraints: const BoxConstraints(
                    minWidth: 38,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _showHistoryMenu(context),
                ),
              const SizedBox(height: 2),
              SizedBox(
                width: 38,
                height: 38,
                child: IconButton.filled(
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  tooltip: 'Send Command',
                  padding: EdgeInsets.zero,
                  onPressed: widget.isRunning ? _submit : null,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
