import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../src/rust/api/runtime.dart';
import '../platform/host_apis.g.dart';
import 'app_logger.dart';
import 'path_service.dart';
import 'storage_permissions_bridge.dart';

final Logger _log = appLogger('core.app_paths');

/// The runtime directories of the app.
///
/// The directories are resolved once by [AppPathsService] and shared by the
/// Dart layer and the Rust core: Rust never hardcodes a package path.
class AppPaths {
  /// Creates the resolved paths.
  const AppPaths({
    required this.filesDir,
    required this.supportDir,
    required this.cacheDir,
    required this.tmpDir,
    required this.nativeLibDir,
    required this.projectsRoot,
    required this.externalProjectsRoot,
    required this.configDir,
    required this.caBundlePath,
  });

  /// The private files directory of the app.
  final Directory filesDir;

  /// The directory the permanent data of the app lives in.
  final Directory supportDir;

  /// The cache directory of the app.
  final Directory cacheDir;

  /// A writable temporary directory.
  final Directory tmpDir;

  /// The directory the native libraries of the app are loaded from.
  ///
  /// It is empty when the platform does not expose one (desktop).
  final String nativeLibDir;

  /// The default directory the projects of the user live in.
  final Directory projectsRoot;

  /// The projects directory on the shared storage, when it is available.
  final Directory? externalProjectsRoot;

  /// The directory that holds `settings.toml` and the custom themes.
  final Directory configDir;

  /// The path of the extracted CA bundle.
  final String caBundlePath;

  /// The directory the on-device toolchain is installed into.
  ///
  /// It is [defaultToolchainDir] unless the settings configure another
  /// directory (see [AppPathsService.applyToolchainDirectory]).
  Directory get toolchainDir => Directory(
    AppPathsService._toolchainDirOverride ?? defaultToolchainDir.path,
  );

  /// The toolchain directory of the platform, without the configured
  /// override.
  Directory get defaultToolchainDir =>
      Directory(p.join(supportDir.path, 'toolchain'));

  /// The `bin` directory of the installed toolchain.
  Directory get toolchainBinDir => Directory(p.join(toolchainDir.path, 'bin'));

  /// The `lib` directory of the installed toolchain.
  Directory get toolchainLibDir => Directory(p.join(toolchainDir.path, 'lib'));

  /// The paths in the shape the Rust core expects.
  AppRuntimePaths toBridgePaths() => AppRuntimePaths(
    filesDir: filesDir.path,
    supportDir: supportDir.path,
    cacheDir: cacheDir.path,
    tmpDir: tmpDir.path,
    nativeLibDir: nativeLibDir,
    projectsRoot: projectsRoot.path,
    externalProjectsRoot: externalProjectsRoot?.path,
    configDir: configDir.path,
    caBundlePath: caBundlePath,
  );
}

/// Resolves the directories of the platform and installs them in the Rust
/// core.
///
/// [initialize] is called once from `main` before the first Rust call. Every
/// later use reads [current] instead of resolving the directories again.
class AppPathsService {
  AppPathsService._();

  /// The directory of the projects on the shared storage.
  ///
  /// It is used when the permission to access it was granted.
  static const String externalProjectsRootPath =
      '/storage/emulated/0/RustDroid/Projects';

  /// The asset the CA bundle is extracted from.
  static const String caBundleAsset = 'assets/certificates/cacert.pem';

  static AppPaths? _current;

  /// The running initialization, shared by concurrent callers.
  static Future<AppPaths>? _initializing;

  /// The toolchain directory configured in the settings, `null` for the
  /// default.
  static String? _toolchainDirOverride;

  /// Tells whether [path] can be used as the toolchain install directory.
  ///
  /// It must be an absolute path and, once the runtime paths are resolved, a
  /// strict child of one of the private directories of the app. The installer
  /// extracts archives into the directory, so shared storage and the runtime
  /// roots themselves are refused.
  static bool isUsableToolchainDirectory(String path) {
    final String value = path.trim();
    if (value.isEmpty || !p.isAbsolute(value)) return false;

    final AppPaths? paths = _current;
    if (paths == null) return true;

    final String normalized = p.normalize(value);
    final List<String> roots = <String>[
      paths.filesDir.path,
      paths.supportDir.path,
      paths.cacheDir.path,
      paths.tmpDir.path,
    ];
    return roots.any(
      (String root) => p.isWithin(p.normalize(root), normalized),
    );
  }

