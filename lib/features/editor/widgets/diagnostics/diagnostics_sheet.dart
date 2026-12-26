import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../core/widgets/ui/ui.dart';

import '../../models/diagnostic_item.dart';

/// Bottom sheet displaying compiler and LSP diagnostics problems with tap-to-navigate.
class DiagnosticsSheet extends StatelessWidget {
  final List<DiagnosticItem> diagnostics;
  final ValueChanged<DiagnosticItem> onSelectDiagnostic;

  const DiagnosticsSheet({
    super.key,
    required this.diagnostics,
    required this.onSelectDiagnostic,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final errors = diagnostics.where((d) => d.isError).toList();
    final warnings = diagnostics.where((d) => d.isWarning).toList();
    final others = diagnostics
        .where((d) => !d.isError && !d.isWarning)
        .toList();

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              MediaQuery.sizeOf(context).height *
              context.ui.sheetMaxHeightFraction,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSheetHeader(
              title: 'Problems (${diagnostics.length})',
              leading: Icon(
                Icons.bug_report_rounded,
                size: context.ui.iconSize,
                color: colorScheme.error,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Expanded(
              child: diagnostics.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 48,
                            color: context.semantics.success.withValues(
                              alpha: 0.7,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No problems detected in the project',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      children: [
                        ...errors.map((e) => _buildDiagTile(context, e)),
                        ...warnings.map((w) => _buildDiagTile(context, w)),
                        ...others.map((o) => _buildDiagTile(context, o)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagTile(BuildContext context, DiagnosticItem item) {
    final theme = Theme.of(context);
    final isErr = item.isError;
    final isWarn = item.isWarning;

    final semantics = context.semantics;
    final iconColor = isErr
        ? semantics.error
        : (isWarn ? semantics.warning : semantics.info);

    final icon = isErr
        ? Icons.error_outline_rounded
        : (isWarn ? Icons.warning_amber_rounded : Icons.info_outline_rounded);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: iconColor.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: iconColor.withValues(alpha: 0.25)),
        ),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          leading: Icon(icon, color: iconColor, size: 20),
          title: Text(
            item.message,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            item.filePath != null && item.filePath!.isNotEmpty
                ? '${item.filePath!.split('/').last} · Line ${item.fromLine}, Col ${item.fromCol}'
                : 'Line ${item.fromLine}, Col ${item.fromCol}',
            style: monoStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          onTap: () {
            Navigator.pop(context);
            onSelectDiagnostic(item);
          },
        ),
      ),
    );
  }
}
