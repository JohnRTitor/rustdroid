import 'package:flutter_test/flutter_test.dart';
import 'package:rustdroid/features/file_viewer/file_viewer_kind.dart';

void main() {
  group('fileViewerKindFor', () {
    test('images are shown as images', () {
      for (final String path in <String>[
        'a.png',
        'b.JPG',
        'c.webp',
        'd.ico',
        'e.gif',
      ]) {
        expect(fileViewerKindFor(path), FileViewerKind.image, reason: path);
      }
    });

    test('source files are text', () {
      for (final String path in <String>[
        'main.rs',
        'Cargo.toml',
        'README.md',
        '.gitignore',
        'notes.txt',
        'icon.svg',
      ]) {
        expect(fileViewerKindFor(path), FileViewerKind.text, reason: path);
      }
    });

    test('binaries are hex', () {
      for (final String path in <String>['lib.so', 'app.apk', 'archive.zip']) {
        expect(fileViewerKindFor(path), FileViewerKind.hex, reason: path);
      }
    });

    test('PDFs are opened by another app', () {
      expect(fileViewerKindFor('doc.pdf'), FileViewerKind.pdf);
      expect(
        fileViewerKindFor('no_extension', headerBytes: '%PDF-1.4'.codeUnits),
        FileViewerKind.pdf,
      );
    });

    test('fonts are previewed', () {
      for (final String path in <String>[
        'a.ttf',
        'b.otf',
        'c.woff',
        'd.woff2',
      ]) {
        expect(fileViewerKindFor(path), FileViewerKind.font, reason: path);
      }
    });

    test('an unknown extension is text', () {
      expect(fileViewerKindFor('data.weird'), FileViewerKind.text);
      expect(fileViewerKindFor('no_extension'), FileViewerKind.text);
    });

    test('the header of an extensionless file detects binaries', () {
      // PNG magic bytes.
      expect(
        fileViewerKindFor(
          'no_extension',
          headerBytes: <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
        ),
        FileViewerKind.image,
      );
      // PDF magic bytes.
      expect(
        fileViewerKindFor('no_extension', headerBytes: '%PDF-1.4'.codeUnits),
        FileViewerKind.pdf,
      );
      // Plain text has no magic number: it stays text.
      expect(
        fileViewerKindFor(
          'no_extension',
          headerBytes: 'fn main() {}'.codeUnits,
        ),
        FileViewerKind.text,
      );
    });

    test('a known extension wins over the header', () {
      // A Rust file is text even when its first bytes look like a PNG.
      expect(
        fileViewerKindFor(
          'main.rs',
          headerBytes: <int>[0x89, 0x50, 0x4E, 0x47],
        ),
        FileViewerKind.text,
      );
    });
  });

  group('opensInViewer', () {
    test('only images, fonts and binaries open the viewer from the tree', () {
      expect(opensInViewer('a.png'), isTrue);
      expect(opensInViewer('lib.so'), isTrue);
      expect(opensInViewer('font.ttf'), isTrue);
      // A PDF is handed to another app instead.
      expect(opensInViewer('doc.pdf'), isFalse);
      expect(opensInViewer('main.rs'), isFalse);
      expect(opensInViewer('README.md'), isFalse);
    });
  });
}
