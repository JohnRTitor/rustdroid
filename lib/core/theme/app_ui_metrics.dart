import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Global UI density / touch-target preset.
enum AppUiSize {
  compact('compact', 'Compact', '40 dp targets · more code on screen'),
  comfortable(
    'comfortable',
    'Comfortable',
    '48 dp targets · balanced for phones',
  ),
  large('large', 'Large', '54 dp targets · extra room for thumbs');

  const AppUiSize(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  static AppUiSize fromStorage(String raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return AppUiSize.comfortable;
  }
}

/// Layout preset for the editor accessory bar (`SymbolBar`).
enum EditorBarLayout {
  unified(
    'unified',
    'Unified Row',
    'Single scrollable row with pinned thumb actions',
  ),
  splitActionsTop(
    'split_actions_top',
    'Split (Actions Top)',
    'LSP & editor actions above the symbols row',
  ),
  splitSymbolsTop(
    'split_symbols_top',
    'Split (Symbols Top)',
    'Symbols row above thumb-reachable actions',
  ),
  thumbDock(
    'thumb_dock',
    'Thumb Dock',
    'Full-width symbols with an expandable action grid',
  );

  const EditorBarLayout(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  static EditorBarLayout fromStorage(String raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return EditorBarLayout.splitSymbolsTop;
  }
}

/// Layout preset for the terminal virtual extra-keys bar.
enum TerminalKeysLayout {
  singleRow('single_row', 'Single Row', 'Scrollable horizontal key strip'),
  twoRow('two_row', 'Two-Row Grid', 'All 11 keys visible without scrolling');

  const TerminalKeysLayout(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  static TerminalKeysLayout fromStorage(String raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return TerminalKeysLayout.twoRow;
  }
}

/// Dominant thumb reach bias for pinned actions, dock triggers, and key order.
enum AppHandedness {
  left('left', 'Left-handed', 'Primary controls anchored on the left edge'),
  right('right', 'Right-handed', 'Primary controls anchored on the right edge');

  const AppHandedness(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  bool get isLeft => this == AppHandedness.left;

  static AppHandedness fromStorage(String raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return AppHandedness.right;
  }
}

/// Display mode of the editor status footer bar.
enum StatusFooterMode {
  normal('normal', 'Normal', 'Spacious tappable status pills'),
  compact('compact', 'Compact', 'Slim bar keeping full horizontal info'),
  hidden('hidden', 'Hidden', 'Maximize vertical code viewport');

  const StatusFooterMode(this.storageKey, this.label, this.description);

  final String storageKey;
  final String label;
  final String description;

  static StatusFooterMode fromStorage(String raw) {
    for (final value in values) {
      if (value.storageKey == raw) return value;
    }
    return StatusFooterMode.normal;
  }
}

/// Theme extension carrying responsive mobile dimensions, bar layouts,
/// handedness bias, and status footer configuration.
@immutable
class AppUiMetrics extends ThemeExtension<AppUiMetrics> {
  const AppUiMetrics({
    required this.uiSize,
    required this.editorBarLayout,
    required this.editorBarHeightOverride,
    required this.terminalKeysLayout,
    required this.terminalBarHeightOverride,
    required this.handedness,
    required this.statusFooterMode,
    required this.footerShowDiagnostics,
    required this.footerShowCursor,
    required this.footerShowEncoding,
    required this.footerShowLsp,
    required this.footerShowLanguage,
    required this.minTouchTarget,
    required this.appBarHeight,
    required this.bottomNavHeight,
    required this.tabBarHeight,
    required this.baseSymbolBarRowHeight,
    required this.baseTerminalBarRowHeight,
    required this.normalStatusFooterHeight,
    required this.compactStatusFooterHeight,
    required this.listRowVerticalPadding,
    required this.treeRowMinHeight,
    required this.iconSize,
    required this.keyFontSize,
    required this.labelFontSize,
    required this.sheetMaxHeightFraction,
    required this.switchScale,
    required this.chipMinHeight,
    required this.keyGap,
    required this.barHorizontalPadding,
    required this.drawerHandleHeight,
  });

