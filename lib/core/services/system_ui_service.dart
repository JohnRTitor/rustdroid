import 'package:flutter/widgets.dart';

import '../platform/host_apis.g.dart';
import 'app_logger.dart';

final Logger _log = appLogger('core.system_ui');

/// The system UI of the Android activity.
///
/// The guard and the shell talk to `MainActivity` through this service: the
/// navigation bar insets decide where the guard bands sit and the immersive
/// mode keeps the navigation bar out of the way of the IDE.
class SystemUiService {
  SystemUiService._();

  /// Hides the navigation bar while the app is in the foreground.
  static Future<void> enableImmersiveNavigation() async {
    try {
      await SystemUiApi().enableImmersiveNavigation();
    } catch (error) {
      _log.warning('Could not enable the immersive navigation: $error');
    }
  }

  /// Shows the navigation bar again.
  static Future<void> disableImmersiveNavigation() async {
    try {
      await SystemUiApi().disableImmersiveNavigation();
    } catch (error) {
      _log.warning('Could not disable the immersive navigation: $error');
    }
  }

  /// Reports whether the software keyboard is visible.
  static Future<void> setImeVisible(bool visible) async {
    try {
      await SystemUiApi().setImeVisible(visible);
    } catch (error) {
      _log.warning('Could not report the keyboard visibility: $error');
    }
  }

  /// The insets of the navigation bar in logical pixels.
  ///
  /// It is `null` when the platform does not expose them (desktop or a test).
  static Future<EdgeInsets?> navigationBarInsets() async {
    try {
      final NavigationBarInsets result = await SystemUiApi()
          .getNavigationBarInsets();
      return EdgeInsets.fromLTRB(result.left, 0, result.right, result.bottom);
    } catch (error) {
      _log.warning('Could not read the navigation bar insets: $error');
      return null;
    }
  }
}
