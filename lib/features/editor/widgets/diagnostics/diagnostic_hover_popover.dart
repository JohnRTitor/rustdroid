import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../src/rust/api/lsp.dart';
import '../../models/diagnostic_item.dart';

/// Floating card shown when the user taps a squiggly diagnostic or long-presses
/// a symbol. Displays diagnostics, quick fixes, hover docs, and navigation
/// actions.
class DiagnosticHoverPopover extends StatelessWidget {
  const DiagnosticHoverPopover({
    super.key,
    required this.diagnostics,
    this.hoverInfo,
    this.codeActions = const <LspCodeAction>[],
    this.isLoadingDetails = false,
    required this.onDismiss,
    this.onApplyCodeAction,
    this.onGoToDefinition,
    this.onFindReferences,
    this.onRenameSymbol,
  });

  final List<DiagnosticItem> diagnostics;
  final LspHoverInfo? hoverInfo;
  final List<LspCodeAction> codeActions;
  final bool isLoadingDetails;
  final VoidCallback onDismiss;
  final ValueChanged<LspCodeAction>? onApplyCodeAction;
  final VoidCallback? onGoToDefinition;
  final VoidCallback? onFindReferences;
  final VoidCallback? onRenameSymbol;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final semantics = context.semantics;

    final screen = MediaQuery.sizeOf(context);
    final ui = context.ui;
    return Material(
      elevation: 10,
      color: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: (screen.width - 24).clamp(240.0, 420.0),
          maxHeight: (screen.height * 0.52).clamp(240.0, 440.0),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Compact header
            Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.6,
                ),
                border: Border(
                  bottom: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    diagnostics.isNotEmpty
                        ? 'Diagnostics (${diagnostics.length})'
                        : 'Symbol Info',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (isLoadingDetails) ...[
                    const SizedBox(width: 8),
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: ui.iconSize),
                    constraints: const BoxConstraints(
                      minWidth: 40,
                      minHeight: 40,
                    ),
                    tooltip: 'Dismiss',
                    onPressed: onDismiss,
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final diag in diagnostics) ...[
                      _DiagnosticRow(diag: diag, semantics: semantics),
                      const SizedBox(height: 8),
                    ],
                    if (codeActions.isNotEmpty) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final action in codeActions)
                            ActionChip(
                              avatar: Icon(
                                action.isPreferred
                                    ? Icons.auto_fix_high_rounded
                                    : Icons.lightbulb_outline_rounded,
                                size: 15,
                                color: semantics.warning,
                              ),
                              label: Text(
                                action.title,
                                style: TextStyle(fontSize: ui.labelFontSize),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: onApplyCodeAction == null
                                  ? null
                                  : () => onApplyCodeAction!(action),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (hoverInfo != null &&
                        hoverInfo!.markdown.trim().isNotEmpty) ...[
                      if (diagnostics.isNotEmpty) const Divider(height: 12),
                      MarkdownBody(
                        data: hoverInfo!.markdown,
                        selectable: true,
                        styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
                          p: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                          code: monoStyle(
                            fontSize: 11.5,
                            color: colorScheme.primary,
                          ),
                          codeblockDecoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                      ),
                    ] else if (diagnostics.isEmpty && !isLoadingDetails) ...[
                      Text(
                        'No hover documentation at this position.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (onGoToDefinition != null ||
                onFindReferences != null ||
                onRenameSymbol != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Wrap(
                  spacing: 4,
                  children: [
                    if (onGoToDefinition != null)
                      TextButton.icon(
                        icon: const Icon(Icons.my_location_rounded, size: 16),
                        label: const Text('Definition'),
                        onPressed: onGoToDefinition,
                      ),
                    if (onFindReferences != null)
                      TextButton.icon(
                        icon: const Icon(Icons.link_rounded, size: 16),
                        label: const Text('References'),
                        onPressed: onFindReferences,
                      ),
                    if (onRenameSymbol != null)
                      TextButton.icon(
                        icon: const Icon(
                          Icons.drive_file_rename_outline_rounded,
                          size: 16,
                        ),
                        label: const Text('Rename'),
                        onPressed: onRenameSymbol,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({required this.diag, required this.semantics});

  final DiagnosticItem diag;
  final AppSemanticColors semantics;

  @override
  Widget build(BuildContext context) {
    final color = diag.isError
        ? semantics.error
        : (diag.isWarning ? semantics.warning : semantics.info);
    final icon = diag.isError
        ? Icons.error_outline_rounded
        : (diag.isWarning
              ? Icons.warning_amber_rounded
              : Icons.info_outline_rounded);
    final meta = <String>[
      if (diag.source != null && diag.source!.isNotEmpty) diag.source!,
      if (diag.code != null && diag.code!.isNotEmpty) diag.code!,
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                diag.severity.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(
                      fontSize: 10,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              IconButton(
                icon: const Icon(Icons.copy_rounded, size: 17),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                tooltip: 'Copy diagnostic message',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: diag.message));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Diagnostic copied to clipboard.'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          SelectableText(
            diag.message,
            style: monoStyle(fontSize: 11.5, color: color),
          ),
        ],
      ),
    );
  }
}
