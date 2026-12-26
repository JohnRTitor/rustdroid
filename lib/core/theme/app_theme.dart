import 'package:material_ui/material_ui.dart';

import 'app_fonts.dart';
import 'app_ui_metrics.dart';

class ThemePalette {
  final String id;
  final String name;
  final bool isDark;
  final Color background;
  final Color surface;
  final Color card;
  final Color primary;
  final Color accent;
  final Color text;
  final Color textDark;
  final Color border;
  final Color error;
  final Color warning;
  final Color success;

  static const Color _defaultError = Color(0xFFF85149);
  static const Color _defaultWarning = Color(0xFFD29922);
  static const Color _defaultSuccess = Color(0xFF3FB950);

  const ThemePalette({
    required this.id,
    required this.name,
    required this.isDark,
    required this.background,
    required this.surface,
    required this.card,
    required this.primary,
    required this.accent,
    required this.text,
    required this.textDark,
    required this.border,
    this.error = _defaultError,
    this.warning = _defaultWarning,
    this.success = _defaultSuccess,
  });
}

/// Semantic accent colors derived from the active [ThemePalette].
///
/// Widgets read these through `Theme.of(context).extension<AppSemanticColors>()`
/// or the [AppSemanticColorsX] context getter instead of hardcoding raw colors.
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
    required this.pin,
    required this.purple,
    required this.modified,
    required this.added,
    required this.deleted,
  });

  final Color success;
  final Color warning;
  final Color error;
  final Color info;
  final Color pin;
  final Color purple;
  final Color modified;
  final Color added;
  final Color deleted;

  factory AppSemanticColors.fromPalette(ThemePalette palette) {
    final isDark = palette.isDark;
    final success = isDark
        ? palette.success
        : (palette.success == ThemePalette._defaultSuccess
              ? const Color(0xFF1A7F37)
              : palette.success);
    final warning = isDark
        ? palette.warning
        : (palette.warning == ThemePalette._defaultWarning
              ? const Color(0xFF9A6700)
              : palette.warning);
    final error = isDark
        ? palette.error
        : (palette.error == ThemePalette._defaultError
              ? const Color(0xFFCF222E)
              : palette.error);
    return AppSemanticColors(
      success: success,
      warning: warning,
      error: error,
      info: palette.primary,
      pin: isDark ? const Color(0xFFE3B341) : const Color(0xFF9A6700),
      purple: isDark ? const Color(0xFFBC8CFF) : const Color(0xFF8250DF),
      modified: isDark ? const Color(0xFFD29922) : const Color(0xFF9A6700),
      added: isDark ? const Color(0xFF3FB950) : const Color(0xFF1A7F37),
      deleted: isDark ? const Color(0xFFF85149) : const Color(0xFFCF222E),
    );
  }

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? warning,
    Color? error,
    Color? info,
    Color? pin,
    Color? purple,
    Color? modified,
    Color? added,
    Color? deleted,
  }) => AppSemanticColors(
    success: success ?? this.success,
    warning: warning ?? this.warning,
    error: error ?? this.error,
    info: info ?? this.info,
    pin: pin ?? this.pin,
    purple: purple ?? this.purple,
    modified: modified ?? this.modified,
    added: added ?? this.added,
    deleted: deleted ?? this.deleted,
  );

  @override
  AppSemanticColors lerp(ThemeExtension<AppSemanticColors>? other, double t) {
    if (other is! AppSemanticColors) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      info: Color.lerp(info, other.info, t)!,
      pin: Color.lerp(pin, other.pin, t)!,
      purple: Color.lerp(purple, other.purple, t)!,
      modified: Color.lerp(modified, other.modified, t)!,
      added: Color.lerp(added, other.added, t)!,
      deleted: Color.lerp(deleted, other.deleted, t)!,
    );
  }
}

extension AppSemanticColorsX on BuildContext {
  AppSemanticColors get semantics =>
      Theme.of(this).extension<AppSemanticColors>() ??
      AppSemanticColors.fromPalette(AppThemes.githubDark);
}

class AppThemes {
  static const githubDark = ThemePalette(
    id: 'github_dark',
    name: 'GitHub Dark',
    isDark: true,
    background: Color(0xFF0D1117),
    surface: Color(0xFF161B22),
    card: Color(0xFF21262D),
    primary: Color(0xFF58A6FF),
    accent: Color(0xFF1F6FEB),
    text: Color(0xFFF0F6FC),
    textDark: Color(0xFF8B949E),
    border: Color(0xFF30363D),
  );

