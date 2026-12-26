import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/routes.dart';
import '../../../../core/mascot/crab_companion_controller.dart';
import '../../../../core/mascot/crab_painter.dart';
import '../../../../core/mascot/crab_state.dart';
import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../settings/pages/layout_settings_page.dart';
import '../../../toolchain/controllers/toolchain_controller.dart';
import '../../controllers/editor_controller.dart';
import '../search/go_to_line_dialog.dart';
import 'diagnostics_sheet.dart';

/// Mobile-friendly bottom status bar displaying tappable problems counter,
/// cursor position (tap to Go to Line), encoding, LSP menu, and language mode.
///
/// Honors [AppUiMetrics.statusFooterMode] (`normal` / `compact` / `hidden`),
/// per-item visibility toggles, and handedness order.
class EditorStatusFooter extends ConsumerWidget {
  /// The root of the project whose editor session is shown.
  final String projectRoot;

  const EditorStatusFooter({super.key, required this.projectRoot});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final ui = context.ui;
    if (!ui.showStatusFooter) {
      return const SizedBox.shrink();
    }

    final provider = editorControllerProvider(projectRoot);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final activeTab = state.activeTab;
    final crab = ref.watch(crabCompanionControllerProvider);

    final errorCount = state.diagnostics.where((d) => d.isError).length;
    final warningCount = state.diagnostics.where((d) => d.isWarning).length;
    final semantics = context.semantics;
    final isCompact = ui.statusFooterMode == StatusFooterMode.compact;
    final height = ui.statusFooterHeight;
    final fontSize = isCompact
        ? (ui.labelFontSize - 1.5).clamp(10.0, 12.0)
        : (ui.labelFontSize - 0.5).clamp(11.0, 13.0);

