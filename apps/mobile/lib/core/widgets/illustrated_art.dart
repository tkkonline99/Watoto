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

  @override
  bool shouldRepaint(covariant _VectorGlyphPainter old) => old.glyph != glyph;
}
