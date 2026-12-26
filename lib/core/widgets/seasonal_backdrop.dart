import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/seasonal_effects.dart';

/// Lightweight ambient seasonal particle overlay rendered via [CustomPaint].
///
/// Honors [MediaQuery.disableAnimationsOf] and [SeasonalConfig.effectsEnabled]:
/// when animations are disabled it draws a crisp static constellation of specks
/// with zero active [AnimationController] ticker (keeping battery usage low and
/// widget tests fast under `pumpAndSettle`).
class SeasonalBackdrop extends StatefulWidget {
  const SeasonalBackdrop({
    super.key,
    required this.config,
    required this.child,
    this.burstTrigger = 0,
    this.particleCount = 26,
  });

  final SeasonalConfig config;
  final Widget child;

  /// Increment to trigger a short playful flurry burst (e.g. secret taps).
  final int burstTrigger;
  final int particleCount;

  @override
  State<SeasonalBackdrop> createState() => _SeasonalBackdropState();
}

class _SeasonalBackdropState extends State<SeasonalBackdrop>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  late final List<_Particle> _particles;
  int _lastBurstTrigger = 0;
  double _burstBoost = 0.0;

  @override
  void initState() {
    super.initState();
    _particles = _generateParticles(widget.particleCount);
    _lastBurstTrigger = widget.burstTrigger;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SeasonalBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.burstTrigger != _lastBurstTrigger) {
      _lastBurstTrigger = widget.burstTrigger;
      _burstBoost = 1.0;
    }
    _syncTicker();
  }

  void _syncTicker() {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final shouldAnimate = widget.config.effectsEnabled && !disableAnimations;
    if (shouldAnimate) {
      if (_controller == null) {
        _controller =
            AnimationController(
              vsync: this,
              duration: const Duration(seconds: 18),
            )..addListener(() {
              if (_burstBoost > 0) {
                _burstBoost = math.max(0.0, _burstBoost - 0.008);
              }
            });
        _controller!.repeat();
      } else if (!_controller!.isAnimating) {
        _controller!.repeat();
      }
    } else {
      _controller?.stop();
      _controller?.dispose();
      _controller = null;
      _burstBoost = 0.0;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  static List<_Particle> _generateParticles(int count) {
    final rng = math.Random(20150515); // Deterministic seed (Rust 1.0 release).
    return List<_Particle>.generate(count, (index) {
      return _Particle(
        x: rng.nextDouble(),
        y: rng.nextDouble(),
        radius: 1.1 + rng.nextDouble() * 2.2,
        speed: 0.4 + rng.nextDouble() * 0.9,
        swayAmp: 0.015 + rng.nextDouble() * 0.035,
        phase: rng.nextDouble() * math.pi * 2,
        alpha: 0.20 + rng.nextDouble() * 0.38,
        useSecondary: rng.nextBool(),
      );
    }, growable: false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.config.effectsEnabled) return widget.child;

    final controller = _controller;
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: controller != null
                ? AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) => CustomPaint(
                      painter: _SeasonalPainter(
                        progress: controller.value,
                        particles: _particles,
                        config: widget.config,
                        burstBoost: _burstBoost,
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: _SeasonalPainter(
                      progress: 0.25,
                      particles: _particles,
                      config: widget.config,
                      burstBoost: 0.0,
                    ),
                  ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _Particle {
  const _Particle({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.swayAmp,
    required this.phase,
    required this.alpha,
    required this.useSecondary,
  });

  final double x;
  final double y;
  final double radius;
  final double speed;
  final double swayAmp;
  final double phase;
  final double alpha;
  final bool useSecondary;
}

class _SeasonalPainter extends CustomPainter {
  const _SeasonalPainter({
    required this.progress,
    required this.particles,
    required this.config,
    required this.burstBoost,
  });

  final double progress;
  final List<_Particle> particles;
  final SeasonalConfig config;
  final double burstBoost;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final boostScale = 1.0 + burstBoost * 0.45;
    final alphaBoost = burstBoost * 0.25;

    for (final p in particles) {
      final t = (progress * p.speed + p.y) % 1.0;
      final sway = math.sin(progress * math.pi * 2 * p.speed + p.phase);
      final double dx = ((p.x + sway * p.swayAmp) % 1.0) * size.width;
      final double dy = switch (config.season) {
        AppSeason.summer => (p.y + sway * 0.04).clamp(0.05, 0.95) * size.height,
        _ => t * (size.height + 16) - 8,
      };

      final color = p.useSecondary
          ? config.secondaryParticleColor
          : config.particleColor;
      final twinkle = config.season == AppSeason.summer
          ? (0.5 + 0.5 * math.sin(progress * math.pi * 4 + p.phase))
          : 1.0;
      paint.color = color.withValues(
        alpha: (p.alpha * twinkle + alphaBoost).clamp(0.08, 0.82),
      );

      switch (config.season) {
        case AppSeason.autumn:
          canvas.save();
          canvas.translate(dx, dy);
          canvas.rotate(sway * 0.8 + p.phase);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.radius * 2.5 * boostScale,
              height: p.radius * 1.2 * boostScale,
            ),
            paint,
          );
          canvas.restore();
        case AppSeason.spring:
          canvas.save();
          canvas.translate(dx, dy);
          canvas.rotate(progress * math.pi * 2 * p.speed + p.phase);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.radius * 2.1 * boostScale,
              height: p.radius * 1.15 * boostScale,
            ),
            paint,
          );
          canvas.restore();
        case AppSeason.winter:
        case AppSeason.summer:
          canvas.drawCircle(Offset(dx, dy), p.radius * boostScale, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SeasonalPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.config != config ||
        oldDelegate.burstBoost != burstBoost;
  }
}
