import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_ui_metrics.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../settings/controllers/settings_providers.dart';
import '../../settings/pages/layout_settings_page.dart';
import '../controllers/terminal_controller.dart';
import '../models/terminal_themes.dart';
import 'terminal_cwd_sheet.dart';

/// Modal dialog for customizing terminal font size, color scheme, extra keys
/// and behavior.
///
/// Writes go through [terminalSettingsProvider] so this dialog and
/// [TerminalSettingsPage] share one persistence path, while also updating the
/// active terminal tab controller identified by [args].
class TerminalSettingsDialog extends ConsumerWidget {
  /// The tab whose controller is configured.
  final TerminalArgs args;

  const TerminalSettingsDialog({super.key, required this.args});

  static Future<void> show(BuildContext context, TerminalArgs args) {
    return showDialog(
      context: context,
      builder: (ctx) => TerminalSettingsDialog(args: args),
    );
  }

  void _setFontSize(WidgetRef ref, double size) {
    ref.read(terminalControllerProvider(args).notifier).setFontSize(size);
    ref.read(terminalSettingsProvider.notifier).setFontSize(size);
  }

  void _setTheme(WidgetRef ref, String id) {
    ref.read(terminalControllerProvider(args).notifier).setThemeId(id);
    ref.read(terminalSettingsProvider.notifier).setThemeId(id);
  }

  void _toggleExtraKeys(WidgetRef ref, bool showExtraKeys) {
    ref.read(terminalControllerProvider(args).notifier).toggleShowExtraKeys();
    ref
        .read(terminalSettingsProvider.notifier)
        .setShowExtraKeys(!showExtraKeys);
  }

  void _setCursorBlink(WidgetRef ref, bool value) {
    ref.read(terminalControllerProvider(args).notifier).setCursorBlink(value);
    ref.read(terminalSettingsProvider.notifier).setCursorBlink(value);
  }

  void _resetDefaults(WidgetRef ref, TerminalState state) {
    ref.read(terminalSettingsProvider.notifier).resetDefaults();
    final defaults = ref.read(terminalSettingsProvider);
    final controller = ref.read(terminalControllerProvider(args).notifier);
    controller.setFontSize(defaults.fontSize);
    controller.setThemeId(defaults.themeId);
    if (state.showExtraKeys != defaults.showExtraKeys) {
      controller.toggleShowExtraKeys();
    }
    if (state.cursorBlink != defaults.cursorBlink) {
      controller.setCursorBlink(defaults.cursorBlink);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(terminalControllerProvider(args));

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.tune_rounded),
          SizedBox(width: 10),
          Text('Terminal Settings'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Font Size Stepper
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Font Size'),
              subtitle: Text('${state.fontSize.toInt()} px'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: state.fontSize > 9
                        ? () => _setFontSize(ref, state.fontSize - 1)
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: state.fontSize < 24
                        ? () => _setFontSize(ref, state.fontSize + 1)
                        : null,
                  ),
                ],
              ),
            ),
            const Divider(),
            // Color scheme selector
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Color Scheme'),
              trailing: DropdownButton<String>(
                value: state.themeId,
                underline: const SizedBox.shrink(),
                items: kTerminalThemePresets
                    .map(
                      (preset) => DropdownMenuItem<String>(
                        value: preset.id,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: preset.theme.background,
                                border: Border.all(
                                  color: preset.theme.foreground,
                                  width: 1,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(preset.name),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) _setTheme(ref, value);
                },
              ),
            ),
            const Divider(),
            AppSwitchRow(
              title: 'Virtual Extra Keys Bar',
              subtitle: 'ESC, TAB, CTRL, ALT, arrows',
              value: state.showExtraKeys,
              onChanged: (_) => _toggleExtraKeys(ref, state.showExtraKeys),
            ),
            if (state.showExtraKeys) ...[
              const SizedBox(height: 8),
              SegmentedButton<TerminalKeysLayout>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: TerminalKeysLayout.singleRow,
                    label: Text('Single Row'),
                  ),
                  ButtonSegment(
                    value: TerminalKeysLayout.twoRow,
                    label: Text('2-Row Grid'),
                  ),
                ],
                selected: {
                  ref.watch(
                    layoutSettingsProvider.select((s) => s.terminalKeysLayout),
                  ),
                },
                onSelectionChanged: (sel) => ref
                    .read(layoutSettingsProvider.notifier)
                    .setTerminalKeysLayout(sel.first),
              ),
            ],
            const Divider(),
            AppSwitchRow(
              title: 'Blinking Cursor',
              value: state.cursorBlink,
              onChanged: (value) => _setCursorBlink(ref, value),
            ),
            const Divider(),
            AppSwitchRow(
              title: 'Show Path Strip',
              subtitle: 'Option A header (turn off for single-bar Option B)',
              value: ref.watch(
                terminalSettingsProvider.select((s) => s.showPathStrip),
              ),
              onChanged: (value) => ref
                  .read(terminalSettingsProvider.notifier)
                  .setShowPathStrip(value),
            ),
            AppNavRow(
              icon: Icons.folder_open_rounded,
              title: 'Directory & Presets',
              subtitle: 'Starting PWD override and quick-jump presets',
              onTap: () {
                Navigator.pop(context);
                TerminalCwdSheet.show(context);
              },
            ),
            const Divider(),
            AppNavRow(
              icon: Icons.view_quilt_outlined,
              title: 'Layout & Sizing',
              subtitle: 'Key height, handedness, global size',
              onTap: () {
                Navigator.pop(context);
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const LayoutSettingsPage(),
                  ),
                );
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _resetDefaults(ref, state),
          child: const Text('Reset Defaults'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
