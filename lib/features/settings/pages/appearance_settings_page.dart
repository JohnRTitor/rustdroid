import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../controllers/settings_providers.dart';
import '../dialogs/create_theme_dialog.dart';
import 'layout_settings_page.dart';

/// Focused settings screen for theme, typography, preview, and Home banner.
class AppearanceSettingsPage extends ConsumerStatefulWidget {
  const AppearanceSettingsPage({super.key});

  @override
  ConsumerState<AppearanceSettingsPage> createState() =>
      _AppearanceSettingsPageState();
}

class _AppearanceSettingsPageState
    extends ConsumerState<AppearanceSettingsPage> {
  double? _draggingFontSize;

  Future<void> _pickTheme(String currentThemeId) async {
    final chosen = await AppThemeSwatchSheet.show(
      context,
      selectedThemeId: currentThemeId,
      onCreateCustom: _createCustomTheme,
    );
    if (chosen == null || !mounted) return;
    ref.read(appearanceSettingsProvider.notifier).setTheme(chosen);
  }

  Future<void> _createCustomTheme() async {
    final created = await CreateThemeDialog.show(context);
    if (created == null || !mounted) return;
    ref.read(appearanceSettingsProvider.notifier).addCustomTheme(created);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appearanceSettingsProvider);
    final customThemes = ref.watch(customThemesProvider);
    final basePalette = AppThemes.getTheme(
      settings.themeId,
      customThemes: customThemes,
    );
    final accentOverride = ref.watch(accentColorOverrideProvider);
    final palette =
        (accentOverride == null ||
            basePalette.id == AppThemes.retroPhosphor.id)
        ? basePalette
        : AppThemes.withAccent(basePalette, Color(accentOverride));
    final fontSize = _draggingFontSize ?? settings.editorFontSize;
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final previewFamily = monoFamilyFor(settings.fontFamily);

    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Live Rust snippet preview
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LIVE PREVIEW',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.9,
                    color: palette.textDark,
                  ),
                ),
                const SizedBox(height: 8),
                RichText(
                  text: TextSpan(
                    style: TextStyle(
                      fontFamily: previewFamily,
                      fontSize: fontSize,
                      height: 1.45,
                      color: palette.text,
                    ),
                    children: [
                      TextSpan(
                        text: 'fn ',
                        style: TextStyle(color: semantics.purple),
                      ),
                      TextSpan(
                        text: 'main',
                        style: TextStyle(color: palette.primary),
                      ),
                      const TextSpan(text: '() {\n    '),
                      TextSpan(
                        text: 'println!',
                        style: TextStyle(color: palette.primary),
                      ),
                      const TextSpan(text: '('),
                      TextSpan(
                        text: '"Hello, RustDroid!"',
                        style: TextStyle(color: palette.success),
                      ),
                      const TextSpan(text: ');\n}'),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const AppSectionHeader('Theme & Typography'),
          AppGroupedCard(
            dividerIndent: 14,
            children: [
              AppNavRow(
                title: 'Color Theme',
                value: palette.name,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: palette.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: palette.border),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                onTap: () => _pickTheme(settings.themeId),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Accent Color',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (accentOverride != null)
                          TextButton(
                            onPressed: () => ref
                                .read(accentColorOverrideProvider.notifier)
                                .select(null),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            child: const Text(
                              'Theme default',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        for (final swatch in const <Color>[
                          Color(0xFF56C2D6),
                          Color(0xFFFF6B4A),
                          Color(0xFF7BC9A6),
                          Color(0xFFC099FF),
                          Color(0xFF58A6FF),
                          Color(0xFFD99B52),
                          Color(0xFFF0A6CA),
                        ])
                          _AccentSwatch(
                            color: swatch,
                            selected: accentOverride == swatch.toARGB32(),
                            onTap: () {
                              final argb = swatch.toARGB32();
                              ref
                                  .read(accentColorOverrideProvider.notifier)
                                  .select(accentOverride == argb ? null : argb);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Font Family',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: 'monospace',
                          label: Text('System', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment(
                          value: 'jetBrainsMono',
                          label: Text(
                            'JetBrains',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                      selected: {settings.fontFamily},
                      onSelectionChanged: (selection) {
                        ref
                            .read(appearanceSettingsProvider.notifier)
                            .setFontFamily(selection.first);
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Editor Font Size',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AppStatusBadge(
                          '${fontSize.toInt()} pt',
                          tone: AppBadgeTone.info,
                        ),
                      ],
                    ),
                    Slider(
                      value: fontSize,
                      min: SettingsStore.minEditorFontSize,
                      max: SettingsStore.maxEditorFontSize,
                      divisions: 14,
                      onChanged: (v) => setState(() => _draggingFontSize = v),
                      onChangeEnd: (v) {
                        setState(() => _draggingFontSize = null);
                        ref
                            .read(appearanceSettingsProvider.notifier)
                            .setEditorFontSize(v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),

          const AppSectionHeader('Home Screen'),
          AppGroupedCard(
            dividerIndent: 14,
            children: [
              AppSwitchRow(
                title: 'Show welcome banner',
                subtitle: 'Compact status card at the top of Home',
                // Single source of truth: the same provider Home reads and
                // writes, so hiding the banner there is reflected here.
                value: ref.watch(showWelcomeBannerProvider),
                onChanged: (v) =>
                    ref.read(showWelcomeBannerProvider.notifier).setVisible(v),
              ),
              AppNavRow(
                icon: Icons.view_quilt_outlined,
                title: 'Layout & Sizing',
                subtitle: 'Bar layouts, button sizes, and thumb reach',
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

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final border = selected
        ? Theme.of(context).colorScheme.onSurface
        : Colors.transparent;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
        ),
        padding: const EdgeInsets.all(2),
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
