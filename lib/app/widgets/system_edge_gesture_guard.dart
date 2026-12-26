import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../core/services/system_ui_service.dart';

/// Keeps the system edge gestures away from the content of the app.
///
/// Android reserves the edge of the screen for its own navigation gestures:
/// a swipe that starts there goes back (or home), even when the user meant to
/// scroll or to drag inside the app. The guard lays transparent gesture bands
/// over the edges of the navigation bar and wins the gesture arena for the
/// touches that start there, so an accidental edge swipe does not navigate
/// away from the editor.
///
/// The bands are sized from the navigation bar insets of the activity and
/// they are hidden while the software keyboard is open.
class SystemEdgeGestureGuard extends StatefulWidget {
  /// Creates the guard around [child].
  const SystemEdgeGestureGuard({super.key, required this.child});

  /// The content of the app.
  final Widget child;

  @override
  State<SystemEdgeGestureGuard> createState() => _SystemEdgeGestureGuardState();
}

class _SystemEdgeGestureGuardState extends State<SystemEdgeGestureGuard>
    with WidgetsBindingObserver {
  EdgeInsets _barInsets = EdgeInsets.zero;
  int _loadGeneration = 0;
  bool? _lastKeyboardVisible;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInsets();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bool? wasKeyboardVisible = _lastKeyboardVisible;
    if (keyboardVisible == wasKeyboardVisible) return;
    _lastKeyboardVisible = keyboardVisible;
    SystemUiService.setImeVisible(keyboardVisible);
    if (wasKeyboardVisible == true && !keyboardVisible) {
      _loadInsets();
    }
  }

  @override
  void didChangeMetrics() {
    if (_lastKeyboardVisible == true) return;
    _loadInsets();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadInsets();
  }

  @override
  void dispose() {
    _loadGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadInsets() async {
    final int generation = ++_loadGeneration;
    final EdgeInsets? result = await SystemUiService.navigationBarInsets();
    if (!mounted || generation != _loadGeneration || result == null) return;
    if (result == _barInsets) return;
    setState(() => _barInsets = result);
  }

  @override
  Widget build(BuildContext context) {
    final bool keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final DeviceGestureSettings? gestureSettings =
        MediaQuery.maybeGestureSettingsOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (!keyboardVisible && _barInsets.bottom > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: _barInsets.bottom,
            child: _GuardBand(
              key: const ValueKey<String>('bottom'),
              gestures: _upwardGestures(gestureSettings),
            ),
          ),
        if (!keyboardVisible && _barInsets.left > 0)
          Positioned(
            left: 0,
            top: 0,
            bottom: _barInsets.bottom,
            width: _barInsets.left,
            child: _GuardBand(
              key: const ValueKey<String>('left'),
              gestures: _inwardGestures(
                gestureSettings,
                inwardIsPositive: true,
              ),
            ),
          ),
        if (!keyboardVisible && _barInsets.right > 0)
          Positioned(
            right: 0,
            top: 0,
            bottom: _barInsets.bottom,
            width: _barInsets.right,
            child: _GuardBand(
              key: const ValueKey<String>('right'),
              gestures: _inwardGestures(
                gestureSettings,
                inwardIsPositive: false,
              ),
            ),
          ),
      ],
    );
  }
}

class _GuardBand extends StatelessWidget {
  const _GuardBand({super.key, required this.gestures});

  final Map<Type, GestureRecognizerFactory> gestures;

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      gestures: gestures,
      child: const SizedBox.expand(),
    );
  }
}

Map<Type, GestureRecognizerFactory> _upwardGestures(
  DeviceGestureSettings? gestureSettings,
) {
  return <Type, GestureRecognizerFactory>{
    _UpwardDragGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<_UpwardDragGestureRecognizer>(
          () => _UpwardDragGestureRecognizer(),
          (instance) => instance
            ..gestureSettings = gestureSettings
            ..onStart = (_) {},
        ),
  };
}

Map<Type, GestureRecognizerFactory> _inwardGestures(
  DeviceGestureSettings? gestureSettings, {
  required bool inwardIsPositive,
}) {
  return <Type, GestureRecognizerFactory>{
    _InwardHorizontalDragGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<
          _InwardHorizontalDragGestureRecognizer
        >(
          () => _InwardHorizontalDragGestureRecognizer(
            inwardIsPositive: inwardIsPositive,
          ),
          (instance) => instance
            ..gestureSettings = gestureSettings
            ..inwardIsPositive = inwardIsPositive
            ..onStart = (_) {},
        ),
  };
}

class _UpwardDragGestureRecognizer extends VerticalDragGestureRecognizer {
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (globalDistanceMoved >= 0) return false;
    return super.hasSufficientGlobalDistanceToAccept(
      pointerDeviceKind,
      deviceTouchSlop,
    );
  }
}

class _InwardHorizontalDragGestureRecognizer
    extends HorizontalDragGestureRecognizer {
  _InwardHorizontalDragGestureRecognizer({required this.inwardIsPositive});

  bool inwardIsPositive;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (inwardIsPositive
        ? globalDistanceMoved <= 0
        : globalDistanceMoved >= 0) {
      return false;
    }
    return super.hasSufficientGlobalDistanceToAccept(
      pointerDeviceKind,
      deviceTouchSlop,
    );
  }
}