  static const githubLight = ThemePalette(
    id: 'github_light',
    name: 'GitHub Light',
    isDark: false,
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF6F8FA),
    card: Color(0xFFEAEEF2),
    primary: Color(0xFF0969DA),
    accent: Color(0xFF218BFF),
    text: Color(0xFF1F2328),
    textDark: Color(0xFF656D76),
    border: Color(0xFFD0D7DE),
  );

  static const vscodeDark = ThemePalette(
    id: 'vscode_dark',
    name: 'VS Code Dark',
    isDark: true,
    background: Color(0xFF1E1E1E),
    surface: Color(0xFF252526),
    card: Color(0xFF2D2D2D),
    primary: Color(0xFF007ACC),
    accent: Color(0xFF3794FF),
    text: Color(0xFFCCCCCC),
    textDark: Color(0xFF858585),
    border: Color(0xFF3C3C3C),
  );

  static const dracula = ThemePalette(
    id: 'dracula',
    name: 'Dracula',
    isDark: true,
    background: Color(0xFF282A36),
    surface: Color(0xFF21222C),
    card: Color(0xFF44475A),
    primary: Color(0xFFFF79C6),
    accent: Color(0xFFBD93F9),
    text: Color(0xFFF8F8F2),
    textDark: Color(0xFF6272A4),
    border: Color(0xFF6272A4),
  );

  static const atomOne = ThemePalette(
    id: 'atomone',
    name: 'Atom One Dark',
    isDark: true,
    background: Color(0xFF282C34),
    surface: Color(0xFF21252B),
    card: Color(0xFF2C313C),
    primary: Color(0xFF61AFEF),
    accent: Color(0xFF98C379),
    text: Color(0xFFABB2BF),
    textDark: Color(0xFF5C6370),
    border: Color(0xFF3E4451),
  );

  static const nord = ThemePalette(
    id: 'nord',
    name: 'Nord',
    isDark: true,
    background: Color(0xFF2E3440),
    surface: Color(0xFF3B4252),
    card: Color(0xFF434C5E),
    primary: Color(0xFF88C0D0),
    accent: Color(0xFF81A1C1),
    text: Color(0xFFECEFF4),
    textDark: Color(0xFFD8DEE9),
    border: Color(0xFF4C566A),
  );

  static const monokai = ThemePalette(
    id: 'monokai',
    name: 'Monokai',
    isDark: true,
    background: Color(0xFF272822),
    surface: Color(0xFF1E1F1C),
    card: Color(0xFF383830),
    primary: Color(0xFFF92672),
    accent: Color(0xFFA6E22E),
    text: Color(0xFFF8F8F2),
    textDark: Color(0xFF75715E),
    border: Color(0xFF49483E),
  );

  static const sublime = ThemePalette(
    id: 'sublime',
    name: 'Sublime',
    isDark: true,
    background: Color(0xFF303030),
    surface: Color(0xFF202020),
    card: Color(0xFF404040),
    primary: Color(0xFF6699CC),
    accent: Color(0xFFF99157),
    text: Color(0xFFCCCCCC),
    textDark: Color(0xFF999999),
    border: Color(0xFF505050),
  );

  static const tokyoNight = ThemePalette(
    id: 'tokyo_night',
    name: 'Tokyo Night',
    isDark: true,
    background: Color(0xFF1A1B26),
    surface: Color(0xFF24283B),
    card: Color(0xFF2F354A),
    primary: Color(0xFF7AA2F7),
    accent: Color(0xFFBB9AF7),
    text: Color(0xFFC0CAF5),
    textDark: Color(0xFF565F89),
    border: Color(0xFF414868),
  );

  static const neonRust = ThemePalette(
    id: 'neon_rust',
    name: 'Neon Rust',
    isDark: true,
    background: Color(0xFF0E0E12),
    surface: Color(0xFF181822),
    card: Color(0xFF232330),
    primary: Color(0xFFFF6B4A),
    accent: Color(0xFFFFA726),
    text: Color(0xFFF5F5FA),
    textDark: Color(0xFF8E8EA0),
    border: Color(0xFF35354A),
  );

  static const midnightOcean = ThemePalette(
    id: 'midnight_ocean',
    name: 'Midnight Ocean',
    isDark: true,
    background: Color(0xFF0B1320),
    surface: Color(0xFF111C2D),
    card: Color(0xFF19273D),
    primary: Color(0xFF56C2D6),
    accent: Color(0xFF3A86FF),
    text: Color(0xFFE3EFF7),
    textDark: Color(0xFF7E99B2),
    border: Color(0xFF263852),
  );

  static const paperAndInk = ThemePalette(
    id: 'paper_and_ink',
    name: 'Paper & Ink',
    isDark: false,
    background: Color(0xFFFBF7EE),
    surface: Color(0xFFF4EEE1),
    card: Color(0xFFEAE1CE),
    primary: Color(0xFFB45309),
    accent: Color(0xFF4D7C5F),
    text: Color(0xFF2B2620),
    textDark: Color(0xFF6B6257),
    border: Color(0xFFD6CBB7),
  );

  static const amethyst = ThemePalette(
    id: 'amethyst',
    name: 'Amethyst',
    isDark: true,
    background: Color(0xFF1A1625),
    surface: Color(0xFF231D31),
    card: Color(0xFF2E2640),
    primary: Color(0xFFC099FF),
    accent: Color(0xFFF0A6CA),
    text: Color(0xFFEEE8F6),
    textDark: Color(0xFF9183AB),
    border: Color(0xFF3D3354),
  );

  static const forest = ThemePalette(
    id: 'forest',
    name: 'Forest',
    isDark: true,
    background: Color(0xFF111A16),
    surface: Color(0xFF18241E),
    card: Color(0xFF213029),
    primary: Color(0xFF7BC9A6),
    accent: Color(0xFF9AD1B8),
    text: Color(0xFFE4F0EA),
    textDark: Color(0xFF7B9689),
    border: Color(0xFF2C3F36),
  );

  /// Hidden old-school green phosphor theme unlocked via `:retro`.
  static const retroPhosphor = ThemePalette(
    id: 'retro_phosphor',
    name: 'Retro Phosphor',
    isDark: true,
    background: Color(0xFF050A05),
    surface: Color(0xFF0A140A),
    card: Color(0xFF102010),
    primary: Color(0xFF33FF66),
    accent: Color(0xFF00CC44),
    text: Color(0xFF99FFAA),
    textDark: Color(0xFF3E8E4F),
    border: Color(0xFF1D4D26),
    error: Color(0xFFFFB000),
    warning: Color(0xFFCCFF33),
    success: Color(0xFF33FF66),
  );

  static const List<ThemePalette> predefinedThemes = [
    githubDark,
    neonRust,
    tokyoNight,
    vscodeDark,
    dracula,
    atomOne,
    nord,
    monokai,
    sublime,
    midnightOcean,
    amethyst,
    forest,
    githubLight,
    paperAndInk,
  ];

  /// Returns a copy of [base] with a custom [primary] accent color.
  static ThemePalette withAccent(ThemePalette base, Color primary) {
    return ThemePalette(
      id: base.id,
      name: base.name,
      isDark: base.isDark,
      background: base.background,
      surface: base.surface,
      card: base.card,
      primary: primary,
      accent: Color.lerp(primary, base.accent, 0.35) ?? primary,
      text: base.text,
      textDark: base.textDark,
      border: base.border,
      error: base.error,
      warning: base.warning,
      success: base.success,
    );
  }

  static ThemePalette getTheme(
    String id, {
    Iterable<ThemePalette> customThemes = const <ThemePalette>[],
  }) {
    if (id == retroPhosphor.id) return retroPhosphor;
    for (final t in predefinedThemes) {
      if (t.id == id) return t;
    }
    for (final t in customThemes) {
      if (t.id == id) return t;
    }
    return githubDark;
  }

  static Color _contrastOn(Color background) =>
      ThemeData.estimateBrightnessForColor(background) == Brightness.dark
      ? Colors.white
      : const Color(0xFF0D1117);

  static ThemeData buildTheme(ThemePalette palette, {AppUiMetrics? uiMetrics}) {
    final ui = uiMetrics ?? AppUiMetrics.comfortable;
    final semantics = AppSemanticColors.fromPalette(palette);
    final brightness = palette.isDark ? Brightness.dark : Brightness.light;
    final colorScheme =
        ColorScheme.fromSeed(
          seedColor: palette.primary,
          brightness: brightness,
        ).copyWith(
          primary: palette.primary,
          onPrimary: _contrastOn(palette.primary),
          secondary: palette.accent,
          onSecondary: _contrastOn(palette.accent),
          error: semantics.error,
          onError: _contrastOn(semantics.error),
          errorContainer: semantics.error.withValues(alpha: 0.14),
          onErrorContainer: semantics.error,
          surface: palette.surface,
          onSurface: palette.text,
          onSurfaceVariant: palette.textDark,
          surfaceContainerLowest: palette.background,
          surfaceContainerLow: palette.surface,
          surfaceContainer: palette.surface,
          surfaceContainerHigh: palette.card,
          surfaceContainerHighest: palette.card,
          outline: palette.textDark,
          outlineVariant: palette.border,
        );

    final baseTextTheme = palette.isDark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    final textTheme = baseTextTheme
        .apply(fontFamily: kAppFontFamily)
        .apply(bodyColor: palette.text, displayColor: palette.text);

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      fontFamily: kAppFontFamily,
      scaffoldBackgroundColor: palette.background,
      colorScheme: colorScheme,
      extensions: <ThemeExtension<dynamic>>[semantics, ui],
      textTheme: textTheme,
      cardColor: palette.surface,
      dividerColor: palette.border,
      visualDensity: ui.uiSize == AppUiSize.compact
          ? VisualDensity.compact
          : VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: palette.surface,
        foregroundColor: palette.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: ui.appBarHeight,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: ui.uiSize == AppUiSize.large ? 18 : 16.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        shape: Border(bottom: BorderSide(color: palette.border, width: 1)),
      ),
      dividerTheme: DividerThemeData(
        color: palette.border.withValues(alpha: 0.7),
        thickness: 1,
        space: 1,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: Size(ui.minTouchTarget, ui.minTouchTarget),
          iconSize: ui.iconSize,
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      listTileTheme: ListTileThemeData(
        dense: ui.uiSize == AppUiSize.compact,
        minTileHeight: ui.minTouchTarget,
        horizontalTitleGap: 12,
        minVerticalPadding: ui.listRowVerticalPadding * 0.65,
        iconColor: palette.textDark,
        titleTextStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: ui.uiSize == AppUiSize.large ? 15 : 14,
          fontWeight: FontWeight.w500,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.textDark,
          fontSize: ui.labelFontSize,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colorScheme.onPrimary;
          }
          return palette.textDark;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return palette.primary;
          return palette.card;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return palette.primary;
          return palette.border;
        }),
        trackOutlineWidth: WidgetStateProperty.all(1),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: palette.primary,
        inactiveTrackColor: palette.border,
        thumbColor: palette.primary,
        overlayColor: palette.primary.withValues(alpha: 0.16),
        thumbShape: RoundSliderThumbShape(
          enabledThumbRadius: ui.uiSize == AppUiSize.compact ? 8 : 10,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: palette.surface,
        selectedColor: palette.primary.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        selectedShadowColor: Colors.transparent,
        checkmarkColor: palette.primary,
        elevation: 0,
        pressElevation: 0,
        side: BorderSide(color: palette.border),
        padding: EdgeInsets.symmetric(
          horizontal: ui.uiSize == AppUiSize.compact ? 8 : 11,
          vertical: ui.uiSize == AppUiSize.compact ? 4 : 6,
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        labelStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: ui.labelFontSize,
          fontWeight: FontWeight.w500,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: palette.primary,
        unselectedLabelColor: palette.textDark,
        indicatorColor: palette.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: palette.border,
        labelStyle: TextStyle(
          fontFamily: kAppFontFamily,
          fontSize: ui.labelFontSize + 0.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(
          fontFamily: kAppFontFamily,
          fontSize: ui.labelFontSize + 0.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.primary.withValues(alpha: 0.14),
        elevation: 0,
        height: ui.bottomNavHeight,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: kAppFontFamily,
            fontSize: ui.labelFontSize,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? palette.primary : palette.textDark,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: ui.iconSize + 2,
            color: selected ? palette.primary : palette.textDark,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          side: BorderSide(color: palette.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: palette.border),
        ),
        titleTextStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.background,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: palette.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: palette.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: palette.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: BorderSide(color: palette.error),
        ),
        labelStyle: TextStyle(color: palette.textDark, fontSize: 12.5),
        helperStyle: TextStyle(color: palette.textDark, fontSize: 11),
        hintStyle: TextStyle(color: palette.textDark, fontSize: 12.5),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.primary,
          foregroundColor: colorScheme.onPrimary,
          minimumSize: Size(64, ui.minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          textStyle: TextStyle(
            fontSize: ui.labelFontSize + 1.5,
            fontWeight: FontWeight.w600,
          ),
          elevation: 0,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: Size(64, ui.minTouchTarget),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          textStyle: TextStyle(
            fontSize: ui.labelFontSize + 1.5,
            fontWeight: FontWeight.w600,
          ),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.text,
          minimumSize: Size(64, ui.minTouchTarget),
          side: BorderSide(color: palette.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          textStyle: TextStyle(
            fontSize: ui.labelFontSize + 1.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: Size(48, ui.minTouchTarget - 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          textStyle: TextStyle(
            fontSize: ui.labelFontSize + 1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.card,
        contentTextStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: 12.5,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: palette.border),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: palette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.border),
        ),
        textStyle: TextStyle(
          fontFamily: kAppFontFamily,
          color: palette.text,
          fontSize: 13,
        ),
      ),
    );
  }
}
