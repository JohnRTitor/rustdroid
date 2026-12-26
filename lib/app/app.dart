import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:toastification/toastification.dart';

import '../core/platform/host_apis.g.dart';
import '../core/services/app_logger.dart';
import '../core/theme/app_theme.dart';
import '../core/widgets/material_ui_localizations.dart';
import '../features/projects/services/saf_picker.dart';
import '../features/settings/controllers/settings_providers.dart';
import '../l10n/app_localizations.dart';
import 'providers.dart';
import 'router.dart';
import 'routes.dart';
import 'widgets/system_edge_gesture_guard.dart';

final Logger _log = appLogger('app');

/// The root of the app: a Riverpod scope around the routed Material app.
class RustdroidApp extends ConsumerStatefulWidget {
  /// Creates the app.
  const RustdroidApp({super.key});

  @override
  ConsumerState<RustdroidApp> createState() => _RustdroidAppState();
}

class _RustdroidAppState extends ConsumerState<RustdroidApp> {
  @override
  void initState() {
    super.initState();
    // The import events implemented by `MainActivity` for shared files.
    ImportEventsApi.setUp(_ImportEventsHandler(_openSharedFiles));
    // Open the files the app was launched with (VIEW / SEND intents).
    WidgetsBinding.instance.addPostFrameCallback((_) => _openSharedFiles());
  }

  @override
  void dispose() {
    ImportEventsApi.setUp(null);
    super.dispose();
  }

  /// Copies the shared files into the app storage and opens them.
  Future<void> _openSharedFiles() async {
    List<String> paths;
    try {
      paths = await const SafPicker().takeSharedFiles();
    } catch (error) {
      _log.warning('Could not take the shared files: $error');
      return;
    }
    if (paths.isEmpty || !mounted) return;

    final String first = paths.first;
    final int separator = first.lastIndexOf('/');
    final String directory = separator > 0
        ? first.substring(0, separator)
        : first;
    final String name = directory.split('/').last;
    // This context is the parent of the MaterialApp, above the router: the
    // route is pushed through the router instance, not through the context.
    ref
        .read(routerProvider)
        .push(
          EditorRoute(
            projectPath: directory,
            projectName: name,
            initialFiles: paths,
          ).location,
        );
  }

  @override
  Widget build(BuildContext context) {
    final ThemePalette palette = ref.watch(themeProvider);
    final uiMetrics = ref.watch(layoutSettingsProvider).toMetrics();
    final GoRouter router = ref.watch(routerProvider);

    return ToastificationWrapper(
      config: const ToastificationConfig(
        alignment: Alignment.bottomCenter,
        maxToastLimit: 3,
        maxTitleLines: 4,
        applyMediaQueryViewInsets: true,
        animationDuration: Duration(milliseconds: 260),
      ),
      child: MaterialApp.router(
        routerConfig: router,
        onGenerateTitle: (BuildContext context) =>
            AppLocalizations.of(context).appTitle,
        localizationsDelegates: MaterialUiLocalizations.delegates,
        supportedLocales: AppLocalizations.supportedLocales,
        debugShowCheckedModeBanner: false,
        theme: AppThemes.buildTheme(palette, uiMetrics: uiMetrics),
        builder: (BuildContext context, Widget? child) =>
            SystemEdgeGestureGuard(child: child ?? const SizedBox.shrink()),
      ),
    );
  }
}

/// Handles the import events that arrive while the app is running.
class _ImportEventsHandler implements ImportEventsApi {
  const _ImportEventsHandler(this._onSharedFiles);

  /// Opens the shared files; the platform does not wait for the result.
  final Future<void> Function() _onSharedFiles;

  @override
  Future<void> sharedFilesAvailable() => _onSharedFiles();
}
