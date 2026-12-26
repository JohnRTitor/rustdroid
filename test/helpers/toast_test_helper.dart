import 'package:flutter_test/flutter_test.dart';
import 'package:toastification/toastification.dart';

/// Advances frames long enough for `toastification`'s post-frame insertion,
/// `AnimatedList` item build, and entrance animation.
Future<void> pumpToast(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Number of active toastification notifications across all alignments.
int activeToastCount() {
  var count = 0;
  for (final manager in toastification.managers.values) {
    count += manager.notifications.length;
  }
  return count;
}

/// Immediately disposes all active toastification items and overlays.
///
/// `Toastification` stores managers in a global singleton; resetting it in
/// `tearDown` prevents pending `PausableTimer`s and stale `OverlayEntry`
/// references from leaking into subsequent widget tests.
void resetToasts() {
  for (final manager in toastification.managers.values) {
    for (final item in List<ToastificationItem>.of(manager.notifications)) {
      item.stop();
      item.dispose();
    }
    manager.notifications.clear();
    manager.overlayEntry?.remove();
    manager.overlayEntry?.dispose();
    manager.overlayEntry = null;
  }
  toastification.managers.clear();
}
