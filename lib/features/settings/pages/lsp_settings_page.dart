import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/lsp.dart' as lsp_api;
import '../../toolchain/controllers/toolchain_controller.dart';
import '../controllers/settings_providers.dart';

/// Settings page for `rust-analyzer` memory limits, diagnostics, flycheck,
/// Cargo loading, completions, inlay hints, and formatting.
class LspSettingsPage extends ConsumerStatefulWidget {
  const LspSettingsPage({super.key});

  @override
  ConsumerState<LspSettingsPage> createState() => _LspSettingsPageState();
}

class _LspSettingsPageState extends ConsumerState<LspSettingsPage> {
  late final TextEditingController _disabledDiagCtrl;
  late final TextEditingController _checkExtraArgsCtrl;
  late final TextEditingController _featuresCtrl;
  late final TextEditingController _targetCtrl;
  late final TextEditingController _rustfmtArgsCtrl;

  @override
  void initState() {
    super.initState();
    final s = ref.read(rustAnalyzerSettingsProvider);
    _disabledDiagCtrl = TextEditingController(text: s.diagnosticsDisabled);
    _checkExtraArgsCtrl = TextEditingController(text: s.checkExtraArgs);
    _featuresCtrl = TextEditingController(text: s.cargoFeatures);
    _targetCtrl = TextEditingController(text: s.cargoTargetOverride);
    _rustfmtArgsCtrl = TextEditingController(text: s.rustfmtExtraArgs);
  }

