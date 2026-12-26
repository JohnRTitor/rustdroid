import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../src/rust/api/lsp.dart';
import '../../../settings/pages/layout_settings_page.dart';
import '../../../toolchain/controllers/toolchain_controller.dart';
import '../../controllers/editor_controller.dart';
import '../diagnostics/diagnostic_hover_popover.dart';
import 'document_outline_sheet.dart';
import 'references_sheet.dart';

/// Mobile-first accessory toolbar for Rust symbols, undo/redo, LSP actions,
/// and find. Adapts to [AppUiMetrics] (`unified`, `splitActionsTop`,
/// `splitSymbolsTop`, `thumbDock`), custom row heights, and handedness.
class SymbolBar extends ConsumerStatefulWidget {
  final String projectRoot;

  const SymbolBar({super.key, required this.projectRoot});

  static const List<String> symbols = [
    'Tab',
    '{',
    '}',
    '(',
    ')',
    '[',
    ']',
    ';',
    ':',
    '::',
    '->',
    '=>',
    '*',
    '&',
    '<',
    '>',
    '|',
    '#',
    '"',
    "'",
    '=',
    '!',
    '?',
    '_',
    '/',
    '\\',
  ];

  @override
  ConsumerState<SymbolBar> createState() => _SymbolBarState();
}

class _SymbolBarState extends ConsumerState<SymbolBar> {
  bool _dockExpanded = false;

  void _haptic() => HapticFeedback.selectionClick();