  /// Minimum explicit bar height allowed by the Settings slider.
  static const double minBarHeight = 36.0;

  /// Maximum explicit bar height allowed by the Settings slider.
  static const double maxBarHeight = 72.0;

  /// Sentinel stored when bar height tracks the active [AppUiSize] preset.
  static const double autoBarHeight = 0.0;

  final AppUiSize uiSize;
  final EditorBarLayout editorBarLayout;
  final double editorBarHeightOverride;
  final TerminalKeysLayout terminalKeysLayout;
  final double terminalBarHeightOverride;
  final AppHandedness handedness;
  final StatusFooterMode statusFooterMode;
  final bool footerShowDiagnostics;
  final bool footerShowCursor;
  final bool footerShowEncoding;
  final bool footerShowLsp;
  final bool footerShowLanguage;

  final double minTouchTarget;
  final double appBarHeight;
  final double bottomNavHeight;
  final double tabBarHeight;
  final double baseSymbolBarRowHeight;
  final double baseTerminalBarRowHeight;
  final double normalStatusFooterHeight;
  final double compactStatusFooterHeight;
  final double listRowVerticalPadding;
  final double treeRowMinHeight;
  final double iconSize;
  final double keyFontSize;
  final double labelFontSize;
  final double sheetMaxHeightFraction;
  final double switchScale;
  final double chipMinHeight;
  final double keyGap;
  final double barHorizontalPadding;
  final double drawerHandleHeight;

  /// Resolved single-row height of the editor accessory bar.
  double get editorBarRowHeight => editorBarHeightOverride > 0
      ? editorBarHeightOverride.clamp(minBarHeight, maxBarHeight)
      : baseSymbolBarRowHeight;

  /// Resolved single-row height of the terminal extra-keys bar.
  double get terminalBarRowHeight => terminalBarHeightOverride > 0
      ? terminalBarHeightOverride.clamp(minBarHeight, maxBarHeight)
      : baseTerminalBarRowHeight;

  /// Resolved height of the editor status footer (`0` when hidden).
  double get statusFooterHeight => switch (statusFooterMode) {
    StatusFooterMode.normal => normalStatusFooterHeight,
    StatusFooterMode.compact => compactStatusFooterHeight,
    StatusFooterMode.hidden => 0,
  };

  /// Whether at least one status footer pill is configured visible.
  bool get hasAnyFooterItem =>
      footerShowDiagnostics ||
      footerShowCursor ||
      footerShowEncoding ||
      footerShowLsp ||
      footerShowLanguage;

  /// Whether the status footer should render at all.
  bool get showStatusFooter =>
      statusFooterMode != StatusFooterMode.hidden && hasAnyFooterItem;

