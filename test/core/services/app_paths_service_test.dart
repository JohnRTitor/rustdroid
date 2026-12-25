import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/core/services/app_paths_service.dart';
import 'package:rustdroid/src/rust/api/runtime.dart';

void main() {
  AppPaths createPaths({Directory? externalProjectsRoot}) => AppPaths(
    filesDir: Directory('/data/app/files'),
    supportDir: Directory('/data/app/support'),
    cacheDir: Directory('/data/app/cache'),
    tmpDir: Directory('/data/app/tmp'),
    nativeLibDir: '/data/app/lib',
    projectsRoot: Directory('/data/app/support/projects'),
    externalProjectsRoot: externalProjectsRoot,
    configDir: Directory('/data/app/support/config'),
    caBundlePath: '/data/app/support/certificates/cacert.pem',
  );

  group('AppPaths', () {
    test('derives the toolchain directories from the support directory', () {
      final AppPaths paths = createPaths();

      expect(paths.toolchainDir.path, p.join('/data/app/support', 'toolchain'));
      expect(
        paths.toolchainBinDir.path,
        p.join('/data/app/support', 'toolchain', 'bin'),
      );
      expect(
        paths.toolchainLibDir.path,
        p.join('/data/app/support', 'toolchain', 'lib'),
      );
    });

    test('maps every directory to the shape the Rust core expects', () {
      final AppRuntimePaths bridge = createPaths(
        externalProjectsRoot: Directory(
          '/storage/emulated/0/RustDroid/Projects',
        ),
      ).toBridgePaths();

      expect(bridge.filesDir, '/data/app/files');
      expect(bridge.supportDir, '/data/app/support');
      expect(bridge.cacheDir, '/data/app/cache');
      expect(bridge.tmpDir, '/data/app/tmp');
      expect(bridge.nativeLibDir, '/data/app/lib');
      expect(bridge.projectsRoot, '/data/app/support/projects');
      expect(
        bridge.externalProjectsRoot,
        '/storage/emulated/0/RustDroid/Projects',
      );
      expect(bridge.configDir, '/data/app/support/config');
      expect(bridge.caBundlePath, '/data/app/support/certificates/cacert.pem');
    });

    test('keeps a missing external projects root null across the bridge', () {
      expect(createPaths().toBridgePaths().externalProjectsRoot, isNull);
    });
  });

  group('AppPathsService', () {
    test('refuses to expose paths before initialize ran', () {
      // No test in this file initializes the service, so the static state is
      // still empty here.
      expect(AppPathsService.currentOrNull, isNull);
      expect(() => AppPathsService.current, throwsStateError);
    });
  });
}
