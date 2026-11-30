import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/gen/app_localizations.dart';
import '../theme/watoto_theme.dart';

/// When true, Kibo's perpetual bounce is held still. Tests set this so
/// `pumpAndSettle` doesn't wait forever on an animation that never completes.
/// Reduce-motion users get the same treatment automatically.
bool debugDisableMascotAnimation = false;

/// Kibo the lion cub — lightweight mascot without Rive dependency.
///
/// States: idle bounce, cheer, think, sleep, speak (lip-sync). Swap for a Rive
/// state machine later behind the same [MascotMood] API.
enum MascotMood { idle, cheer, think, sleep, speak }

class MascotWidget extends StatefulWidget {
  const MascotWidget({
    super.key,
    this.mood = MascotMood.idle,
    this.size = 96,
    this.label,
    this.onTap,
  });

  final MascotMood mood;
  final double size;
  final String? label;
  final VoidCallback? onTap;

  @override
  State<MascotWidget> createState() => _MascotWidgetState();
}

class _MascotWidgetState extends State<MascotWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;

  static Duration _beatFor(MascotMood mood) => switch (mood) {
        MascotMood.cheer => const Duration(milliseconds: 400),
        MascotMood.speak => const Duration(milliseconds: 280),
        MascotMood.sleep => const Duration(milliseconds: 2200),
        MascotMood.idle || MascotMood.think => const Duration(milliseconds: 1200),
      };

  @override
  void initState() {
    super.initState();
    _ctl = AnimationController(vsync: this, duration: _beatFor(widget.mood));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncBounce();
  }

  @override
  void didUpdateWidget(covariant MascotWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncBounce();
  }

  /// Runs (or holds) the bounce for the current mood. Held still under
  /// reduce-motion and in tests, where a perpetual controller would stall
  /// `pumpAndSettle`.
  void _syncBounce() {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (debugDisableMascotAnimation || reduce) {
      if (_ctl.isAnimating) _ctl.stop();
      _ctl.value = 0;
      return;
    }
    final beat = _beatFor(widget.mood);
    if (_ctl.duration != beat || !_ctl.isAnimating) {
      _ctl.duration = beat;
      _ctl.repeat(reverse: true);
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
    // Six of the seven call sites let this default, so for a child using a
    // screen reader it IS the mascot's name — it has to be in their language.
    // Looked up leniently rather than via AppLocalizations.of: this widget also
    // fills loading and error states, which can render before a Localizations
    // ancestor exists, and a semantic label is never worth crashing over.
    final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
    return Semantics(
      label: widget.label ?? l10n?.mascotName ?? 'Kibo the lion cub',
      // Without this the reader says the name and then the emoji it is drawn
      // with — "Kibo the lion cub, lion face". Same rule the tiles follow.
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _ctl,
        builder: (context, child) {
          final t = reduce ? 0.0 : _ctl.value;
          final dy = switch (widget.mood) {
            MascotMood.cheer => -8 * math.sin(t * math.pi),
            MascotMood.speak => -3 * math.sin(t * math.pi),
            MascotMood.sleep => 2 * math.sin(t * math.pi),
            MascotMood.think => 0.0,
            MascotMood.idle => -4 * math.sin(t * math.pi),
          };
          final scale = widget.mood == MascotMood.cheer ? 1 + 0.08 * t : 1.0;
          final tilt = switch (widget.mood) {
            MascotMood.think => 0.06 * math.sin(t * math.pi),
            MascotMood.cheer => 0.05 * math.sin(t * math.pi * 2),
            MascotMood.speak => 0.03 * math.sin(t * math.pi * 2),
            _ => 0.0,
          };
          final body = Transform.translate(
            offset: Offset(0, dy),
            child: Transform.rotate(
              angle: tilt,
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        WatotoColors.sun.withValues(alpha: 0.35),
                        WatotoColors.cloud,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: WatotoColors.deep.withValues(alpha: 0.08),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: CustomPaint(
                    size: Size.square(widget.size * 0.82),
                    painter: _KiboPainter(widget.mood, beat: t),
                  ),
                ),
              ),
            ),
          );
          if (widget.onTap != null) {
            return RepaintBoundary(
              child: GestureDetector(onTap: widget.onTap, child: body),
            );
          }
          return RepaintBoundary(child: body);
        },
      ),
    );
  }
}

class _KiboPainter extends CustomPainter {
  const _KiboPainter(this.mood, {this.beat = 0});
  final MascotMood mood;
  final double beat;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(size.width / 2, size.height / 2);