  void _showUnavailableReason(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _openLayoutSettings(BuildContext context) {
    setState(() => _dockExpanded = false);
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const LayoutSettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ui = context.ui;
    final provider = editorControllerProvider(widget.projectRoot);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);

    final analyzerAvailable = ref.watch(
      toolchainControllerProvider.select((s) => s.rustAnalyzerAvailable),
    );
    final lspReady = analyzerAvailable != false && state.lspStatus.isReady;
    final isRust = state.activeTab?.isRust == true;
    final canUseRustLsp = lspReady && isRust;
    final lspDisabledReason = analyzerAvailable == false
        ? 'rust-analyzer is not installed. Install it from the Toolchain manager.'
        : (!lspReady
              ? 'Language server is not ready yet.'
              : 'Available for Rust files only.');

    final actions = <_BarAction>[
      _BarAction(
        icon: Icons.undo_rounded,
        label: 'Undo',
        tooltip: 'Undo',
        enabled: state.canUndo,
        disabledReason: 'Nothing to undo.',
        onTap: controller.undo,
      ),
      _BarAction(
        icon: Icons.redo_rounded,
        label: 'Redo',
        tooltip: 'Redo',
        enabled: state.canRedo,
        disabledReason: 'Nothing to redo.',
        onTap: controller.redo,
      ),
      _BarAction(
        icon: Icons.format_align_left_rounded,
        label: 'Format',
        tooltip: canUseRustLsp ? 'Format Code' : lspDisabledReason,
        enabled: canUseRustLsp,
        disabledReason: lspDisabledReason,
        onTap: () => _formatDocument(context, controller),
      ),
      _BarAction(
        icon: Icons.auto_awesome_rounded,
        label: 'Complete',
        tooltip: canUseRustLsp
            ? 'LSP Completions (Ctrl+Space)'
            : lspDisabledReason,
        enabled: canUseRustLsp,
        disabledReason: lspDisabledReason,
        onTap: () => _showCompletions(context, controller),
      ),
      _BarAction(
        icon: Icons.lightbulb_outline_rounded,
        label: 'Quick Fix',
        tooltip: canUseRustLsp
            ? 'Quick Fix & Hover Info (Ctrl+.)'
            : lspDisabledReason,
        enabled: canUseRustLsp,
        disabledReason: lspDisabledReason,
        onTap: () => _showQuickFixAndHover(context, controller),
      ),
      _BarAction(
        icon: Icons.my_location_rounded,
        label: 'Definition',
        tooltip: canUseRustLsp ? 'Go to Definition (F12)' : lspDisabledReason,
        enabled: canUseRustLsp,
        disabledReason: lspDisabledReason,
        onTap: () => _goToDefinition(context, controller),
      ),
      _BarAction(
        icon: Icons.account_tree_outlined,
        label: 'Outline',
        tooltip: canUseRustLsp
            ? 'Document Outline (Ctrl+Shift+O)'
            : lspDisabledReason,
        enabled: canUseRustLsp,
        disabledReason: lspDisabledReason,
        onTap: () => _showOutline(context, controller),
      ),
      _BarAction(
        icon: Icons.search_rounded,
        label: 'Find',
        tooltip: 'Find / Replace',
        enabled: true,
        onTap: controller.openSearch,
      ),
    ];

    final rowHeight = ui.editorBarRowHeight;
    final actionRowHeight = (rowHeight * 0.92).clamp(
      AppUiMetrics.minBarHeight,
      AppUiMetrics.maxBarHeight,
    );
    final isLeft = ui.handedness.isLeft;

    final Widget barBody = switch (ui.editorBarLayout) {
      EditorBarLayout.unified => _buildUnifiedBar(
        context,
        controller: controller,
        actions: actions,
        rowHeight: rowHeight,
        isLeft: isLeft,
        ui: ui,
      ),
      EditorBarLayout.splitActionsTop => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildActionStrip(
            context,
            actions: actions,
            rowHeight: actionRowHeight,
            isLeft: isLeft,
            ui: ui,
          ),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          _buildSymbolStrip(
            context,
            controller: controller,
            rowHeight: rowHeight,
            ui: ui,
          ),
        ],
      ),
      EditorBarLayout.splitSymbolsTop => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSymbolStrip(
            context,
            controller: controller,
            rowHeight: rowHeight,
            ui: ui,
          ),
          Divider(
            height: 1,
            color: colorScheme.outlineVariant.withValues(alpha: 0.5),
          ),
          _buildActionStrip(
            context,
            actions: actions,
            rowHeight: actionRowHeight,
            isLeft: isLeft,
            ui: ui,
          ),
        ],
      ),
      EditorBarLayout.thumbDock => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: _dockExpanded
                ? _buildThumbDockPanel(context, actions: actions, ui: ui)
                : const SizedBox.shrink(),
          ),
          _buildThumbDockBar(
            context,
            controller: controller,
            canUndo: state.canUndo,
            rowHeight: rowHeight,
            isLeft: isLeft,
            ui: ui,
          ),
        ],
      ),
    };

    return Material(
      color: colorScheme.surface,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: barBody,
      ),
    );
  }

  Widget _buildUnifiedBar(
    BuildContext context, {
    required EditorController controller,
    required List<_BarAction> actions,
    required double rowHeight,
    required bool isLeft,
    required AppUiMetrics ui,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final undo = actions[0];
    final redo = actions[1];

    final pinned = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ActionKey(
          action: undo,
          rowHeight: rowHeight,
          ui: ui,
          onUnavailable: (reason) => _showUnavailableReason(context, reason),
          onHaptic: _haptic,
        ),
        _ActionKey(
          action: redo,
          rowHeight: rowHeight,
          ui: ui,
          onUnavailable: (reason) => _showUnavailableReason(context, reason),
          onHaptic: _haptic,
        ),
        VerticalDivider(
          color: colorScheme.outlineVariant,
          width: 8,
          indent: 8,
          endIndent: 8,
        ),
      ],
    );

    final scrollingContent = Expanded(
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: ui.barHorizontalPadding,
          vertical: 4,
        ),
        children: [
          for (final sym in SymbolBar.symbols) ...[
            _SymbolKey(
              label: sym,
              rowHeight: rowHeight,
              ui: ui,
              onTap: () {
                _haptic();
                controller.insertSymbol(sym == 'Tab' ? '    ' : sym);
              },
            ),
            SizedBox(width: ui.keyGap),
          ],
          VerticalDivider(
            color: colorScheme.outlineVariant,
            width: 12,
            indent: 6,
            endIndent: 6,
          ),
          for (final action in actions.skip(2))
            _ActionKey(
              action: action,
              rowHeight: rowHeight,
              ui: ui,
              onUnavailable: (reason) =>
                  _showUnavailableReason(context, reason),
              onHaptic: _haptic,
            ),
          _LayoutShortcutKey(
            rowHeight: rowHeight,
            ui: ui,
            onTap: () => _openLayoutSettings(context),
          ),
        ],
      ),
    );

    return SizedBox(
      height: rowHeight,
      child: Row(
        children: isLeft
            ? [pinned, scrollingContent]
            : [scrollingContent, pinned],
      ),
    );
  }

  Widget _buildActionStrip(
    BuildContext context, {
    required List<_BarAction> actions,
    required double rowHeight,
    required bool isLeft,
    required AppUiMetrics ui,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final layoutKey = _LayoutShortcutKey(
      rowHeight: rowHeight,
      ui: ui,
      onTap: () => _openLayoutSettings(context),
    );

    final strip = Expanded(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: ui.barHorizontalPadding,
          vertical: 2,
        ),
        itemCount: actions.length,
        separatorBuilder: (_, _) => SizedBox(width: ui.keyGap * 0.5),
        itemBuilder: (ctx, i) => _ActionKey(
          action: actions[i],
          rowHeight: rowHeight,
          ui: ui,
          onUnavailable: (reason) => _showUnavailableReason(context, reason),
          onHaptic: _haptic,
        ),
      ),
    );

    final pinnedLayout = Container(
      decoration: BoxDecoration(
        border: Border(
          left: isLeft
              ? BorderSide.none
              : BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                ),
          right: isLeft
              ? BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.6),
                )
              : BorderSide.none,
        ),
      ),
      child: layoutKey,
    );

    return SizedBox(
      height: rowHeight,
      child: Row(
        children: isLeft ? [pinnedLayout, strip] : [strip, pinnedLayout],
      ),
    );
  }

  Widget _buildSymbolStrip(
    BuildContext context, {
    required EditorController controller,
    required double rowHeight,
    required AppUiMetrics ui,
  }) {
    return SizedBox(
      height: rowHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: ui.barHorizontalPadding,
          vertical: 4,
        ),
        itemCount: SymbolBar.symbols.length,
        separatorBuilder: (_, _) => SizedBox(width: ui.keyGap),
        itemBuilder: (ctx, i) {
          final sym = SymbolBar.symbols[i];
          return _SymbolKey(
            label: sym,
            rowHeight: rowHeight,
            ui: ui,
            onTap: () {
              _haptic();
              controller.insertSymbol(sym == 'Tab' ? '    ' : sym);
            },
          );
        },
      ),
    );
  }

  Widget _buildThumbDockBar(
    BuildContext context, {
    required EditorController controller,
    required bool canUndo,
    required double rowHeight,
    required bool isLeft,
    required AppUiMetrics ui,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final dockButton = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: ui.barHorizontalPadding * 0.75,
        vertical: 4,
      ),
      child: Material(
        color: _dockExpanded
            ? colorScheme.primary
            : colorScheme.primaryContainer.withValues(alpha: 0.65),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: BorderSide(
            color: _dockExpanded
                ? colorScheme.primary
                : colorScheme.primary.withValues(alpha: 0.45),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            _haptic();
            setState(() => _dockExpanded = !_dockExpanded);
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: rowHeight + 8,
              minHeight: rowHeight - 8,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _dockExpanded
                        ? Icons.close_rounded
                        : Icons.grid_view_rounded,
                    size: ui.iconSize - 1,
                    color: _dockExpanded
                        ? colorScheme.onPrimary
                        : colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Tools',
                    style: TextStyle(
                      fontSize: ui.labelFontSize,
                      fontWeight: FontWeight.w600,
                      color: _dockExpanded
                          ? colorScheme.onPrimary
                          : colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final symbols = Expanded(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: ui.barHorizontalPadding,
          vertical: 4,
        ),
        itemCount: SymbolBar.symbols.length,
        separatorBuilder: (_, _) => SizedBox(width: ui.keyGap),
        itemBuilder: (ctx, i) {
          final sym = SymbolBar.symbols[i];
          return _SymbolKey(
            label: sym,
            rowHeight: rowHeight,
            ui: ui,
            onTap: () {
              _haptic();
              controller.insertSymbol(sym == 'Tab' ? '    ' : sym);
            },
          );
        },
      ),
    );

    return SizedBox(
      height: rowHeight,
      child: Row(
        children: isLeft ? [dockButton, symbols] : [symbols, dockButton],
      ),
    );
  }

  Widget _buildThumbDockPanel(
    BuildContext context, {
    required List<_BarAction> actions,
    required AppUiMetrics ui,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.fromLTRB(
        ui.barHorizontalPadding,
        8,
        ui.barHorizontalPadding,
        8,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 320 ? 4 : 2;
              final gap = ui.keyGap + 1;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final action in actions)
                    SizedBox(
                      width: width,
                      child: Material(
                        color: action.enabled
                            ? colorScheme.surfaceContainerHigh
                            : colorScheme.surfaceContainerHigh.withValues(
                                alpha: 0.45,
                              ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: colorScheme.outlineVariant),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            _haptic();
                            if (action.enabled) {
                              setState(() => _dockExpanded = false);
                              action.onTap();
                            } else if (action.disabledReason != null) {
                              _showUnavailableReason(
                                context,
                                action.disabledReason!,
                              );
                            }
                          },
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: ui.minTouchTarget,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 6,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    action.icon,
                                    size: ui.iconSize,
                                    color: action.enabled
                                        ? colorScheme.onSurface
                                        : colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.55),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    action.label,
                                    style: TextStyle(
                                      fontSize: ui.labelFontSize - 1,
                                      fontWeight: FontWeight.w500,
                                      color: action.enabled
                                          ? colorScheme.onSurface
                                          : colorScheme.onSurfaceVariant
                                                .withValues(alpha: 0.55),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          Align(
            alignment: ui.handedness.isLeft
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _openLayoutSettings(context),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('Customize layout & size'),
            ),
          ),
        ],
      ),
    );
  }

  /// Formats the active document and reports the outcome.
  Future<void> _formatDocument(
    BuildContext context,
    EditorController controller,
  ) async {
    final success = await controller.formatDocument();
    if (!context.mounted) return;
    if (success) {
      if (controller.lastFormatUnchanged) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Document is already formatted.')),
        );
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          controller.lastFormatError ?? 'The document could not be formatted.',
        ),
      ),
    );
  }

  /// Requests LSP completions at the cursor and lets the user pick one.
  Future<void> _showCompletions(
    BuildContext context,
    EditorController controller,
  ) async {
    final items = await controller.requestCompletionsAtCursor();
    if (!context.mounted) return;
    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No LSP completions at cursor.')),
      );
      return;
    }
    final picked = await showModalBottomSheet<int>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Text(
                'Completions (${items.length})',
                style: Theme.of(ctx).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: items.length,
                itemBuilder: (_, idx) {
                  final item = items[idx];
                  return ListTile(
                    title: Text(item.label, style: monoStyle(fontSize: 13.5)),
                    subtitle: item.detail != null && item.detail!.isNotEmpty
                        ? Text(
                            item.detail!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          )
                        : null,
                    trailing: Text(
                      item.kind.name,
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () => Navigator.pop(ctx, idx),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      controller.insertCompletion(items[picked]);
    }
  }

  Future<void> _showQuickFixAndHover(
    BuildContext context,
    EditorController controller,
  ) async {
    final line = controller.cursorLine;
    final col = controller.cursorCol;
    final diags = controller.diagnosticsAtPosition(line, col);
    final results = await Future.wait<Object?>([
      controller.fetchHover(line, col),
      controller.fetchCodeActions(diags, line, col),
    ]);
    if (!context.mounted) return;
    final hover = results[0] as LspHoverInfo?;
    final actions = results[1] as List<LspCodeAction>;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: DiagnosticHoverPopover(
            diagnostics: diags,
            hoverInfo: hover,
            codeActions: actions,
            onDismiss: () => Navigator.pop(ctx),
            onApplyCodeAction: (action) async {
              Navigator.pop(ctx);
              await controller.applyCodeAction(action);
            },
            onGoToDefinition: () {
              Navigator.pop(ctx);
              _goToDefinition(context, controller);
            },
          ),
        ),
      ),
    );
  }

  Future<void> _goToDefinition(
    BuildContext context,
    EditorController controller,
  ) async {
    final locs = await controller.fetchDefinitions(
      controller.cursorLine,
      controller.cursorCol,
    );
    if (!context.mounted) return;
    if (locs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No definition found.')));
      return;
    }
    if (locs.length == 1) {
      await controller.openLocation(locs.first);
    } else {
      await ReferencesSheet.show(
        context,
        title: 'Definitions',
        locations: locs,
        onSelectLocation: controller.openLocation,
      );
    }
  }

  Future<void> _showOutline(
    BuildContext context,
    EditorController controller,
  ) async {
    final symbols = await controller.fetchDocumentSymbols();
    if (!context.mounted) return;
    await DocumentOutlineSheet.show(
      context,
      symbols: symbols,
      onSelectSymbol: (sym) {
        controller.goToLine(
          sym.selectionRange.start.line,
          column: sym.selectionRange.start.column,
        );
      },
    );
  }
}

