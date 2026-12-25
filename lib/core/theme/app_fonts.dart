import 'package:flutter/painting.dart';

/// The sans-serif family that is bundled with the app.
const String kAppFontFamily = 'Inter';

/// The monospace family that is bundled with the app.
const String kAppMonoFontFamily = 'JetBrainsMono';

/// The monospace families the font-family setting can select.
///
/// Only the families that are actually available are offered: the bundled
/// JetBrains Mono and the monospace family of the platform.
const Map<String, String> kMonoFontFamilies = <String, String>{
  'monospace': 'monospace',
  'jetBrainsMono': kAppMonoFontFamily,
};

/// The Flutter font family of a stored font-family setting value.
String monoFamilyFor(String id) =>
    kMonoFontFamilies[id] ?? kAppMonoFontFamily;

/// A text style of the bundled monospace family.
///
/// The app never downloads a font at runtime: the family is declared in
/// `pubspec.yaml` and served from `assets/fonts/`.
TextStyle monoStyle({
  double? fontSize,
  Color? color,
  FontWeight? fontWeight,
  FontStyle? fontStyle,
  double? letterSpacing,
  double? height,
  TextDecoration? decoration,
  String? fontFamily,
  TextStyle? textStyle,
}) {
  final TextStyle style = TextStyle(
    fontFamily: fontFamily ?? kAppMonoFontFamily,
    fontSize: fontSize,
    color: color,
    fontWeight: fontWeight,
    fontStyle: fontStyle,
    letterSpacing: letterSpacing,
    height: height,
    decoration: decoration,
  );
  return textStyle == null ? style : style.merge(textStyle);
}
