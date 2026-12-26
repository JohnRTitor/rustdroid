import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_logger.dart';
import '../../../core/theme/app_theme.dart';
import '../../../src/rust/api/project.dart';
import '../controllers/projects_controller.dart';
import '../services/saf_picker.dart';

final Logger _log = appLogger('projects.import_dialog');

class ImportProjectDialog extends ConsumerStatefulWidget {
  final ValueChanged<ProjectInfo>? onProjectImported;

  /// The picker that opens the platform document picker.
  ///
  /// Defaults to the platform channel implementation; tests can inject their
  /// own instance.
  final SafPicker? picker;

  const ImportProjectDialog({super.key, this.onProjectImported, this.picker});

  @override
  ConsumerState<ImportProjectDialog> createState() =>
      _ImportProjectDialogState();
}

class _ImportProjectDialogState extends ConsumerState<ImportProjectDialog> {
  late final SafPicker _picker = widget.picker ?? const SafPicker();

  bool _isFolderMode = false;
  bool _isZipMode = false;
  bool _isLoading = false;

  /// Local path of the folder the user picked, `null` while nothing is picked.
  String? _folderPath;

  /// Local path of the ZIP archive the user picked, `null` while nothing is
  /// picked.
  String? _zipPath;

  Future<void> _chooseFolder() async {
    try {
      final path = await _picker.pickFolder();
      if (!mounted) return;
      // A dismissed picker is not an error, the dialog simply stays as it is.
      if (path == null) return;
      setState(() => _folderPath = path);
    } on SafPickerException catch (e) {
      _showError(e.message);
    } catch (e) {
      _log.warning('The folder picker failed: $e');
      _showError('The folder could not be selected.');
    }
  }

  Future<void> _chooseZip() async {
    try {
      final path = await _picker.pickZip();
      if (!mounted) return;
      // A dismissed picker is not an error, the dialog simply stays as it is.
      if (path == null) return;
      setState(() => _zipPath = path);
    } on SafPickerException catch (e) {
      _showError(e.message);
    } catch (e) {
      _log.warning('The archive picker failed: $e');
      _showError('The ZIP archive could not be selected.');
    }
  }

  Future<void> _importFolder() async {
    final path = _folderPath;
    if (path == null) return;

    setState(() => _isLoading = true);
    ProjectInfo? project;
    try {
      project = await ref
          .read(projectsControllerProvider.notifier)
          .importPickedFolder(sourceDir: path);
    } catch (e) {
      _log.warning('The folder import failed: $e');
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (project != null) {
      Navigator.of(context).pop(project);
      widget.onProjectImported?.call(project);
    } else {
      _showError(
        ref.read(projectsControllerProvider).errorMessage ??
            'Failed to import project folder',
      );
    }
  }

  Future<void> _importZip() async {
    final path = _zipPath;
    if (path == null) return;

    setState(() => _isLoading = true);
    ProjectInfo? project;
    try {
      project = await ref
          .read(projectsControllerProvider.notifier)
          .importPickedZip(zipPath: path);
    } catch (e) {
      _log.warning('The ZIP import failed: $e');
    }
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (project != null) {
      Navigator.of(context).pop(project);
      widget.onProjectImported?.call(project);
    } else {
      _showError(
        ref.read(projectsControllerProvider).errorMessage ??
            'Failed to import project ZIP',
      );
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 480),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'IMPORT RUST PROJECT',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                    color: theme.colorScheme.primary,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Select how you would like to import your existing Rust project:',
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 20),
            if (!_isFolderMode && !_isZipMode) ...[
              // Option 1: Folder
              InkWell(
                onTap: () => setState(() => _isFolderMode = true),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.1,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.folder_open,
                          color: theme.colorScheme.primary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Import Folder',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Load an existing project folder containing a Cargo.toml',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Option 2: ZIP
              InkWell(
                onTap: () => setState(() => _isZipMode = true),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: context.semantics.pin.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.archive_outlined,
                          color: context.semantics.pin,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Import from ZIP',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Extract and open a project packaged in a .zip archive',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (_isFolderMode) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _isLoading ? null : _chooseFolder,
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: const Text('Choose Folder…'),
                ),
              ),
              const SizedBox(height: 12),
              _SelectedPath(
                path: _folderPath,
                emptyLabel: 'No folder selected yet',
                icon: Icons.folder,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _isFolderMode = false),
                    child: const Text('Back'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _isLoading || _folderPath == null
                        ? null
                        : _importFolder,
                    child: _isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Import'),
                  ),
                ],
              ),
            ] else if (_isZipMode) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _isLoading ? null : _chooseZip,
                  icon: const Icon(Icons.archive_outlined, size: 18),
                  label: const Text('Choose ZIP…'),
                ),
              ),
              const SizedBox(height: 12),
              _SelectedPath(
                path: _zipPath,
                emptyLabel: 'No ZIP archive selected yet',
                icon: Icons.archive_outlined,
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _isZipMode = false),
                    child: const Text('Back'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton(
                    onPressed: _isLoading || _zipPath == null
                        ? null
                        : _importZip,
                    child: _isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Extract & Import'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shows the path of the picked item, or a hint while nothing is picked.
///
/// The path is read only: it is a copy inside the storage of the app and can
/// not be edited.
class _SelectedPath extends StatelessWidget {
  final String? path;
  final String emptyLabel;
  final IconData icon;

  const _SelectedPath({
    required this.path,
    required this.emptyLabel,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = path;

    if (selected == null) {
      return Text(
        emptyLabel,
        style: TextStyle(
          fontSize: 12,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              selected,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
