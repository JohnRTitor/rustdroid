import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import '../../../core/services/file_opener_service.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/editor.dart';
import '../../../src/rust/editor/hex_reader.dart';
import '../file_viewer_kind.dart';

/// Universal file viewer: images, text and arbitrary binaries.
///
/// Text and binary files are read through the Rust core: a binary is never
/// loaded as a whole, the hex inspector pages through it.
class FileViewerPage extends StatefulWidget {
  /// Creates the viewer of [path].
  const FileViewerPage({
    super.key,
    required this.path,
    this.readHexPageFn,
    this.readFileFn,
    this.readFileBytesFn,
  });

  /// The absolute path of the file.
  final String path;

  /// Optional hex-page reader seam for widget tests.
  final Future<HexPage> Function({
    required String path,
    required BigInt offset,
    required int length,
  })?
  readHexPageFn;

  /// Optional text file reader seam for widget tests.
  final Future<String> Function({required String filePath})? readFileFn;

  /// Optional raw-byte reader seam (for SVG/font preview) for widget tests.
  final Future<Uint8List> Function({required String filePath})? readFileBytesFn;

  @override
  State<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends State<FileViewerPage> {
  /// The number of bytes one hex page holds.
  static const int _pageLength = 4096;

  /// The number of leading bytes sniffed to tell a binary from a text file.
  static const int _headerLength = 512;

  /// The resolved kind, `null` while the header is being sniffed.
  FileViewerKind? _kind;

  /// Whether the user forced the hex view of a text file.
  bool _forceHex = false;

  /// Whether the source of an SVG is shown instead of the rendered image.
  bool _showSvgSource = false;

  /// Loaded font families cached by canonical path: Flutter cannot unload a
  /// registered family, so reopening the same font reuses its entry.
  static final Map<String, String> _loadedFontFamilies = <String, String>{};

  /// The family the previewed font was loaded under, `null` until loaded.
  String? _fontFamily;

  /// Raw SVG bytes read through the Rust core when rendering an `.svg`.
  Uint8List? _svgBytes;

  /// The largest font/SVG preview payload (16 MiB, also enforced in Rust).
  static const int _maxFontBytes = 16 * 1024 * 1024;

  String? _text;
  String? _error;
  bool _loading = true;

  /// The bytes that were loaded so far in the hex view.
  final List<HexPage> _hexPages = <HexPage>[];
  bool _hexLoading = false;
  bool _hexEnd = false;

  FileViewerKind get _shownKind =>
      _forceHex ? FileViewerKind.hex : (_kind ?? FileViewerKind.text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Sniffs the first bytes of the file so an extensionless binary is not
  /// misread as text. The window is read through the Rust core, like the rest
  /// of the file access. A read failure (missing file, permission) leaves the
  /// decision to the extension.
  Future<List<int>?> _readHeaderBytes() async {
    try {
      final HexPage page =
          await (widget.readHexPageFn?.call(
                path: widget.path,
                offset: BigInt.zero,
                length: _headerLength,
              ) ??
              readHexPage(
                path: widget.path,
                offset: BigInt.zero,
                length: _headerLength,
              ));
      return page.bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _kind = fileViewerKindFor(
        widget.path,
        headerBytes: await _readHeaderBytes(),
      );
      switch (_kind!) {
        case FileViewerKind.image:
          // The image widget reads the file itself.
          break;
        case FileViewerKind.text:
          _text =
              await (widget.readFileFn?.call(filePath: widget.path) ??
                  readFile(filePath: widget.path));
          if (isSvgPath(widget.path)) {
            _svgBytes = await _readBytes();
          }
        case FileViewerKind.hex:
          await _loadHexPage();
        case FileViewerKind.font:
          await _loadFont();
        case FileViewerKind.pdf:
          // A PDF is opened by another app, the IDE does not render it.
          break;
      }
    } catch (error) {
      _error = 'The file could not be read: $error';
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  /// Loads the next window of the hex view.
  Future<void> _loadHexPage() async {
    if (_hexLoading || _hexEnd) return;
    setState(() => _hexLoading = true);
    try {
      final BigInt offset = _hexPages.isEmpty
          ? BigInt.zero
          : _hexPages.last.offset + BigInt.from(_hexPages.last.bytes.length);
      final HexPage page =
          await (widget.readHexPageFn?.call(
                path: widget.path,
                offset: offset,
                length: _pageLength,
              ) ??
              readHexPage(
                path: widget.path,
                offset: offset,
                length: _pageLength,
              ));
      if (!mounted) return;
      setState(() {
        _hexPages.add(page);
        _hexEnd = page.eof;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'The file could not be read: $error');
    } finally {
      if (mounted) {
        setState(() => _hexLoading = false);
      }
    }
  }

  Future<Uint8List> _readBytes() {
    final seam = widget.readFileBytesFn;
    if (seam != null) return seam(filePath: widget.path);
    return readFileBytes(filePath: widget.path);
  }

  Future<String> _canonicalPath() async {
    try {
      return await File(widget.path).resolveSymbolicLinks();
    } catch (_) {
      return p.normalize(widget.path);
    }
  }

  /// Loads the font into the engine so the preview can render with it.
  ///
  /// The bytes are read through the Rust core (capped at 16 MiB). A family
  /// cannot be unloaded from Flutter's font registry, so loaded families are
  /// cached by canonical path.
  Future<void> _loadFont() async {
    final String key = await _canonicalPath();
    final String? cached = _loadedFontFamilies[key];
    if (cached != null) {
      _fontFamily = cached;
      return;
    }
    final Uint8List bytes;
    try {
      bytes = await _readBytes();
    } catch (error) {
      if (error.toString().contains('too large')) {
        _forceHex = true;
        await _loadHexPage();
        return;
      }
      rethrow;
    }
    if (bytes.length > _maxFontBytes) {
      _forceHex = true;
      await _loadHexPage();
      return;
    }
    final String family = 'viewer-font-${key.hashCode}';
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loadedFontFamilies[key] = family;
    _fontFamily = family;
  }

  /// Opens the file with the app the user chooses.
  Future<void> _openWithSystemApp() async {
    try {
      await FileOpenerService.openWithSystemApp(widget.path);
    } on FileOpenerException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  /// Whether the file is an SVG image.
  bool get _isSvg => isSvgPath(widget.path);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              p.basename(widget.path),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            AppPathText(p.dirname(widget.path), segments: 2),
          ],
        ),
        actions: [
          if (_isSvg && _kind == FileViewerKind.text)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Render', style: TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Code', style: TextStyle(fontSize: 11)),
                  ),
                ],
                selected: {_showSvgSource},
                onSelectionChanged: (s) =>
                    setState(() => _showSvgSource = s.first),
              ),
            )
          else if (_kind == FileViewerKind.text)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Text', style: TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Hex', style: TextStyle(fontSize: 11)),
                  ),
                ],
                selected: {_forceHex},
                onSelectionChanged: (s) {
                  setState(() => _forceHex = s.first);
                  if (_shownKind == FileViewerKind.hex && _hexPages.isEmpty) {
                    _loadHexPage();
                  }
                },
              ),
            ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final String? error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      );
    }
    if (_loading && _shownKind != FileViewerKind.hex) {
      return const Center(child: CircularProgressIndicator());
    }

    switch (_shownKind) {
      case FileViewerKind.image:
        return Center(
          child: InteractiveViewer(
            maxScale: 8,
            child: Image.file(
              File(widget.path),
              errorBuilder: (context, error, stack) => Text(
                'The image could not be shown: $error',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        );
      case FileViewerKind.text:
        if (_isSvg && !_showSvgSource && _svgBytes != null) {
          return Center(
            child: InteractiveViewer(
              maxScale: 8,
              child: SvgPicture.memory(
                _svgBytes!,
                placeholderBuilder: (BuildContext context) =>
                    const CircularProgressIndicator(),
              ),
            ),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: SelectableText(_text ?? '', style: monoStyle(fontSize: 12.5)),
        );
      case FileViewerKind.hex:
        return _buildHexView(context);
      case FileViewerKind.pdf:
        return _buildPdfPrompt(context);
      case FileViewerKind.font:
        return _buildFontPreview(context);
    }
  }

  /// The prompt of a PDF: the IDE hands it to another app.
  Widget _buildPdfPrompt(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.picture_as_pdf_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              p.basename(widget.path),
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'A PDF opens in another app.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _openWithSystemApp,
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Open with another app'),
            ),
          ],
        ),
      ),
    );
  }

  /// The sample sheet of a loaded font.
  Widget _buildFontPreview(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? family = _fontFamily;
    if (family == null) {
      return const Center(child: Text('The font could not be loaded.'));
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Text(p.basename(widget.path), style: theme.textTheme.titleMedium),
        const Divider(),
        Text(
          'AaBbCcDdEeFfGg 0123456789',
          style: TextStyle(fontFamily: family, fontSize: 28),
        ),
        const SizedBox(height: 12),
        Text(
          'The quick brown fox jumps over the lazy dog.',
          style: TextStyle(fontFamily: family, fontSize: 18),
        ),
        const SizedBox(height: 12),
        Text(
          'fn main() { println!("Hello, RustDroid!"); }',
          style: TextStyle(fontFamily: family, fontSize: 15),
        ),
        const SizedBox(height: 12),
        Text(
          'ABCDEFGHIJKLMNOPQRSTUVWXYZ abcdefghijklmnopqrstuvwxyz',
          style: TextStyle(fontFamily: family, fontSize: 14),
        ),
      ],
    );
  }

  Widget _buildHexView(BuildContext context) {
    final List<Widget> rows = <Widget>[];
    for (final HexPage page in _hexPages) {
      for (int start = 0; start < page.bytes.length; start += 16) {
        final int end = (start + 16).clamp(0, page.bytes.length);
        rows.add(
          _HexRow(
            offset: (page.offset + BigInt.from(start)).toInt(),
            bytes: page.bytes.sublist(start, end),
          ),
        );
      }
    }

    if (rows.isEmpty) {
      return const Center(child: Text('Empty file'));
    }

    final totalBytes = _hexPages.fold<int>(
      0,
      (sum, page) => sum + page.bytes.length,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final rangeLabel =
        '0x0000–0x${(totalBytes > 0 ? totalBytes - 1 : 0).toRadixString(16).padLeft(4, '0')}';

    return Column(
      children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.all(12), children: rows),
        ),
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Text(
                '$rangeLabel · $totalBytes B',
                style: monoStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (_hexLoading)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (!_hexEnd)
                TextButton(
                  onPressed: _loadHexPage,
                  child: const Text('Load +4 KiB'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One line of the hex view: offset, hex bytes and ASCII.
class _HexRow extends StatelessWidget {
  const _HexRow({required this.offset, required this.bytes});

  final int offset;
  final List<int> bytes;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    final String ascii = bytes
        .map(
          (byte) => byte >= 32 && byte < 127 ? String.fromCharCode(byte) : '.',
        )
        .join();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            offset.toRadixString(16).padLeft(8, '0'),
            style: monoStyle(
              fontSize: 11.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(hex, style: monoStyle(fontSize: 11.5))),
          const SizedBox(width: 10),
          Text(
            ascii,
            style: monoStyle(fontSize: 11.5, color: theme.colorScheme.primary),
          ),
        ],
      ),
    );
  }
}
