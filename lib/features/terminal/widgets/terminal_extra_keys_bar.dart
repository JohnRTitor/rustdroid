import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../controllers/terminal_controller.dart';

/// Mobile-first virtual extra-keys toolbar supporting both `singleRow`
/// scrollable mode and Termux-style `twoRow` grid with an inverted-T arrow
/// cluster, custom row heights, haptics, handedness mirroring, and long-press
/// key repeat on navigation and repeatable keys.
class TerminalExtraKeysBar extends ConsumerWidget {
  final TerminalArgs args;

  const TerminalExtraKeysBar({super.key, required this.args});

  static const List<Map<String, String>> keys = [
    {'label': 'ESC', 'key': 'ESC'},
    {'label': 'TAB', 'key': 'TAB'},
    {'label': 'CTRL', 'key': 'CTRL'},
    {'label': 'ALT', 'key': 'ALT'},
    {'label': 'SHIFT', 'key': 'SHIFT'},
    {'label': '↑', 'key': 'UP'},
    {'label': '↓', 'key': 'DOWN'},
    {'label': '←', 'key': 'LEFT'},
    {'label': '→', 'key': 'RIGHT'},
    {'label': 'HOME', 'key': 'HOME'},
    {'label': 'END', 'key': 'END'},
    {'label': 'PGUP', 'key': 'PGUP'},
    {'label': 'PGDN', 'key': 'PGDN'},
    {'label': '-', 'key': '-'},
    {'label': '/', 'key': '/'},
    {'label': 'DEL', 'key': 'DEL'},
  ];

  static const Set<String> _repeatableKeys = <String>{
    'UP',
    'DOWN',
    'LEFT',
    'RIGHT',
    'HOME',
    'END',
    'PGUP',
    'PGDN',
    'DEL',
    'TAB',
    '-',
    '/',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    final state = ref.watch(terminalControllerProvider(args));
    final notifier = ref.read(terminalControllerProvider(args).notifier);
    final rowHeight = ui.terminalBarRowHeight;

    Widget buildKey(String label, String keyName, {bool expanded = false}) {
      final isModifierActive =
          (keyName == 'CTRL' && state.isCtrlActive) ||
          (keyName == 'ALT' && state.isAltActive) ||
          (keyName == 'SHIFT' && state.isShiftActive);
      final isArrow =
          keyName == 'UP' ||
          keyName == 'DOWN' ||
          keyName == 'LEFT' ||
          keyName == 'RIGHT';
      final repeatable = state.isRunning && _repeatableKeys.contains(keyName);

      final button = _RepeatableKeyButton(
        label: label,
        isModifierActive: isModifierActive,
        isArrow: isArrow,
        repeatable: repeatable,
        minWidth: expanded ? 0 : (rowHeight * 0.98).clamp(44, 72),
        minHeight: rowHeight - 8,
        horizontalPadding: expanded ? 3 : 10,
        fontSize: (isArrow ? ui.keyFontSize + 1.5 : ui.keyFontSize - 0.5).clamp(
          10.5,
          16.5,
        ),
        onPress: () => notifier.sendExtraKey(keyName),
      );

      if (!expanded) return button;
      return Expanded(child: button);
    }

    if (ui.terminalKeysLayout == TerminalKeysLayout.singleRow) {
      return Container(
        height: rowHeight,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(
            horizontal: ui.barHorizontalPadding,
            vertical: 4,
          ),
          itemCount: keys.length,
          separatorBuilder: (_, _) => SizedBox(width: ui.keyGap),
          itemBuilder: (context, index) {
            final item = keys[index];
            return buildKey(item['label']!, item['key']!);
          },
        ),
      );
    }

    // Termux-style two-row grid (7 columns) with inverted-T arrow cluster:
    // Right-handed:
    //   Row 1: ESC  /     -    HOME  ↑  END  DEL
    //   Row 2: TAB  CTRL  ALT   ←    ↓   →   SHIFT
    // Left-handed mirrors the arrow cluster to the left side.
    final gap = SizedBox(width: ui.keyGap);

    final row1 = ui.handedness.isLeft
        ? <Widget>[
            buildKey('HOME', 'HOME', expanded: true),
            gap,
            buildKey('↑', 'UP', expanded: true),
            gap,
            buildKey('END', 'END', expanded: true),
            SizedBox(width: ui.keyGap * 1.4),
            buildKey('DEL', 'DEL', expanded: true),
            gap,
            buildKey('-', '-', expanded: true),
            gap,
            buildKey('/', '/', expanded: true),
            gap,
            buildKey('ESC', 'ESC', expanded: true),
          ]
        : <Widget>[
            buildKey('ESC', 'ESC', expanded: true),
            gap,
            buildKey('/', '/', expanded: true),
            gap,
            buildKey('-', '-', expanded: true),
            SizedBox(width: ui.keyGap * 1.4),
            buildKey('HOME', 'HOME', expanded: true),
            gap,
            buildKey('↑', 'UP', expanded: true),
            gap,
            buildKey('END', 'END', expanded: true),
            gap,
            buildKey('DEL', 'DEL', expanded: true),
          ];

