import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rustdroid/features/editor/utils/executable_stager.dart';

void main() {
  group('needsExecutableStaging', () {
    const privateRoots = <String>[
      '/data/user/0/dev.masum.rustdroid/files',
      '/data/user/0/dev.masum.rustdroid/cache',
    ];

    test('returns false on non-Android platforms', () {
      expect(
        needsExecutableStaging(
          '/storage/emulated/0/RustDroid/Projects/hi/target/debug/hi',
          privateRoots: privateRoots,
          isAndroid: false,
        ),
        isFalse,
      );
    });

    test('returns false for binaries inside private app storage', () {
      expect(
        needsExecutableStaging(
          '/data/user/0/dev.masum.rustdroid/files/Projects/hi/target/debug/hi',
          privateRoots: privateRoots,
          isAndroid: true,
        ),
        isFalse,
      );
    });

    test('returns true for shared-storage binaries on Android', () {
      expect(
        needsExecutableStaging(
          '/storage/emulated/0/RustDroid/Projects/hi/target/debug/hi',
          privateRoots: privateRoots,
          isAndroid: true,
        ),
        isTrue,
      );
    });
  });

  group('stageExecutable', () {
    test('copies binary to cache/run with unique hash and 0755 mode', () async {
      final tmp = await Directory.systemTemp.createTemp('rustdroid_stage_');
      addTearDown(() => tmp.delete(recursive: true));

      final projA = Directory(p.join(tmp.path, 'projA'))..createSync();
      final projB = Directory(p.join(tmp.path, 'projB'))..createSync();
      final binA = File(p.join(projA.path, 'hi'))..writeAsStringSync('bin-a');
      final binB = File(p.join(projB.path, 'hi'))..writeAsStringSync('bin-b');
      final cacheDir = Directory(p.join(tmp.path, 'cache'))..createSync();

      final stagedA = await stageExecutable(
        sourcePath: binA.path,
        cacheDir: cacheDir,
        chmodBinary: 'chmod',
      );
      final stagedB = await stageExecutable(
        sourcePath: binB.path,
        cacheDir: cacheDir,
        chmodBinary: 'chmod',
      );

      expect(stagedA, isNot(stagedB));
      expect(File(stagedA).readAsStringSync(), 'bin-a');
      expect(File(stagedB).readAsStringSync(), 'bin-b');
      expect(p.dirname(stagedA), p.join(cacheDir.path, 'run'));
      expect((File(stagedA).statSync().mode & 0x49) != 0, isTrue);
    });
  });

  group('buildRunCommandArgs', () {
    test('prefixes androidSystemLinker on Android only', () {
      expect(
        buildRunCommandArgs('/cache/run/hi', <String>[
          '--flag',
        ], isAndroid: true),
        <String>[androidSystemLinker, '/cache/run/hi', '--flag'],
      );
      expect(
        buildRunCommandArgs('/tmp/hi', <String>['--flag'], isAndroid: false),
        <String>['/tmp/hi', '--flag'],
      );
    });
  });
}
