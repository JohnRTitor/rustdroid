import 'dart:async';

import 'package:code_forge/code_forge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../src/rust/api/lsp.dart';
import '../../../core/theme/app_fonts.dart';
import '../../../core/widgets/material_ui_localizations.dart';
import '../controllers/editor_controller.dart';
import '../controllers/rustdroid_code_forge_controller.dart';
import '../../settings/controllers/settings_providers.dart';
import '../models/diagnostic_item.dart';
import '../models/editor_tab.dart';
import '../utils/editor_languages.dart';
import '../utils/editor_themes.dart';
import 'diagnostics/diagnostic_hover_popover.dart';
import 'navigation/references_sheet.dart';
import 'search/find_panel_widget.dart';

/// Embedded CodeForge native code editor view with syntax highlighting,
/// code folding, indentation guides, search & replace, pinch-to-zoom, and
/// floating tap-on-squiggly diagnostic / hover / quick-fix popover.
class CodeForgeView extends ConsumerStatefulWidget {
  /// The root of the project whose editor session is shown.
  final String projectRoot;

  final EditorTab tab;

  const CodeForgeView({
    super.key,
    required this.projectRoot,
    required this.tab,
  });

  @override
  ConsumerState<CodeForgeView> createState() => _CodeForgeViewState();
}

