import 'package:material_ui/material_ui.dart';
import 'package:toastification/toastification.dart';

import '../../theme/app_fonts.dart';
import '../../theme/app_theme.dart';

/// Semantic severity of an [AppToast] notification.
enum AppToastKind { info, success, warning, error }

/// Theme-aware toast notifications backed by `package:toastification`.
///
/// Centralizes styling against RustDroid's `material_ui` theme (since
/// `toastification`'s built-in builder reads the Flutter SDK `ThemeData`
/// rather than `material_ui`'s) and exposes concise helpers without leaking
/// `toastification` imports across feature modules.
class AppToast {
  const AppToast._();

  /// Shows a toast notification styled with the active theme palette.
  ///
  /// When [replace] is true, any currently visible toasts are dismissed before
  /// the new toast is displayed.
  static ToastificationItem? show(
    BuildContext context,
    String message, {
    AppToastKind kind = AppToastKind.info,
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = false,
  }) {
    if (!context.mounted) return null;
    if (replace) {
      dismissAll();
    }

    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    final AppSemanticColors semantics = context.semantics;
    final (Color accent, IconData iconData) = switch (kind) {
      AppToastKind.info => (semantics.info, Icons.info_outline_rounded),
      AppToastKind.success => (
        semantics.success,
        Icons.check_circle_outline_rounded,
      ),
      AppToastKind.warning => (semantics.warning, Icons.warning_amber_rounded),
      AppToastKind.error => (semantics.error, Icons.error_outline_rounded),
    };

    final ToastificationType type = switch (kind) {
      AppToastKind.info => ToastificationType.info,
      AppToastKind.success => ToastificationType.success,
      AppToastKind.warning => ToastificationType.warning,
      AppToastKind.error => ToastificationType.error,
    };

    final Duration effectiveDuration =
        duration ??
        switch (kind) {
          AppToastKind.info ||
          AppToastKind.success => const Duration(seconds: 3),
          AppToastKind.warning ||
          AppToastKind.error => const Duration(seconds: 4),
        };

    final bool hasAction = actionLabel != null && onAction != null;
    final ToastificationConfig? config = ToastificationConfigProvider.maybeOf(
      context,
    )?.config;

    final Widget text = Text(
      message,
      style: TextStyle(
        fontFamily: kAppFontFamily,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        color: colorScheme.onSurface,
        height: 1.35,
      ),
    );

    late final ToastificationItem item;
    item = toastification.show(
      context: context,
      alignment: config?.alignment ?? Alignment.bottomCenter,
      type: type,
      style: ToastificationStyle.flat,
      autoCloseDuration: effectiveDuration,
      primaryColor: accent,
      backgroundColor: colorScheme.surfaceContainerHigh,
      foregroundColor: colorScheme.onSurface,
      icon: Icon(iconData, size: 20, color: accent),
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(
        color: kind == AppToastKind.error
            ? semantics.error.withValues(alpha: 0.45)
            : colorScheme.outlineVariant,
      ),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.28),
          blurRadius: 16,
          offset: const Offset(0, 6),
        ),
      ],
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      showProgressBar: false,
      closeButton: const ToastCloseButton(showType: CloseButtonShowType.none),
      closeOnClick: !hasAction,
      dragToClose: true,
      pauseOnHover: true,
      title: hasAction
          ? Row(
              children: <Widget>[
                Expanded(child: text),
                const SizedBox(width: 8),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () {
                    toastification.dismiss(item);
                    onAction();
                  },
                  child: Text(actionLabel),
                ),
              ],
            )
          : text,
    );
    return item;
  }

  /// Shows an informational toast.
  static ToastificationItem? info(
    BuildContext context,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = false,
  }) => show(
    context,
    message,
    kind: AppToastKind.info,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    replace: replace,
  );

  /// Shows a success toast.
  static ToastificationItem? success(
    BuildContext context,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = false,
  }) => show(
    context,
    message,
    kind: AppToastKind.success,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    replace: replace,
  );

  /// Shows a warning toast.
  static ToastificationItem? warning(
    BuildContext context,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = false,
  }) => show(
    context,
    message,
    kind: AppToastKind.warning,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    replace: replace,
  );

  /// Shows an error toast.
  static ToastificationItem? error(
    BuildContext context,
    String message, {
    Duration? duration,
    String? actionLabel,
    VoidCallback? onAction,
    bool replace = false,
  }) => show(
    context,
    message,
    kind: AppToastKind.error,
    duration: duration,
    actionLabel: actionLabel,
    onAction: onAction,
    replace: replace,
  );

  /// Dismisses all active toast notifications.
  static void dismissAll({bool delayForAnimation = false}) {
    toastification.dismissAll(delayForAnimation: delayForAnimation);
  }
}