  /// Applies the toolchain install directory of the settings.
  ///
  /// The directory is used by the Dart layer (the toolchain manager installs
  /// there) and installed in the Rust core, which derives `PATH`,
  /// `LD_LIBRARY_PATH` and the toolchain discovery from it. An empty or
  /// relative value restores the default.
  static Future<void> applyToolchainDirectory(String directory) async {
    final String value = directory.trim();
    final String? normalized = value.isNotEmpty && p.isAbsolute(value)
        ? p.normalize(value)
        : null;
    if (normalized == _toolchainDirOverride) return;

    final String? previous = _toolchainDirOverride;
    _toolchainDirOverride = normalized;
    try {
      await setToolchainInstallDir(directory: normalized);
    } catch (error) {
      // The Rust core refused the directory: keep using the previous one.
      _toolchainDirOverride = previous;
      _log.warning('Could not apply the toolchain install directory: $error');
    }
  }

  /// Applies the configured projects root.
  ///
  /// The projects live in the private storage of the app by default. When
  /// [useExternal] is set and the all-files access was granted, the shared
  /// storage directory is used instead; without the permission the private
  /// directory stays in place, because the shared one cannot be written.
  static Future<void> applyProjectsRoot(bool useExternal) async {
    String? root;
    if (useExternal && await StoragePermissionsBridge.hasAllFilesAccess()) {
      root = externalProjectsRootPath;
    }
    await PathService.setProjectsRoot(root);
  }

  /// The resolved paths, `null` before [initialize] ran.
  static AppPaths? get currentOrNull => _current;

  /// The resolved paths.
  ///
  /// Throws a [StateError] when [initialize] did not run yet: a fallback path
  /// would silently hide the missing initialization.
  static AppPaths get current {
    final AppPaths? current = _current;
    if (current == null) {
      throw StateError('AppPathsService.initialize() has not been called yet.');
    }
    return current;
  }

  /// Resolves the directories of the platform and installs them in Rust.
  ///
  /// Calling it again returns the paths of the first call; concurrent calls
  /// share one resolution.
  static Future<AppPaths> initialize() async {
    final AppPaths? existing = _current;
    if (existing != null) return existing;

    final Future<AppPaths>? running = _initializing;
    if (running != null) return running;

    final Future<AppPaths> future = _initialize();
    _initializing = future;
    try {
      return await future;
    } catch (_) {
      // A failed initialization is retried by the next caller.
      _initializing = null;
      rethrow;
    }
  }

  static Future<AppPaths> _initialize() async {
    final Directory support = await getApplicationSupportDirectory();
    final Directory cache = await getApplicationCacheDirectory();
    final Directory temporary = await getTemporaryDirectory();

    final Directory config = Directory(p.join(support.path, 'config'));
    await config.create(recursive: true);

    final Directory projects = Directory(await PathService.getProjectsRoot());
    await projects.create(recursive: true);

    final AppPaths paths = AppPaths(
      filesDir: support,
      supportDir: support,
      cacheDir: cache,
      tmpDir: temporary,
      nativeLibDir: await _nativeLibraryDir(),
      projectsRoot: projects,
      externalProjectsRoot: await _externalProjectsRoot(),
      configDir: config,
      caBundlePath: await _extractCaBundle(support),
    );

    await initializeRuntimePaths(paths: paths.toBridgePaths());

    _current = paths;
    return paths;
  }

  /// The directory the native libraries are loaded from.
  ///
  /// Only Android exposes one; an empty string is passed everywhere else.
  static Future<String> _nativeLibraryDir() async {
    if (kIsWeb || !Platform.isAndroid) return '';
    try {
      return await RuntimeApi().getNativeLibraryDir();
    } catch (error) {
      _log.warning('Could not resolve the native library directory: $error');
      return '';
    }
  }

  /// The projects directory on the shared storage, `null` when it is not
  /// available (no permission, not Android, or not created yet).
  static Future<Directory?> _externalProjectsRoot() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    final Directory directory = Directory(externalProjectsRootPath);
    try {
      if (!await directory.exists()) {
        // The directory is created only when the shared storage is granted.
        if (!await StoragePermissionsBridge.hasAllFilesAccess()) return null;
        await directory.create(recursive: true);
      }
      return directory;
    } catch (error) {
      _log.warning('Could not access the external projects root: $error');
      return null;
    }
  }

  /// Copies the bundled CA certificate to a readable file and returns its
  /// path.
  ///
  /// The Rust HTTP and Git stacks need a file path: an asset cannot be read
  /// as a plain file on Android. An empty string is returned when the
  /// certificate could not be extracted; the callers then fall back to the
  /// certificate of the toolchain or of the host.
  static Future<String> _extractCaBundle(Directory support) async {
    final Directory directory = Directory(p.join(support.path, 'certificates'));
    final File file = File(p.join(directory.path, 'cacert.pem'));
    try {
      if (!await file.exists()) {
        final ByteData data = await rootBundle.load(caBundleAsset);
        await directory.create(recursive: true);
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      }
      return file.path;
    } catch (error) {
      _log.warning('Could not extract the CA bundle: $error');
      return '';
    }
  }
}
