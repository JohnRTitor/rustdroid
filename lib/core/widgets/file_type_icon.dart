import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import 'package:vscode_material_icon_theme/vscode_material_icon_theme.dart';

/// The VS Code Material icon of a file or a directory.
///
/// The icons come from the bundled `vscode_material_icon_theme` package, so
/// the file tree and the editor tabs show the same icon for the same file as
/// VS Code does - without a network access.
class FileTypeIcon extends StatelessWidget {
  /// Creates the icon of [name].
  const FileTypeIcon(
    this.name, {
    super.key,
    this.isDirectory = false,
    this.isExpanded = false,
    this.size = 16,
  });

  /// The file or directory name the icon is chosen for.
  final String name;

  /// Whether [name] is a directory.
  final bool isDirectory;

  /// Whether the directory is expanded (only used for directories).
  final bool isExpanded;

  /// The width and height of the icon.
  final double size;

  @override
  Widget build(BuildContext context) {
    final loader = isDirectory
        ? directoryToIcon(name, isExpanded: isExpanded)
        : fileToIcon(name);

    return VectorGraphic(loader: loader, width: size, height: size);
  }
}
