import 'dart:io';

import 'package:path_provider/path_provider.dart';

class PathService {
  static String? _cachedProjectsRoot;

  /// The projects root that was selected at runtime, `null` for the default.
  ///
  /// The shared storage is only used when the user enabled it and granted the
  /// all-files access; the default is the app-private documents directory.
  static String? _overrideRoot;

  /// Uses [root] as the projects directory, `null` restores the default.
  ///
  /// The cached default is dropped, so the next [getProjectsRoot] resolves the
  /// new directory.
  static Future<void> setProjectsRoot(String? root) async {
    _overrideRoot = root;
    _cachedProjectsRoot = null;
  }

  static Future<String> getProjectsRoot() async {
    if (_cachedProjectsRoot != null) {
      return _cachedProjectsRoot!;
    }

    final String? override = _overrideRoot;
    if (override != null) {
      final Directory directory = Directory(override);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
      _cachedProjectsRoot = directory.path;
      return directory.path;
    }

    String root;
    try {
      if (Platform.isAndroid) {
        // Prefer external storage or app files dir
        final appDir = await getApplicationDocumentsDirectory();
        final projectsDir = Directory('${appDir.path}/RustDroid/Projects');
        if (!await projectsDir.exists()) {
          await projectsDir.create(recursive: true);
        }
        root = projectsDir.path;
      } else {
        // Desktop / Linux dev environment
        final appDir = await getApplicationDocumentsDirectory();
        final projectsDir = Directory('${appDir.path}/rustdroid_projects');
        if (!await projectsDir.exists()) {
          await projectsDir.create(recursive: true);
        }
        root = projectsDir.path;
      }
    } catch (_) {
      // Fallback
      final currentDir = Directory.current;
      final fallbackDir = Directory('${currentDir.path}/workspace_projects');
      if (!fallbackDir.existsSync()) {
        fallbackDir.createSync(recursive: true);
      }
      root = fallbackDir.path;
    }

    _cachedProjectsRoot = root;
    return root;
  }
}