  /// Builds metrics for [uiSize] with optional bar layout / override settings.
  factory AppUiMetrics.fromSettings({
    AppUiSize uiSize = AppUiSize.comfortable,
    EditorBarLayout editorBarLayout = EditorBarLayout.splitSymbolsTop,
    double editorBarHeightOverride = autoBarHeight,
    TerminalKeysLayout terminalKeysLayout = TerminalKeysLayout.twoRow,
    double terminalBarHeightOverride = autoBarHeight,
    AppHandedness handedness = AppHandedness.right,
    StatusFooterMode statusFooterMode = StatusFooterMode.normal,
    bool footerShowDiagnostics = true,
    bool footerShowCursor = true,
    bool footerShowEncoding = true,
    bool footerShowLsp = true,
    bool footerShowLanguage = true,
  }) {
    return switch (uiSize) {
      AppUiSize.compact => AppUiMetrics(
        uiSize: uiSize,
        editorBarLayout: editorBarLayout,
        editorBarHeightOverride: editorBarHeightOverride,
        terminalKeysLayout: terminalKeysLayout,
        terminalBarHeightOverride: terminalBarHeightOverride,
        handedness: handedness,
        statusFooterMode: statusFooterMode,
        footerShowDiagnostics: footerShowDiagnostics,
        footerShowCursor: footerShowCursor,
        footerShowEncoding: footerShowEncoding,
        footerShowLsp: footerShowLsp,
        footerShowLanguage: footerShowLanguage,
        minTouchTarget: 40,
        appBarHeight: 50,
        bottomNavHeight: 58,
        tabBarHeight: 40,
        baseSymbolBarRowHeight: 40,
        baseTerminalBarRowHeight: 40,
        normalStatusFooterHeight: 28,
        compactStatusFooterHeight: 24,
        listRowVerticalPadding: 10,
        treeRowMinHeight: 38,
        iconSize: 18,
        keyFontSize: 12,
        labelFontSize: 11,
        sheetMaxHeightFraction: 0.65,
        switchScale: 0.85,
        chipMinHeight: 32,
        keyGap: 4,
        barHorizontalPadding: 6,
        drawerHandleHeight: 22,
      ),
      AppUiSize.comfortable => AppUiMetrics(
        uiSize: uiSize,
        editorBarLayout: editorBarLayout,
        editorBarHeightOverride: editorBarHeightOverride,
        terminalKeysLayout: terminalKeysLayout,
        terminalBarHeightOverride: terminalBarHeightOverride,
        handedness: handedness,
        statusFooterMode: statusFooterMode,
        footerShowDiagnostics: footerShowDiagnostics,
        footerShowCursor: footerShowCursor,
        footerShowEncoding: footerShowEncoding,
        footerShowLsp: footerShowLsp,
        footerShowLanguage: footerShowLanguage,
        minTouchTarget: 48,
        appBarHeight: 56,
        bottomNavHeight: 66,
        tabBarHeight: 46,
        baseSymbolBarRowHeight: 48,
        baseTerminalBarRowHeight: 48,
        normalStatusFooterHeight: 34,
        compactStatusFooterHeight: 28,
        listRowVerticalPadding: 13,
        treeRowMinHeight: 44,
        iconSize: 20,
        keyFontSize: 13.5,
        labelFontSize: 12,
        sheetMaxHeightFraction: 0.72,
        switchScale: 0.95,
        chipMinHeight: 38,
        keyGap: 5,
        barHorizontalPadding: 8,
        drawerHandleHeight: 28,
      ),
      AppUiSize.large => AppUiMetrics(
        uiSize: uiSize,
        editorBarLayout: editorBarLayout,
        editorBarHeightOverride: editorBarHeightOverride,
        terminalKeysLayout: terminalKeysLayout,
        terminalBarHeightOverride: terminalBarHeightOverride,
        handedness: handedness,
        statusFooterMode: statusFooterMode,
        footerShowDiagnostics: footerShowDiagnostics,
        footerShowCursor: footerShowCursor,
        footerShowEncoding: footerShowEncoding,
        footerShowLsp: footerShowLsp,
        footerShowLanguage: footerShowLanguage,
        minTouchTarget: 54,
        appBarHeight: 62,
        bottomNavHeight: 74,
        tabBarHeight: 52,
        baseSymbolBarRowHeight: 56,
        baseTerminalBarRowHeight: 56,
        normalStatusFooterHeight: 40,
        compactStatusFooterHeight: 32,
        listRowVerticalPadding: 16,
        treeRowMinHeight: 50,
        iconSize: 22,
        keyFontSize: 15,
        labelFontSize: 13,
        sheetMaxHeightFraction: 0.80,
        switchScale: 1.0,
        chipMinHeight: 44,
        keyGap: 6,
        barHorizontalPadding: 10,
        drawerHandleHeight: 32,
      ),
    };
  }

