// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'RustDroid';

  @override
  String get homeTitle => 'RustDroid IDE';

  @override
  String get projects => 'Projects';

  @override
  String get templates => 'Templates';

  @override
  String get terminal => 'Terminal';

  @override
  String get settings => 'Settings';

  @override
  String get github => 'GitHub';

  @override
  String get toolchain => 'Toolchain';

  @override
  String get cancel => 'Cancel';

  @override
  String get save => 'Save';

  @override
  String get retry => 'Retry';

  @override
  String get errorGeneric => 'Something went wrong.';
}
