import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/core/theme/app_theme.dart';
import 'package:rustdroid/features/file_viewer/pages/file_viewer_page.dart';
import 'package:rustdroid/src/rust/editor/hex_reader.dart';

void main() {
  group('FileViewerPage', () {
    testWidgets('switches text file to hex view and pages forward', (
      tester,
    ) async {
      final requestedOffsets = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: FileViewerPage(
            path: '/tmp/sample.rs',
            readFileFn: ({required String filePath}) async => 'fn main() {}',
            readHexPageFn:
                ({
                  required String path,
                  required BigInt offset,
                  required int length,
                }) async {
                  if (length == 512) {
                    return HexPage(
                      offset: BigInt.zero,
                      bytes: Uint8List.fromList('fn main() {}'.codeUnits),
                      totalSize: BigInt.from(32),
                      eof: true,
                    );
                  }
                  requestedOffsets.add(offset.toInt());
                  if (offset == BigInt.zero) {
                    return HexPage(
                      offset: BigInt.zero,
                      bytes: Uint8List.fromList(List.filled(16, 0x41)),
                      totalSize: BigInt.from(32),
                      eof: false,
                    );
                  }
                  return HexPage(
                    offset: offset,
                    bytes: Uint8List.fromList(List.filled(16, 0x42)),
                    totalSize: BigInt.from(32),
                    eof: true,
                  );
                },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts in Text mode
      expect(find.text('fn main() {}'), findsOneWidget);
      expect(find.text('Hex'), findsOneWidget);

      // Toggle to Hex mode and load first page
      await tester.tap(find.text('Hex'));
      await tester.pumpAndSettle();
      expect(find.textContaining('16 B'), findsOneWidget);
      expect(find.text('Load +4 KiB'), findsOneWidget);

      // Load second page
      await tester.tap(find.text('Load +4 KiB'));
      await tester.pumpAndSettle();
      expect(requestedOffsets, [0, 16]);
      expect(find.textContaining('32 B'), findsOneWidget);
      expect(find.text('Load +4 KiB'), findsNothing);
    });

    testWidgets('shows error message when reading text fails', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: FileViewerPage(
            path: '/tmp/broken.txt',
            readHexPageFn: ({
              required String path,
              required BigInt offset,
              required int length,
            }) async => throw Exception('missing'),
            readFileFn: ({required String filePath}) async =>
                throw Exception('permission denied'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The file could not be read:'),
        findsOneWidget,
      );
      expect(find.textContaining('permission denied'), findsOneWidget);
    });

    testWidgets('shows Render/Code toggle for SVG files', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemes.buildTheme(AppThemes.githubDark),
          home: FileViewerPage(
            path: '/tmp/icon.svg',
            readHexPageFn:
                ({
                  required String path,
                  required BigInt offset,
                  required int length,
                }) async => HexPage(
                  offset: BigInt.zero,
                  bytes: Uint8List.fromList('<svg/>'.codeUnits),
                  totalSize: BigInt.from(6),
                  eof: true,
                ),
            readFileFn: ({required String filePath}) async =>
                '<svg viewBox="0 0 1 1"/>',
            readFileBytesFn: ({required String filePath}) async =>
                Uint8List.fromList('<svg viewBox="0 0 1 1"/>'.codeUnits),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Render'), findsOneWidget);
      expect(find.text('Code'), findsOneWidget);
      await tester.tap(find.text('Code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('<svg viewBox="0 0 1 1"/>'), findsOneWidget);
    });
  });
}
