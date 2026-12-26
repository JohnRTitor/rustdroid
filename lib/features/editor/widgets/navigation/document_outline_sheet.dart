import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../core/widgets/ui/ui.dart';
import '../../../../src/rust/api/lsp.dart';

/// Filterable bottom sheet displaying hierarchical LSP document outline symbols.
class DocumentOutlineSheet extends StatefulWidget {
  const DocumentOutlineSheet({
    super.key,
    required this.symbols,
    required this.onSelectSymbol,
  });

  final List<LspDocumentSymbol> symbols;
  final ValueChanged<LspDocumentSymbol> onSelectSymbol;

  static Future<void> show(
    BuildContext context, {
    required List<LspDocumentSymbol> symbols,
    required ValueChanged<LspDocumentSymbol> onSelectSymbol,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DocumentOutlineSheet(
        symbols: symbols,
        onSelectSymbol: onSelectSymbol,
      ),
    );
  }

  @override
  State<DocumentOutlineSheet> createState() => _DocumentOutlineSheetState();
}

class _DocumentOutlineSheetState extends State<DocumentOutlineSheet> {
  String _query = '';

  List<({LspDocumentSymbol symbol, int depth})> _flatten(
    List<LspDocumentSymbol> nodes,
    int depth,
  ) {
    final result = <({LspDocumentSymbol symbol, int depth})>[];
    for (final node in nodes) {
      final matches =
          _query.isEmpty ||
          node.name.toLowerCase().contains(_query.toLowerCase());
      final children = _flatten(node.children, depth + 1);
      if (matches || children.isNotEmpty) {
        result.add((symbol: node, depth: depth));
        result.addAll(children);
      }
    }
    return result;
  }

  static IconData _iconForKind(int kind) => switch (kind) {
    2 => Icons.folder_outlined, // Module
    5 => Icons.category_outlined, // Class
    6 => Icons.settings_ethernet_rounded, // Method
    7 || 8 => Icons.tune_rounded, // Property / Field
    10 => Icons.format_list_bulleted_rounded, // Enum
    11 => Icons.integration_instructions_outlined, // Interface / Trait
    12 => Icons.functions_rounded, // Function
    13 || 14 => Icons.label_outline_rounded, // Variable / Constant
    23 => Icons.data_object_rounded, // Struct
    _ => Icons.code_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final items = _flatten(widget.symbols, 0);
    final colorScheme = Theme.of(context).colorScheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight:
              MediaQuery.sizeOf(context).height *
              context.ui.sheetMaxHeightFraction,
        ),
        child: Column(
          children: [
            AppSheetHeader(
              title: 'Document Outline (${items.length})',
              leading: Icon(
                Icons.account_tree_outlined,
                size: context.ui.iconSize,
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Filter symbols…',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        'No symbols found.',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (ctx, index) {
                        final entry = items[index];
                        final sym = entry.symbol;
                        return ListTile(
                          contentPadding: EdgeInsets.only(
                            left: 16.0 + entry.depth * 16.0,
                            right: 16,
                          ),
                          leading: Icon(
                            _iconForKind(sym.kind),
                            size: 17,
                            color: colorScheme.primary,
                          ),
                          title: Text(sym.name, style: monoStyle(fontSize: 13)),
                          subtitle:
                              sym.detail != null && sym.detail!.isNotEmpty
                              ? Text(
                                  sym.detail!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: monoStyle(
                                    fontSize: 10.5,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          trailing: Text(
                            ':${sym.selectionRange.start.line}',
                            style: monoStyle(
                              fontSize: 11,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(ctx);
                            widget.onSelectSymbol(sym);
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
