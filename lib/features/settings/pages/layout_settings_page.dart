import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/ui/ui.dart';
import '../controllers/settings_providers.dart';

/// Focused settings screen for mobile UI size, editor/terminal bar layouts,
/// thumb-reach handedness, independent bar heights, and status footer items.
class LayoutSettingsPage extends ConsumerStatefulWidget {
  const LayoutSettingsPage({super.key});

  @override
  ConsumerState<LayoutSettingsPage> createState() => _LayoutSettingsPageState();
}

class _LayoutSettingsPageState extends ConsumerState<LayoutSettingsPage> {
  double? _draggingEditorHeight;
  double? _draggingTerminalHeight;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(layoutSettingsProvider);
    final notifier = ref.read(layoutSettingsProvider.notifier);
    final metrics = settings.toMetrics();
    final colorScheme = Theme.of(context).colorScheme;

    final effectiveEditorHeight =
        _draggingEditorHeight ??
        (settings.editorBarHeight > 0
            ? settings.editorBarHeight
            : metrics.baseSymbolBarRowHeight);
    final effectiveTerminalHeight =
        _draggingTerminalHeight ??
        (settings.terminalBarHeight > 0
            ? settings.terminalBarHeight
            : metrics.baseTerminalBarRowHeight);

    final previewMetrics = metrics.copyWith(
      editorBarHeightOverride:
          _draggingEditorHeight ?? settings.editorBarHeight,
      terminalBarHeightOverride:
          _draggingTerminalHeight ?? settings.terminalBarHeight,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Layout & Sizing'),
        actions: [
          TextButton(
            onPressed: notifier.resetDefaults,
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _LayoutPreviewCard(metrics: previewMetrics),

          const AppSectionHeader('Global UI Size'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<AppUiSize>(
                      showSelectedIcon: false,
                      segments: [
                        for (final preset in AppUiSize.values)
                          ButtonSegment(
                            value: preset,
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                preset.label,
                                maxLines: 1,
                                softWrap: false,
                              ),
                            ),
                          ),
                      ],
                      selected: {settings.uiSize},
                      onSelectionChanged: (sel) =>
                          notifier.setUiSize(sel.first),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      settings.uiSize.description,
                      style: TextStyle(
                        fontSize: metrics.labelFontSize,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const AppSectionHeader('Thumb Reach (Handedness)'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<AppHandedness>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AppHandedness.left,
                          icon: Icon(Icons.pan_tool_alt_outlined, size: 18),
                          label: Text(
                            'Left',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: AppHandedness.right,
                          icon: Icon(Icons.pan_tool_alt_rounded, size: 18),
                          label: Text(
                            'Right',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: {settings.handedness},
                      onSelectionChanged: (sel) =>
                          notifier.setHandedness(sel.first),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      settings.handedness.description,
                      style: TextStyle(
                        fontSize: metrics.labelFontSize,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const AppSectionHeader('Editor Accessory Bar'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 320 ? 2 : 1;
                    const gap = 8.0;
                    final tileWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final layout in EditorBarLayout.values)
                          SizedBox(
                            width: tileWidth,
                            child: _LayoutOptionCard(
                              title: layout.label,
                              subtitle: layout.description,
                              selected: settings.editorBarLayout == layout,
                              preview: _EditorBarWireframe(
                                layout: layout,
                                handedness: settings.handedness,
                              ),
                              onTap: () => notifier.setEditorBarLayout(layout),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              _BarHeightSliderRow(
                title: 'Bar Row Height',
                value: effectiveEditorHeight,
                isAuto:
                    _draggingEditorHeight == null &&
                    settings.editorBarHeight <= 0,
                onChanged: (v) => setState(() => _draggingEditorHeight = v),
                onChangeEnd: (v) {
                  setState(() => _draggingEditorHeight = null);
                  notifier.setEditorBarHeight(v);
                },
                onResetAuto: () {
                  setState(() => _draggingEditorHeight = null);
                  notifier.setEditorBarHeight(0);
                },
              ),
            ],
          ),

          const AppSectionHeader('Editor Status Footer'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<StatusFooterMode>(
                      showSelectedIcon: false,
                      segments: [
                        for (final mode in StatusFooterMode.values)
                          ButtonSegment(
                            value: mode,
                            label: Text(
                              mode.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      selected: {settings.statusFooterMode},
                      onSelectionChanged: (sel) =>
                          notifier.setStatusFooterMode(sel.first),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      settings.statusFooterMode.description,
                      style: TextStyle(
                        fontSize: metrics.labelFontSize,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (settings.statusFooterMode != StatusFooterMode.hidden) ...[
                AppSwitchRow(
                  title: 'Problems Counter',
                  subtitle: 'Errors and warnings badge',
                  value: settings.footerShowDiagnostics,
                  onChanged: notifier.setFooterShowDiagnostics,
                ),
                AppSwitchRow(
                  title: 'Cursor Position',
                  subtitle: 'Tap Ln, Col to jump to a line',
                  value: settings.footerShowCursor,
                  onChanged: notifier.setFooterShowCursor,
                ),
                AppSwitchRow(
                  title: 'Encoding',
                  subtitle: 'Show UTF-8 indicator',
                  value: settings.footerShowEncoding,
                  onChanged: notifier.setFooterShowEncoding,
                ),
                AppSwitchRow(
                  title: 'LSP Status',
                  subtitle: 'Language server state and menu',
                  value: settings.footerShowLsp,
                  onChanged: notifier.setFooterShowLsp,
                ),
                AppSwitchRow(
                  title: 'Language Mode',
                  subtitle: 'Active syntax badge (Rust, TOML, …)',
                  value: settings.footerShowLanguage,
                  onChanged: notifier.setFooterShowLanguage,
                ),
              ],
            ],
          ),

          const AppSectionHeader('Terminal Extra Keys'),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 320 ? 2 : 1;
                    const gap = 8.0;
                    final tileWidth =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final layout in TerminalKeysLayout.values)
                          SizedBox(
                            width: tileWidth,
                            child: _LayoutOptionCard(
                              title: layout.label,
                              subtitle: layout.description,
                              selected: settings.terminalKeysLayout == layout,
                              preview: _TerminalBarWireframe(
                                layout: layout,
                                handedness: settings.handedness,
                              ),
                              onTap: () =>
                                  notifier.setTerminalKeysLayout(layout),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              _BarHeightSliderRow(
                title: 'Key Row Height',
                value: effectiveTerminalHeight,
                isAuto:
                    _draggingTerminalHeight == null &&
                    settings.terminalBarHeight <= 0,
                onChanged: (v) => setState(() => _draggingTerminalHeight = v),
                onChangeEnd: (v) {
                  setState(() => _draggingTerminalHeight = null);
                  notifier.setTerminalBarHeight(v);
                },
                onResetAuto: () {
                  setState(() => _draggingTerminalHeight = null);
                  notifier.setTerminalBarHeight(0);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: notifier.resetDefaults,
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Reset Layout & Sizing to Defaults'),
          ),
        ],
      ),
    );
  }
}

class _BarHeightSliderRow extends StatelessWidget {
  const _BarHeightSliderRow({
    required this.title,
    required this.value,
    required this.isAuto,
    required this.onChanged,
    required this.onChangeEnd,
    required this.onResetAuto,
  });

  final String title;
  final double value;
  final bool isAuto;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  final VoidCallback onResetAuto;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: ui.uiSize == AppUiSize.large ? 15 : 14,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              if (!isAuto) ...[
                TextButton(
                  onPressed: onResetAuto,
                  child: const Text('Auto'),
                ),
                const SizedBox(width: 4),
              ],
              AppStatusBadge(
                isAuto ? 'Auto (${value.round()} dp)' : '${value.round()} dp',
                tone: AppBadgeTone.info,
              ),
            ],
          ),
          Slider(
            value: value.clamp(
              AppUiMetrics.minBarHeight,
              AppUiMetrics.maxBarHeight,
            ),
            min: AppUiMetrics.minBarHeight,
            max: AppUiMetrics.maxBarHeight,
            divisions: 18,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }
}

class _LayoutOptionCard extends StatelessWidget {
  const _LayoutOptionCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.preview,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final Widget preview;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colorScheme.primary.withValues(alpha: 0.12)
          : colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(
          color: selected ? colorScheme.primary : colorScheme.outlineVariant,
          width: selected ? 1.4 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: 30, child: preview),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? colorScheme.primary : colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10.5,
                  color: colorScheme.onSurfaceVariant,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorBarWireframe extends StatelessWidget {
  const _EditorBarWireframe({
    required this.layout,
    required this.handedness,
  });

  final EditorBarLayout layout;
  final AppHandedness handedness;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget bar(Color color, {int flex = 1}) => Expanded(
      flex: flex,
      child: Container(
        height: 10,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );

    final actionColor = cs.primary.withValues(alpha: 0.75);
    final symColor = cs.onSurfaceVariant.withValues(alpha: 0.4);
    final actionRow = Row(
      children: [bar(actionColor), bar(actionColor), bar(actionColor)],
    );
    final symRow = Row(
      children: [bar(symColor), bar(symColor), bar(symColor), bar(symColor)],
    );

    return switch (layout) {
      EditorBarLayout.unified => Center(
        child: Row(
          children: handedness.isLeft
              ? [bar(actionColor, flex: 2), bar(symColor, flex: 4)]
              : [bar(symColor, flex: 4), bar(actionColor, flex: 2)],
        ),
      ),
      EditorBarLayout.splitActionsTop => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [actionRow, const SizedBox(height: 4), symRow],
      ),
      EditorBarLayout.splitSymbolsTop => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [symRow, const SizedBox(height: 4), actionRow],
      ),
      EditorBarLayout.thumbDock => Center(
        child: Row(
          children: handedness.isLeft
              ? [
                  Container(
                    width: 24,
                    height: 20,
                    decoration: BoxDecoration(
                      color: actionColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 4),
                  bar(symColor, flex: 4),
                ]
              : [
                  bar(symColor, flex: 4),
                  const SizedBox(width: 4),
                  Container(
                    width: 24,
                    height: 20,
                    decoration: BoxDecoration(
                      color: actionColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
        ),
      ),
    };
  }
}

class _TerminalBarWireframe extends StatelessWidget {
  const _TerminalBarWireframe({
    required this.layout,
    required this.handedness,
  });

  final TerminalKeysLayout layout;
  final AppHandedness handedness;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget key(Color c) => Expanded(
      child: Container(
        height: 10,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
    final mod = cs.primary.withValues(alpha: 0.7);
    final nav = cs.onSurfaceVariant.withValues(alpha: 0.45);
    return switch (layout) {
      TerminalKeysLayout.singleRow => Center(
        child: Row(children: [key(mod), key(mod), key(nav), key(nav), key(nav)]),
      ),
      TerminalKeysLayout.twoRow => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(children: [key(mod), key(mod), key(mod), key(mod), key(nav)]),
          const SizedBox(height: 4),
          Row(
            children: handedness.isLeft
                ? [key(nav), key(nav), key(nav), key(nav), key(mod)]
                : [key(mod), key(nav), key(nav), key(nav), key(nav)],
          ),
        ],
      ),
    };
  }
}

/// Live mini-preview showing the configured editor bar and status footer.
class _LayoutPreviewCard extends StatelessWidget {
  const _LayoutPreviewCard({required this.metrics});

  final AppUiMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = context.semantics;
    final isLeft = metrics.handedness.isLeft;

    Widget chip(String text, {Color? bg, Color? fg}) => Container(
      height: (metrics.editorBarRowHeight - 10).clamp(24, 52),
      padding: const EdgeInsets.symmetric(horizontal: 9),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg ?? cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Text(
        text,
        style: monoStyle(
          fontSize: (metrics.keyFontSize - 1).clamp(10, 14),
          fontWeight: FontWeight.w600,
          color: fg ?? cs.onSurface,
        ),
      ),
    );

    final actionStrip = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          for (final icon in [
            Icons.undo_rounded,
            Icons.redo_rounded,
            Icons.format_align_left_rounded,
            Icons.auto_awesome_rounded,
            Icons.lightbulb_outline_rounded,
            Icons.search_rounded,
          ])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Icon(icon, size: metrics.iconSize, color: cs.onSurface),
            ),
        ],
      ),
    );

    final symStrip = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          for (final s in ['Tab', '{', '}', '(', ')', ';', '->', '&'])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: chip(s),
            ),
        ],
      ),
    );

    final pinnedDock = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: chip(
        'Tools',
        bg: cs.primary.withValues(alpha: 0.16),
        fg: cs.primary,
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Text(
              'LIVE BAR PREVIEW',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.9,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: cs.surface,
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: switch (metrics.editorBarLayout) {
              EditorBarLayout.unified => SizedBox(
                height: metrics.editorBarRowHeight,
                child: Row(
                  children: isLeft
                      ? [pinnedDock, Expanded(child: symStrip)]
                      : [Expanded(child: symStrip), pinnedDock],
                ),
              ),
              EditorBarLayout.splitActionsTop => Column(
                children: [
                  SizedBox(
                    height: (metrics.editorBarRowHeight * 0.92).clamp(36, 68),
                    child: actionStrip,
                  ),
                  SizedBox(
                    height: metrics.editorBarRowHeight,
                    child: symStrip,
                  ),
                ],
              ),
              EditorBarLayout.splitSymbolsTop => Column(
                children: [
                  SizedBox(
                    height: metrics.editorBarRowHeight,
                    child: symStrip,
                  ),
                  SizedBox(
                    height: (metrics.editorBarRowHeight * 0.92).clamp(36, 68),
                    child: actionStrip,
                  ),
                ],
              ),
              EditorBarLayout.thumbDock => SizedBox(
                height: metrics.editorBarRowHeight,
                child: Row(
                  children: isLeft
                      ? [pinnedDock, Expanded(child: symStrip)]
                      : [Expanded(child: symStrip), pinnedDock],
                ),
              ),
            },
          ),
          if (metrics.showStatusFooter)
            Container(
              height: metrics.statusFooterHeight,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: cs.surface,
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (metrics.footerShowDiagnostics) ...[
                      Icon(Icons.error_rounded, size: 13, color: sem.error),
                      const SizedBox(width: 3),
                      Text(
                        '2',
                        style: TextStyle(
                          fontSize: metrics.labelFontSize - 1,
                          fontWeight: FontWeight.w600,
                          color: sem.error,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (metrics.footerShowCursor) ...[
                      Text(
                        'Ln 4, Col 1',
                        style: monoStyle(
                          fontSize: metrics.labelFontSize - 1,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (metrics.footerShowEncoding) ...[
                      Text(
                        'UTF-8',
                        style: monoStyle(
                          fontSize: metrics.labelFontSize - 1,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    if (metrics.footerShowLsp) ...[
                      AppStatusBadge('LSP', tone: AppBadgeTone.success),
                      const SizedBox(width: 8),
                    ],
                    if (metrics.footerShowLanguage)
                      AppStatusBadge('Rust', tone: AppBadgeTone.info),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
