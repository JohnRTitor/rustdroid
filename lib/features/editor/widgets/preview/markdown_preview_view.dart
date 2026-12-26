import 'package:material_ui/material_ui.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../../../core/theme/app_fonts.dart';
import '../../../../core/theme/app_ui_metrics.dart';
import '../../../../src/rust/api/editor.dart' as editor_api;
import '../../../../src/rust/editor/markdown_toc.dart';
import '../../utils/editor_themes.dart';

/// Native Flutter Markdown live preview powered by flutter_markdown_plus with
/// synchronized themes and syntax-aware code blocks.
///
/// It is completely WebView-free.
class MarkdownPreviewView extends StatelessWidget {
  final String content;
  final String themeName;

  const MarkdownPreviewView({
    super.key,
    required this.content,
    required this.themeName,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark =
        theme.brightness == Brightness.dark ||
        !themeName.toLowerCase().contains('light');

    final editorTheme = EditorThemes.getTheme(themeName);
    final bgColor = EditorThemes.getBackgroundColor(themeName);
    final textColor = colorScheme.onSurface;
    final headingColor = colorScheme.onSurface;
    final codeBackground =
        editorTheme['root']?.backgroundColor ??
        colorScheme.surfaceContainerHighest;

    return Container(
      color: bgColor,
      width: double.infinity,
      height: double.infinity,
      child: content.trim().isEmpty
          ? Center(
              child: Text(
                'Empty Markdown file',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.outline,
                ),
              ),
            )
          : Stack(
              children: [
                Markdown(
                  data: content,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  selectable: true,
                  styleSheet: _styleSheet(
                    theme,
                    isDark,
                    headingColor,
                    textColor,
                    codeBackground,
                  ),
                ),
                Positioned(
                  bottom: 12,
                  left: context.ui.handedness.isLeft ? 12 : null,
                  right: context.ui.handedness.isLeft ? null : 12,
                  child: _TocButton(content: content),
                ),
              ],
            ),
    );
  }

  /// The style of the rendered Markdown.
  MarkdownStyleSheet _styleSheet(
    ThemeData theme,
    bool isDark,
    Color headingColor,
    Color textColor,
    Color codeBackground,
  ) {
    final colorScheme = theme.colorScheme;
    return MarkdownStyleSheet(
      p:
          theme.textTheme.bodyMedium?.copyWith(
            fontSize: 14.5,
            height: 1.6,
            color: textColor,
          ) ??
          TextStyle(fontSize: 14.5, height: 1.6, color: textColor),
      h1:
          theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: headingColor,
          ) ??
          TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: headingColor,
          ),
      h2:
          theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.bold,
            color: headingColor,
          ) ??
          TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: headingColor,
          ),
      h3:
          theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w600,
            color: headingColor,
          ) ??
          TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: headingColor,
          ),
      code: monoStyle(
        fontSize: 12.5,
        color: colorScheme.primary,
        textStyle: TextStyle(
          background: Paint()..color = colorScheme.surfaceContainerLow,
        ),
      ),
      codeblockPadding: const EdgeInsets.all(12),
      codeblockDecoration: BoxDecoration(
        color: codeBackground,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.3),
          width: 0.8,
        ),
      ),
      blockquoteDecoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        border: Border(left: BorderSide(color: colorScheme.primary, width: 3)),
      ),
      blockquotePadding: const EdgeInsets.all(12),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colorScheme.outlineVariant)),
      ),
    );
  }
}

/// The button that opens the table of contents of the document.
///
/// The headings are extracted by the Rust core with `pulldown-cmark`, so a
/// `#` inside a fenced code block is not listed. The button is hidden when the
/// native core is unavailable (for example in a widget test).
class _TocButton extends StatefulWidget {
  const _TocButton({required this.content});

  final String content;

  @override
  State<_TocButton> createState() => _TocButtonState();
}

class _TocButtonState extends State<_TocButton> {
  List<MarkdownHeading>? _headings;

  @override
  void didUpdateWidget(covariant _TocButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The document changed: the outline is extracted again lazily.
    if (oldWidget.content != widget.content) _headings = null;
  }

  /// The headings of the document, empty when the native core is missing.
  ///
  /// The result is cached: the preview is rebuilt on every cursor move of the
  /// editor, a repeated parse of a large document would be wasted work.
  List<MarkdownHeading> _headingsOf() {
    final List<MarkdownHeading>? cached = _headings;
    if (cached != null) return cached;
    List<MarkdownHeading> headings;
    try {
      headings = editor_api.markdownToc(markdown: widget.content);
    } catch (_) {
      headings = const <MarkdownHeading>[];
    }
    _headings = headings;
    return headings;
  }

  @override
  Widget build(BuildContext context) {
    final List<MarkdownHeading> headings = _headingsOf();
    if (headings.isEmpty) return const SizedBox.shrink();

    final ui = context.ui;
    return Material(
      elevation: 3,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showToc(context, headings),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: ui.minTouchTarget - 4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.toc_rounded, size: ui.iconSize),
                const SizedBox(width: 6),
                Text(
                  'TOC',
                  style: TextStyle(
                    fontSize: ui.labelFontSize,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showToc(BuildContext context, List<MarkdownHeading> headings) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: headings.length,
          itemBuilder: (context, index) {
            final MarkdownHeading heading = headings[index];
            return ListTile(
              dense: true,
              contentPadding: EdgeInsets.only(
                left: 16.0 + (heading.level - 1).clamp(0, 5) * 16.0,
                right: 16,
              ),
              leading: Text(
                heading.level.toString(),
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                ),
              ),
              title: Text(
                heading.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: heading.level <= 2
                      ? FontWeight.w600
                      : FontWeight.normal,
                ),
              ),
              subtitle: Text('Line ${heading.line}'),
            );
          },
        ),
      ),
    );
  }
}
