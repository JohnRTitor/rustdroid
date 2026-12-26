import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'crab_painter.dart';
import 'crab_state.dart';

/// Optional hidden underwater aquarium scene launched from `:aquarium`.
///
/// Honors [MediaQuery.disableAnimationsOf]: renders a serene static frame with
/// no active ticker when reduced motion is enabled.
class CrabAquariumSheet extends StatefulWidget {
  const CrabAquariumSheet({super.key, this.outfit = CrabOutfit.none});

  final CrabOutfit outfit;

  static Future<void> show(
    BuildContext context, {
    CrabOutfit outfit = CrabOutfit.none,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0A2239),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => CrabAquariumSheet(outfit: outfit),
    );
  }

  @override
  State<CrabAquariumSheet> createState() => _CrabAquariumSheetState();
}

class _CrabAquariumSheetState extends State<CrabAquariumSheet>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  void _syncTicker() {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (!disableAnimations) {
      if (_controller == null) {
        _controller = AnimationController(
          vsync: this,
          duration: const Duration(seconds: 12),
        )..repeat();
      } else if (!_controller!.isAnimating) {
        _controller!.repeat();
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
    final controller = _controller;

    return SafeArea(
      child: SizedBox(
        height: 300,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                child: controller != null
                    ? AnimatedBuilder(
                        animation: controller,
                        builder: (context, _) => _AquariumScene(
                          progress: controller.value,
                          outfit: widget.outfit,
                          animate: true,
                        ),
                      )
                    : _AquariumScene(
                        progress: 0.28,
                        outfit: widget.outfit,
                        animate: false,
                      ),
              ),
            ),
            Positioned(
              top: 12,
              left: 16,
              right: 8,
              child: Row(
                children: [
                  const Text(
                    'Crab Aquarium',
                    style: TextStyle(
                      color: Color(0xFFE6F4FA),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Take a breather',
                    style: TextStyle(
                      color: const Color(0xFFE6F4FA).withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Color(0xFFE6F4FA),
                      size: 20,
                    ),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AquariumScene extends StatelessWidget {
  const _AquariumScene({
    required this.progress,
    required this.outfit,
    required this.animate,
  });

  final double progress;
  final CrabOutfit outfit;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final crabX = 0.5 + math.sin(progress * math.pi * 2) * 0.28;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(painter: _AquariumPainter(progress: progress)),
            ),
            Positioned(
              left: (constraints.maxWidth * crabX - 28).clamp(
                12.0,
                math.max(12.0, constraints.maxWidth - 68),
              ),
              bottom: 34,
              child: CrabMascot(
                state: CrabState.idle,
                outfit: outfit,
                size: 56,
                animate: animate,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AquariumPainter extends CustomPainter {
  const _AquariumPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final phase = progress * math.pi * 2;

    // Ocean gradient
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0E3B5C), Color(0xFF0A2239), Color(0xFF071625)],
        ).createShader(rect),
    );

    // Subtle sunlight rays
    final rayPaint = Paint()..color = const Color(0x129CE5FF);
    for (int i = 0; i < 3; i++) {
      final base = size.width * (0.18 + i * 0.3) + math.sin(phase + i) * 14;
      final ray = Path()
        ..moveTo(base, 0)
        ..lineTo(base + 48, 0)
        ..lineTo(base + 115, size.height)
        ..lineTo(base + 22, size.height)
        ..close();
      canvas.drawPath(ray, rayPaint);
    }

    // Swaying kelp
    final kelpPaint = Paint()
      ..color = const Color(0xFF2D6A4F)
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final xFrac in const [0.10, 0.16, 0.84, 0.90]) {
      final baseX = size.width * xFrac;
      final sway = math.sin(phase + xFrac * 10) * 12;
      final h = size.height * (0.34 + (xFrac > 0.5 ? 0.08 : 0.02));
      final path = Path()
        ..moveTo(baseX, size.height - 26)
        ..quadraticBezierTo(
          baseX + sway,
          size.height - h * 0.55,
          baseX - sway * 0.6,
          size.height - h,
        );
      canvas.drawPath(path, kelpPaint);
    }

    // Little fish swimming calmly
    final fishes = const [
      (y: 0.34, speed: 1.0, offset: 0.1, color: Color(0xFFFFB703), r: 10.0),
      (y: 0.48, speed: -1.0, offset: 0.6, color: Color(0xFF8ECAE6), r: 8.5),
      (y: 0.28, speed: 1.0, offset: 0.42, color: Color(0xFFFB8500), r: 7.5),
    ];
    for (final f in fishes) {
      final raw = (f.offset + progress * f.speed) % 1.0;
      final x = (raw < 0 ? raw + 1.0 : raw) * (size.width + 60) - 30;
      final y = size.height * f.y + math.sin(phase * 2 + f.offset * 8) * 6;
      final dir = f.speed > 0 ? 1.0 : -1.0;
      final fishPaint = Paint()..color = f.color.withValues(alpha: 0.85);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: f.r * 2.2,
          height: f.r * 1.3,
        ),
        fishPaint,
      );
      final tail = Path()
        ..moveTo(x - dir * f.r, y)
        ..lineTo(x - dir * f.r * 1.85, y - f.r * 0.6)
        ..lineTo(x - dir * f.r * 1.85, y + f.r * 0.6)
        ..close();
      canvas.drawPath(tail, fishPaint);
      canvas.drawCircle(
        Offset(x + dir * f.r * 0.55, y - f.r * 0.12),
        1.5,
        Paint()..color = const Color(0xFF0A2239),
      );
    }

    // Rising bubbles
    final bubblePaint = Paint()
      ..color = const Color(0x66D9F3FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (int i = 0; i < 8; i++) {
      final bx = size.width * (0.14 + (i * 0.11)) + math.sin(phase + i * 2) * 8;
      final t = (progress * (0.65 + (i % 3) * 0.25) + i * 0.19) % 1.0;
      final by = (size.height - 34) * (1.0 - t);
      canvas.drawCircle(Offset(bx, by), 2.5 + (i % 3) * 1.5, bubblePaint);
    }

    // Sandy seabed
    final sand = Path()
      ..moveTo(0, size.height - 32)
      ..quadraticBezierTo(
        size.width * 0.25,
        size.height - 46,
        size.width * 0.5,
        size.height - 34,
      )
      ..quadraticBezierTo(
        size.width * 0.78,
        size.height - 22,
        size.width,
        size.height - 38,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(sand, Paint()..color = const Color(0xFFD6B98C));
  }

  @override
  bool shouldRepaint(covariant _AquariumPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
