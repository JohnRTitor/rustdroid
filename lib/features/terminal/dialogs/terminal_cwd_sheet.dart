import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/app_paths_service.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../../../src/rust/api/settings.dart' as settings_model;
import '../../settings/controllers/settings_providers.dart';

/// A resolved built-in directory preset shown alongside user presets.
class _BuiltInPreset {
  const _BuiltInPreset({
    required this.label,
    required this.path,
    required this.icon,
  });

  final String label;
  final String path;
  final IconData icon;
}

/// Bottom sheet for jumping between working directories, managing custom PWD
/// presets, and setting the default starting directory for generic terminals.
class TerminalCwdSheet extends ConsumerStatefulWidget {
  const TerminalCwdSheet({
    super.key,
    this.currentCwd,
    this.onJump,
    this.onOpenNewTab,
  });

  final String? currentCwd;
  final ValueChanged<String>? onJump;
  final ValueChanged<String>? onOpenNewTab;

  static Future<void> show(
    BuildContext context, {
    String? currentCwd,
    ValueChanged<String>? onJump,
    ValueChanged<String>? onOpenNewTab,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TerminalCwdSheet(
        currentCwd: currentCwd,
        onJump: onJump,
        onOpenNewTab: onOpenNewTab,
      ),
    );
  }

  @override
  ConsumerState<TerminalCwdSheet> createState() => _TerminalCwdSheetState();
}

class _TerminalCwdSheetState extends ConsumerState<TerminalCwdSheet> {
  List<_BuiltInPreset> _builtInPresets() {
    final paths = AppPathsService.currentOrNull;
    if (paths == null) return const <_BuiltInPreset>[];
    final items = <_BuiltInPreset>[
      _BuiltInPreset(
        label: 'Projects',
        path: paths.projectsRoot.path,
        icon: Icons.folder_special_outlined,
      ),
      _BuiltInPreset(
        label: 'Home',
        path: paths.supportDir.path,
        icon: Icons.home_outlined,
      ),
      _BuiltInPreset(
        label: 'Toolchain',
        path: paths.toolchainDir.path,
        icon: Icons.build_circle_outlined,
      ),
    ];
    final externalRoot = paths.externalProjectsRoot;
    if (externalRoot != null && externalRoot.path.trim().isNotEmpty) {
      items.add(
        _BuiltInPreset(
          label: 'External Storage',
          path: externalRoot.path,
          icon: Icons.sd_storage_outlined,
        ),
      );
    }
    return items;
  }

  Future<void> _showPresetEditor({
    String? existingId,
    String initialLabel = '',
    String initialPath = '',
  }) async {
    final result = await showDialog<({String label, String path})>(
      context: context,
      builder: (ctx) => _PresetEditorDialog(
        existingId: existingId,
        initialLabel: initialLabel,
        initialPath: initialPath,
      ),
    );
    if (result == null || !mounted) return;
    final notifier = ref.read(terminalSettingsProvider.notifier);
    if (existingId == null) {
      notifier.addCwdPreset(label: result.label, path: result.path);
    } else {
      notifier.updateCwdPreset(
        id: existingId,
        label: result.label,
        path: result.path,
      );
    }
  }