  /// Default mobile-friendly preset.
  static final AppUiMetrics comfortable = AppUiMetrics.fromSettings();

  /// Compact preset.
  static final AppUiMetrics compact = AppUiMetrics.fromSettings(
    uiSize: AppUiSize.compact,
  );

  /// Large preset.
  static final AppUiMetrics large = AppUiMetrics.fromSettings(
    uiSize: AppUiSize.large,
  );

  @override
  AppUiMetrics copyWith({
    AppUiSize? uiSize,
    EditorBarLayout? editorBarLayout,
    double? editorBarHeightOverride,
    TerminalKeysLayout? terminalKeysLayout,
    double? terminalBarHeightOverride,
    AppHandedness? handedness,
    StatusFooterMode? statusFooterMode,
    bool? footerShowDiagnostics,
    bool? footerShowCursor,
    bool? footerShowEncoding,
    bool? footerShowLsp,
    bool? footerShowLanguage,
    double? minTouchTarget,
    double? appBarHeight,
    double? bottomNavHeight,
    double? tabBarHeight,
    double? baseSymbolBarRowHeight,
    double? baseTerminalBarRowHeight,
    double? normalStatusFooterHeight,
    double? compactStatusFooterHeight,
    double? listRowVerticalPadding,
    double? treeRowMinHeight,
    double? iconSize,
    double? keyFontSize,
    double? labelFontSize,
    double? sheetMaxHeightFraction,
    double? switchScale,
    double? chipMinHeight,
    double? keyGap,
    double? barHorizontalPadding,
    double? drawerHandleHeight,
  }) => AppUiMetrics(
    uiSize: uiSize ?? this.uiSize,
    editorBarLayout: editorBarLayout ?? this.editorBarLayout,
    editorBarHeightOverride:
        editorBarHeightOverride ?? this.editorBarHeightOverride,
    terminalKeysLayout: terminalKeysLayout ?? this.terminalKeysLayout,
    terminalBarHeightOverride:
        terminalBarHeightOverride ?? this.terminalBarHeightOverride,
    handedness: handedness ?? this.handedness,
    statusFooterMode: statusFooterMode ?? this.statusFooterMode,
    footerShowDiagnostics: footerShowDiagnostics ?? this.footerShowDiagnostics,
    footerShowCursor: footerShowCursor ?? this.footerShowCursor,
    footerShowEncoding: footerShowEncoding ?? this.footerShowEncoding,
    footerShowLsp: footerShowLsp ?? this.footerShowLsp,
    footerShowLanguage: footerShowLanguage ?? this.footerShowLanguage,
    minTouchTarget: minTouchTarget ?? this.minTouchTarget,
    appBarHeight: appBarHeight ?? this.appBarHeight,
    bottomNavHeight: bottomNavHeight ?? this.bottomNavHeight,
    tabBarHeight: tabBarHeight ?? this.tabBarHeight,
    baseSymbolBarRowHeight:
        baseSymbolBarRowHeight ?? this.baseSymbolBarRowHeight,
    baseTerminalBarRowHeight:
        baseTerminalBarRowHeight ?? this.baseTerminalBarRowHeight,
    normalStatusFooterHeight:
        normalStatusFooterHeight ?? this.normalStatusFooterHeight,
    compactStatusFooterHeight:
        compactStatusFooterHeight ?? this.compactStatusFooterHeight,
    listRowVerticalPadding:
        listRowVerticalPadding ?? this.listRowVerticalPadding,
    treeRowMinHeight: treeRowMinHeight ?? this.treeRowMinHeight,
    iconSize: iconSize ?? this.iconSize,
    keyFontSize: keyFontSize ?? this.keyFontSize,
    labelFontSize: labelFontSize ?? this.labelFontSize,
    sheetMaxHeightFraction:
        sheetMaxHeightFraction ?? this.sheetMaxHeightFraction,
    switchScale: switchScale ?? this.switchScale,
    chipMinHeight: chipMinHeight ?? this.chipMinHeight,
    keyGap: keyGap ?? this.keyGap,
    barHorizontalPadding: barHorizontalPadding ?? this.barHorizontalPadding,
    drawerHandleHeight: drawerHandleHeight ?? this.drawerHandleHeight,
  );

