import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../controllers/terminal_controller.dart';

/// Mobile-first virtual extra-keys toolbar supporting both `singleRow`
/// scrollable mode and `twoRow` full-width grid (all 11 keys visible without
/// horizontal scrolling), custom row heights, haptics, and handedness mirroring.
class TerminalExtraKeysBar extends ConsumerWidget {
  final TerminalArgs args;

  const TerminalExtraKeysBar({super.key, required this.args});

  static const List<Map<String, String>> keys = [
    {'label': 'ESC', 'key': 'ESC'},
    {'label': 'TAB', 'key': 'TAB'},
    {'label': 'CTRL', 'key': 'CTRL'},
    {'label': 'ALT', 'key': 'ALT'},
    {'label': 'SHIFT', 'key': 'SHIFT'},
    {'label': '▲', 'key': 'UP'},
    {'label': '▼', 'key': 'DOWN'},
    {'label': '◀', 'key': 'LEFT'},
    {'label': '▶', 'key': 'RIGHT'},
    {'label': 'HOME', 'key': 'HOME'},
    {'label': 'END', 'key': 'END'},
    {'label': '-', 'key': '-'},
    {'label': '/', 'key': '/'},
    {'label': 'DEL', 'key': 'DEL'},
  ];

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
      final keyWidget = Material(
        color: isModifierActive
            ? colorScheme.primary
            : colorScheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: isModifierActive
                ? colorScheme.primary
                : colorScheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            notifier.sendExtraKey(keyName);
          },
          child: Container(
            constraints: BoxConstraints(
              minWidth: expanded ? 0 : (rowHeight * 0.98).clamp(44, 72),
              minHeight: rowHeight - 8,
            ),
            padding: EdgeInsets.symmetric(horizontal: expanded ? 4 : 10),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
              style: monoStyle(
                fontWeight: FontWeight.w600,
                fontSize: (ui.keyFontSize - 0.5).clamp(11.0, 14.5),
                color: isModifierActive
                    ? colorScheme.onPrimary
                    : colorScheme.onSurface,
              ),
            ),
          ),
        ),
      );

      if (!expanded) return keyWidget;
      return Expanded(child: keyWidget);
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

    // Two-row full-width grid plus a compact modifier/symbol row.
    // Keeps existing key order usable while adding SHIFT, -, / for mobile.
    final row1 = <Widget>[
      buildKey('ESC', 'ESC', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('TAB', 'TAB', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('CTRL', 'CTRL', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('ALT', 'ALT', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('SHIFT', 'SHIFT', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('HOME', 'HOME', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('END', 'END', expanded: true),
    ];

    final arrows = <Widget>[
      buildKey('◀', 'LEFT', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('▼', 'DOWN', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('▲', 'UP', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('▶', 'RIGHT', expanded: true),
    ];
    final delAndSymbols = <Widget>[
      buildKey('-', '-', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('/', '/', expanded: true),
      SizedBox(width: ui.keyGap),
      buildKey('DEL', 'DEL', expanded: true),
    ];

    final row2 = ui.handedness.isLeft
        ? <Widget>[
            ...arrows,
            SizedBox(width: ui.keyGap * 1.5),
            ...delAndSymbols,
          ]
        : <Widget>[
            ...delAndSymbols,
            SizedBox(width: ui.keyGap * 1.5),
            ...arrows,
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
