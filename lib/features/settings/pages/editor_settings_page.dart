import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/ui/ui.dart';
import '../controllers/settings_providers.dart';
import 'layout_settings_page.dart';

/// Focused settings screen for editor display and productivity toggles.
class EditorSettingsPage extends ConsumerWidget {
  const EditorSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(editorSettingsProvider);
    final notifier = ref.read(editorSettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Editor')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const AppSectionHeader(
            'Display',
            padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
          ),
          AppGroupedCard(
            children: [
              AppSwitchRow(
                title: 'Line Numbers',
                subtitle: 'Show line numbers in the gutter',
                value: settings.lineNumbers,
                onChanged: notifier.setLineNumbers,
              ),
              AppSwitchRow(
                title: 'Code Folding',
                subtitle: 'Collapse functions and blocks',
                value: settings.codeFolding,
                onChanged: notifier.setCodeFolding,
              ),
              AppSwitchRow(
                title: 'Indent Guide Lines',
                subtitle: 'Show vertical guides at each indent level',
                value: settings.indentGuides,
                onChanged: notifier.setIndentGuides,
              ),
              AppSwitchRow(
                title: 'Bracket Matching',
                subtitle: 'Highlight matching bracket pair',
                value: settings.bracketMatching,
                onChanged: notifier.setBracketMatching,
              ),
              AppSwitchRow(
                title: 'Active Line Highlight',
                subtitle: 'Highlight the line the cursor is on',
                value: settings.activeLine,
                onChanged: notifier.setActiveLine,
              ),
              AppSwitchRow(
                title: 'Highlight Trailing Whitespace',
                subtitle: 'Tint trailing spaces and tabs at line ends',
                value: settings.highlightWhitespace,
                onChanged: notifier.setHighlightWhitespace,
              ),
              AppSwitchRow(
                title: 'Soft Word Wrap',
                subtitle: 'Wrap long lines visually',
                value: settings.wordWrap,
                onChanged: notifier.setWordWrap,
              ),
            ],
          ),
          const AppSectionHeader('Productivity'),
          AppGroupedCard(
            children: [
              AppSwitchRow(
                title: 'Auto-close Brackets/Quotes',
                subtitle:
                    'Insert matching closing brackets and quotes while typing',
                value: settings.autoCloseBrackets,
                onChanged: notifier.setAutoCloseBrackets,
              ),
              AppSwitchRow(
                title: 'Autocomplete',
                subtitle: 'Suggestions from rust-analyzer',
                value: settings.autocomplete,
                onChanged: notifier.setAutocomplete,
              ),
              AppSwitchRow(
                title: 'Hide Dotfiles',
                subtitle: 'Hide .dot entries in the file tree',
                value: settings.hideDotfiles,
                onChanged: notifier.setHideDotfiles,
              ),
            ],
          ),
          const AppSectionHeader('Bars & Controls'),
          AppGroupedCard(
            children: [
              AppNavRow(
                icon: Icons.view_quilt_outlined,
                title: 'Layout & Sizing',
                subtitle:
                    'Symbol bar layout, height, status footer, and handedness',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LayoutSettingsPage(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