  @override
  void dispose() {
    _disabledDiagCtrl.dispose();
    _checkExtraArgsCtrl.dispose();
    _featuresCtrl.dispose();
    _targetCtrl.dispose();
    _rustfmtArgsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(rustAnalyzerSettingsProvider);
    final n = ref.read(rustAnalyzerSettingsProvider.notifier);
    final analyzerAvailable = ref.watch(
      toolchainControllerProvider.select((t) => t.rustAnalyzerAvailable),
    );
    final isMissing = analyzerAvailable == false;
    final enabled = !isMissing;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Language Server (rust-analyzer)')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (isMissing) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    color: colorScheme.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'rust-analyzer is not installed. Install it to configure and run live code intelligence.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => const ToolchainRoute().push(context),
                    child: const Text('Install'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (s.restartRequired && enabled) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.restart_alt_rounded,
                    color: colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Restart rust-analyzer to apply thread, target, or log changes.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () async {
                      n.clearRestartRequired();
                      await lsp_api.lspReloadConfig().catchError((Object _) {});
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Restart the language server from the editor LSP menu to apply.',
                          ),
                        ),
                      );
                    },
                    child: const Text('Acknowledge'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          IgnorePointer(
            ignoring: !enabled,
            child: Opacity(
              opacity: enabled ? 1.0 : 0.5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const AppSectionHeader(
                    'Memory & Performance',
                    padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
                  ),
                  AppGroupedCard(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Memory Preset',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'rust-analyzer controls RAM via its Salsa LRU cache, cache priming, threads, and proc-macro loading.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final p in const [
                                  ('low', 'Low RAM'),
                                  ('balanced', 'Balanced'),
                                  ('full', 'Full'),
                                ])
                                  ChoiceChip(
                                    label: Text(p.$2),
                                    selected: s.memoryPreset == p.$1,
                                    onSelected: (_) =>
                                        n.applyMemoryPreset(p.$1),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        title: const Text('LRU Cache Capacity'),
                        subtitle: Text(
                          s.lruCapacity == 0
                              ? 'rust-analyzer default'
                              : '${s.lruCapacity} queries (lower uses less RAM)',
                        ),
                        trailing: DropdownButton<int>(
                          value:
                              [
                                0,
                                16,
                                32,
                                64,
                                128,
                                256,
                                512,
                              ].contains(s.lruCapacity)
                              ? s.lruCapacity
                              : 64,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('Default')),
                            DropdownMenuItem(value: 16, child: Text('16')),
                            DropdownMenuItem(value: 32, child: Text('32')),
                            DropdownMenuItem(value: 64, child: Text('64')),
                            DropdownMenuItem(value: 128, child: Text('128')),
                            DropdownMenuItem(value: 256, child: Text('256')),
                            DropdownMenuItem(value: 512, child: Text('512')),
                          ],
                          onChanged: (v) {
                            if (v != null) n.setLruCapacity(v);
                          },
                        ),
                      ),
                      ListTile(
                        title: const Text('Worker Threads'),
                        subtitle: Text(
                          s.numThreads == 0
                              ? 'Auto'
                              : '${s.numThreads} thread(s)',
                        ),
                        trailing: DropdownButton<int>(
                          value: [0, 1, 2, 4, 8].contains(s.numThreads)
                              ? s.numThreads
                              : 2,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('Auto')),
                            DropdownMenuItem(value: 1, child: Text('1')),
                            DropdownMenuItem(value: 2, child: Text('2')),
                            DropdownMenuItem(value: 4, child: Text('4')),
                            DropdownMenuItem(value: 8, child: Text('8')),
                          ],
                          onChanged: (v) {
                            if (v != null) n.setNumThreads(v);
                          },
                        ),
                      ),
                      AppSwitchRow(
                        title: 'Cache Priming',
                        subtitle: 'Pre-index crates on startup (uses extra RAM & battery)',
                        value: s.cachePriming,
                        onChanged: n.setCachePriming,
                      ),
                      ListTile(
                        title: const Text('Log Level (RA_LOG)'),
                        trailing: DropdownButton<String>(
                          value: s.logLevel,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(
                              value: 'error',
                              child: Text('Error'),
                            ),
                            DropdownMenuItem(
                              value: 'warn',
                              child: Text('Warn'),
                            ),
                            DropdownMenuItem(
                              value: 'info',
                              child: Text('Info'),
                            ),
                            DropdownMenuItem(
                              value: 'debug',
                              child: Text('Debug'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) n.setLogLevel(v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const AppSectionHeader('Diagnostics & Check'),
                  AppGroupedCard(
                    children: [
                      AppSwitchRow(
                        title: 'Enable Diagnostics',
                        subtitle: 'Report syntax and semantic errors',
                        value: s.diagnosticsEnable,
                        onChanged: n.setDiagnosticsEnable,
                      ),
                      AppSwitchRow(
                        title: 'Live Unsaved Diagnostics',
                        subtitle: 'Pull textDocument/diagnostic while typing before save/run',
                        value: s.liveDiagnosticsPull,
                        onChanged: n.setLiveDiagnosticsPull,
                      ),
                      AppSwitchRow(
                        title: 'Experimental Diagnostics',
                        subtitle: 'Catch extra type/name errors live without waiting for cargo check',
                        value: s.diagnosticsExperimental,
                        onChanged: n.setDiagnosticsExperimental,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                        child: TextField(
                          controller: _disabledDiagCtrl,
                          style: monoStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Disabled Diagnostic Codes',
                            hintText: 'inactive-code, unresolved-proc-macro',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: n.setDiagnosticsDisabled,
                        ),
                      ),
                      AppSwitchRow(
                        title: 'Check on Save (Flycheck)',
                        subtitle: 'Run cargo check/clippy when saving a file',
                        value: s.checkOnSave,
                        onChanged: n.setCheckOnSave,
                      ),
                      ListTile(
                        title: const Text('Flycheck Command'),
                        trailing: DropdownButton<String>(
                          value: s.checkCommand == 'clippy'
                              ? 'clippy'
                              : 'check',
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(
                              value: 'check',
                              child: Text('check'),
                            ),
                            DropdownMenuItem(
                              value: 'clippy',
                              child: Text('clippy'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) n.setCheckCommand(v);
                          },
                        ),
                      ),
                      AppSwitchRow(
                        title: 'Check All Targets',
                        subtitle: 'Include tests, benches, and examples',
                        value: s.checkAllTargets,
                        onChanged: n.setCheckAllTargets,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                        child: TextField(
                          controller: _checkExtraArgsCtrl,
                          style: monoStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Extra Flycheck Arguments',
                            hintText: '--all-features',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: n.setCheckExtraArgs,
                        ),
                      ),
                    ],
                  ),
                  const AppSectionHeader('Cargo & Macros'),
                  AppGroupedCard(
                    children: [
                      AppSwitchRow(
                        title: 'Run Build Scripts (build.rs)',
                        subtitle: 'Evaluate generated code and cfg flags',
                        value: s.buildScriptsEnable,
                        onChanged: n.setBuildScriptsEnable,
                      ),
                      AppSwitchRow(
                        title: 'Proc Macro Expansion',
                        subtitle: 'Expand derive and attribute macros (disable to save RAM)',
                        value: s.procMacroEnable,
                        onChanged: n.setProcMacroEnable,
                      ),
                      AppSwitchRow(
                        title: 'All Features',
                        subtitle: 'Load workspace with --all-features',
                        value: s.cargoAllFeatures,
                        onChanged: n.setCargoAllFeatures,
                      ),
                      AppSwitchRow(
                        title: 'No Default Features',
                        subtitle: 'Load workspace with --no-default-features',
                        value: s.cargoNoDefaultFeatures,
                        onChanged: n.setCargoNoDefaultFeatures,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
                        child: TextField(
                          controller: _featuresCtrl,
                          style: monoStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Enabled Features (comma-separated)',
                            hintText: 'serde, tokio',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: n.setCargoFeatures,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                        child: TextField(
                          controller: _targetCtrl,
                          style: monoStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Target Triple Override',
                            hintText: 'aarch64-linux-android',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: n.setCargoTargetOverride,
                        ),
                      ),
                    ],
                  ),
                  const AppSectionHeader('Completions, Hints & Formatting'),
                  AppGroupedCard(
                    children: [
                      AppSwitchRow(
                        title: 'Auto-import Completions',
                        subtitle: 'Suggest items outside current scope',
                        value: s.completionAutoimport,
                        onChanged: n.setCompletionAutoimport,
                      ),
                      AppSwitchRow(
                        title: 'Postfix Completions',
                        subtitle: 'Enable .if, .match, .dbg, .some snippets',
                        value: s.completionPostfix,
                        onChanged: n.setCompletionPostfix,
                      ),
                      ListTile(
                        title: const Text('Callable Snippets'),
                        trailing: DropdownButton<String>(
                          value: s.completionCallableSnippets,
                          underline: const SizedBox.shrink(),
                          items: const [
                            DropdownMenuItem(
                              value: 'none',
                              child: Text('None'),
                            ),
                            DropdownMenuItem(
                              value: 'add_parentheses',
                              child: Text('Add ()'),
                            ),
                            DropdownMenuItem(
                              value: 'fill_arguments',
                              child: Text('Fill args'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) n.setCompletionCallableSnippets(v);
                          },
                        ),
                      ),
                      AppSwitchRow(
                        title: 'Inlay Hints',
                        subtitle: 'Inline inferred types & parameter names (off by default for narrow screens)',
                        value: s.inlayHintsEnable,
                        onChanged: n.setInlayHintsEnable,
                      ),
                      if (s.inlayHintsEnable) ...[
                        AppSwitchRow(
                          title: 'Type Hints',
                          value: s.inlayTypeHints,
                          onChanged: n.setInlayTypeHints,
                        ),
                        AppSwitchRow(
                          title: 'Parameter Hints',
                          value: s.inlayParameterHints,
                          onChanged: n.setInlayParameterHints,
                        ),
                        AppSwitchRow(
                          title: 'Chaining Hints',
                          value: s.inlayChainingHints,
                          onChanged: n.setInlayChainingHints,
                        ),
                        AppSwitchRow(
                          title: 'Binding Mode Hints',
                          value: s.inlayBindingModeHints,
                          onChanged: n.setInlayBindingModeHints,
                        ),
                      ],
                      AppSwitchRow(
                        title: 'Semantic Tokens',
                        subtitle: 'Enhanced semantic syntax highlighting',
                        value: s.semanticTokensEnable,
                        onChanged: n.setSemanticTokensEnable,
                      ),
                      AppSwitchRow(
                        title: 'Code Lenses',
                        subtitle: 'Request code lens metadata from server',
                        value: s.lensEnable,
                        onChanged: n.setLensEnable,
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
                        child: TextField(
                          controller: _rustfmtArgsCtrl,
                          style: monoStyle(fontSize: 12),
                          decoration: const InputDecoration(
                            labelText: 'Extra rustfmt Arguments',
                            hintText: '--edition=2024',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: n.setRustfmtExtraArgs,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