    final row2 = ui.handedness.isLeft
        ? <Widget>[
            buildKey('←', 'LEFT', expanded: true),
            gap,
            buildKey('↓', 'DOWN', expanded: true),
            gap,
            buildKey('→', 'RIGHT', expanded: true),
            SizedBox(width: ui.keyGap * 1.4),
            buildKey('SHIFT', 'SHIFT', expanded: true),
            gap,
            buildKey('ALT', 'ALT', expanded: true),
            gap,
            buildKey('CTRL', 'CTRL', expanded: true),
            gap,
            buildKey('TAB', 'TAB', expanded: true),
          ]
        : <Widget>[
            buildKey('TAB', 'TAB', expanded: true),
            gap,
            buildKey('CTRL', 'CTRL', expanded: true),
            gap,
            buildKey('ALT', 'ALT', expanded: true),
            SizedBox(width: ui.keyGap * 1.4),
            buildKey('←', 'LEFT', expanded: true),
            gap,
            buildKey('↓', 'DOWN', expanded: true),
            gap,
            buildKey('→', 'RIGHT', expanded: true),
            gap,
            buildKey('SHIFT', 'SHIFT', expanded: true),
          ];

    final effectiveRowHeight = (rowHeight - 2).clamp(
      AppUiMetrics.minBarHeight,
      AppUiMetrics.maxBarHeight,
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: ui.barHorizontalPadding,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: effectiveRowHeight,
            child: Row(children: row1),
          ),
          SizedBox(height: ui.keyGap),
          SizedBox(
            height: effectiveRowHeight,
            child: Row(children: row2),
          ),
        ],
      ),
    );
  }
}

class _RepeatableKeyButton extends StatefulWidget {
  const _RepeatableKeyButton({
    required this.label,
    required this.isModifierActive,
    required this.isArrow,
    required this.repeatable,
    required this.minWidth,
    required this.minHeight,
    required this.horizontalPadding,
    required this.fontSize,
    required this.onPress,
  });

  final String label;
  final bool isModifierActive;
  final bool isArrow;
  final bool repeatable;
  final double minWidth;
  final double minHeight;
  final double horizontalPadding;
  final double fontSize;
  final VoidCallback onPress;

  @override
  State<_RepeatableKeyButton> createState() => _RepeatableKeyButtonState();
}

class _RepeatableKeyButtonState extends State<_RepeatableKeyButton> {
  static const Duration _repeatInterval = Duration(milliseconds: 65);
  static const Duration _fastRepeatInterval = Duration(milliseconds: 45);
  static const Duration _accelerateAfter = Duration(milliseconds: 1000);

  Timer? _repeatTimer;
  Timer? _accelerateTimer;
  bool _pressed = false;
  bool _isRepeating = false;

  @override
  void didUpdateWidget(covariant _RepeatableKeyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.repeatable && _isRepeating) {
      _stopRepeat();
    }
  }

  @override
  void deactivate() {
    _stopRepeat();
    super.deactivate();
  }

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  void _startRepeat() {
    if (!widget.repeatable) return;
    _stopRepeat();
    _isRepeating = true;
    setState(() => _pressed = true);
    HapticFeedback.lightImpact();
    // Fire immediately on long-press activation, then repeat smoothly.
    widget.onPress();
    _repeatTimer = Timer.periodic(_repeatInterval, (_) {
      if (!mounted || !widget.repeatable) {
        _stopRepeat();
        return;
      }
      widget.onPress();
    });
    _accelerateTimer = Timer(_accelerateAfter, () {
      if (!mounted || !_isRepeating || !widget.repeatable) return;
      _repeatTimer?.cancel();
      _repeatTimer = Timer.periodic(_fastRepeatInterval, (_) {
        if (!mounted || !widget.repeatable) {
          _stopRepeat();
          return;
        }
        widget.onPress();
      });
    });
  }

  void _stopRepeat() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
    _accelerateTimer?.cancel();
    _accelerateTimer = null;
    _isRepeating = false;
    if (_pressed && mounted) {
      setState(() => _pressed = false);
    } else {
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final bgColor = widget.isModifierActive
        ? colorScheme.primary
        : (_pressed
              ? colorScheme.surfaceContainerHighest
              : colorScheme.surfaceContainerHigh);
    final borderColor = widget.isModifierActive
        ? colorScheme.primary
        : (_pressed
              ? colorScheme.primary.withValues(alpha: 0.55)
              : colorScheme.outlineVariant);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        if (!_pressed) setState(() => _pressed = true);
      },
      onTapUp: (_) {
        if (!_isRepeating && _pressed) {
          setState(() => _pressed = false);
        }
      },
      onTapCancel: () {
        if (!_isRepeating) _stopRepeat();
      },
      onTap: () {
        HapticFeedback.selectionClick();
        widget.onPress();
      },
      onLongPressStart: widget.repeatable ? (_) => _startRepeat() : null,
      onLongPressEnd: widget.repeatable ? (_) => _stopRepeat() : null,
      onLongPressCancel: widget.repeatable ? _stopRepeat : null,
      child: AnimatedScale(
        scale: (_pressed && !disableAnimations) ? 0.93 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          constraints: BoxConstraints(
            minWidth: widget.minWidth,
            minHeight: widget.minHeight,
          ),
          padding: EdgeInsets.symmetric(horizontal: widget.horizontalPadding),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: borderColor),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: monoStyle(
              fontWeight: widget.isArrow ? FontWeight.w700 : FontWeight.w600,
              fontSize: widget.fontSize,
              color: widget.isModifierActive
                  ? colorScheme.onPrimary
                  : colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
