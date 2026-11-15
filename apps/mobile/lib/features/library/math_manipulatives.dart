import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/watoto_theme.dart';

/// Interactive fraction pie: children tap slices to explore numerator/denominator.
class FractionPieManipulative extends StatefulWidget {
  const FractionPieManipulative({
    super.key,
    this.denominator = 4,
    this.initialShaded = 1,
    this.targetShaded,
    this.onSolved,
  });

  final int denominator;
  final int initialShaded;
  final int? targetShaded;
  final VoidCallback? onSolved;

  @override
  State<FractionPieManipulative> createState() =>
      _FractionPieManipulativeState();
}

class _FractionPieManipulativeState extends State<FractionPieManipulative> {
  late final Set<int> _shaded;

  @override
  void initState() {
    super.initState();
    _shaded = {
      for (var i = 0; i < widget.initialShaded.clamp(0, widget.denominator); i++)
        i,
    };
  }

  void _toggle(Offset local, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final dx = local.dx - c.dx;
    final dy = local.dy - c.dy;
    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;
    final slice = ((angle / (2 * math.pi)) * widget.denominator).floor() %
        widget.denominator;
    setState(() {
      if (_shaded.contains(slice)) {
        _shaded.remove(slice);
      } else {
        _shaded.add(slice);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${_shaded.length} / ${widget.denominator}',
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTapDown: (d) => _toggle(d.localPosition, const Size.square(140)),
          child: CustomPaint(
            size: const Size.square(140),
            painter: _FractionPiePainter(widget.denominator, _shaded),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.targetShaded != null
              ? 'Shade ${widget.targetShaded}/${widget.denominator} and tap Check!'
              : 'Tap slices to shade or unshade!',
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        ),
        if (widget.targetShaded != null) ...[
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _shaded.length == widget.targetShaded
                ? widget.onSolved
                : null,
            child: const Text('Check Fraction'),
          ),
        ],
      ],
    );
  }
}

class _FractionPiePainter extends CustomPainter {
  const _FractionPiePainter(this.denominator, this.shaded);
  final int denominator;
  final Set<int> shaded;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final sweep = 2 * math.pi / denominator;
    for (var i = 0; i < denominator; i++) {
      final start = -math.pi / 2 + i * sweep;
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()
          ..color = shaded.contains(i)
              ? WatotoColors.mango
              : WatotoColors.cloud,
      );
      canvas.drawArc(
        rect,
        start,
        sweep,
        true,
        Paint()
          ..color = WatotoColors.deep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FractionPiePainter old) => true;
}

/// Interactive analog clock for telling-time lessons.
class ClockHandManipulative extends StatefulWidget {
  const ClockHandManipulative({
    super.key,
    this.targetHour,
    this.targetMinute,
    this.onSolved,
  });

  final int? targetHour;
  final int? targetMinute;
  final VoidCallback? onSolved;

  @override
  State<ClockHandManipulative> createState() => _ClockHandManipulativeState();
}

class _ClockHandManipulativeState extends State<ClockHandManipulative> {
  int _hour = 3;
  int _minute = 0;

  @override
  Widget build(BuildContext context) {
    final minText = _minute.toString().padLeft(2, '0');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$_hour:$minText',
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
        const SizedBox(height: 8),
        CustomPaint(
          size: const Size.square(140),
          painter: _ClockPainter(_hour, _minute),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          children: [
            FilledButton.tonal(
              onPressed: () =>
                  setState(() => _hour = _hour == 12 ? 1 : _hour + 1),
              child: const Text('+1 Hour'),
            ),
            FilledButton.tonal(
              onPressed: () =>
                  setState(() => _minute = (_minute + 15) % 60),
              child: const Text('+15 Min'),
            ),
            if (widget.targetHour != null && widget.targetMinute != null)
              FilledButton(
                onPressed: _hour == widget.targetHour &&
                        _minute == widget.targetMinute
                    ? widget.onSolved
                    : null,
                child: const Text('Check Time'),
              ),
          ],
        ),
      ],
    );
  }
}

class _ClockPainter extends CustomPainter {
  const _ClockPainter(this.hour, this.minute);
  final int hour;
  final int minute;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide * 0.46;
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = WatotoColors.sky
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6 - math.pi / 2;
      canvas.drawCircle(
        c + Offset(math.cos(a), math.sin(a)) * (r * 0.82),
        2.5,
        Paint()..color = WatotoColors.deep,
      );
    }
    final hAngle = ((hour % 12) + minute / 60) * (math.pi / 6) - math.pi / 2;
    canvas.drawLine(
      c,
      c + Offset(math.cos(hAngle), math.sin(hAngle)) * (r * 0.5),
      Paint()
        ..color = WatotoColors.deep
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
    final mAngle = minute * (math.pi / 30) - math.pi / 2;
    canvas.drawLine(
      c,
      c + Offset(math.cos(mAngle), math.sin(mAngle)) * (r * 0.74),
      Paint()
        ..color = WatotoColors.mango
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, 5, Paint()..color = WatotoColors.deep);
  }

  @override
  bool shouldRepaint(covariant _ClockPainter old) =>
      old.hour != hour || old.minute != minute;
}

/// Interactive Base-10 tens rods & ones cubes for place-value lessons.
class BaseTenBlocksManipulative extends StatefulWidget {
  const BaseTenBlocksManipulative({
    super.key,
    this.targetValue,
    this.onSolved,
  });

  final int? targetValue;
  final VoidCallback? onSolved;

  @override
  State<BaseTenBlocksManipulative> createState() =>
      _BaseTenBlocksManipulativeState();
}

class _BaseTenBlocksManipulativeState extends State<BaseTenBlocksManipulative> {
  int _tens = 1;
  int _ones = 2;

  @override
  Widget build(BuildContext context) {
    final total = _tens * 10 + _ones;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Total: $total ($_tens tens + $_ones ones)',
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < _tens; i++)
              Container(
                width: 16,
                height: 56,
                decoration: BoxDecoration(
                  color: WatotoColors.sky,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            for (var i = 0; i < _ones; i++)
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: WatotoColors.mango,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _tens < 9 ? () => setState(() => _tens++) : null,
              child: const Text('+10 Rod'),
            ),
            FilledButton.tonal(
              onPressed: _ones < 9 ? () => setState(() => _ones++) : null,
              child: const Text('+1 Cube'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                _tens = 0;
                _ones = 0;
              }),
              child: const Text('Clear'),
            ),
            if (widget.targetValue != null)
              FilledButton(
                onPressed: total == widget.targetValue ? widget.onSolved : null,
                child: const Text('Check Blocks'),
              ),
          ],
        ),
      ],
    );
  }
}
