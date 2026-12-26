import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../../../core/mascot/crab_painter.dart';
import '../../../../core/mascot/crab_state.dart';
import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/ui/app_empty_state.dart';

class CommandPaletteAction {
  final String id;
  final String title;
  final String category;
  final IconData icon;
  final VoidCallback onExecute;
  final String? shortcut;

  /// Optional concise description shown beneath the command title and matched
  /// by the palette search filter.
  final String? description;

  /// Whether the command can be executed right now.
  ///
  /// Disabled commands are rendered dimmed and cannot be triggered. This is
  /// used for actions that are temporarily unavailable, e.g. the language
  /// server commands while a restart is still running.
  final bool enabled;

  /// Why the command is disabled, shown under its title.
  ///
  /// It is only rendered when [enabled] is false: a disabled command without
  /// a reason is a dead end for the user.
  final String? disabledReason;

  /// Runs instead of the command when the disabled entry is tapped.
  ///
  /// It is the way out of the disabled state (opening the toolchain manager
  /// for a missing tool); a disabled entry without it is not tappable.
  final VoidCallback? onDisabledTap;

  const CommandPaletteAction({
    required this.id,
    required this.title,
    required this.category,
    required this.icon,
    required this.onExecute,
    this.shortcut,
    this.description,
    this.enabled = true,
    this.disabledReason,
    this.onDisabledTap,
  });
}

/// Quick action command launcher (Command Palette) for RustDroid IDE.
class CommandPaletteDialog extends StatefulWidget {
  final List<CommandPaletteAction> actions;

  const CommandPaletteDialog({super.key, required this.actions});

  static Future<void> show({
    required BuildContext context,
    required List<CommandPaletteAction> actions,
  }) {
    return showDialog(
      context: context,
      builder: (ctx) => CommandPaletteDialog(actions: actions),
    );
  }

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<CommandPaletteAction> get _filteredActions {
    if (_query.trim().isEmpty) return widget.actions;
    final q = _query.toLowerCase().trim();
    return widget.actions.where((a) {
      return a.title.toLowerCase().contains(q) ||
          a.category.toLowerCase().contains(q) ||
          (a.description?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final actions = _filteredActions;

    final semantics = context.semantics;
    Color getCategoryColor(String cat) {
      switch (cat.toLowerCase()) {
        case 'cargo':
          return colorScheme.primary;
        case 'git':
          return semantics.purple;
        case 'editor':
          return semantics.info;
        case 'terminal':
          return semantics.success;
        case 'appearance':
          return semantics.pin;
        case 'fun':
          return const Color(0xFFE06D53);
        default:
          return colorScheme.primary;
      }
    }

    return Dialog(
      alignment: Alignment.topCenter,
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.only(top: 50, left: 16, right: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Material(
            color: colorScheme.surface.withValues(alpha: 0.94),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: colorScheme.primary.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Search Input Header
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      style: const TextStyle(fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'Type a command or search...',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: colorScheme.primary,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                              )
                            : null,
                        isDense: true,
                        filled: true,
                        fillColor: colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.5),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.3,
                            ),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: colorScheme.outlineVariant.withValues(
                              alpha: 0.3,
                            ),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide(
                            color: colorScheme.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                      onChanged: (val) => setState(() => _query = val),
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: colorScheme.outlineVariant.withValues(alpha: 0.2),
                  ),

                  // Command list
                  Expanded(
                    child: actions.isEmpty
                        ? AppEmptyState(
                            icon: Icons.search_off_rounded,
                            illustration: const CrabMascot(
                              state: CrabState.failed,
                              size: 46,
                              animate: false,
                            ),
                            title: 'No matching commands found.',
                            subtitle: 'Try ":crab", ":retro", or ":aquarium".',
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            itemCount: actions.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: colorScheme.outlineVariant.withValues(
                                alpha: 0.1,
                              ),
                            ),
                            itemBuilder: (context, index) {
                              final cmd = actions[index];
                              final catColor = getCategoryColor(cmd.category);
                              final badgeColor = cmd.enabled
                                  ? catColor
                                  : catColor.withValues(alpha: 0.45);

                              return ListTile(
                                enabled: cmd.enabled,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 4,
                                ),
                                leading: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: badgeColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(
                                    cmd.icon,
                                    size: 18,
                                    color: badgeColor,
                                  ),
                                ),
                                title: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: badgeColor.withValues(
                                          alpha: 0.12,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        '${cmd.category}: ',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: badgeColor,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        cmd.title,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w500,
                                          fontSize: 13,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle:
                                    !cmd.enabled && cmd.disabledReason != null
                                    ? Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              cmd.disabledReason!,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                          if (cmd.onDisabledTap != null)
                                            TextButton(
                                              onPressed: () {
                                                Navigator.pop(context);
                                                cmd.onDisabledTap!();
                                              },
                                              child: const Text('Set up'),
                                            ),
                                        ],
                                      )
                                    : (cmd.description != null &&
                                              cmd.description!.isNotEmpty
                                          ? Text(
                                              cmd.description!,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            )
                                          : null),
                                trailing: cmd.shortcut != null
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: colorScheme
                                              .surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          border: Border.all(
                                            color: colorScheme.outlineVariant
                                                .withValues(alpha: 0.3),
                                          ),
                                        ),
                                        child: Text(
                                          cmd.shortcut!,
                                          style: monoStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: colorScheme.outline,
                                          ),
                                        ),
                                      )
                                    : null,
                                onTap: cmd.enabled
                                    ? () {
                                        Navigator.pop(context);
                                        cmd.onExecute();
                                      }
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