    // Mane scallops
    final manePaint = Paint()..color = const Color(0xFFD97706);
    for (var i = 0; i < 10; i++) {
      final a = i * (2 * math.pi / 10);
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * (s * 0.27),
        s * 0.14,
        manePaint,
      );
    }

    // Ears
    final earOuter = Paint()..color = const Color(0xFFF59E0B);
    final earInner = Paint()..color = const Color(0xFFFDE68A);
    for (final dx in [-1.0, 1.0]) {
      final ec = c + Offset(dx * s * 0.24, -s * 0.24);
      canvas.drawCircle(ec, s * 0.1, earOuter);
      canvas.drawCircle(ec, s * 0.055, earInner);
    }

    // Face
    canvas.drawCircle(c, s * 0.28, Paint()..color = const Color(0xFFFBBF24));

    // Rosy cheeks
    final cheek = Paint()..color = const Color(0xFFFB7185).withValues(alpha: 0.45);
    canvas.drawCircle(c + Offset(-s * 0.15, s * 0.06), s * 0.055, cheek);
    canvas.drawCircle(c + Offset(s * 0.15, s * 0.06), s * 0.055, cheek);

    // Eyes by mood
    final eyePaint = Paint()
      ..color = const Color(0xFF1E293B)
      ..strokeWidth = s * 0.035
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final dotPaint = Paint()..color = const Color(0xFF1E293B);

    if (mood == MascotMood.sleep) {
      for (final dx in [-1.0, 1.0]) {
        final ex = c.dx + dx * s * 0.1;
        final ey = c.dy - s * 0.03;
        canvas.drawArc(
          Rect.fromCenter(center: Offset(ex, ey), width: s * 0.09, height: s * 0.06),
          0,
          math.pi,
          false,
          eyePaint,
        );
      }
    } else if (mood == MascotMood.cheer) {
      for (final dx in [-1.0, 1.0]) {
        final ex = c.dx + dx * s * 0.1;
        final ey = c.dy - s * 0.02;
        canvas.drawArc(
          Rect.fromCenter(center: Offset(ex, ey), width: s * 0.09, height: s * 0.08),
          math.pi,
          math.pi,
          false,
          eyePaint,
        );
      }
    } else {
      final blinking = beat > 0.9;
      final eyeOffset = mood == MascotMood.think ? s * 0.02 : 0.0;
      for (final dx in [-1.0, 1.0]) {
        final ec = c + Offset(dx * s * 0.1 + eyeOffset, -s * 0.04);
        if (blinking) {
          canvas.drawLine(
            ec + Offset(-s * 0.035, 0),
            ec + Offset(s * 0.035, 0),
            eyePaint,
          );
        } else {
          canvas.drawCircle(ec, s * 0.042, dotPaint);
          canvas.drawCircle(
            ec + Offset(-s * 0.012, -s * 0.014),
            s * 0.014,
            Paint()..color = Colors.white,
          );
        }
      }
    }

    // Muzzle + nose + mouth
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, s * 0.09),
        width: s * 0.22,
        height: s * 0.14,
      ),
      Paint()..color = const Color(0xFFFEF3C7),
    );
    canvas.drawCircle(
      c + Offset(0, s * 0.055),
      s * 0.04,
      Paint()..color = const Color(0xFF78350F),
    );
    if (mood == MascotMood.cheer) {
      canvas.drawArc(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.11),
          width: s * 0.12,
          height: s * 0.08,
        ),
        0,
        math.pi,
        false,
        eyePaint,
      );
      // Celebration sparkles & waving paw
      final sparkle = Paint()..color = const Color(0xFF0EA5E9);
      canvas.drawCircle(c + Offset(-s * 0.36, -s * 0.32), s * 0.035, sparkle);
      canvas.drawCircle(c + Offset(s * 0.36, -s * 0.32), s * 0.035, sparkle);
      final pawOffset = Offset(s * 0.33, s * 0.14 - s * 0.06 * math.sin(beat * math.pi));
      canvas.drawCircle(pawOffset, s * 0.075, Paint()..color = const Color(0xFFFBBF24));
    } else if (mood == MascotMood.speak) {
      final mouthHeight = s * (0.03 + 0.065 * beat);
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.12),
          width: s * 0.1,
          height: mouthHeight,
        ),
        Paint()..color = const Color(0xFF78350F),
      );
    } else if (mood == MascotMood.think) {
      canvas.drawLine(
        c + Offset(-s * 0.04, s * 0.12),
        c + Offset(s * 0.04, s * 0.11),
        eyePaint,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.1),
          width: s * 0.1,
          height: s * 0.06,
        ),
        0.15,
        math.pi - 0.3,
        false,
        eyePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _KiboPainter old) =>
      old.mood != mood || old.beat != beat;
}
