import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Renders cohesive custom vector illustrations for common kid-friendly
/// subjects (animals, fruits, nature, everyday objects), falling back to the
/// [glyph] text for anything else.
class IllustratedGlyph extends StatelessWidget {
  const IllustratedGlyph({
    super.key,
    required this.glyph,
    this.size = 44,
  });

  final String glyph;
  final double size;

  static const _supported = {
    '⚽',
    '⭐',
    '🌟',
    '☀️',
    '🌞',
    '🍎',
    '❤️',
    '🌳',
    '🌲',
    '🏠',
    '🏡',
    '🌸',
    '🌺',
    '🐘',
    '🐶',
    '🐕',
    '🐱',
    '🐈',
    '🦁',
    '🦆',
    '🐦',
    '🐟',
    '🐠',
    '🚗',
    '🚙',
    '🐰',
    '🐻',
    '🐮',
    '🐄',
    '🐸',
    '🦋',
    '🐢',
    '🍌',
    '🥭',
    '🥕',
    '🍪',
    '🥤',
    '🔔',
    '🥁',
    '📖',
    '📚',
    '🤖',
    '🌙',
    '☁️',
    '🌧️',
    '💧',
    '🌱',
    '🎈',
    '🕐',
  };

  static bool supports(String glyph) => _supported.contains(glyph);