class _CodeForgeViewState extends ConsumerState<CodeForgeView>
    with AutomaticKeepAliveClientMixin {
  double _initialFontSize = 14.0;
  double? _initialPinchDistance;
  bool _isPinching = false;
  bool _showZoomBadge = false;
  Timer? _zoomBadgeTimer;
  final Map<int, Offset> _activePointers = <int, Offset>{};
  final Set<int> _pinchPointerIds = <int>{};
  Offset? _lastTapLocal;
  Offset? _popoverAnchorLocal;
  List<DiagnosticItem> _popoverDiagnostics = const <DiagnosticItem>[];
  LspHoverInfo? _popoverHover;
  List<LspCodeAction> _popoverActions = const <LspCodeAction>[];
  bool _popoverLoading = false;
  bool _showPopover = false;
  int _popoverLine = 1;
  int _popoverCol = 1;
  int _popoverSeq = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void didUpdateWidget(covariant CodeForgeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tab.path != widget.tab.path && _showPopover) {
      _dismissPopover();
    }
  }

  void _dismissPopover() {
    if (!_showPopover) return;
    _popoverSeq++;
    setState(() {
      _showPopover = false;
      _popoverDiagnostics = const <DiagnosticItem>[];
      _popoverHover = null;
      _popoverActions = const <LspCodeAction>[];
      _popoverLoading = false;
    });
  }

  (int line, int col) _lineColFromOffset(String text, int offset) {
    final safe = offset.clamp(0, text.length);
    var line = 1;
    var lastNl = -1;
    for (var i = 0; i < safe; i++) {
      if (text.codeUnitAt(i) == 0x0A) {
        line++;
        lastNl = i;
      }
    }
    return (line, safe - lastNl);
  }

  @override
  void dispose() {
    _zoomBadgeTimer?.cancel();
    super.dispose();
  }

  void _onPointerDown(PointerDownEvent event, double currentFontSize) {
    _activePointers[event.pointer] = event.position;
    if (_activePointers.length == 2) {
      final pts = _activePointers.values.toList(growable: false);
      final dist = (pts[0] - pts[1]).distance;
      if (dist > 0) {
        _initialPinchDistance = dist;
        _initialFontSize = currentFontSize;
        _zoomBadgeTimer?.cancel();
        _pinchPointerIds.addAll(_activePointers.keys);
        setState(() {
          _isPinching = true;
          _showZoomBadge = true;
        });
      }
    } else if (_isPinching) {
      _pinchPointerIds.add(event.pointer);
    }
  }

  void _onPointerMove(PointerMoveEvent event, EditorController controller) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.position;
    if (!_isPinching ||
        _activePointers.length != 2 ||
        _initialPinchDistance == null ||
        _initialPinchDistance! <= 0) {
      return;
    }
    final pts = _activePointers.values.toList(growable: false);
    final dist = (pts[0] - pts[1]).distance;
    final rawSize = _initialFontSize * (dist / _initialPinchDistance!);
    // Snap to 0.5 pt increments to prevent sub-pixel thrashing while zooming.
    final snapped = ((rawSize * 2).round() / 2).clamp(10.0, 36.0);
    if ((snapped - controller.fontSize).abs() >= 0.5) {
      controller.setFontSize(snapped);
    }
  }

  void _endPointer(int pointer, EditorController controller) {
    _activePointers.remove(pointer);
    if (_isPinching && _activePointers.length < 2) {
      _initialPinchDistance = null;
      final finalSize = controller.fontSize;
      setState(() => _isPinching = false);
      _zoomBadgeTimer?.cancel();
      _zoomBadgeTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _showZoomBadge = false);
      });
      try {
        ref
            .read(appearanceSettingsProvider.notifier)
            .setEditorFontSize(finalSize);
      } catch (_) {
        // Standalone widget tests may not mount settingsStoreProvider.
      }
    }
  }

  Future<void> _handlePointerUp(
    PointerUpEvent event,
    EditorController controller,
  ) async {
    final wasPinchPointer = _pinchPointerIds.remove(event.pointer);
    _endPointer(event.pointer, controller);
    if (wasPinchPointer) return;
    _lastTapLocal = event.localPosition;
  }

  void _handleTapPosition(int zeroLine, int zeroCol, Offset localPosition) {
    _lastTapLocal = localPosition;
    if (!widget.tab.isRust || !widget.tab.hasController) return;
    final line = zeroLine + 1;
    final col = zeroCol + 1;
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final hits = controller.diagnosticsAtPosition(line, col);
    if (hits.isEmpty) {
      if (_showPopover) _dismissPopover();
      return;
    }
    unawaited(_openPopoverAt(localPosition, line, col, hits));
  }

  Future<void> _handleLongPress() async {
    if (!widget.tab.isRust || !widget.tab.hasController) return;
    final ctrl = widget.tab.controller;
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final offset = ctrl.selection.extentOffset.clamp(0, ctrl.length);
    final (line, col) = _lineColFromOffset(ctrl.text, offset);
    final hits = controller.diagnosticsAtPosition(line, col);
    final anchor = _lastTapLocal ?? const Offset(24, 120);
    unawaited(_openPopoverAt(anchor, line, col, hits));
  }

  Future<void> _openPopoverAt(
    Offset localAnchor,
    int line,
    int col,
    List<DiagnosticItem> diagnostics,
  ) async {
    final seq = ++_popoverSeq;
    setState(() {
      _showPopover = true;
      _popoverAnchorLocal = localAnchor;
      _popoverLine = line;
      _popoverCol = col;
      _popoverDiagnostics = diagnostics;
      _popoverHover = null;
      _popoverActions = const <LspCodeAction>[];
      _popoverLoading = true;
    });

    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final results = await Future.wait<Object?>([
      controller.fetchHover(line, col),
      controller.fetchCodeActions(diagnostics, line, col),
    ]);
    if (!mounted || seq != _popoverSeq) return;
    setState(() {
      _popoverHover = results[0] as LspHoverInfo?;
      _popoverActions = results[1] as List<LspCodeAction>;
      _popoverLoading = false;
    });
  }

  Future<void> _applyAction(LspCodeAction action) async {
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final ok = await controller.applyCodeAction(action);
    if (!mounted) return;
    _dismissPopover();
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not apply the quick fix.')),
      );
    }
  }

  Future<void> _goToDefinition() async {
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final locs = await controller.fetchDefinitions(_popoverLine, _popoverCol);
    if (!mounted) return;
    _dismissPopover();
    if (locs.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No definition found.')));
      return;
    }
    if (locs.length == 1) {
      await controller.openLocation(locs.first);
    } else {
      await ReferencesSheet.show(
        context,
        title: 'Definitions',
        locations: locs,
        onSelectLocation: controller.openLocation,
      );
    }
  }

  Future<void> _findReferences() async {
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final locs = await controller.fetchReferences(_popoverLine, _popoverCol);
    if (!mounted) return;
    _dismissPopover();
    await ReferencesSheet.show(
      context,
      title: 'References',
      locations: locs,
      onSelectLocation: controller.openLocation,
    );
  }

  Future<void> _renameSymbol() async {
    final textCtrl = TextEditingController();
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Symbol'),
        content: TextField(
          controller: textCtrl,
          autofocus: true,
          style: monoStyle(fontSize: 13),
          decoration: const InputDecoration(
            labelText: 'New name',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textCtrl.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    textCtrl.dispose();
    if (newName == null || newName.trim().isEmpty || !mounted) return;
    final controller = ref.read(
      editorControllerProvider(widget.projectRoot).notifier,
    );
    final ok = await controller.renameSymbol(
      _popoverLine,
      _popoverCol,
      newName,
    );
    if (!mounted) return;
    _dismissPopover();
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not rename symbol.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final provider = editorControllerProvider(widget.projectRoot);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final highlightWhitespace = state.features['highlightWhitespace'] ?? true;
    final editorTheme = EditorThemes.getTheme(
      state.currentTheme,
      trailingWhitespaceColor: highlightWhitespace
          ? colorScheme.error.withValues(alpha: 0.28)
          : null,
    );
    final languageMode = highlightWhitespace
        ? EditorLanguages.withTrailingWhitespace(widget.tab.languageMode)
        : widget.tab.languageMode;

    final lineWrap = state.features['lineWrap'] ?? false;
    final enableFolding = state.features['codeFolding'] ?? true;
    final enableGuideLines = state.features['indentLineStatus'] ?? true;
    final enableGutter = state.features['lineNumbers'] ?? true;
    final enableSuggestions = state.features['autocompletion'] ?? true;
    final bracketMatching = state.features['bracketMatching'] ?? true;
    final activeLine = state.features['activeLine'] ?? true;
    final autoCloseBrackets = state.features['autoCloseBrackets'] ?? true;
    final lspReady = widget.tab.isRust && state.lspStatus.isReady;
    if (widget.tab.hasController &&
        widget.tab.controller is RustDroidCodeForgeController) {
      final rdCtrl = widget.tab.controller as RustDroidCodeForgeController;
      rdCtrl
        ..onSaveRequested = () {
          unawaited(controller.saveCurrentFile());
        }
        ..onCompletionsRequested = widget.tab.isRust
            ? () {
                unawaited(controller.triggerCompletionsAtCursor());
              }
            : null
        ..onCodeActionRequested = widget.tab.isRust
            ? () {
                unawaited(_handleLongPress());
              }
            : null;
    }
    // Rust tabs use rust-analyzer completions pushed via `suggestionsNotifier`.
    // Disabling `code_forge`'s local word-bag scraper stops it from
    // suggesting typos typed in the buffer (e.g. `prfintln!`).
    final enableLocalWordBag = enableSuggestions && !widget.tab.isRust;

    return LayoutBuilder(
      builder: (context, constraints) {
        final anchor = _popoverAnchorLocal ?? const Offset(24, 120);
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        final popoverLeft = (anchor.dx - 24).clamp(
          8.0,
          (maxW - 368).clamp(8.0, maxW),
        );
        final showAbove = anchor.dy > maxH * 0.52;
        final popoverTop = showAbove
            ? (anchor.dy - 240).clamp(8.0, maxH - 80)
            : (anchor.dy + 24).clamp(8.0, (maxH - 180).clamp(8.0, maxH));

        return Stack(
          children: [
            Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) => _onPointerDown(e, state.fontSize),
              onPointerMove: (e) => _onPointerMove(e, controller),
              onPointerUp: (e) => _handlePointerUp(e, controller),
              onPointerCancel: (e) {
                _pinchPointerIds.remove(e.pointer);
                _endPointer(e.pointer, controller);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPress: _handleLongPress,
                child: ColoredBox(
                  color: EditorThemes.getBackgroundColor(state.currentTheme),
                  child: MaterialUiLocalizations(
                    child: CodeForge(
                      key: ValueKey(
                        '${widget.tab.path}:${widget.tab.language}',
                      ),
                      controller: widget.tab.controller,
                      undoController: widget.tab.undoRedoController,
                      findController: widget.tab.findController,
                      language: languageMode,
                      customCodeSnippets: widget.tab.customSnippets,
                      tabSize: 4,
                      onTapPosition: _handleTapPosition,
                      verticalScrollPhysics: _isPinching
                          ? const NeverScrollableScrollPhysics()
                          : const ClampingScrollPhysics(),
                      codeForgeFeatures: CodeForgeFeatures(
                        lineWrap: lineWrap,
                        enableFolding: enableFolding,
                        enableGuideLines: enableGuideLines,
                        enableGutter: enableGutter,
                        // The minimap covers a part of a phone screen and
                        // repaints the whole document: it is off by default.
                        enableMinimap: false,
                        enableLocalSuggestions: enableLocalWordBag,
                        // Android IME predictive text suggests/autocorrects
                        // code tokens (including typos like `prfintln!`), so
                        // keep it off in code.
                        enableKeyboardSuggestions: false,
                        enableBracketPairMatching: bracketMatching,
                        autoCloseBrackets: autoCloseBrackets,
                      ),
                      lspSuggestionBuilder: (context, item, isSelected) {
                        final displayLabel = item.label;
                        final detail = item.completionItem['detail'] as String?;
                        final fg = isSelected
                            ? Colors.white
                            : colorScheme.onSurface;
                        final muted = isSelected
                            ? Colors.white70
                            : colorScheme.onSurfaceVariant;
                        return Row(
                          children: [
                            item.icon,
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: Text(
                                displayLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: monoStyle(fontSize: 12, color: fg),
                              ),
                            ),
                            if (detail != null && detail.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Flexible(
                                flex: 2,
                                child: Text(
                                  detail,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.right,
                                  style: monoStyle(
                                    fontSize: 10.5,
                                    color: muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                      editorTheme: editorTheme,
                      codeForgeStyling: CodeForgeStyling(
                        gutterStyle: GutterStyle(
                          activeLineNumberColor: activeLine
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant.withValues(
                                  alpha: 0.6,
                                ),
                        ),
                        textStyle: monoStyle(
                          fontSize: state.fontSize,
                          fontFamily: state.fontFamily,
                        ),
                        selectionStyle: CodeSelectionStyle(
                          selectionColor: colorScheme.primary.withValues(
                            alpha: 0.35,
                          ),
                          cursorBubbleColor: colorScheme.primary,
                          cursorBlinkEnabled: true,
                          cursorBlinkInterval: const Duration(seconds: 2),
                          activeLineHighlightColor: activeLine
                              ? colorScheme.onSurface.withValues(
                                  alpha:
                                      EditorThemes.isDarkTheme(
                                        state.currentTheme,
                                      )
                                      ? 0.055
                                      : 0.045,
                                )
                              : null,
                          documentHighlightColor: colorScheme.primary
                              .withValues(alpha: 0.18),
                        ),
                        diagnosticStyle: DiagnosticStyle(
                          errorColor: colorScheme.error,
                          warningColor: const Color(0xFFD29922),
                          infoColor: colorScheme.primary,
                          hintColor: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        bracketPairStyle: EditorThemes.getBracketPairStyle(
                          state.currentTheme,
                          accentColor: colorScheme.primary,
                        ),
                        matchedWordStyle: const MatchedWordStyle(
                          currentMatchStyle: TextStyle(
                            backgroundColor: Color(0xFFFFA726),
                          ),
                          otherMatchStyle: TextStyle(
                            backgroundColor: Color(0x55FFFF00),
                          ),
                        ),
                      ),
                      finderBuilder: (context, findController) {
                        return FindPanelWidget(
                          controller: findController,
                          onClose: () {},
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _showZoomBadge ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest.withValues(
                          alpha: 0.92,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: Text(
                        '${state.fontSize.toStringAsFixed(state.fontSize.truncateToDouble() == state.fontSize ? 0 : 1)} pt',
                        style: monoStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_showPopover)
              Positioned(
                left: popoverLeft,
                top: popoverTop,
                child: DiagnosticHoverPopover(
                  diagnostics: _popoverDiagnostics,
                  hoverInfo: _popoverHover,
                  codeActions: _popoverActions,
                  isLoadingDetails: _popoverLoading,
                  onDismiss: _dismissPopover,
                  onApplyCodeAction: lspReady ? _applyAction : null,
                  onGoToDefinition: lspReady ? _goToDefinition : null,
                  onFindReferences: lspReady ? _findReferences : null,
                  onRenameSymbol: lspReady ? _renameSymbol : null,
                ),
              ),
          ],
        );
      },
    );
  }
}
