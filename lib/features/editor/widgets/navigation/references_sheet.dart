import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../core/widgets/ui/ui.dart';
import '../../../../src/rust/api/lsp.dart';

/// Bottom sheet showing LSP definition or reference locations for tap-to-jump.
class ReferencesSheet extends StatelessWidget {
  const ReferencesSheet({
    super.key,
    required this.title,
    required this.locations,
    required this.onSelectLocation,
  });

  final String title;
  final List<LspLocation> locations;
  final ValueChanged<LspLocation> onSelectLocation;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<LspLocation> locations,
    required ValueChanged<LspLocation> onSelectLocation,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ReferencesSheet(
        title: title,
        locations: locations,
        onSelectLocation: onSelectLocation,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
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
              title: '$title (${locations.length})',
              leading: Icon(Icons.place_outlined, size: context.ui.iconSize),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Expanded(
              child: locations.isEmpty
                  ? Center(
                      child: Text(
                        'No locations found.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      itemCount: locations.length,
                      itemBuilder: (ctx, index) {
                        final loc = locations[index];
                        final name = loc.filePath.split('/').last;
                        return ListTile(
                          leading: Icon(
                            Icons.place_outlined,
                            size: context.ui.iconSize,
                            color: colorScheme.primary,
                          ),
                          title: Text(name, style: monoStyle(fontSize: 13)),
                          subtitle: Text(
                            '${loc.filePath}:${loc.range.start.line}:${loc.range.start.column}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: monoStyle(
                              fontSize: 10.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            onSelectLocation(loc);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
