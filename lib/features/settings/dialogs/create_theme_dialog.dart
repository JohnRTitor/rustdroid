import 'package:flex_color_picker/flex_color_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';

/// Compact modal dialog to create and save a custom [ThemePalette].
class CreateThemeDialog extends StatefulWidget {
  const CreateThemeDialog({super.key});

  static Future<ThemePalette?> show(BuildContext context) {
    return showDialog<ThemePalette>(
      context: context,
      builder: (_) => const CreateThemeDialog(),
    );
  }

  @override
  State<CreateThemeDialog> createState() => _CreateThemeDialogState();
}

class _CreateThemeDialogState extends State<CreateThemeDialog> {
  final _nameCtrl = TextEditingController(text: 'My Theme');
  bool _isDark = true;
  Color _primary = const Color(0xFF58A6FF);
  Color _background = const Color(0xFF0D1117);
  bool _showPrimaryPicker = false;
  bool _showBackgroundPicker = false;

  static const List<Color> _accentPresets = [
    Color(0xFF58A6FF),
    Color(0xFF3FB950),
    Color(0xFFFF7B72),
    Color(0xFFD29922),
    Color(0xFFBC8CFF),
    Color(0xFFFF79C6),
    Color(0xFF00B4D8),
    Color(0xFFFF9E00),
  ];

  static const List<Color> _darkBgPresets = [
    Color(0xFF0D1117),
    Color(0xFF1E1E1E),
    Color(0xFF282A36),
    Color(0xFF282C34),
    Color(0xFF1A1B26),
    Color(0xFF000000),
  ];

  static const List<Color> _lightBgPresets = [
    Color(0xFFFFFFFF),
    Color(0xFFF6F8FA),
    Color(0xFFF0F2F5),
    Color(0xFFFFFBEF),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  void _save() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final id = 'custom_${name.toLowerCase().replaceAll(RegExp(r'\s+'), '_')}';
    final surface = _isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.05), _background)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.04), _background);
    final card = _isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.08), _background)
        : Color.alphaBlend(Colors.black.withValues(alpha: 0.08), _background);
    final border = _isDark
        ? Colors.white.withValues(alpha: 0.15)
        : Colors.black.withValues(alpha: 0.15);

    Navigator.pop(
      context,
      ThemePalette(
        id: id,
        name: name,
        isDark: _isDark,
        background: _background,
        surface: surface,
        card: card,
        primary: _primary,
        accent: _primary,
        text: _isDark ? const Color(0xFFF0F6FC) : const Color(0xFF1F2328),
        textDark: _isDark ? const Color(0xFF8B949E) : const Color(0xFF656D76),
        border: border,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgPresets = _isDark ? _darkBgPresets : _lightBgPresets;
    final fg = _isDark ? const Color(0xFFF0F6FC) : const Color(0xFF1F2328);

    return AlertDialog(
      title: const Text('New Custom Theme'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Live miniature preview bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: _background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _isDark
                      ? Colors.white.withValues(alpha: 0.18)
                      : Colors.black.withValues(alpha: 0.15),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: _primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _nameCtrl.text.trim().isEmpty
                        ? 'Preview'
                        : _nameCtrl.text.trim(),
                    style: TextStyle(
                      color: fg,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'fn main()',
                    style: TextStyle(
                      color: _primary,
                      fontFamily: 'monospace',
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Theme name'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Dark')),
                ButtonSegment(value: false, label: Text('Light')),
              ],
              selected: {_isDark},
              onSelectionChanged: (s) {
                final dark = s.first;
                setState(() {
                  _isDark = dark;
                  _background = dark
                      ? const Color(0xFF0D1117)
                      : const Color(0xFFFFFFFF);
                });
              },
            ),
            const SizedBox(height: 14),
            const Text(
              'Accent Color',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _accentPresets
                  .map(
                    (col) => _ColorChip(
                      color: col,
                      selected: _primary == col,
                      onTap: () => setState(() => _primary = col),
                    ),
                  )
                  .toList(),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () =>
                    setState(() => _showPrimaryPicker = !_showPrimaryPicker),
                icon: const Icon(Icons.colorize_rounded, size: 15),
                label: Text(_showPrimaryPicker ? 'Hide picker' : 'Custom…'),
              ),
            ),
            if (_showPrimaryPicker)
              ColorPicker(
                color: _primary,
                onColorChanged: (c) => setState(() => _primary = c),
                enableOpacity: false,
                enableShadesSelection: true,
                showColorCode: true,
                wheelDiameter: 168,
                wheelWidth: 16,
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                pickersEnabled: const <ColorPickerType, bool>{
                  ColorPickerType.both: false,
                  ColorPickerType.primary: false,
                  ColorPickerType.accent: false,
                  ColorPickerType.bw: false,
                  ColorPickerType.custom: false,
                  ColorPickerType.customSecondary: false,
                  ColorPickerType.wheel: true,
                },
              ),
            const SizedBox(height: 8),
            const Text(
              'Background Color',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: bgPresets
                  .map(
                    (col) => _ColorChip(
                      color: col,
                      selected: _background == col,
                      onTap: () => setState(() => _background = col),
                    ),
                  )
                  .toList(),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _showBackgroundPicker = !_showBackgroundPicker,
                ),
                icon: const Icon(Icons.colorize_rounded, size: 15),
                label: Text(_showBackgroundPicker ? 'Hide picker' : 'Custom…'),
              ),
            ),
            if (_showBackgroundPicker)
              ColorPicker(
                color: _background,
                onColorChanged: (c) => setState(() => _background = c),
                enableOpacity: false,
                enableShadesSelection: true,
                showColorCode: true,
                wheelDiameter: 168,
                wheelWidth: 16,
                padding: const EdgeInsets.only(top: 6, bottom: 10),
                pickersEnabled: const <ColorPickerType, bool>{
                  ColorPickerType.both: false,
                  ColorPickerType.primary: false,
                  ColorPickerType.accent: false,
                  ColorPickerType.bw: false,
                  ColorPickerType.custom: false,
                  ColorPickerType.customSecondary: false,
                  ColorPickerType.wheel: true,
                },
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _ColorChip extends StatelessWidget {
  const _ColorChip({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? Theme.of(context).colorScheme.onSurface
        : Theme.of(context).colorScheme.outlineVariant;
    final checkColor = color.computeLuminance() > 0.55
        ? Colors.black
        : Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: borderColor, width: selected ? 2.2 : 1),
        ),
        child: selected ? Icon(Icons.check, size: 15, color: checkColor) : null,
      ),
    );
  }
}