    final Widget? diagnosticsPill = ui.footerShowDiagnostics
        ? _FooterPill(
            height: height,
            onTap: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (ctx) => DiagnosticsSheet(
                  diagnostics: state.diagnostics,
                  onSelectDiagnostic: controller.openDiagnostic,
                ),
              );
            },
            backgroundColor: errorCount > 0
                ? semantics.error.withValues(alpha: 0.12)
                : (warningCount > 0
                      ? semantics.warning.withValues(alpha: 0.12)
                      : null),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  errorCount > 0
                      ? Icons.error_rounded
                      : Icons.check_circle_outline_rounded,
                  size: fontSize + 2,
                  color: errorCount > 0 ? semantics.error : semantics.success,
                ),
                const SizedBox(width: 4),
                Text(
                  '$errorCount',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    color: errorCount > 0
                        ? semantics.error
                        : colorScheme.onSurface,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.warning_amber_rounded,
                  size: fontSize + 2,
                  color: warningCount > 0
                      ? semantics.warning
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  '$warningCount',
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    color: warningCount > 0
                        ? semantics.warning
                        : colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          )
        : null;

    final Widget? cursorPill = (ui.footerShowCursor && activeTab != null)
        ? _FooterPill(
            height: height,
            tooltip: 'Go to Line',
            onTap: () async {
              final maxLine = activeTab.content.split('\n').length;
              final line = await GoToLineDialog.show(context, maxLine: maxLine);
              if (line != null) controller.goToLine(line);
            },
            child: Text(
              'Ln ${state.cursorLine}, Col ${state.cursorCol}',
              style: monoStyle(
                fontSize: fontSize,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : null;

    final Widget? encodingPill = ui.footerShowEncoding
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Center(
              child: Text(
                'UTF-8',
                style: monoStyle(
                  fontSize: fontSize,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        : null;

    final Widget? lspPill = ui.footerShowLsp
        ? _buildLspBadge(context, ref, state, height: height, fontSize: fontSize)
        : null;

    final Widget? languagePill = ui.footerShowLanguage
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompact ? 6 : 8,
                  vertical: isCompact ? 1.5 : 3,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  activeTab != null
                      ? (activeTab.isRust
                            ? 'Rust'
                            : (activeTab.isToml
                                  ? 'TOML'
                                  : (activeTab.isMarkdown
                                        ? 'Markdown'
                                        : activeTab.language)))
                      : 'Plain Text',
                  style: TextStyle(
                    fontSize: fontSize - 0.5,
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          )
        : null;

    final Widget? crabStatusPill =
        (crab.state.isBuilding ||
            crab.state == CrabState.failed ||
            crab.state == CrabState.succeeded ||
            crab.state == CrabState.testsPassed ||
            crab.state == CrabState.cancelled ||
            crab.state == CrabState.coffeeBreak)
        ? _FooterPill(
            height: height,
            tooltip: crab.state.shortLabel(detail: crab.activeDetail),
            onTap: () {
              if (crab.state == CrabState.coffeeBreak) {
                ref
                    .read(crabCompanionControllerProvider.notifier)
                    .markUserActivity();
                return;
              }
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                builder: (ctx) => DiagnosticsSheet(
                  diagnostics: state.diagnostics,
                  onSelectDiagnostic: controller.openDiagnostic,
                ),
              );
            },
            backgroundColor: switch (crab.state) {
              CrabState.failed => semantics.error.withValues(alpha: 0.14),
              CrabState.succeeded || CrabState.testsPassed =>
                semantics.success.withValues(alpha: 0.14),
              _ => colorScheme.primary.withValues(alpha: 0.10),
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CrabMascot(
                  state: crab.state,
                  outfit: crab.outfit,
                  size: isCompact ? 15 : 17,
                  animate: crab.state != CrabState.coffeeBreak,
                ),
                const SizedBox(width: 5),
                Text(
                  crab.state.shortLabel(detail: crab.activeDetail),
                  style: TextStyle(
                    fontSize: fontSize - 0.5,
                    fontWeight: FontWeight.w600,
                    color: switch (crab.state) {
                      CrabState.failed => semantics.error,
                      CrabState.succeeded || CrabState.testsPassed =>
                        semantics.success,
                      _ => colorScheme.onSurface,
                    },
                  ),
                ),
              ],
            ),
          )
        : null;

    final Widget savedFlash = AnimatedSwitcher(
      duration: const Duration(milliseconds: 160),
      child: crab.savedFlashVisible
          ? Padding(
              key: const ValueKey('saved_flash'),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: fontSize + 1,
                    color: semantics.success,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Saved',
                    style: TextStyle(
                      fontSize: fontSize - 0.5,
                      fontWeight: FontWeight.w600,
                      color: semantics.success,
                    ),
                  ),
                ],
              ),
            )
          : const SizedBox.shrink(key: ValueKey('saved_hidden')),
    );

    final leftGroup = <Widget>[
      ?diagnosticsPill,
      ?crabStatusPill,
      savedFlash,
    ];
    final rightGroup = <Widget>[
      ?cursorPill,
      ?encodingPill,
      ?lspPill,
      ?languagePill,
    ];

    final isLeftHanded = ui.handedness.isLeft;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final leftWidgets = isLeftHanded
              ? <Widget>[
                  ...leftGroup,
                  if (lspPill != null) ...[
                    const SizedBox(width: 4),
                    lspPill,
                  ],
                ]
              : leftGroup;
          final rightWidgets = isLeftHanded
              ? <Widget>[
                  ?languagePill,
                  ?encodingPill,
                  ?cursorPill,
                ]
              : rightGroup;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: (constraints.maxWidth - 12).clamp(0.0, double.infinity),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(mainAxisSize: MainAxisSize.min, children: leftWidgets),
                  if (leftWidgets.isNotEmpty && rightWidgets.isNotEmpty)
                    const SizedBox(width: 12),
                  Row(mainAxisSize: MainAxisSize.min, children: rightWidgets),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Build the tappable LSP status badge with mobile-sized popup menu rows.
  Widget _buildLspBadge(
    BuildContext context,
    WidgetRef ref,
    EditorState state, {
    required double height,
    required double fontSize,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final status = state.lspStatus;
    final isReady = status.isReady;
    final isFailed = status.isCrashed;
    final isRestarting = state.isRestartingLsp;
    final isRunning = status.isActive;

    final isAnalyzerMissing =
        ref.watch(
          toolchainControllerProvider.select((s) => s.rustAnalyzerAvailable),
        ) ==
        false;
    final canRestart = !isRestarting && !isAnalyzerMissing;
    final canStop = !isRestarting && !isAnalyzerMissing && isRunning;

    final semantics = context.semantics;
    final statusColor = isAnalyzerMissing
        ? semantics.error
        : isReady
        ? semantics.success
        : (isFailed ? semantics.error : semantics.warning);

    return PopupMenuButton<String>(
      tooltip: 'Language Server Actions',
      enabled: !isRestarting,
      onSelected: (value) => _handleLspAction(context, ref, value),
      itemBuilder: (ctx) => [
        PopupMenuItem(
          value: 'status',
          enabled: false,
          height: 36,
          child: Text(
            isAnalyzerMissing
                ? 'rust-analyzer is not installed'
                : 'Status: ${status.name}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const PopupMenuDivider(),
        if (isAnalyzerMissing)
          PopupMenuItem(
            value: 'install',
            height: 46,
            child: _menuEntry(
              icon: Icons.download_rounded,
              label: 'Install rust-analyzer',
            ),
          )
        else ...[
          PopupMenuItem(
            value: 'restart',
            enabled: canRestart,
            height: 46,
            child: _menuEntry(
              icon: Icons.restart_alt_rounded,
              label: 'Restart Language Server',
            ),
          ),
          PopupMenuItem(
            value: 'stop',
            enabled: canStop,
            height: 46,
            child: _menuEntry(
              icon: Icons.stop_circle_outlined,
              label: 'Stop Language Server',
            ),
          ),
        ],
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'layout',
          height: 46,
          child: _menuEntry(
            icon: Icons.view_quilt_outlined,
            label: 'Layout & Sizing…',
          ),
        ),
      ],
      child: SizedBox(
        height: height,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: isReady
                  ? semantics.success.withValues(alpha: 0.2)
                  : colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: isReady
                    ? semantics.success.withValues(alpha: 0.35)
                    : colorScheme.outlineVariant,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isRestarting)
                  SizedBox(
                    width: 9,
                    height: 9,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: statusColor,
                    ),
                  )
                else
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: statusColor,
                    ),
                  ),
                const SizedBox(width: 5),
                Text(
                  'LSP',
                  style: TextStyle(
                    fontSize: fontSize - 0.5,
                    fontWeight: FontWeight.w700,
                    color: isReady
                        ? semantics.success
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuEntry({required IconData icon, required String label}) {
    return Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 12),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  Future<void> _handleLspAction(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    if (action == 'install') {
      await const ToolchainRoute().push(context);
      return;
    }
    if (action == 'layout') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const LayoutSettingsPage()),
      );
      return;
    }

    final bool restart;
    if (action == 'restart') {
      restart = true;
    } else if (action == 'stop') {
      restart = false;
    } else {
      return;
    }

    final provider = editorControllerProvider(projectRoot);
    final messenger = ScaffoldMessenger.of(context);
    final success = restart
        ? await ref.read(provider.notifier).restartLspServer()
        : await ref.read(provider.notifier).stopLspServer();

    if (!context.mounted) return;

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          success
              ? (restart
                    ? 'Language server restarted.'
                    : 'Language server stopped.')
              : (ref.read(provider).lspErrorMessage ??
                    (restart
                        ? 'Failed to restart the language server.'
                        : 'Failed to stop the language server.')),
        ),
      ),
    );
  }
}

class _FooterPill extends StatelessWidget {
  const _FooterPill({
    required this.height,
    required this.child,
    this.onTap,
    this.tooltip,
    this.backgroundColor,
  });

  final double height;
  final Widget child;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final pill = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.center,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: backgroundColor == null
                ? null
                : BoxDecoration(
                    color: backgroundColor,
                    borderRadius: BorderRadius.circular(5),
                  ),
            child: child,
          ),
        ),
      ),
    );
    if (tooltip == null) return pill;
    return Tooltip(message: tooltip!, child: pill);
  }
}
