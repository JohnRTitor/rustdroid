import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

/// How a file is shown by the universal file viewer.
enum FileViewerKind {
  /// A raster image, shown with the Flutter image widget.
  image,

  /// A text file, shown as selectable monospace text.
  text,

  /// Anything else, shown by the windowed hex inspector.
  hex,

  /// A PDF: handed to another app, the IDE does not render it.
  pdf,

  /// A font file, shown with a sample of the loaded font.
  font,
}

/// The extensions that are opened as PDFs.
const Set<String> _pdfExtensions = <String>{'.pdf'};

/// The extensions that are opened as fonts.
const Set<String> _fontExtensions = <String>{'.ttf', '.otf', '.woff', '.woff2'};

/// The extensions that are opened as text.
const Set<String> _textExtensions = <String>{
  '.rs',
  '.toml',
  '.md',
  '.markdown',
  '.json',
  '.yaml',
  '.yml',
  '.txt',
  '.sh',
  '.bash',
  '.zsh',
  '.dart',
  '.kt',
  '.kts',
  '.java',
  '.xml',
  '.html',
  '.htm',
  '.css',
  '.js',
  '.mjs',
  '.ts',
  '.tsx',
  '.jsx',
  '.py',
  '.rb',
  '.go',
  '.c',
  '.h',
  '.cc',
  '.cpp',
  '.hpp',
  '.cs',
  '.swift',
  '.lua',
  '.pl',
  '.php',
  '.sql',
  '.lock',
  '.gitignore',
  '.gitattributes',
  '.gradle',
  '.properties',
  '.ini',
  '.cfg',
  '.conf',
  '.log',
  '.arb',
  '.svg',
  '.env',
  '.editorconfig',
  '.cmake',
  '.mk',
  '.zig',
  '.ex',
  '.exs',
  '.clj',
  '.scala',
  '.vue',
  '.svelte',
};

/// The extensions that are opened as images.
const Set<String> _imageExtensions = <String>{
  '.png',
  '.jpg',
  '.jpeg',
  '.gif',
  '.webp',
  '.bmp',
  '.ico',
};

/// The extensions that are certainly binary.
const Set<String> _binaryExtensions = <String>{
  '.pdf',
  '.ttf',
  '.otf',
  '.woff',
  '.woff2',
  '.so',
  '.a',
  '.o',
  '.bin',
  '.zip',
  '.apk',
  '.jar',
  '.wasm',
  '.dylib',
  '.class',
  '.dex',
  '.mp3',
  '.mp4',
  '.webm',
  '.wav',
  '.ogg',
  '.flac',
  '.7z',
  '.gz',
  '.xz',
  '.zst',
};

/// The MIME types that are textual even though they are not `text/*`.
const Set<String> _textMimeTypes = <String>{
  'application/json',
  'application/ld+json',
  'application/xml',
  'application/javascript',
  'application/x-javascript',
  'application/x-sh',
  'application/x-httpd-php',
  'application/x-yaml',
};

/// How [path] is shown by the viewer.
///
/// The explicit extension sets win: a known code or config extension is text
/// even when its MIME type is not `text/*` (an `.svg` is text, not an image).
/// For an unknown or missing extension [headerBytes] (the first bytes of the
/// file) are sniffed with `package:mime`, so an extensionless binary is sent to
/// the hex inspector instead of being misread as text. Without a MIME match
/// the file is treated as text: the viewer shows it as text and the hex view is
/// always reachable from the toolbar.
FileViewerKind fileViewerKindFor(String path, {List<int>? headerBytes}) {
  final String extension = p.extension(path).toLowerCase();
  if (_imageExtensions.contains(extension)) return FileViewerKind.image;
  if (_pdfExtensions.contains(extension)) return FileViewerKind.pdf;
  if (_fontExtensions.contains(extension)) return FileViewerKind.font;
  if (_binaryExtensions.contains(extension)) return FileViewerKind.hex;
  if (_textExtensions.contains(extension)) return FileViewerKind.text;

  final String? mimeType = lookupMimeType(path, headerBytes: headerBytes);
  if (mimeType == null) return FileViewerKind.text;
  if (mimeType.startsWith('image/')) return FileViewerKind.image;
  if (mimeType == 'application/pdf') return FileViewerKind.pdf;
  if (mimeType.startsWith('font/') ||
      mimeType == 'application/font-sfnt' ||
      mimeType == 'application/vnd.ms-fontobject') {
    return FileViewerKind.font;
  }
  if (mimeType.startsWith('text/') || _textMimeTypes.contains(mimeType)) {
    return FileViewerKind.text;
  }
  return FileViewerKind.hex;
}

/// How a file tap should be routed across the tree, menu and viewer.
enum FileOpenAction {
  /// Open in the code editor.
  editor,

  /// Open in the built-in universal file viewer.
  viewer,

  /// Hand off to another app via the system chooser.
  external,
}

/// Whether [path] is an SVG file.
bool isSvgPath(String path) => p.extension(path).toLowerCase() == '.svg';

/// Single routing decision for [path] across the file tree, menus and viewer.
FileOpenAction fileOpenActionFor(String path, {List<int>? headerBytes}) {
  final FileViewerKind kind = fileViewerKindFor(path, headerBytes: headerBytes);
  return switch (kind) {
    FileViewerKind.pdf => FileOpenAction.external,
    FileViewerKind.image ||
    FileViewerKind.hex ||
    FileViewerKind.font => FileOpenAction.viewer,
    FileViewerKind.text => FileOpenAction.editor,
  };
}

/// Whether a tap on [path] in the file tree should open the viewer instead of
/// the editor.
///
/// Images, fonts and binaries cannot be edited: they go straight to the
/// viewer. A PDF is handed to another app, a text file still opens in the
/// editor (the viewer is reachable from the context menu).
bool opensInViewer(String path) =>
    fileOpenActionFor(path) == FileOpenAction.viewer;
