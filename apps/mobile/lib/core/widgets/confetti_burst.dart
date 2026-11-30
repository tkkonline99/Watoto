import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/watoto_theme.dart';
import 'mascot_widget.dart' show debugDisableMascotAnimation;

/// Lightweight savanna confetti burst overlay for celebrations.
///
/// Plays once over [duration] and stops cleanly so widget tests using
/// `pumpAndSettle` never hang.
class ConfettiBurst extends StatefulWidget {
  const ConfettiBurst({
    super.key,
    this.duration = const Duration(milliseconds: 1800),
  });

  final Duration duration;

  @override
  State<ConfettiBurst> createState() => _ConfettiBurstState();
}

class _ConfettiBurstState extends State<ConfettiBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(42);
    const colors = [
      WatotoColors.mango,
      WatotoColors.sky,
      WatotoColors.leaf,
      Color(0xFFFF758F),
      WatotoColors.sun,
    ];
    _particles = List.generate(28, (i) {
      return _Particle(
        x: rng.nextDouble(),
        speedY: 0.45 + rng.nextDouble() * 0.65,
        driftX: (rng.nextDouble() - 0.5) * 0.25,
        size: 6 + rng.nextDouble() * 7,
        rotation: rng.nextDouble() * math.pi * 2,
        color: colors[i % colors.length],
      );
    });
    _ctl = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!debugDisableMascotAnimation && !reduce && !_ctl.isAnimating && _ctl.value == 0) {
      _ctl.forward();
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (debugDisableMascotAnimation || reduce) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _ctl,
          builder: (context, _) {
            if (_ctl.isCompleted) return const SizedBox.shrink();
            return CustomPaint(
              size: Size.infinite,
              painter: _ConfettiPainter(_particles, _ctl.value),
            );
          },
        ),
      ),
    );
  }
}

class _Particle {
  const _Particle({
    required this.x,
    required this.speedY,
    required this.driftX,
    required this.size,
    required this.rotation,
    required this.color,
  });

  final double x;
  final double speedY;
  final double driftX;
  final double size;
  final double rotation;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.particles, this.t);
  final List<_Particle> particles;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = (1.0 - t).clamp(0.0, 1.0);
    for (final p in particles) {
      final dx = (p.x + p.driftX * t) * size.width;
      final dy = (-0.05 + p.speedY * t) * size.height;
      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(p.rotation + t * 6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.6),
          const Radius.circular(2),
        ),
        Paint()..color = p.color.withValues(alpha: alpha),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}
