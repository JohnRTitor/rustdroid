import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as material_ui;

import '../../l10n/app_localizations.dart';

/// Provides the Material localizations of the `material_ui` package.
///
/// code_forge 12 is built on the standalone `material_ui` package, so the
/// editor subtree uses `material_ui` localization delegates.
class MaterialUiLocalizations extends StatelessWidget {
  /// Wraps [child] with the `material_ui` and app localizations.
  const MaterialUiLocalizations({super.key, required this.child});

  /// The subtree that is localized.
  final Widget child;

  /// The delegates of the subtree, one per localization type.
  ///
  /// `Localizations` only consults its own delegates for the types it knows,
  /// so a duplicate type would shadow the other delegate: the first delegate
  /// of a type wins.
  static List<LocalizationsDelegate<dynamic>> get delegates {
    final Map<Type, LocalizationsDelegate<dynamic>> byType =
        <Type, LocalizationsDelegate<dynamic>>{};
    final List<LocalizationsDelegate<dynamic>> candidates =
        <LocalizationsDelegate<dynamic>>[
          ...material_ui.GlobalMaterialLocalizations.delegates,
          AppLocalizations.delegate,
        ];
    for (final LocalizationsDelegate<dynamic> delegate in candidates) {
      byType.putIfAbsent(delegate.runtimeType, () => delegate);
    }
    return byType.values.toList();
  }

  @override
  Widget build(BuildContext context) {
    // `Localizations` is the widget of the Flutter SDK: `material_ui`
    // re-exports it, only the delegates differ.
    return Localizations(
      locale: Localizations.maybeLocaleOf(context) ?? const Locale('en'),
      delegates: delegates,
      child: child,
    );
  }
}