  Future<void> _editDefaultCwd(String currentDefault) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => _DefaultCwdDialog(initialValue: currentDefault),
    );
    if (updated == null || !mounted) return;
    ref.read(terminalSettingsProvider.notifier).setDefaultCwd(updated);
  }

  void _setAsDefault(String path) {
    ref.read(terminalSettingsProvider.notifier).setDefaultCwd(path);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Default starting directory set to ${formatShortPath(path)}',
        ),
      ),
    );
  }

  void _handleJump(String path) {
    final cb = widget.onJump;
    if (cb == null) return;
    Navigator.pop(context);
    cb(path);
  }

  void _handleNewTab(String path) {
    final cb = widget.onOpenNewTab;
    if (cb == null) return;
    Navigator.pop(context);
    cb(path);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantics = context.semantics;
    final terminalSettings = ref.watch(terminalSettingsProvider);
    final builtIns = _builtInPresets();
    final customPresets = terminalSettings.cwdPresets;
    final defaultCwd = terminalSettings.defaultCwd.trim();
    final currentCwd = widget.currentCwd?.trim() ?? '';

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Working Directory & Presets',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _showPresetEditor(initialPath: currentCwd),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text(
                    'Add Preset',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ],
            ),
            if (currentCwd.isNotEmpty) ...[
              const SizedBox(height: 10),
              AppGroupedCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.folder_open_rounded,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Current Directory',
                              style: TextStyle(
                                fontSize: 11,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              formatShortPath(currentCwd, segments: 3),
                              style: monoStyle(fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 17),
                        tooltip: 'Copy path',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: currentCwd),
                          );
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Path copied.')),
                          );
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                        tooltip: 'Pin current as preset',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          final segments = currentCwd
                              .split('/')
                              .where((s) => s.isNotEmpty)
                              .toList();
                          final suggested = segments.isNotEmpty
                              ? segments.last
                              : 'Directory';
                          _showPresetEditor(
                            initialLabel: suggested,
                            initialPath: currentCwd,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            AppGroupedCard(
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.start_rounded,
                      size: 18,
                      color: semantics.info,
                    ),
                    title: const Text(
                      'Default Starting Directory',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      defaultCwd.isEmpty
                          ? 'Projects root (default)'
                          : formatShortPath(defaultCwd, segments: 3),
                      style: monoStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.edit_outlined, size: 17),
                    onTap: () => _editDefaultCwd(defaultCwd),
                  ),
                ),
              ],
            ),
            if (builtIns.isNotEmpty) ...[
              const AppSectionHeader('Built-in Locations'),
              AppGroupedCard(
                children: [
                  for (final preset in builtIns)
                    _buildPresetTile(
                      label: preset.label,
                      path: preset.path,
                      icon: preset.icon,
                      isDefault: defaultCwd == preset.path,
                      isCustom: false,
                    ),
                ],
              ),
            ],
            const AppSectionHeader('Saved Presets'),
            if (customPresets.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    'No custom presets yet. Pin the current directory or tap Add Preset.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              AppGroupedCard(
                children: [
                  for (final preset in customPresets)
                    _buildPresetTile(
                      preset: preset,
                      label: preset.label,
                      path: preset.path,
                      icon: Icons.bookmark_outline_rounded,
                      isDefault: defaultCwd == preset.path,
                      isCustom: true,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPresetTile({
    settings_model.TerminalCwdPreset? preset,
    required String label,
    required String path,
    required IconData icon,
    required bool isDefault,
    required bool isCustom,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        leading: Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
        title: Row(
          children: [
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isDefault) ...[
              const SizedBox(width: 6),
              const AppStatusBadge('Default', tone: AppBadgeTone.info),
            ],
          ],
        ),
        subtitle: Text(
          formatShortPath(path, segments: 3),
          style: monoStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: widget.onJump != null ? () => _handleJump(path) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.onOpenNewTab != null)
              IconButton(
                icon: const Icon(Icons.add_box_outlined, size: 18),
                tooltip: 'Open in new tab',
                visualDensity: VisualDensity.compact,
                onPressed: () => _handleNewTab(path),
              ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              padding: EdgeInsets.zero,
              onSelected: (value) {
                switch (value) {
                  case 'default':
                    _setAsDefault(path);
                  case 'edit':
                    if (preset != null) {
                      _showPresetEditor(
                        existingId: preset.id,
                        initialLabel: preset.label,
                        initialPath: preset.path,
                      );
                    }
                  case 'delete':
                    if (preset != null) {
                      ref
                          .read(terminalSettingsProvider.notifier)
                          .removeCwdPreset(preset.id);
                    }
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'default',
                  child: Text('Set as default starting PWD'),
                ),
                if (isCustom) ...[
                  const PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit preset'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Delete preset',
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PresetEditorDialog extends StatefulWidget {
  const _PresetEditorDialog({
    this.existingId,
    required this.initialLabel,
    required this.initialPath,
  });

  final String? existingId;
  final String initialLabel;
  final String initialPath;

  @override
  State<_PresetEditorDialog> createState() => _PresetEditorDialogState();
}

class _PresetEditorDialogState extends State<_PresetEditorDialog> {
  late final TextEditingController _labelController = TextEditingController(
    text: widget.initialLabel,
  );
  late final TextEditingController _pathController = TextEditingController(
    text: widget.initialPath,
  );

  @override
  void dispose() {
    _labelController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existingId == null ? 'Add Directory Preset' : 'Edit Preset',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _labelController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Label',
              hintText: 'e.g. Workspace',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pathController,
            style: monoStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Directory path',
              hintText: '/path/to/dir',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final label = _labelController.text.trim();
            final path = _pathController.text.trim();
            if (label.isEmpty || path.isEmpty) return;
            Navigator.pop(context, (label: label, path: path));
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DefaultCwdDialog extends StatefulWidget {
  const _DefaultCwdDialog({required this.initialValue});

  final String initialValue;

  @override
  State<_DefaultCwdDialog> createState() => _DefaultCwdDialogState();
}

class _DefaultCwdDialogState extends State<_DefaultCwdDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Default Starting Directory'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Used for generic terminal opens (Home, +, Drawer). Editor/Run project terminals still open in the project directory.',
            style: TextStyle(
              fontSize: 12.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            style: monoStyle(fontSize: 12),
            decoration: const InputDecoration(
              labelText: 'Directory path',
              hintText: 'Leave empty for Projects root',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, ''),
          child: const Text('Reset'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