  @override
  AppUiMetrics lerp(ThemeExtension<AppUiMetrics>? other, double t) {
    if (other is! AppUiMetrics) return this;
    final target = t < 0.5 ? this : other;
    return AppUiMetrics(
      uiSize: target.uiSize,
      editorBarLayout: target.editorBarLayout,
      editorBarHeightOverride: lerpDouble(
        editorBarHeightOverride,
        other.editorBarHeightOverride,
        t,
      )!,
      terminalKeysLayout: target.terminalKeysLayout,
      terminalBarHeightOverride: lerpDouble(
        terminalBarHeightOverride,
        other.terminalBarHeightOverride,
        t,
      )!,
      handedness: target.handedness,
      statusFooterMode: target.statusFooterMode,
      footerShowDiagnostics: target.footerShowDiagnostics,
      footerShowCursor: target.footerShowCursor,
      footerShowEncoding: target.footerShowEncoding,
      footerShowLsp: target.footerShowLsp,
      footerShowLanguage: target.footerShowLanguage,
      minTouchTarget: lerpDouble(minTouchTarget, other.minTouchTarget, t)!,
      appBarHeight: lerpDouble(appBarHeight, other.appBarHeight, t)!,
      bottomNavHeight: lerpDouble(bottomNavHeight, other.bottomNavHeight, t)!,
      tabBarHeight: lerpDouble(tabBarHeight, other.tabBarHeight, t)!,
      baseSymbolBarRowHeight: lerpDouble(
        baseSymbolBarRowHeight,
        other.baseSymbolBarRowHeight,
        t,
      )!,
      baseTerminalBarRowHeight: lerpDouble(
        baseTerminalBarRowHeight,
        other.baseTerminalBarRowHeight,
        t,
      )!,
      normalStatusFooterHeight: lerpDouble(
        normalStatusFooterHeight,
        other.normalStatusFooterHeight,
        t,
      )!,
      compactStatusFooterHeight: lerpDouble(
        compactStatusFooterHeight,
        other.compactStatusFooterHeight,
        t,
      )!,
      listRowVerticalPadding: lerpDouble(
        listRowVerticalPadding,
        other.listRowVerticalPadding,
        t,
      )!,
      treeRowMinHeight: lerpDouble(
        treeRowMinHeight,
        other.treeRowMinHeight,
        t,
      )!,
      iconSize: lerpDouble(iconSize, other.iconSize, t)!,
      keyFontSize: lerpDouble(keyFontSize, other.keyFontSize, t)!,
      labelFontSize: lerpDouble(labelFontSize, other.labelFontSize, t)!,
      sheetMaxHeightFraction: lerpDouble(
        sheetMaxHeightFraction,
        other.sheetMaxHeightFraction,
        t,
      )!,
      switchScale: lerpDouble(switchScale, other.switchScale, t)!,
      chipMinHeight: lerpDouble(chipMinHeight, other.chipMinHeight, t)!,
      keyGap: lerpDouble(keyGap, other.keyGap, t)!,
      barHorizontalPadding: lerpDouble(
        barHorizontalPadding,
        other.barHorizontalPadding,
        t,
      )!,
      drawerHandleHeight: lerpDouble(
        drawerHandleHeight,
        other.drawerHandleHeight,
        t,
      )!,
    );
  }
}

/// Convenience accessor for [AppUiMetrics] on any [BuildContext].
extension AppUiMetricsX on BuildContext {
  AppUiMetrics get ui =>
      Theme.of(this).extension<AppUiMetrics>() ?? AppUiMetrics.comfortable;
}
