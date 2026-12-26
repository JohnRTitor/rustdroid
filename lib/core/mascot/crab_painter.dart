import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'crab_state.dart';

/// Compact vector crab mascot driven by [CrabState] and optional [CrabOutfit].
///
/// Honors [MediaQuery.disableAnimationsOf]: when reduced motion is active (or
/// [animate] is false), it paints a crisp static pose with zero active ticker.
class CrabMascot extends StatefulWidget {
  const CrabMascot({
    super.key,
    required this.state,
    this.outfit = CrabOutfit.none,
    this.size = 32,
    this.color,
    this.accentColor,
    this.animate = true,
  });

  final CrabState state;
  final CrabOutfit outfit;
  final double size;

  /// Primary shell color. Defaults to warm Rust coral.
  final Color? color;

  /// Accent color for props (sparkles, visor tint, etc.).
  final Color? accentColor;

  /// Set false to render a static frame even when animations are enabled.
  final bool animate;

  @override
  State<CrabMascot> createState() => _CrabMascotState();
}

class _CrabMascotState extends State<CrabMascot>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  Duration _durationFor(CrabState state) => switch (state) {
    CrabState.tickled => const Duration(milliseconds: 420),
    CrabState.dancing => const Duration(milliseconds: 620),
    CrabState.compiling ||
    CrabState.running ||
    CrabState.linking => const Duration(milliseconds: 780),
    CrabState.downloading ||
    CrabState.checking ||
    CrabState.resolvingDependencies => const Duration(milliseconds: 1100),
    CrabState.succeeded ||
    CrabState.testsPassed => const Duration(milliseconds: 900),
    CrabState.floatingSpace => const Duration(milliseconds: 2400),
    CrabState.coffeeBreak => const Duration(milliseconds: 2800),
    CrabState.failed ||
    CrabState.cancelled => const Duration(milliseconds: 1500),
    CrabState.idle => const Duration(milliseconds: 2200),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant CrabMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state ||
        oldWidget.animate != widget.animate) {
      _syncTicker(resetDuration: oldWidget.state != widget.state);
    }
  }

  void _syncTicker({bool resetDuration = false}) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final shouldAnimate = widget.animate && !disableAnimations;
    final desired = _durationFor(widget.state);

    if (shouldAnimate) {
      if (_controller == null) {
        _controller = AnimationController(vsync: this, duration: desired)
          ..repeat();
      } else {
        if (resetDuration || _controller!.duration != desired) {
          _controller!.duration = desired;
        }
        if (!_controller!.isAnimating) {
          _controller!.repeat();
        }
      }
    } else {
      _controller?.stop();
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shell = widget.color ?? const Color(0xFFE06D53);
    final accent = widget.accentColor ?? theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final controller = _controller;

    if (controller == null) {
      return SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: CrabPainter(
            state: widget.state,
            outfit: widget.outfit,
            progress: 0.25,
            shellColor: shell,
            accentColor: accent,
            isDark: isDark,
          ),
        ),
      );
    }

    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => CustomPaint(
          painter: CrabPainter(
            state: widget.state,
            outfit: widget.outfit,
            progress: controller.value,
            shellColor: shell,
            accentColor: accent,
            isDark: isDark,
          ),
        ),
      ),
    );
  }
}

/// Pure [CustomPainter] rendering RustDroid's rounded vector crab companion.
class CrabPainter extends CustomPainter {
  const CrabPainter({
    required this.state,
    required this.outfit,
    required this.progress,
    required this.shellColor,
    required this.accentColor,
    required this.isDark,
  });

  final CrabState state;
  final CrabOutfit outfit;
  final double progress;
  final Color shellColor;
  final Color accentColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final s = math.min(size.width, size.height);
    final phase = progress * math.pi * 2;
    final sinP = math.sin(phase);
    final cosP = math.cos(phase);

    final effectiveOutfit = switch (state) {
      CrabState.running when outfit == CrabOutfit.none => CrabOutfit.hardHat,
      CrabState.floatingSpace => CrabOutfit.astronaut,
      CrabState.coffeeBreak => CrabOutfit.coffeeMug,
      _ => outfit,
    };

    final bodyShade = Color.lerp(shellColor, Colors.black, 0.22)!;
    final bodyHighlight = Color.lerp(shellColor, Colors.white, 0.28)!;
    final ink = isDark ? const Color(0xFF14181F) : const Color(0xFF1F2328);

