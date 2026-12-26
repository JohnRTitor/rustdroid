import 'package:code_forge/code_forge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_ui_metrics.dart';

const double _kFindRowHeight = 46;
const double _kReplacePanelExtra = 46;
const double _kFindIconSize = 20;
const double _kFindInputFontSize = 14;
const double _kFindResultFontSize = 11.5;

/// Responsive mobile-first Search & Replace panel embedded inside CodeForge.
class FindPanelWidget extends StatelessWidget implements PreferredSizeWidget {
  final FindController controller;
  final VoidCallback? onClose;

  const FindPanelWidget({super.key, required this.controller, this.onClose});

  @override
  Size get preferredSize => Size(
    double.infinity,
    !controller.isActive
        ? 0
        : (controller.isReplaceMode
                  ? _kFindRowHeight * 2 + _kReplacePanelExtra
                  : _kFindRowHeight * 2) +
              12,
  );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, child) {
        if (!controller.isActive) {
          return const SizedBox.shrink();
        }

        final colorScheme = Theme.of(context).colorScheme;
        final ui = context.ui;
        final screenWidth = MediaQuery.sizeOf(context).width;
        final panelWidth = (screenWidth - 16).clamp(240.0, 480.0);
        final isLeft = ui.handedness.isLeft;

        final toggleChevron = IconButton(
          icon: Icon(
            controller.isReplaceMode
                ? Icons.keyboard_arrow_down_rounded
                : Icons.keyboard_arrow_right_rounded,
            color: colorScheme.onSurfaceVariant,
            size: ui.iconSize + 2,
          ),
          constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
          tooltip: 'Toggle Replace',
          onPressed: controller.toggleReplaceMode,
        );

        final bodyColumn = Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildFindInputRow(context),
              _buildFindControlsRow(context),
              if (controller.isReplaceMode) _buildReplaceRow(context),
            ],
          ),
        );

        return Align(
          alignment: isLeft ? Alignment.topLeft : Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            child: Focus(
              canRequestFocus: false,
              onKeyEvent: (node, event) {
                if (event.logicalKey == LogicalKeyboardKey.escape) {
                  controller.isActive = false;
                  onClose?.call();
                  return KeyEventResult.handled;
                }
                if (event.logicalKey == LogicalKeyboardKey.tab &&
                    controller.isReplaceMode &&
                    controller.findInputFocusNode.hasFocus) {
                  controller.replaceInputFocusNode.requestFocus();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Container(
                width: panelWidth,
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colorScheme.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: isLeft
                      ? [toggleChevron, bodyColumn]
                      : [bodyColumn, toggleChevron],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFindInputRow(BuildContext context) {
    return SizedBox(
      height: _kFindRowHeight,
      child: _buildTextField(
        context: context,
        focusNode: controller.findInputFocusNode,
        controller: controller.findInputController,
        hintText: 'Find in file',
        onSubmit: (_) {
          if (controller.matchCount > 0) controller.next();
        },
      ),
    );
  }

  Widget _buildFindControlsRow(BuildContext context) {
    return SizedBox(
      height: _kFindRowHeight - 2,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _buildTogglePill(
              context: context,
              text: 'Aa',
              tooltip: 'Match Case',
              checked: controller.caseSensitive,
              onPressed: controller.toggleCaseSensitive,
            ),
            const SizedBox(width: 4),
            _buildTogglePill(
              context: context,
              text: 'W',
              tooltip: 'Match Whole Word',
              checked: controller.matchWholeWord,
              onPressed: controller.toggleMatchWholeWord,
            ),
            const SizedBox(width: 4),
            _buildTogglePill(
              context: context,
              text: '.*',
              tooltip: 'Use Regular Expression',
              checked: controller.isRegex,
              onPressed: controller.toggleRegex,
            ),
            const SizedBox(width: 8),
            _buildResultText(context),
            const SizedBox(width: 4),
            _buildIconButton(
              context,
              icon: Icons.arrow_upward_rounded,
              tooltip: 'Previous (Shift+Enter)',
              onPressed: controller.matchCount == 0
                  ? null
                  : controller.previous,
            ),
            _buildIconButton(
              context,
              icon: Icons.arrow_downward_rounded,
              tooltip: 'Next (Enter)',
              onPressed: controller.matchCount == 0 ? null : controller.next,
            ),
            _buildIconButton(
              context,
              icon: Icons.close_rounded,
              tooltip: 'Close (Escape)',
              onPressed: () {
                controller.toggleActive();
                onClose?.call();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReplaceRow(BuildContext context) {
    return SizedBox(
      height: _kReplacePanelExtra,
      child: Row(
        children: [
          Expanded(
            child: _buildTextField(
              context: context,
              focusNode: controller.replaceInputFocusNode,
              controller: controller.replaceInputController,
              hintText: 'Replace with',
              onSubmit: (_) {
                controller.replace();
                controller.replaceInputFocusNode.requestFocus();
              },
            ),
          ),
          _buildIconButton(
            context,
            icon: Icons.done_rounded,
            tooltip: 'Replace',
            onPressed: controller.matchCount == 0 ? null : controller.replace,
          ),
          _buildIconButton(
            context,
            icon: Icons.done_all_rounded,
            tooltip: 'Replace All',
            onPressed: controller.matchCount == 0
                ? null
                : controller.replaceAll,
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required BuildContext context,
    required TextEditingController controller,
    required FocusNode focusNode,
    String? hintText,
    ValueChanged<String>? onSubmit,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: TextField(
        controller: controller,
        maxLines: 1,
        focusNode: focusNode,
        autofocus: false,
        style: TextStyle(
          fontSize: _kFindInputFontSize,
          color: colorScheme.onSurface,
        ),
        onSubmitted: onSubmit,
        decoration: InputDecoration(
          filled: true,
          fillColor: colorScheme.surfaceContainerLowest,
          hintText: hintText,
          hintStyle: TextStyle(
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            fontSize: _kFindInputFontSize,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 8,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(color: colorScheme.outlineVariant),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: BorderSide(width: 1.4, color: colorScheme.primary),
          ),
        ),
      ),
    );
  }

  Widget _buildTogglePill({
    required BuildContext context,
    required String text,
    required String tooltip,
    required bool checked,
    required VoidCallback onPressed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: checked
            ? colorScheme.primary.withValues(alpha: 0.18)
            : colorScheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(7),
          side: BorderSide(
            color: checked ? colorScheme.primary : colorScheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 36, minHeight: 34),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: checked
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIconButton(
    BuildContext context, {
    required IconData icon,
    VoidCallback? onPressed,
    String? tooltip,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      icon: Icon(
        icon,
        size: _kFindIconSize,
        color: onPressed != null
            ? colorScheme.onSurface
            : colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
      ),
    );
  }

  Widget _buildResultText(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasMatch = controller.matchCount > 0;
    final text = hasMatch
        ? '${controller.currentMatchIndex + 1}/${controller.matchCount}'
        : 'No match';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: _kFindResultFontSize,
          fontWeight: FontWeight.w600,
          color: hasMatch ? colorScheme.onSurfaceVariant : colorScheme.error,
        ),
      ),
    );
  }
}