class _BarAction {
  const _BarAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    this.disabledReason,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;
  final String? disabledReason;
}

class _SymbolKey extends StatelessWidget {
  const _SymbolKey({
    required this.label,
    required this.rowHeight,
    required this.ui,
    required this.onTap,
  });

  final String label;
  final double rowHeight;
  final AppUiMetrics ui;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isWide = label.length > 1;
    final minWidth = isWide
        ? (rowHeight * 1.15).clamp(46.0, 76.0)
        : (rowHeight * 0.9).clamp(38.0, 62.0);
    return Material(
      color: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: minWidth,
            minHeight: rowHeight - 8,
          ),
          padding: EdgeInsets.symmetric(horizontal: isWide ? 11 : 8),
          alignment: Alignment.center,
          child: Text(
            label,
            style: monoStyle(
              fontWeight: FontWeight.w600,
              fontSize: ui.keyFontSize,
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionKey extends StatelessWidget {
  const _ActionKey({
    required this.action,
    required this.rowHeight,
    required this.ui,
    required this.onUnavailable,
    required this.onHaptic,
  });

  final _BarAction action;
  final double rowHeight;
  final AppUiMetrics ui;
  final ValueChanged<String> onUnavailable;
  final VoidCallback onHaptic;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final minWidth = rowHeight.clamp(40.0, 62.0);
    return Tooltip(
      message: action.tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          onHaptic();
          if (action.enabled) {
            action.onTap();
          } else if (action.disabledReason != null) {
            onUnavailable(action.disabledReason!);
          }
        },
        child: Container(
          constraints: BoxConstraints(
            minWidth: minWidth,
            minHeight: rowHeight - 4,
          ),
          alignment: Alignment.center,
          child: Icon(
            action.icon,
            size: ui.iconSize,
            color: action.enabled
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant.withValues(alpha: 0.42),
          ),
        ),
      ),
    );
  }
}

class _LayoutShortcutKey extends StatelessWidget {
  const _LayoutShortcutKey({
    required this.rowHeight,
    required this.ui,
    required this.onTap,
  });

  final double rowHeight;
  final AppUiMetrics ui;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Customize layout & size',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(
            minWidth: rowHeight.clamp(40.0, 56.0),
            minHeight: rowHeight - 4,
          ),
          alignment: Alignment.center,
          child: Icon(
            Icons.tune_rounded,
            size: ui.iconSize - 1,
            color: colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
