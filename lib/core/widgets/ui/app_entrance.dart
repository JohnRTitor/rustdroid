import 'package:flutter_animate/flutter_animate.dart';
import 'package:material_ui/material_ui.dart';

/// One-shot fade + slide (+ optional gentle scale) entrance animation built on
/// `flutter_animate`.
///
/// Honors [MediaQuery.disableAnimationsOf]: when reduced motion is enabled it
/// renders [child] directly with zero active ticker so accessibility settings
/// and `disableAnimations: true` widget tests stay instant.
class AppEntrance extends StatelessWidget {
  const AppEntrance({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 380),
    this.slideY = 0.08,
    this.scaleBegin,
    this.curve = Curves.easeOutCubic,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final double slideY;
  final double? scaleBegin;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    var animated = child
        .animate(delay: delay)
        .fadeIn(duration: duration, curve: curve)
        .slideY(begin: slideY, end: 0, duration: duration, curve: curve);
    if (scaleBegin != null) {
      animated = animated.scale(
        begin: Offset(scaleBegin!, scaleBegin!),
        end: const Offset(1, 1),
        duration: duration,
        curve: curve,
      );
    }
    return animated;
  }
}

/// Tactile press-scale wrapper giving cards, tiles, and tappable pills a crisp
/// subtle spring feedback when pressed.
class AppPressableScale extends StatefulWidget {
  const AppPressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<AppPressableScale> createState() => _AppPressableScaleState();
}

class _AppPressableScaleState extends State<AppPressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: Duration(milliseconds: _pressed ? 90 : 160),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
