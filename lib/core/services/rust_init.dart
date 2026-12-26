import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:path/path.dart' as p;

import '../../src/rust/frb_generated.dart';

/// Loads the native Rust core.
///
/// On Android the library is packaged in the APK and the loader finds it by
/// name. On the desktop (the development host) the library is a build
/// artifact next to the executable or in the Cargo target directory, so it is
/// opened explicitly when it exists.
Future<void> initializeRust() async {
  ExternalLibrary? externalLibrary;
  if (!kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) {
    final String executable = Platform.resolvedExecutable;
    final List<String> candidates = <String>[
      p.join(p.dirname(executable), 'lib', _libraryName),
      p.join(p.dirname(executable), _libraryName),
      p.join(Directory.current.path, 'rust', 'target', 'debug', _libraryName),
      p.join(Directory.current.path, 'rust', 'target', 'release', _libraryName),
    ];
    for (final String candidate in candidates) {
      if (File(candidate).existsSync()) {
        externalLibrary = ExternalLibrary.open(candidate);
        break;
      }
    }
  }
  await RustLib.init(externalLibrary: externalLibrary);
}

/// The file name of the Rust core on the current platform.
String get _libraryName {
  if (Platform.isMacOS) return 'librustdroid_core.dylib';
  if (Platform.isWindows) return 'rustdroid_core.dll';
  return 'librustdroid_core.so';
}

/// The app that is shown when the Rust core cannot be loaded.
///
/// The IDE cannot work without its backend: showing the reason is better than
/// running an app whose every action fails.
class RustInitErrorApp extends StatelessWidget {
  /// Creates the error app for [error].
  const RustInitErrorApp({super.key, required this.error});

  /// The failure of the initialization.
  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'The Rust core could not be loaded.',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                SelectableText(
                  '$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
