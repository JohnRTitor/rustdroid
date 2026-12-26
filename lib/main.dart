import 'package:code_forge/LSP/lsp.dart' show CustomIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'core/services/app_logger.dart';
import 'core/services/app_paths_service.dart';
import 'core/services/foreground_service_bridge.dart';
import 'core/services/rust_init.dart';
import 'core/services/settings_backend.dart';
import 'core/services/settings_store.dart';
import 'core/services/system_ui_service.dart';
import 'features/settings/controllers/settings_providers.dart';

final Logger _log = appLogger('main');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initAppLogging();

  // code_forge's completion-kind IconData use plain font family names (no
  // fontPackage), so they only resolve against fonts registered under those
  // names. The package bundles the font assets but cannot register them that
  // way on its own, so we load them here before the editor is shown.
  try {
    await CustomIcons.loadAllCustomFonts();
  } catch (e) {
    _log.warning('Could not load code_forge icon fonts: $e');
  }

  try {
    await initializeRust();
  } catch (error) {
    runApp(RustInitErrorApp(error: error));
    return;
  }

  // The directories of the platform are installed in the Rust core before
  // anything reads a path from it: Rust never hardcodes a package path.
  try {
    await AppPathsService.initialize();
  } catch (e) {
    _log.warning('Could not initialize the runtime paths: $e');
  }

  // The settings are read before the first frame, so the app starts with the
  // persisted theme and the persisted preferences.
  SettingsStore settingsStore;
  String? settingsLoadError;
  try {
    settingsStore = await SettingsStore.load();
  } catch (e) {
    _log.warning('Could not load the persisted settings: $e');
    settingsStore = SettingsStore(InMemorySettingsBackend());
    settingsLoadError =
        'The saved settings could not be read. The defaults are used.';
  }

  // A configured toolchain directory is installed before the first frame, so
  // the toolchain discovery, the builds, the LSP and the terminal all use it.
  await AppPathsService.applyToolchainDirectory(
    settingsStore.toolchainInstallDir,
  );

  // The projects directory follows the storage setting: the shared storage is
  // only used when it was granted, otherwise the private directory stays.
  await AppPathsService.applyProjectsRoot(
    settingsStore.useExternalProjectsRoot,
  );

  // The guard needs the navigation bar insets, which exist only while the
  // system navigation bar is hidden behind the app.
  await SystemUiService.enableImmersiveNavigation();

  // The Stop action of the foreground notification is handled from the very
  // start: it can arrive before any session began in this process.
  ForegroundServiceBridge.initialize();

  runApp(
    ProviderScope(
      overrides: [
        settingsStoreProvider.overrideWithValue(settingsStore),
        if (settingsLoadError != null)
          settingsLoadErrorProvider.overrideWithValue(settingsLoadError),
      ],
      child: const RustdroidApp(),
    ),
  );
}
