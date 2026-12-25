import 'dart:io';

import 'package:path/path.dart' as p;

/// Android dynamic linker used to run binaries in app-private storage where
/// SELinux forbids direct `execute_no_trans` when `targetSdk >= 29`.
const String androidSystemLinker = '/system/bin/linker64';

/// Returns whether [executablePath] must be copied into app-private storage
/// before running on Android.
///
/// Android mounts shared storage (`/storage/emulated/...`) with `noexec` and
/// strips `+x`, so neither direct `execve` nor `/system/bin/linker64` can
/// map the binary as executable in place.
bool needsExecutableStaging(
  String executablePath, {
  required List<String> privateRoots,
  required bool isAndroid,
}) {
  if (!isAndroid) return false;
  final String normalized = p.normalize(executablePath);
  for (final String root in privateRoots) {
    if (root.isEmpty) continue;
    final String normalizedRoot = p.normalize(root);
    if (normalized == normalizedRoot ||
        p.isWithin(normalizedRoot, normalized)) {
      return false;
    }
  }
  return true;
}

/// Deterministic 32-bit FNV-1a hex digest used to avoid filename collisions
/// between two projects that build binaries with the same name.
String _shortPathHash(String value) {
  int hash = 0x811c9dc5;
  for (final int unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// Copies [sourcePath] into `<cacheDir>/run/<hash>-<basename>` and marks it
/// executable (`0755`) via `chmod`.
///
/// The copy is written to a temporary sibling file and atomically renamed so
/// re-running while an earlier instance is still mapped does not hit
/// `ETXTBSY`.
Future<String> stageExecutable({
  required String sourcePath,
  required Directory cacheDir,
  String chmodBinary = '/system/bin/chmod',
}) async {
  final Directory runDir = Directory(p.join(cacheDir.path, 'run'));
  await runDir.create(recursive: true);

  final String baseName = p.basename(sourcePath);
  final String hash = _shortPathHash(p.normalize(sourcePath));
  final String destPath = p.join(runDir.path, '$hash-$baseName');
  final String tempPath = '$destPath.tmp.$pid';

  final File tempFile = await File(sourcePath).copy(tempPath);
  try {
    final ProcessResult result = await Process.run(
      chmodBinary,
      <String>['0755', tempFile.path],
    );
    if (result.exitCode != 0) {
      throw ProcessException(
        chmodBinary,
        <String>['0755', tempFile.path],
        'chmod failed: ${result.stderr}',
        result.exitCode,
      );
    }
    await tempFile.rename(destPath);
    return destPath;
  } catch (_) {
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
    rethrow;
  }
}

/// Builds the argv list to launch [executable] with [args].
///
/// On Android, app-private executables are invoked via [androidSystemLinker]
/// so they execute reliably even if `LD_PRELOAD` is unavailable.
List<String> buildRunCommandArgs(
  String executable,
  List<String> args, {
  required bool isAndroid,
}) {
  if (isAndroid) {
    return <String>[androidSystemLinker, executable, ...args];
  }
  return <String>[executable, ...args];
}
