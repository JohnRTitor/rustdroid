import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/settings_store.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../terminal/dialogs/terminal_cwd_sheet.dart';
import '../controllers/settings_providers.dart';
import 'layout_settings_page.dart';

/// Focused settings screen for terminal font size, cursor, and extra keys.
class TerminalSettingsPage extends ConsumerStatefulWidget {
  const TerminalSettingsPage({super.key});

  @override
  ConsumerState<TerminalSettingsPage> createState() =>
      _TerminalSettingsPageState();
}

class _TerminalSettingsPageState extends ConsumerState<TerminalSettingsPage> {
  double? _draggingFontSize;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final settings = ref.watch(terminalSettingsProvider);
    final notifier = ref.read(terminalSettingsProvider.notifier);
    final fontSize = _draggingFontSize ?? settings.fontSize;

    return Scaffold(
      appBar: AppBar(title: const Text('Terminal')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          'Font Size',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const Spacer(),
                        AppStatusBadge(
                          '${fontSize.toInt()} pt',
                          tone: AppBadgeTone.info,
                        ),
                      ],
                    ),
                    Slider(
                      value: fontSize,
                      min: SettingsStore.minTerminalFontSize,
                      max: SettingsStore.maxTerminalFontSize,
                      divisions: 10,
                      onChanged: (v) => setState(() => _draggingFontSize = v),
                      onChangeEnd: (v) {
                        setState(() => _draggingFontSize = null);
                        notifier.setFontSize(v);
                      },
                    ),
                  ],
                ),
              ),
              AppSwitchRow(
                title: 'Cursor Blinking',
                subtitle: 'Animate the shell cursor',
                value: settings.cursorBlink,
                onChanged: notifier.setCursorBlink,
              ),
              AppSwitchRow(
                title: 'Show Extra Keys',
                subtitle:
                    'ESC, TAB, CTRL, ALT, arrows (swipe left for input bar)',
                value: settings.showExtraKeys,
                onChanged: notifier.setShowExtraKeys,
              ),
              AppSwitchRow(
                title: 'Show Path Strip',
                subtitle: 'Option A header with PWD, shell & input bar toggle',
                value: settings.showPathStrip,
                onChanged: notifier.setShowPathStrip,
              ),
              AppNavRow(
                icon: Icons.folder_open_rounded,
                title: 'Default Directory & Presets',
                subtitle: settings.defaultCwd.trim().isEmpty
                    ? 'Projects root · ${settings.cwdPresets.length} presets'
                    : '${formatShortPath(settings.defaultCwd, segments: 2)} · ${settings.cwdPresets.length} presets',
                onTap: () => TerminalCwdSheet.show(context),
              ),
              AppNavRow(
                icon: Icons.view_quilt_outlined,
                title: 'Keys Layout & Size',
                subtitle: 'Single row vs two-row grid, row height, handedness',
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
