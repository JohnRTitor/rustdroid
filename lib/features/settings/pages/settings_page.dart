import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../app/routes.dart';
import '../../../core/services/seasonal_effects.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/runtime.dart' as runtime_api;
import '../../toolchain/controllers/toolchain_controller.dart';
import '../controllers/settings_providers.dart';
import 'appearance_settings_page.dart';
import 'editor_settings_page.dart';
import 'git_settings_page.dart';
import 'layout_settings_page.dart';
import 'lsp_settings_page.dart';
import 'rust_cargo_settings_page.dart';
import 'storage_advanced_settings_page.dart';
import 'terminal_settings_page.dart';

/// Clean one-screen Settings hub routing to focused preference sub-pages.
///
/// Holds no preference mirrors or controllers: each category reads directly
/// from its domain provider and each sub-page owns its own inputs.
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(toolchainControllerProvider.notifier).loadToolchainInfo();
      }
    });
  }

  int _versionTapCount = 0;

  void _onVersionEasterEggTap() {
    _versionTapCount++;
    if (_versionTapCount < 7) return;
    _versionTapCount = 0;
    final next = ref.read(seasonalOverrideProvider.notifier).cycle();
    final label = switch (next) {
      null => 'Seasonal effects: Auto (calendar)',
      SeasonalOverride.winter => '❄ Seasonal preview: Winter snow',
      SeasonalOverride.autumn => '❦ Seasonal preview: Autumn leaves',
      SeasonalOverride.spring => '❀ Seasonal preview: Spring blossoms',
      SeasonalOverride.summer => '✦ Seasonal preview: Summer sparkles',
      SeasonalOverride.off => 'Seasonal effects: Off',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(label)));
  }

  Future<void> _push(Widget page) async {
    // Settings sub-pages are focused screens: push them above the tab shell
    // so the bottom navigation bar is hidden while editing preferences.
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  String _appVersionLabel() {
    try {
      return 'RustDroid v${runtime_api.appVersion()}';
    } on StateError {
      // The Rust bridge is unavailable in widget tests that only exercise UI.
      return 'RustDroid';
    }
  }

  /// One-line summary of the toolchain for the hub row.
  ///
  /// It never claims the toolchain is ready while a tool is missing: the
  /// missing tools are named instead.
  String _toolchainSummary(ToolchainAvailability state, String? rustcVersion) {
    if (!state.isProbed) {
      return state.isLoading ? 'Checking…' : 'Unknown';
    }
    if (state.rustc == true && state.cargo == true && state.analyzer == true) {
      return rustcVersion ?? 'Ready';
    }
    final missing = <String>[
      if (state.rustc != true) 'rustc',
      if (state.cargo != true) 'cargo',
      if (state.analyzer != true) 'analyzer',
    ];
    return missing.isEmpty ? 'Ready' : '${missing.join(', ')} missing';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;

    final loadError = ref.watch(settingsLoadErrorProvider);
    final appearance = ref.watch(appearanceSettingsProvider);
    final layoutSummary = ref.watch(
      layoutSettingsProvider.select((s) => s.summary),
    );
    final themeName = AppThemes.getTheme(
      appearance.themeId,
      customThemes: ref.watch(customThemesProvider),
    ).name;
    final editorCount = ref.watch(
      editorSettingsProvider.select((s) => s.enabledCount),
    );
    final terminal = ref.watch(terminalSettingsProvider);
    final authorName = ref.watch(
      gitIdentityProvider.select((s) => s.authorName.trim()),
    );
    final useExternal = ref.watch(
      storageAccessProvider.select((s) => s.useExternalProjectsRoot),
    );
    final toolchainView = ref.watch(
      toolchainControllerProvider.select(
        (s) => (
          availability: s.availability,
          rustcVersion: s.toolchainInfo?.rustc.version,
        ),
      ),
    );
    final toolchainSummary = _toolchainSummary(
      toolchainView.availability,
      toolchainView.rustcVersion,
    );
    final rustCargoSummary = ref.watch(
      rustCargoSettingsProvider.select((s) => s.summary),
    );
    final raSummary = ref.watch(
      rustAnalyzerSettingsProvider.select((s) => s.summary),
    );
    final lspSummary = toolchainView.availability.analyzer == false
        ? 'Not installed'
        : raSummary;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (loadError != null) ...[
            _buildErrorBanner(loadError),
            const SizedBox(height: 12),
          ],
          AppGroupedCard(
            dividerIndent: 56,
            children: [
              AppNavRow(
                icon: Icons.palette_outlined,
                title: 'Appearance',
                value: '$themeName · ${appearance.editorFontSize.toInt()} pt',
                onTap: () => _push(const AppearanceSettingsPage()),
              ),
              AppNavRow(
                icon: Icons.view_quilt_outlined,
                title: 'Layout & Sizing',
                value: layoutSummary,
                onTap: () => _push(const LayoutSettingsPage()),
              ),
              AppNavRow(
                icon: Icons.code_rounded,
                title: 'Editor',
                value: '$editorCount of ${EditorSettingsState.totalCount} on',
                onTap: () => _push(const EditorSettingsPage()),
              ),
              AppNavRow(
                icon: Icons.terminal_rounded,
                title: 'Terminal',
                value:
                    '${terminal.fontSize.toInt()} pt · ${terminal.showExtraKeys ? 'Keys on' : 'Keys off'}',
                onTap: () => _push(const TerminalSettingsPage()),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppGroupedCard(
            dividerIndent: 56,
            children: [
              AppNavRow(
                icon: Icons.build_circle_outlined,
                iconColor: semantics.warning,
                title: 'Rust Toolchain',
                value: toolchainSummary,
                onTap: () => const ToolchainRoute().push(context),
              ),
              AppNavRow(
                icon: Icons.settings_suggest_rounded,
                iconColor: semantics.warning,
                title: 'Rust & Cargo',
                value: rustCargoSummary,
                onTap: () => _push(const RustCargoSettingsPage()),
              ),
              AppNavRow(
                icon: Icons.psychology_outlined,
                iconColor: semantics.info,
                title: 'Language Server',
                value: lspSummary,
                onTap: () => _push(const LspSettingsPage()),
              ),
              AppNavRow(
                icon: Icons.hub_outlined,
                iconColor: semantics.purple,
                title: 'Git & GitHub',
                value: authorName.isEmpty ? null : authorName,
                onTap: () => _push(const GitSettingsPage()),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AppGroupedCard(
            dividerIndent: 56,
            children: [
              AppNavRow(
                icon: Icons.tune_rounded,
                title: 'Storage & Advanced',
                value: useExternal ? 'Shared' : 'Private',
                onTap: () => _push(const StorageAdvancedSettingsPage()),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Center(
            child: GestureDetector(
              onTap: _onVersionEasterEggTap,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      _appVersionLabel(),
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const AppStatusBadge('STABLE', tone: AppBadgeTone.info),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              '  _~^~^~_\n\\) / o o \\ (/\n  \'_  -  _\'\n  / \'---\' \\',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'JetBrainsMono',
                fontSize: 9.5,
                height: 1.15,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(String message) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colorScheme.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: colorScheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colorScheme.error, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
