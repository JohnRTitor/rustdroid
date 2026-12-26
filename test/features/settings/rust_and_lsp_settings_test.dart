import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/app/providers.dart';
import 'package:rustdroid/core/services/settings_backend.dart';
import 'package:rustdroid/core/services/settings_store.dart';
import 'package:rustdroid/features/settings/controllers/settings_providers.dart';
import 'package:rustdroid/features/settings/pages/lsp_settings_page.dart';
import 'package:rustdroid/features/toolchain/controllers/toolchain_controller.dart';
import 'package:rustdroid/src/rust/api/toolchain.dart';

class _MissingAnalyzerToolchainController extends ToolchainController {
  @override
  ToolchainState build() => ToolchainState(
    toolchainInfo: ToolchainInfo(
      installPath: '/toolchain',
      diskUsageMb: BigInt.zero,
      rustc: const ToolInfo(available: true, version: 'rustc 1.85.0'),
      cargo: const ToolInfo(available: true, version: 'cargo 1.85.0'),
      rustAnalyzer: const ToolInfo(available: false),
    ),
  );
}

void main() {
  test('RustCargoSettingsNotifier persists global RUSTFLAGS and options', () {
    final store = SettingsStore(InMemorySettingsBackend());
    final container = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final n = container.read(rustCargoSettingsProvider.notifier);
    n.setRustflags('-D warnings');
    n.setCargoJobs(4);
    n.setOffline(true);

    final state = container.read(rustCargoSettingsProvider);
    expect(state.rustflags, '-D warnings');
    expect(state.cargoJobs, 4);
    expect(state.offline, isTrue);
    expect(state.summary, contains('RUSTFLAGS'));
    expect(store.rustflags, '-D warnings');
    expect(store.cargoJobs, 4);
    expect(store.cargoOffline, isTrue);
  });

  test('RustAnalyzerSettingsNotifier applies memory presets', () {
    final store = SettingsStore(InMemorySettingsBackend());
    final container = ProviderContainer(
      overrides: [settingsStoreProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);

    final n = container.read(rustAnalyzerSettingsProvider.notifier);
    n.applyMemoryPreset('low');
    var s = container.read(rustAnalyzerSettingsProvider);
    expect(s.memoryPreset, 'low');
    expect(s.lruCapacity, 32);
    expect(s.numThreads, 1);
    expect(s.procMacroEnable, isFalse);
    expect(s.cachePriming, isFalse);

    n.applyMemoryPreset('full');
    s = container.read(rustAnalyzerSettingsProvider);
    expect(s.memoryPreset, 'full');
    expect(s.lruCapacity, 128);
    expect(s.numThreads, 0);
    expect(s.procMacroEnable, isTrue);
    expect(s.cachePriming, isTrue);
  });

  testWidgets('LspSettingsPage shows Install banner when analyzer missing', (
    tester,
  ) async {
    final store = SettingsStore(InMemorySettingsBackend());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsStoreProvider.overrideWithValue(store),
          toolchainControllerProvider.overrideWith(
            _MissingAnalyzerToolchainController.new,
          ),
        ],
        child: const MaterialApp(home: LspSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.textContaining('rust-analyzer is not installed'),
      findsOneWidget,
    );
    expect(find.text('Install'), findsOneWidget);
  });
}
