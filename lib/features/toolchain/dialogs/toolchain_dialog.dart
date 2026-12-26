import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/settings_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/ui/ui.dart';
import '../controllers/toolchain_controller.dart';
import '../pages/toolchain_manager_page.dart';

/// Modal dialog displaying installed Rust toolchain versions, status, and path.
class ToolchainDialog extends ConsumerStatefulWidget {
  /// The settings the toolchain manager is opened with.
  final SettingsStore? settingsStore;

  const ToolchainDialog({super.key, this.settingsStore});

  /// Opens the dialog over [context].
  static Future<void> show(
    BuildContext context, {
    SettingsStore? settingsStore,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => ToolchainDialog(settingsStore: settingsStore),
    );
  }

  @override
  ConsumerState<ToolchainDialog> createState() => _ToolchainDialogState();
}

class _ToolchainDialogState extends ConsumerState<ToolchainDialog> {
  ToolchainController get _controller =>
      ref.read(toolchainControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Loading the toolchain mutates the provider: it must run after the
    // first frame, not while the dialog is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.loadToolchainInfo();
    });
  }

  /// Opens the toolchain manager, where the missing components are installed.
  void _openManager() {
    // The navigator is captured before the dialog is popped: the context of
    // the dialog cannot be used once its route is gone.
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(
        builder: (_) =>
            ToolchainManagerPage(settingsStore: widget.settingsStore),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Only the displayed fields are watched: a download in the background
    // does not rebuild the dialog.
    final view = ref.watch(
      toolchainControllerProvider.select(
        (s) => (
          availability: s.availability,
          info: s.toolchainInfo,
          isFullyUsable: s.isFullyUsable,
        ),
      ),
    );
    final info = view.info;
    final availability = view.availability;
    final isLoading = availability.isLoading && !availability.isProbed;
    // "Ready" requires a tool that was found *and* runs: a found-but-broken
    // binary is reported as setup required.
    final isFullyUsable = view.isFullyUsable;
    final anyAvailable =
        availability.rustc == true ||
        availability.cargo == true ||
        availability.analyzer == true;

    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.build_circle_outlined,
            size: 20,
            color: context.semantics.warning,
          ),
          const SizedBox(width: 10),
          const Expanded(child: Text('Rust Toolchain')),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 19),
            tooltip: 'Refresh',
            visualDensity: VisualDensity.compact,
            onPressed: () => _controller.loadToolchainInfo(force: true),
          ),
        ],
      ),
      content: isLoading
          ? const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            )
          : info == null
          ? const Text('Unable to query toolchain status.')
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildStatusRow(
                  'Status',
                  isFullyUsable
                      ? 'Installed & Ready'
                      : (anyAvailable ? 'Setup required' : 'Not Installed'),
                  isFullyUsable
                      ? AppBadgeTone.success
                      : (anyAvailable
                            ? AppBadgeTone.warning
                            : AppBadgeTone.error),
                ),
                const Divider(height: 18),
                _buildToolTile(
                  'rustc',
                  available: availability.rustc,
                  version: info.rustc.version,
                ),
                _buildToolTile(
                  'cargo',
                  available: availability.cargo,
                  version: info.cargo.version,
                ),
                _buildToolTile(
                  'rust-analyzer',
                  available: availability.analyzer,
                  version: info.rustAnalyzer.version,
                ),
                const Divider(height: 18),
                _buildInfoTile('Path', info.installPath, isPath: true),
                _buildInfoTile('Disk Usage', '${info.diskUsageMb} MB'),
              ],
            ),
      actions: [
        TextButton(onPressed: _openManager, child: const Text('Manage')),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }

  Widget _buildStatusRow(String label, String value, AppBadgeTone tone) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        AppStatusBadge(value, tone: tone),
      ],
    );
  }

  Widget _buildInfoTile(String label, String value, {bool isPath = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Colors.grey)),
          Text(
            value,
            style: TextStyle(
              fontSize: isPath ? 11 : 13,
              fontFamily: isPath ? 'monospace' : null,
              fontWeight: FontWeight.w500,
            ),
            maxLines: isPath ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  /// One tool of the toolchain: its version and an install entry when it is
  /// missing.
  ///
  /// A missing tool is not hidden: the row names it and leads to the manager
  /// that installs it.
  Widget _buildToolTile(
    String name, {
    required bool? available,
    required String? version,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final isFound = available == true;
    final isUsable = isFound && version != null;
    final status =
        version ??
        (available == null
            ? 'Checking…'
            : isFound
            ? 'Found, but it does not report a version'
            : 'Not installed');

    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      leading: Icon(
        isUsable
            ? Icons.check_circle_outline_rounded
            : (isFound
                  ? Icons.warning_amber_rounded
                  : Icons.error_outline_rounded),
        size: 18,
        color: isUsable
            ? context.semantics.success
            : (isFound
                  ? context.semantics.warning
                  : colorScheme.onSurfaceVariant),
      ),
      title: Text(name, style: const TextStyle(fontSize: 13)),
      subtitle: Text(
        status,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
      ),
      trailing: isUsable
          ? null
          : TextButton(onPressed: _openManager, child: const Text('Install')),
    );
  }
}
