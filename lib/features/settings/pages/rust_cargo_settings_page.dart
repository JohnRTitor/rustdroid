import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../controllers/settings_providers.dart';

/// Global Rust compiler flags and Cargo behavior settings applied across every
/// project.
class RustCargoSettingsPage extends ConsumerStatefulWidget {
  const RustCargoSettingsPage({super.key});

  @override
  ConsumerState<RustCargoSettingsPage> createState() =>
      _RustCargoSettingsPageState();
}

class _RustCargoSettingsPageState extends ConsumerState<RustCargoSettingsPage> {
  late final TextEditingController _rustflagsCtrl;
  late final TextEditingController _wrapperCtrl;
  late final TextEditingController _extraArgsCtrl;
  late final TextEditingController _extraEnvCtrl;

  static const List<String> _flagPresets = <String>[
    '-D warnings',
    '-C target-cpu=native',
    '-C opt-level=3',
    '-C debuginfo=0',
  ];

  @override
  void initState() {
    super.initState();
    final state = ref.read(rustCargoSettingsProvider);
    _rustflagsCtrl = TextEditingController(text: state.rustflags);
    _wrapperCtrl = TextEditingController(text: state.rustcWrapper);
    _extraArgsCtrl = TextEditingController(text: state.extraCargoArgs);
    _extraEnvCtrl = TextEditingController(text: state.extraEnv);
  }

  @override
  void dispose() {
    _rustflagsCtrl.dispose();
    _wrapperCtrl.dispose();
    _extraArgsCtrl.dispose();
    _extraEnvCtrl.dispose();
    super.dispose();
  }

  void _appendFlag(String flag) {
    final current = _rustflagsCtrl.text.trim();
    if (current.contains(flag)) return;
    final next = current.isEmpty ? flag : '$current $flag';
    _rustflagsCtrl.text = next;
    ref.read(rustCargoSettingsProvider.notifier).setRustflags(next);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(rustCargoSettingsProvider);
    final notifier = ref.read(rustCargoSettingsProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Rust & Cargo'),
        actions: [
          TextButton(
            onPressed: () {
              notifier.resetDefaults();
              _rustflagsCtrl.text = '';
              _wrapperCtrl.text = '';
              _extraArgsCtrl.text = '';
              _extraEnvCtrl.text = '';
            },
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const AppSectionHeader(
            'Compiler Flags (RUSTFLAGS)',
            padding: EdgeInsets.fromLTRB(4, 2, 4, 6),
          ),
          AppGroupedCard(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _rustflagsCtrl,
                      maxLines: 3,
                      minLines: 1,
                      style: monoStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        labelText: 'Global RUSTFLAGS',
                        hintText: '-D warnings -C target-cpu=native',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: notifier.setRustflags,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Applied via CARGO_ENCODED_RUSTFLAGS to every project. '
                      'On Android, -C link-arg=-fuse-ld=lld is preserved automatically.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in _flagPresets)
                          ActionChip(
                            label: Text(
                              preset,
                              style: monoStyle(fontSize: 11),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _appendFlag(preset),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const AppSectionHeader('Build & Cargo'),
          AppGroupedCard(
            children: [
              ListTile(
                title: const Text('Parallel Jobs (-j)'),
                subtitle: Text(
                  settings.cargoJobs == 0
                      ? 'Auto (all CPU cores)'
                      : '${settings.cargoJobs} job(s)',
                ),
                trailing: DropdownButton<int>(
                  value: settings.cargoJobs,
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(value: 0, child: Text('Auto')),
                    for (final n in const <int>[1, 2, 4, 6, 8, 12, 16])
                      DropdownMenuItem(value: n, child: Text('$n')),
                  ],
                  onChanged: (v) {
                    if (v != null) notifier.setCargoJobs(v);
                  },
                ),
              ),
              ListTile(
                title: const Text('Default Check Command'),
                subtitle: const Text('Used when running the Check action'),
                trailing: DropdownButton<String>(
                  value: settings.checkCommand == 'clippy' ? 'clippy' : 'check',
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'check', child: Text('cargo check')),
                    DropdownMenuItem(
                      value: 'clippy',
                      child: Text('cargo clippy'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) notifier.setCheckCommand(v);
                  },
                ),
              ),
              AppSwitchRow(
                title: 'Incremental Compilation',
                subtitle: 'Faster rebuilds at the cost of extra cache space',
                value: settings.incremental,
                onChanged: notifier.setIncremental,
              ),
              AppSwitchRow(
                title: 'Offline Mode',
                subtitle: 'Pass --offline and set CARGO_NET_OFFLINE=true',
                value: settings.offline,
                onChanged: notifier.setOffline,
              ),
              AppSwitchRow(
                title: 'Locked Dependencies',
                subtitle: 'Require Cargo.lock to remain up to date (--locked)',
                value: settings.locked,
                onChanged: notifier.setLocked,
              ),
              ListTile(
                title: const Text('Terminal Color'),
                trailing: DropdownButton<String>(
                  value: settings.termColor,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 'auto', child: Text('Auto')),
                    DropdownMenuItem(value: 'always', child: Text('Always')),
                    DropdownMenuItem(value: 'never', child: Text('Never')),
                  ],
                  onChanged: (v) {
                    if (v != null) notifier.setTermColor(v);
                  },
                ),
              ),
              AppSwitchRow(
                title: 'Verbose Output',
                subtitle: 'Set CARGO_TERM_VERBOSE=true',
                value: settings.termVerbose,
                onChanged: notifier.setTermVerbose,
              ),
              ListTile(
                title: const Text('HTTP Timeout'),
                subtitle: Text('${settings.httpTimeoutSecs} seconds'),
                trailing: DropdownButton<int>(
                  value: settings.httpTimeoutSecs,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final s in const <int>[15, 30, 60, 120, 300])
                      DropdownMenuItem(value: s, child: Text('${s}s')),
                  ],
                  onChanged: (v) {
                    if (v != null) notifier.setHttpTimeoutSecs(v);
                  },
                ),
              ),
            ],
          ),
          const AppSectionHeader('Environment & Advanced'),
          AppGroupedCard(
            children: [
              ListTile(
                title: const Text('RUST_BACKTRACE'),
                subtitle: const Text('Default backtrace verbosity for runs'),
                trailing: DropdownButton<String>(
                  value: settings.rustBacktrace,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: '0', child: Text('Off (0)')),
                    DropdownMenuItem(value: '1', child: Text('Short (1)')),
                    DropdownMenuItem(value: 'full', child: Text('Full')),
                  ],
                  onChanged: (v) {
                    if (v != null) notifier.setRustBacktrace(v);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: TextField(
                  controller: _wrapperCtrl,
                  style: monoStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'RUSTC_WRAPPER',
                    hintText: 'Optional (e.g. sccache)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: notifier.setRustcWrapper,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: TextField(
                  controller: _extraArgsCtrl,
                  style: monoStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Extra Cargo Arguments',
                    hintText: '--all-features --no-fail-fast',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: notifier.setExtraCargoArgs,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                child: TextField(
                  controller: _extraEnvCtrl,
                  maxLines: 4,
                  minLines: 2,
                  style: monoStyle(fontSize: 12.5),
                  decoration: const InputDecoration(
                    labelText: 'Extra Environment (KEY=VALUE per line)',
                    hintText: 'RUST_LOG=debug\nCARGO_PROFILE_DEV_DEBUG=1',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: notifier.setExtraEnv,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