  @override
  Widget build(BuildContext context) {
    if (!supports(glyph)) {
      return Text(glyph, style: TextStyle(fontSize: size * 0.62, height: 1));
    }
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _VectorGlyphPainter(glyph),
          ),
          // Preserve glyph text node for finder/accessibility parity without
          // drawing OS emoji over the custom vector illustration.
          ExcludeSemantics(
            child: Opacity(
              opacity: 0,
              child: SizedBox(
                width: 1,
                height: 1,
                child: Text(glyph, style: const TextStyle(fontSize: 1)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VectorGlyphPainter extends CustomPainter {
  const _VectorGlyphPainter(this.glyph);
  final String glyph;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(size.width / 2, size.height / 2);

    switch (glyph) {
      case '⚽':
        _paintBall(canvas, c, s);
      case '⭐' || '🌟':
        _paintStar(canvas, c, s);
      case '☀️' || '🌞':
        _paintSun(canvas, c, s);
      case '🍎':
        _paintApple(canvas, c, s);
      case '❤️':
        _paintHeart(canvas, c, s);
      case '🌳' || '🌲':
        _paintTree(canvas, c, s);
      case '🏠' || '🏡':
        _paintHouse(canvas, c, s);
      case '🌸' || '🌺':
        _paintFlower(canvas, c, s);
      case '🐘':
        _paintElephant(canvas, c, s);
      case '🐶' || '🐕':
        _paintDog(canvas, c, s);
      case '🐱' || '🐈':
        _paintCat(canvas, c, s);
      case '🦁':
        _paintLion(canvas, c, s);
      case '🦆' || '🐦':
        _paintBird(canvas, c, s);
      case '🐟' || '🐠':
        _paintFish(canvas, c, s);
      case '🚗' || '🚙':
        _paintCar(canvas, c, s);
      case '🐰':
        _paintBunny(canvas, c, s);
      case '🐻':
        _paintBear(canvas, c, s);
      case '🐮' || '🐄':
        _paintCow(canvas, c, s);
      case '🐸':
        _paintFrog(canvas, c, s);
      case '🦋':
        _paintButterfly(canvas, c, s);
      case '🐢':
        _paintTurtle(canvas, c, s);
      case '🍌':
        _paintBanana(canvas, c, s);
      case '🥭':
        _paintMango(canvas, c, s);
      case '🥕':
        _paintCarrot(canvas, c, s);
      case '🍪':
        _paintCookie(canvas, c, s);
      case '🥤':
        _paintCup(canvas, c, s);
      case '🔔':
        _paintBell(canvas, c, s);
      case '🥁':
        _paintDrum(canvas, c, s);
      case '📖' || '📚':
        _paintBook(canvas, c, s);
      case '🤖':
        _paintRobot(canvas, c, s);
      case '🌙':
        _paintMoon(canvas, c, s);
      case '☁️':
        _paintCloud(canvas, c, s, rain: false);
      case '🌧️':
        _paintCloud(canvas, c, s, rain: true);
      case '💧':
        _paintDrop(canvas, c, s);
      case '🌱':
        _paintSprout(canvas, c, s);
      case '🎈':
        _paintBalloon(canvas, c, s);
      case '🕐':
        _paintClock(canvas, c, s);
    }
  }

  void _paintBall(Canvas canvas, Offset c, double s) {
    final r = s * 0.42;
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = const Color(0xFF1E3A5F)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.05,
    );
    final patch = Paint()..color = const Color(0xFF1E3A5F);
    canvas.drawCircle(c, r * 0.28, patch);
    for (var i = 0; i < 5; i++) {
      final a = i * (2 * math.pi / 5) - math.pi / 2;
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * (r * 0.68),
        r * 0.16,
        patch,
      );
    }
  }

  void _paintStar(Canvas canvas, Offset c, double s) {
    final path = Path();
    final outer = s * 0.44;
    final inner = s * 0.2;
    for (var i = 0; i < 10; i++) {
      final r = i.isEven ? outer : inner;
      final a = i * math.pi / 5 - math.pi / 2;
      final pt = c + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFB703));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFE07A00)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.04,
    );
  }

  void _paintSun(Canvas canvas, Offset c, double s) {
    final rayPaint = Paint()
      ..color = const Color(0xFFFFB703)
      ..strokeWidth = s * 0.07
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (s * 0.3),
        c + Offset(math.cos(a), math.sin(a)) * (s * 0.44),
        rayPaint,
      );
    }
    canvas.drawCircle(c, s * 0.24, Paint()..color = const Color(0xFFFFD166));
  }

  void _paintApple(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(
      c + Offset(0, s * 0.06),
      s * 0.34,
      Paint()..color = const Color(0xFFE63946),
    );
    canvas.drawCircle(
      c + Offset(-s * 0.12, -s * 0.04),
      s * 0.08,
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
    canvas.drawLine(
      c + Offset(0, -s * 0.24),
      c + Offset(s * 0.04, -s * 0.38),
      Paint()
        ..color = const Color(0xFF6B4226)
        ..strokeWidth = s * 0.06
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(s * 0.14, -s * 0.3),
        width: s * 0.18,
        height: s * 0.1,
      ),
      Paint()..color = const Color(0xFF4CAF50),
    );
  }

  void _paintHeart(Canvas canvas, Offset c, double s) {
    final w = s * 0.72;
    final h = s * 0.66;
    final top = c.dy - h * 0.35;
    final path = Path()
      ..moveTo(c.dx, top + h * 0.3)
      ..cubicTo(
        c.dx - w * 0.55,
        top - h * 0.25,
        c.dx - w * 0.55,
        top + h * 0.6,
        c.dx,
        top + h * 0.95,
      )
      ..cubicTo(
        c.dx + w * 0.55,
        top + h * 0.6,
        c.dx + w * 0.55,
        top - h * 0.25,
        c.dx,
        top + h * 0.3,
      );
    canvas.drawPath(path, Paint()..color = const Color(0xFFE63946));
  }

  void _paintTree(Canvas canvas, Offset c, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.24),
          width: s * 0.16,
          height: s * 0.32,
        ),
        Radius.circular(s * 0.04),
      ),
      Paint()..color = const Color(0xFF7F5539),
    );
    canvas.drawCircle(
      c + Offset(0, -s * 0.08),
      s * 0.28,
      Paint()..color = const Color(0xFF4CAF50),
    );
    canvas.drawCircle(
      c + Offset(-s * 0.14, 0),
      s * 0.2,
      Paint()..color = const Color(0xFF66BB6A),
    );
    canvas.drawCircle(
      c + Offset(s * 0.14, 0),
      s * 0.2,
      Paint()..color = const Color(0xFF43A047),
    );
  }

  void _paintHouse(Canvas canvas, Offset c, double s) {
    final roof = Path()
      ..moveTo(c.dx - s * 0.38, c.dy)
      ..lineTo(c.dx, c.dy - s * 0.36)
      ..lineTo(c.dx + s * 0.38, c.dy)
      ..close();
    canvas.drawPath(roof, Paint()..color = const Color(0xFFE76F51));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(c.dx - s * 0.28, c.dy, s * 0.56, s * 0.34),
        Radius.circular(s * 0.04),
      ),
      Paint()..color = const Color(0xFFFFF3D6),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(c.dx - s * 0.08, c.dy + s * 0.12, s * 0.16, s * 0.22),
        Radius.circular(s * 0.03),
      ),
      Paint()..color = const Color(0xFF8D5524),
    );
  }

  void _paintFlower(Canvas canvas, Offset c, double s) {
    final petal = Paint()..color = const Color(0xFFFF758F);
    for (var i = 0; i < 5; i++) {
      final a = i * (2 * math.pi / 5) - math.pi / 2;
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * (s * 0.22),
        s * 0.16,
        petal,
      );
    }
    canvas.drawCircle(c, s * 0.14, Paint()..color = const Color(0xFFFFD166));
  }

  void _paintFaceEyes(Canvas canvas, Offset c, double s) {
    final eye = Paint()..color = const Color(0xFF1D3557);
    canvas.drawCircle(c + Offset(-s * 0.12, -s * 0.02), s * 0.045, eye);
    canvas.drawCircle(c + Offset(s * 0.12, -s * 0.02), s * 0.045, eye);
  }

  void _paintElephant(Canvas canvas, Offset c, double s) {
    final earPaint = Paint()..color = const Color(0xFF90A4AE);
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(-s * 0.26, 0),
        width: s * 0.24,
        height: s * 0.34,
      ),
      earPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(s * 0.26, 0),
        width: s * 0.24,
        height: s * 0.34,
      ),
      earPaint,
    );
    canvas.drawCircle(c, s * 0.28, Paint()..color = const Color(0xFFB0BEC5));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.22),
          width: s * 0.13,
          height: s * 0.26,
        ),
        Radius.circular(s * 0.06),
      ),
      Paint()..color = const Color(0xFFB0BEC5),
    );
    _paintFaceEyes(canvas, c, s);
  }

  void _paintDog(Canvas canvas, Offset c, double s) {
    final earPaint = Paint()..color = const Color(0xFF8D5524);
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(-s * 0.25, -s * 0.06),
        width: s * 0.18,
        height: s * 0.32,
      ),
      earPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(s * 0.25, -s * 0.06),
        width: s * 0.18,
        height: s * 0.32,
      ),
      earPaint,
    );
    canvas.drawCircle(c, s * 0.28, Paint()..color = const Color(0xFFD49A6A));
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, s * 0.12),
        width: s * 0.22,
        height: s * 0.14,
      ),
      Paint()..color = const Color(0xFFFFE5CC),
    );
    canvas.drawCircle(
      c + Offset(0, s * 0.09),
      s * 0.055,
      Paint()..color = const Color(0xFF3E2723),
    );
    _paintFaceEyes(canvas, c, s);
  }

  void _paintCat(Canvas canvas, Offset c, double s) {
    final base = Paint()..color = const Color(0xFFF4A261);
    final leftEar = Path()
      ..moveTo(c.dx - s * 0.26, c.dy - s * 0.08)
      ..lineTo(c.dx - s * 0.24, c.dy - s * 0.36)
      ..lineTo(c.dx - s * 0.05, c.dy - s * 0.2)
      ..close();
    final rightEar = Path()
      ..moveTo(c.dx + s * 0.26, c.dy - s * 0.08)
      ..lineTo(c.dx + s * 0.24, c.dy - s * 0.36)
      ..lineTo(c.dx + s * 0.05, c.dy - s * 0.2)
      ..close();
    canvas.drawPath(leftEar, base);
    canvas.drawPath(rightEar, base);
    canvas.drawCircle(c, s * 0.27, base);
    canvas.drawCircle(
      c + Offset(0, s * 0.09),
      s * 0.045,
      Paint()..color = const Color(0xFFE76F51),
    );
    _paintFaceEyes(canvas, c, s);
  }

  void _paintLion(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(c, s * 0.38, Paint()..color = const Color(0xFFD97706));
    canvas.drawCircle(c, s * 0.26, Paint()..color = const Color(0xFFFBBF24));
    canvas.drawCircle(
      c + Offset(0, s * 0.09),
      s * 0.05,
      Paint()..color = const Color(0xFF5C3A21),
    );
    _paintFaceEyes(canvas, c, s);
  }

  void _paintBird(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(
      c + Offset(-s * 0.04, 0),
      s * 0.26,
      Paint()..color = const Color(0xFF4CC9F0),
    );
    final beak = Path()
      ..moveTo(c.dx + s * 0.18, c.dy - s * 0.04)
      ..lineTo(c.dx + s * 0.38, c.dy + s * 0.02)
      ..lineTo(c.dx + s * 0.18, c.dy + s * 0.08)
      ..close();
    canvas.drawPath(beak, Paint()..color = const Color(0xFFFFB703));
    canvas.drawCircle(
      c + Offset(s * 0.08, -s * 0.06),
      s * 0.045,
      Paint()..color = const Color(0xFF1D3557),
    );
  }

  void _paintFish(Canvas canvas, Offset c, double s) {
    final tail = Path()
      ..moveTo(c.dx - s * 0.16, c.dy)
      ..lineTo(c.dx - s * 0.38, c.dy - s * 0.18)
      ..lineTo(c.dx - s * 0.38, c.dy + s * 0.18)
      ..close();
    canvas.drawPath(tail, Paint()..color = const Color(0xFFFB8500));
    canvas.drawOval(
      Rect.fromCenter(center: c, width: s * 0.52, height: s * 0.36),
      Paint()..color = const Color(0xFF219EBC),
    );
    canvas.drawCircle(
      c + Offset(s * 0.12, -s * 0.04),
      s * 0.045,
      Paint()..color = Colors.white,
    );
  }

  void _paintCar(Canvas canvas, Offset c, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, -s * 0.08),
          width: s * 0.44,
          height: s * 0.22,
        ),
        Radius.circular(s * 0.08),
      ),
      Paint()..color = const Color(0xFFE63946),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.06),
          width: s * 0.72,
          height: s * 0.22,
        ),
        Radius.circular(s * 0.07),
      ),
      Paint()..color = const Color(0xFFE63946),
    );
    final wheel = Paint()..color = const Color(0xFF1D3557);
    canvas.drawCircle(c + Offset(-s * 0.2, s * 0.2), s * 0.09, wheel);
    canvas.drawCircle(c + Offset(s * 0.2, s * 0.2), s * 0.09, wheel);
  }

  void _paintBunny(Canvas canvas, Offset c, double s) {
    final white = Paint()..color = const Color(0xFFF8F9FA);
    final outline = Paint()
      ..color = const Color(0xFF1D3557)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.035;
    final pink = Paint()..color = const Color(0xFFFF8FAB);
    for (final dx in [-s * 0.13, s * 0.13]) {
      final ear = Rect.fromCenter(
        center: c + Offset(dx, -s * 0.22),
        width: s * 0.15,
        height: s * 0.34,
      );
      canvas.drawOval(ear, white);
      canvas.drawOval(ear, outline);
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(dx, -s * 0.22),
          width: s * 0.07,
          height: s * 0.22,
        ),
        pink,
      );
    }
    canvas.drawCircle(c + Offset(0, s * 0.08), s * 0.25, white);
    canvas.drawCircle(c + Offset(0, s * 0.08), s * 0.25, outline);
    _paintFaceEyes(canvas, c + Offset(0, s * 0.08), s * 0.9);
    canvas.drawCircle(c + Offset(0, s * 0.14), s * 0.04, pink);
  }

  void _paintBear(Canvas canvas, Offset c, double s) {
    final brown = Paint()..color = const Color(0xFF9C6644);
    final snout = Paint()..color = const Color(0xFFE6CCB2);
    for (final dx in [-s * 0.22, s * 0.22]) {
      canvas.drawCircle(c + Offset(dx, -s * 0.2), s * 0.12, brown);
      canvas.drawCircle(c + Offset(dx, -s * 0.2), s * 0.06, snout);
    }
    canvas.drawCircle(c + Offset(0, s * 0.04), s * 0.28, brown);
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, s * 0.12),
        width: s * 0.2,
        height: s * 0.14,
      ),
      snout,
    );
    _paintFaceEyes(canvas, c + Offset(0, s * 0.02), s);
    canvas.drawCircle(
      c + Offset(0, s * 0.09),
      s * 0.045,
      Paint()..color = const Color(0xFF3E2723),
    );
  }

  void _paintCow(Canvas canvas, Offset c, double s) {
    final white = Paint()..color = Colors.white;
    final spot = Paint()..color = const Color(0xFF2B2D42);
    final outline = Paint()
      ..color = const Color(0xFF1D3557)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.035;
    for (final dx in [-s * 0.28, s * 0.28]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(dx, -s * 0.12),
          width: s * 0.16,
          height: s * 0.1,
        ),
        spot,
      );
    }
    canvas.drawCircle(c, s * 0.26, white);
    canvas.drawCircle(c + Offset(-s * 0.1, -s * 0.1), s * 0.08, spot);
    canvas.drawCircle(c, s * 0.26, outline);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.14),
          width: s * 0.34,
          height: s * 0.18,
        ),
        Radius.circular(s * 0.09),
      ),
      Paint()..color = const Color(0xFFFFB3C1),
    );
    _paintFaceEyes(canvas, c + Offset(0, -s * 0.03), s * 0.9);
  }

  void _paintFrog(Canvas canvas, Offset c, double s) {
    final green = Paint()..color = const Color(0xFF52B788);
    for (final dx in [-s * 0.16, s * 0.16]) {
      canvas.drawCircle(c + Offset(dx, -s * 0.18), s * 0.11, green);
      canvas.drawCircle(
        c + Offset(dx, -s * 0.18),
        s * 0.06,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        c + Offset(dx, -s * 0.18),
        s * 0.035,
        Paint()..color = const Color(0xFF1D3557),
      );
    }
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, s * 0.05),
        width: s * 0.58,
        height: s * 0.42,
      ),
      green,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: c + Offset(0, s * 0.04),
        width: s * 0.3,
        height: s * 0.18,
      ),
      0.2,
      math.pi - 0.4,
      false,
      Paint()
        ..color = const Color(0xFF1D3557)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.04
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintButterfly(Canvas canvas, Offset c, double s) {
    final wingTop = Paint()..color = const Color(0xFFFFB703);
    final wingBot = Paint()..color = const Color(0xFFFB8500);
    for (final sx in [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(sx * s * 0.2, -s * 0.1),
          width: s * 0.32,
          height: s * 0.26,
        ),
        wingTop,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: c + Offset(sx * s * 0.16, s * 0.14),
          width: s * 0.24,
          height: s * 0.22,
        ),
        wingBot,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: s * 0.1, height: s * 0.52),
        Radius.circular(s * 0.05),
      ),
      Paint()..color = const Color(0xFF3E2723),
    );
  }

  void _paintTurtle(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(
      c + Offset(s * 0.28, s * 0.02),
      s * 0.11,
      Paint()..color = const Color(0xFF74C69D),
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: c + Offset(-s * 0.04, s * 0.12),
        width: s * 0.54,
        height: s * 0.48,
      ),
      math.pi,
      math.pi,
      true,
      Paint()..color = const Color(0xFF2D6A4F),
    );
    for (final dx in [-s * 0.2, s * 0.1]) {
      canvas.drawCircle(
        c + Offset(dx, s * 0.18),
        s * 0.07,
        Paint()..color = const Color(0xFF74C69D),
      );
    }
  }

  void _paintBanana(Canvas canvas, Offset c, double s) {
    final path = Path()
      ..moveTo(c.dx - s * 0.3, c.dy + s * 0.16)
      ..quadraticBezierTo(
        c.dx + s * 0.06,
        c.dy + s * 0.36,
        c.dx + s * 0.3,
        c.dy - s * 0.22,
      )
      ..quadraticBezierTo(
        c.dx + s * 0.12,
        c.dy + s * 0.12,
        c.dx - s * 0.3,
        c.dy + s * 0.16,
      );
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFD166));
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFE09F3E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.04,
    );
  }

  void _paintMango(Canvas canvas, Offset c, double s) {
    canvas.save();
    canvas.translate(c.dx, c.dy + s * 0.03);
    canvas.rotate(-0.3);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: s * 0.46, height: s * 0.6),
      Paint()..color = const Color(0xFFFB8500),
    );
    canvas.restore();
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(s * 0.1, -s * 0.28),
        width: s * 0.18,
        height: s * 0.09,
      ),
      Paint()..color = const Color(0xFF52B788),
    );
  }

  void _paintCarrot(Canvas canvas, Offset c, double s) {
    final body = Path()
      ..moveTo(c.dx - s * 0.16, c.dy - s * 0.14)
      ..lineTo(c.dx + s * 0.16, c.dy - s * 0.14)
      ..lineTo(c.dx, c.dy + s * 0.36)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFFF77F00));
    final leaf = Paint()
      ..color = const Color(0xFF40916C)
      ..strokeWidth = s * 0.055
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c + Offset(0, -s * 0.14), c + Offset(-s * 0.1, -s * 0.32), leaf);
    canvas.drawLine(c + Offset(0, -s * 0.14), c + Offset(0, -s * 0.34), leaf);
    canvas.drawLine(c + Offset(0, -s * 0.14), c + Offset(s * 0.1, -s * 0.32), leaf);
  }

  void _paintCookie(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(c, s * 0.34, Paint()..color = const Color(0xFFD4A373));
    final chip = Paint()..color = const Color(0xFF4A2C2A);
    for (final off in const [
      Offset(-0.12, -0.1),
      Offset(0.12, -0.08),
      Offset(-0.04, 0.12),
      Offset(0.14, 0.1),
      Offset(0.0, -0.02),
    ]) {
      canvas.drawCircle(c + Offset(off.dx * s, off.dy * s), s * 0.042, chip);
    }
  }

  void _paintCup(Canvas canvas, Offset c, double s) {
    final body = Path()
      ..moveTo(c.dx - s * 0.24, c.dy - s * 0.2)
      ..lineTo(c.dx + s * 0.24, c.dy - s * 0.2)
      ..lineTo(c.dx + s * 0.18, c.dy + s * 0.3)
      ..lineTo(c.dx - s * 0.18, c.dy + s * 0.3)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFF219EBC));
    canvas.drawLine(
      c + Offset(s * 0.05, -s * 0.2),
      c + Offset(s * 0.14, -s * 0.38),
      Paint()
        ..color = const Color(0xFFE63946)
        ..strokeWidth = s * 0.055
        ..strokeCap = StrokeCap.round,
    );
  }

  void _paintBell(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(
      c + Offset(0, s * 0.28),
      s * 0.08,
      Paint()..color = const Color(0xFFE07A5F),
    );
    final dome = Path()
      ..moveTo(c.dx - s * 0.28, c.dy + s * 0.22)
      ..quadraticBezierTo(c.dx - s * 0.22, c.dy - s * 0.28, c.dx, c.dy - s * 0.28)
      ..quadraticBezierTo(
          c.dx + s * 0.22, c.dy - s * 0.28, c.dx + s * 0.28, c.dy + s * 0.22)
      ..close();
    canvas.drawPath(dome, Paint()..color = const Color(0xFFFFB703));
  }

  void _paintDrum(Canvas canvas, Offset c, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.06),
          width: s * 0.62,
          height: s * 0.44,
        ),
        Radius.circular(s * 0.08),
      ),
      Paint()..color = const Color(0xFFE63946),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, -s * 0.16),
        width: s * 0.62,
        height: s * 0.18,
      ),
      Paint()..color = const Color(0xFFFFF3D6),
    );
  }

  void _paintBook(Canvas canvas, Offset c, double s) {
    for (final sx in [-1.0, 1.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(sx * s * 0.18, 0),
            width: s * 0.34,
            height: s * 0.48,
          ),
          Radius.circular(s * 0.05),
        ),
        Paint()..color = sx < 0 ? const Color(0xFF219EBC) : const Color(0xFF4CC9F0),
      );
    }
    canvas.drawLine(
      c + Offset(0, -s * 0.24),
      c + Offset(0, s * 0.24),
      Paint()
        ..color = Colors.white
        ..strokeWidth = s * 0.04,
    );
  }

  void _paintRobot(Canvas canvas, Offset c, double s) {
    canvas.drawLine(
      c + Offset(0, -s * 0.24),
      c + Offset(0, -s * 0.38),
      Paint()
        ..color = const Color(0xFF1D3557)
        ..strokeWidth = s * 0.05,
    );
    canvas.drawCircle(
      c + Offset(0, -s * 0.4),
      s * 0.055,
      Paint()..color = const Color(0xFFFFB703),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: c + Offset(0, s * 0.04),
          width: s * 0.56,
          height: s * 0.48,
        ),
        Radius.circular(s * 0.12),
      ),
      Paint()..color = const Color(0xFF4CC9F0),
    );
    _paintFaceEyes(canvas, c + Offset(0, s * 0.02), s);
  }

  void _paintMoon(Canvas canvas, Offset c, double s) {
    final full = Path()
      ..addOval(Rect.fromCircle(center: c, radius: s * 0.34));
    final cut = Path()
      ..addOval(
        Rect.fromCircle(
          center: c + Offset(s * 0.14, -s * 0.08),
          radius: s * 0.28,
        ),
      );
    final crescent = Path.combine(PathOperation.difference, full, cut);
    canvas.drawPath(crescent, Paint()..color = const Color(0xFFFFD166));
  }

  void _paintCloud(Canvas canvas, Offset c, double s, {required bool rain}) {
    final cy = rain ? c.dy - s * 0.08 : c.dy;
    final p = Paint()..color = const Color(0xFF90E0EF);
    canvas.drawCircle(Offset(c.dx - s * 0.16, cy + s * 0.04), s * 0.16, p);
    canvas.drawCircle(Offset(c.dx + s * 0.16, cy + s * 0.05), s * 0.15, p);
    canvas.drawCircle(Offset(c.dx, cy - s * 0.06), s * 0.2, p);
    if (rain) {
      final drop = Paint()
        ..color = const Color(0xFF0077B6)
        ..strokeWidth = s * 0.045
        ..strokeCap = StrokeCap.round;
      for (final dx in [-s * 0.14, 0.0, s * 0.14]) {
        canvas.drawLine(
          Offset(c.dx + dx, cy + s * 0.2),
          Offset(c.dx + dx - s * 0.04, cy + s * 0.34),
          drop,
        );
      }
    }
  }

  void _paintDrop(Canvas canvas, Offset c, double s) {
    final path = Path()
      ..moveTo(c.dx, c.dy - s * 0.36)
      ..quadraticBezierTo(
          c.dx + s * 0.3, c.dy + s * 0.05, c.dx, c.dy + s * 0.34)
      ..quadraticBezierTo(
          c.dx - s * 0.3, c.dy + s * 0.05, c.dx, c.dy - s * 0.36);
    canvas.drawPath(path, Paint()..color = const Color(0xFF219EBC));
  }

  void _paintSprout(Canvas canvas, Offset c, double s) {
    canvas.drawLine(
      c + Offset(0, s * 0.32),
      c + Offset(0, -s * 0.12),
      Paint()
        ..color = const Color(0xFF2D6A4F)
        ..strokeWidth = s * 0.07
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(-s * 0.14, -s * 0.12),
        width: s * 0.24,
        height: s * 0.13,
      ),
      Paint()..color = const Color(0xFF52B788),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(s * 0.14, -s * 0.2),
        width: s * 0.24,
        height: s * 0.13,
      ),
      Paint()..color = const Color(0xFF74C69D),
    );
  }

  void _paintBalloon(Canvas canvas, Offset c, double s) {
    canvas.drawLine(
      c + Offset(0, s * 0.18),
      c + Offset(0, s * 0.4),
      Paint()
        ..color = const Color(0xFF6C757D)
        ..strokeWidth = s * 0.035,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: c + Offset(0, -s * 0.06),
        width: s * 0.44,
        height: s * 0.52,
      ),
      Paint()..color = const Color(0xFFE63946),
    );
  }

  void _paintClock(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(c, s * 0.36, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      s * 0.36,
      Paint()
        ..color = const Color(0xFF219EBC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.06,
    );
    final hand = Paint()
      ..color = const Color(0xFF023047)
      ..strokeWidth = s * 0.05
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c, c + Offset(0, -s * 0.2), hand);
    canvas.drawLine(c, c + Offset(s * 0.16, 0), hand);
  }

  @override
  bool shouldRepaint(covariant _VectorGlyphPainter old) => old.glyph != glyph;
}