    // Whole-crab playful transform per state
    double bobY = 0;
    double tilt = 0;
    double scaleX = 1;
    double scaleY = 1;
    switch (state) {
      case CrabState.idle:
        bobY = sinP * 0.015;
      case CrabState.coffeeBreak:
        bobY = sinP * 0.01;
      case CrabState.tickled:
        bobY = -sinP.abs() * 0.11;
        tilt = math.sin(phase * 2) * 0.22;
        final squash = math.cos(phase * 2) * 0.07;
        scaleX = 1 + squash;
        scaleY = 1 - squash;
      case CrabState.dancing:
        bobY = -sinP.abs() * 0.09;
        tilt = sinP * 0.14;
      case CrabState.succeeded:
      case CrabState.testsPassed:
        bobY = -sinP.abs() * 0.08;
      case CrabState.running:
        bobY = -sinP.abs() * 0.055;
        tilt = cosP * 0.05;
      case CrabState.downloading:
        tilt = sinP * 0.06;
      case CrabState.floatingSpace:
        bobY = sinP * 0.06;
        tilt = cosP * 0.12;
      case CrabState.failed:
        bobY = 0.02;
      default:
        bobY = sinP * 0.02;
    }

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2 + bobY * s);
    canvas.rotate(tilt);
    canvas.scale(scaleX, scaleY);

    // Coordinate system: centered at (0,0), nominal radius ~0.5 * s
    final legPaint = Paint()
      ..color = bodyShade
      ..strokeWidth = math.max(1.2, s * 0.068)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // 1. Legs (3 pairs)
    final legWiggle = switch (state) {
      CrabState.tickled => math.sin(phase * 2) * 0.09,
      CrabState.dancing ||
      CrabState.running ||
      CrabState.downloading => sinP * 0.06,
      _ => sinP * 0.015,
    };
    for (final side in const [-1.0, 1.0]) {
      for (int i = 0; i < 3; i++) {
        final offset = (i.isEven ? legWiggle : -legWiggle) * side;
        final startX = side * (0.19 + i * 0.045) * s;
        final startY = (0.16 + i * 0.03) * s;
        final kneeX = side * (0.31 + i * 0.045) * s;
        final kneeY = (0.24 + i * 0.015) * s + offset * s;
        final footX = side * (0.37 + i * 0.042) * s;
        final footY = (0.35 - i * 0.01) * s + offset * s;
        final path = Path()
          ..moveTo(startX, startY)
          ..lineTo(kneeX, kneeY)
          ..lineTo(footX, footY);
        canvas.drawPath(path, legPaint);
      }
    }

    // 2. Arms & claws
    final leftArmAngle = switch (state) {
      CrabState.tickled => -0.78 + math.sin(phase * 2) * 0.38,
      CrabState.succeeded || CrabState.testsPassed => -0.85 - sinP.abs() * 0.25,
      CrabState.dancing => -0.65 + sinP * 0.35,
      CrabState.cancelled => -0.55 + sinP * 0.35,
      CrabState.idle => -0.22 + sinP * 0.14,
      CrabState.coffeeBreak => 0.15,
      CrabState.downloading ||
      CrabState.checking ||
      CrabState.resolvingDependencies => -0.38,
      CrabState.compiling => -0.18,
      CrabState.linking => -0.05 - sinP.abs() * 0.12,
      CrabState.failed => -0.15,
      _ => -0.2 + sinP * 0.08,
    };

    final rightArmAngle = switch (state) {
      CrabState.tickled => -0.78 - math.sin(phase * 2) * 0.38,
      CrabState.succeeded || CrabState.testsPassed => -0.85 - sinP.abs() * 0.25,
      CrabState.dancing => -0.65 - sinP * 0.35,
      CrabState.compiling => -0.55 + (sinP > 0 ? sinP * 0.65 : sinP * 0.15),
      CrabState.idle => -0.22 - sinP * 0.12,
      CrabState.coffeeBreak => -0.1,
      CrabState.downloading ||
      CrabState.checking ||
      CrabState.resolvingDependencies => -0.38,
      CrabState.linking => -0.05 - sinP.abs() * 0.12,
      CrabState.failed => -0.28 + sinP * 0.06,
      _ => -0.2 - sinP * 0.08,
    };

    final clawPaint = Paint()
      ..color = shellColor
      ..style = PaintingStyle.fill;
    final clawOutline = Paint()
      ..color = bodyShade
      ..strokeWidth = math.max(0.8, s * 0.03)
      ..style = PaintingStyle.stroke;

    void drawClaw(double side, double angle) {
      canvas.save();
      canvas.translate(side * 0.26 * s, 0.01 * s);
      canvas.rotate(side * angle);

      // Arm segment
      final armPath = Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(
          side * 0.10 * s,
          -0.04 * s,
          side * 0.13 * s,
          -0.14 * s,
        );
      canvas.drawPath(armPath, legPaint);

      // Pincer bulb
      final clawCenter = Offset(side * 0.14 * s, -0.20 * s);
      final r = 0.092 * s;
      final pincer = Path()
        ..addArc(
          Rect.fromCircle(center: clawCenter, radius: r),
          side < 0 ? -math.pi * 0.15 : math.pi * 0.6,
          math.pi * 1.55,
        )
        ..lineTo(clawCenter.dx, clawCenter.dy)
        ..close();
      canvas.drawPath(pincer, clawPaint);
      canvas.drawPath(pincer, clawOutline);
      canvas.restore();
    }

    drawClaw(-1, leftArmAngle);
    drawClaw(1, rightArmAngle);

    // 3. Eye stalks
    final stalkPaint = Paint()
      ..color = bodyShade
      ..strokeWidth = math.max(1.2, s * 0.06)
      ..strokeCap = StrokeCap.round;
    for (final side in const [-1.0, 1.0]) {
      canvas.drawLine(
        Offset(side * 0.12 * s, -0.14 * s),
        Offset(side * 0.14 * s, -0.26 * s),
        stalkPaint,
      );
    }

    // 4. Shell body
    final bodyRect = Rect.fromCenter(
      center: Offset(0, 0.05 * s),
      width: 0.62 * s,
      height: 0.39 * s,
    );
    final bodyRRect = RRect.fromRectAndRadius(
      bodyRect,
      Radius.circular(0.20 * s),
    );
    final bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bodyHighlight, shellColor, bodyShade],
        stops: const [0.0, 0.42, 1.0],
      ).createShader(bodyRect);
    canvas.drawRRect(bodyRRect, bodyPaint);

    // Soft specular highlight
    final shinePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.24)
      ..style = PaintingStyle.fill;
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(-0.08 * s, -0.055 * s),
        width: 0.22 * s,
        height: 0.075 * s,
      ),
      shinePaint,
    );

    // 5. Eyes
    final isHappy =
        state == CrabState.succeeded ||
        state == CrabState.testsPassed ||
        state == CrabState.dancing ||
        state == CrabState.tickled;
    final isBlinking =
        (state == CrabState.idle || state == CrabState.coffeeBreak) &&
        progress > 0.90;

    for (final side in const [-1.0, 1.0]) {
      final ex = side * 0.14 * s;
      final ey = -0.275 * s;
      final eyeR = 0.078 * s;

      canvas.drawCircle(Offset(ex, ey), eyeR, Paint()..color = Colors.white);
      canvas.drawCircle(
        Offset(ex, ey),
        eyeR,
        Paint()
          ..color = bodyShade
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.7, s * 0.025),
      );

      if (isHappy || isBlinking) {
        final arcPaint = Paint()
          ..color = ink
          ..strokeWidth = math.max(1.0, s * 0.036)
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        if (isHappy) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(ex, ey + eyeR * 0.25),
              width: eyeR * 1.1,
              height: eyeR * 0.9,
            ),
            math.pi,
            math.pi,
            false,
            arcPaint,
          );
        } else {
          canvas.drawLine(
            Offset(ex - eyeR * 0.45, ey),
            Offset(ex + eyeR * 0.45, ey),
            arcPaint,
          );
        }
      } else {
        final pupilShiftX = state == CrabState.failed ? 0.018 * s : 0.0;
        canvas.drawCircle(
          Offset(ex + pupilShiftX, ey + 0.005 * s),
          eyeR * 0.52,
          Paint()..color = ink,
        );
        canvas.drawCircle(
          Offset(ex + pupilShiftX - eyeR * 0.18, ey - eyeR * 0.2),
          eyeR * 0.2,
          Paint()..color = Colors.white,
        );
      }
    }

    // 6. Subtle cute smile / expression on shell
    final mouthPaint = Paint()
      ..color = ink.withValues(alpha: 0.72)
      ..strokeWidth = math.max(0.9, s * 0.032)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    if (state == CrabState.failed) {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(0, 0.135 * s),
          width: 0.13 * s,
          height: 0.08 * s,
        ),
        math.pi * 1.1,
        math.pi * 0.8,
        false,
        mouthPaint,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: Offset(0, 0.085 * s),
          width: 0.16 * s,
          height: 0.095 * s,
        ),
        math.pi * 0.12,
        math.pi * 0.76,
        false,
        mouthPaint,
      );
    }

    // 7. State props
    _paintProps(canvas, s, sinP, phase, bodyShade, ink);

    // 8. Cosmetic outfit
    _paintOutfit(canvas, s, effectiveOutfit, ink);

    canvas.restore();
  }

  void _paintProps(
    Canvas canvas,
    double s,
    double sinP,
    double phase,
    Color bodyShade,
    Color ink,
  ) {
    switch (state) {
      case CrabState.compiling:
        // Tiny swinging hammer on the right claw
        canvas.save();
        canvas.translate(0.35 * s, -0.20 * s);
        canvas.rotate(-0.45 + (sinP > 0 ? sinP * 0.95 : sinP * 0.25));
        final handle = Paint()
          ..color = const Color(0xFFB58458)
          ..strokeWidth = math.max(1.2, s * 0.045)
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset.zero, Offset(0, -0.21 * s), handle);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(0.01 * s, -0.22 * s),
              width: 0.16 * s,
              height: 0.09 * s,
            ),
            Radius.circular(0.02 * s),
          ),
          Paint()..color = const Color(0xFF9DA7B3),
        );
        canvas.restore();

        // Spark dot on strike
        if (sinP > 0.65) {
          canvas.drawCircle(
            Offset(0.42 * s, -0.02 * s),
            0.036 * s,
            Paint()..color = const Color(0xFFFFD166),
          );
        }

      case CrabState.downloading:
      case CrabState.resolvingDependencies:
      case CrabState.checking:
        // Tiny wooden crate held above/in front
        final boxCenter = Offset(
          state == CrabState.downloading ? sinP * 0.035 * s : 0,
          -0.11 * s,
        );
        final boxRect = Rect.fromCenter(
          center: boxCenter,
          width: 0.20 * s,
          height: 0.16 * s,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(boxRect, Radius.circular(0.025 * s)),
          Paint()..color = const Color(0xFFD99B52),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(boxRect, Radius.circular(0.025 * s)),
          Paint()
            ..color = const Color(0xFF8C5A2B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, s * 0.025),
        );
        canvas.drawLine(
          Offset(boxRect.left, boxRect.center.dy),
          Offset(boxRect.right, boxRect.center.dy),
          Paint()
            ..color = const Color(0xFF8C5A2B)
            ..strokeWidth = math.max(0.7, s * 0.02),
        );

      case CrabState.linking:
        // Two tiny puzzle tabs snapping together
        final gap = (1.0 - sinP.abs()) * 0.055 * s;
        final p1 = Rect.fromCenter(
          center: Offset(-0.07 * s - gap, -0.39 * s),
          width: 0.11 * s,
          height: 0.09 * s,
        );
        final p2 = Rect.fromCenter(
          center: Offset(0.07 * s + gap, -0.39 * s),
          width: 0.11 * s,
          height: 0.09 * s,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(p1, Radius.circular(0.02 * s)),
          Paint()..color = accentColor,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(p2, Radius.circular(0.02 * s)),
          Paint()..color = const Color(0xFF63D2A2),
        );

      case CrabState.failed:
        // Tiny magnifying glass
        final lensCenter = Offset(0.32 * s, -0.10 * s);
        canvas.drawLine(
          Offset(lensCenter.dx - 0.06 * s, lensCenter.dy + 0.06 * s),
          Offset(lensCenter.dx - 0.13 * s, lensCenter.dy + 0.15 * s),
          Paint()
            ..color = const Color(0xFF8C5A2B)
            ..strokeWidth = math.max(1.2, s * 0.04)
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(
          lensCenter,
          0.095 * s,
          Paint()..color = const Color(0x5579C0FF),
        );
        canvas.drawCircle(
          lensCenter,
          0.095 * s,
          Paint()
            ..color = isDark ? const Color(0xFFE6EDF3) : ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, s * 0.032),
        );

      case CrabState.coffeeBreak:
        // Tiny steaming cup on left side
        final cupRect = Rect.fromCenter(
          center: Offset(-0.34 * s, -0.02 * s),
          width: 0.14 * s,
          height: 0.14 * s,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(cupRect, Radius.circular(0.025 * s)),
          Paint()..color = const Color(0xFFF3EFE6),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(cupRect, Radius.circular(0.025 * s)),
          Paint()
            ..color = bodyShade.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, s * 0.02),
        );
        final steamPaint = Paint()
          ..color = Colors.white.withValues(alpha: 0.55)
          ..strokeWidth = math.max(0.8, s * 0.022)
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        final steamShift = math.sin(phase) * 0.025 * s;
        canvas.drawLine(
          Offset(-0.36 * s + steamShift, -0.12 * s),
          Offset(-0.35 * s - steamShift, -0.22 * s),
          steamPaint,
        );
        canvas.drawLine(
          Offset(-0.31 * s - steamShift, -0.13 * s),
          Offset(-0.32 * s + steamShift, -0.23 * s),
          steamPaint,
        );

      case CrabState.succeeded:
      case CrabState.testsPassed:
        // Two restrained celebration sparkles
        final sparkAlpha = (0.45 + 0.55 * sinP.abs()).clamp(0.0, 1.0);
        final sparkColor = accentColor.withValues(alpha: sparkAlpha);
        _drawSpark(canvas, Offset(-0.38 * s, -0.34 * s), 0.058 * s, sparkColor);
        _drawSpark(
          canvas,
          Offset(0.38 * s, -0.32 * s),
          0.05 * s,
          const Color(0xFFFFD166).withValues(alpha: sparkAlpha),
        );

      case CrabState.tickled:
        // Rosy blush cheeks
        final blushPaint = Paint()
          ..color = const Color(0xFFFF8FAB).withValues(alpha: 0.65);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(-0.18 * s, 0.05 * s),
            width: 0.10 * s,
            height: 0.055 * s,
          ),
          blushPaint,
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(0.18 * s, 0.05 * s),
            width: 0.10 * s,
            height: 0.055 * s,
          ),
          blushPaint,
        );
        // Playful giggle sparkles popping outward
        final t = (progress * 1.4).clamp(0.0, 1.0);
        final alpha = (0.55 + 0.45 * math.sin(phase * 2)).clamp(0.2, 1.0);
        _drawSpark(
          canvas,
          Offset((-0.36 - 0.08 * t) * s, (-0.30 - 0.08 * t) * s),
          0.055 * s,
          const Color(0xFFFFD166).withValues(alpha: alpha),
        );
        _drawSpark(
          canvas,
          Offset((0.36 + 0.08 * t) * s, (-0.28 - 0.08 * t) * s),
          0.048 * s,
          const Color(0xFFFF8FAB).withValues(alpha: alpha),
        );

      default:
        break;
    }
  }

  void _paintOutfit(
    Canvas canvas,
    double s,
    CrabOutfit effectiveOutfit,
    Color ink,
  ) {
    switch (effectiveOutfit) {
      case CrabOutfit.hardHat:
        final dome = Rect.fromCenter(
          center: Offset(0, -0.15 * s),
          width: 0.36 * s,
          height: 0.24 * s,
        );
        canvas.drawArc(
          dome,
          math.pi,
          math.pi,
          true,
          Paint()..color = const Color(0xFFF6C445),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(0, -0.15 * s),
              width: 0.44 * s,
              height: 0.055 * s,
            ),
            Radius.circular(0.03 * s),
          ),
          Paint()..color = const Color(0xFFD99B16),
        );

      case CrabOutfit.captain:
        final capRect = Rect.fromCenter(
          center: Offset(0, -0.22 * s),
          width: 0.36 * s,
          height: 0.14 * s,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(capRect, Radius.circular(0.04 * s)),
          Paint()..color = const Color(0xFF1E324B),
        );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(0, -0.16 * s),
            width: 0.38 * s,
            height: 0.045 * s,
          ),
          Paint()..color = ink,
        );
        // Tiny gold badge
        canvas.drawCircle(
          Offset(0, -0.22 * s),
          0.032 * s,
          Paint()..color = const Color(0xFFF4C542),
        );

      case CrabOutfit.astronaut:
        final bubbleCenter = Offset(0, -0.05 * s);
        canvas.drawCircle(
          bubbleCenter,
          0.44 * s,
          Paint()..color = const Color(0x28A8D8FF),
        );
        canvas.drawCircle(
          bubbleCenter,
          0.44 * s,
          Paint()
            ..color = const Color(0xAAFFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, s * 0.028),
        );
        canvas.drawArc(
          Rect.fromCircle(center: bubbleCenter, radius: 0.36 * s),
          math.pi * 1.15,
          math.pi * 0.35,
          false,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.0, s * 0.035)
            ..strokeCap = StrokeCap.round,
        );

      case CrabOutfit.none:
      case CrabOutfit.coffeeMug:
        break;
    }
  }

  void _drawSpark(Canvas canvas, Offset center, double r, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = math.max(1.0, r * 0.4)
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(center.dx - r, center.dy),
      Offset(center.dx + r, center.dy),
      p,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - r),
      Offset(center.dx, center.dy + r),
      p,
    );
  }

  @override
  bool shouldRepaint(covariant CrabPainter oldDelegate) {
    return oldDelegate.state != state ||
        oldDelegate.outfit != outfit ||
        oldDelegate.progress != progress ||
        oldDelegate.shellColor != shellColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.isDark != isDark;
  }
}
