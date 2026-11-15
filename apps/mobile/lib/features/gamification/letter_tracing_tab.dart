import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';

/// Normalized guide waypoints (0..1) for full A–Z & 0–9 pre-writing tracing.
const tracingGuides = <String, List<Offset>>{
  'A': [Offset(0.50, 0.16), Offset(0.36, 0.48), Offset(0.24, 0.82), Offset(0.50, 0.16), Offset(0.64, 0.48), Offset(0.76, 0.82), Offset(0.34, 0.56), Offset(0.66, 0.56)],
  'B': [Offset(0.30, 0.16), Offset(0.30, 0.50), Offset(0.30, 0.82), Offset(0.56, 0.20), Offset(0.64, 0.34), Offset(0.38, 0.48), Offset(0.66, 0.62), Offset(0.56, 0.80)],
  'C': [Offset(0.70, 0.24), Offset(0.50, 0.16), Offset(0.30, 0.32), Offset(0.28, 0.52), Offset(0.32, 0.72), Offset(0.50, 0.84), Offset(0.70, 0.76)],
  'D': [Offset(0.30, 0.16), Offset(0.30, 0.50), Offset(0.30, 0.82), Offset(0.56, 0.22), Offset(0.70, 0.50), Offset(0.56, 0.78)],
  'E': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.82), Offset(0.68, 0.18), Offset(0.60, 0.50), Offset(0.68, 0.82)],
  'F': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.82), Offset(0.68, 0.18), Offset(0.60, 0.50)],
  'G': [Offset(0.70, 0.24), Offset(0.48, 0.16), Offset(0.28, 0.36), Offset(0.28, 0.64), Offset(0.48, 0.84), Offset(0.70, 0.72), Offset(0.70, 0.54), Offset(0.54, 0.54)],
  'H': [Offset(0.28, 0.18), Offset(0.28, 0.50), Offset(0.28, 0.82), Offset(0.72, 0.18), Offset(0.72, 0.50), Offset(0.72, 0.82), Offset(0.50, 0.50)],
  'I': [Offset(0.36, 0.18), Offset(0.64, 0.18), Offset(0.50, 0.18), Offset(0.50, 0.50), Offset(0.50, 0.82), Offset(0.36, 0.82), Offset(0.64, 0.82)],
  'J': [Offset(0.64, 0.18), Offset(0.64, 0.52), Offset(0.60, 0.76), Offset(0.44, 0.84), Offset(0.30, 0.72)],
  'K': [Offset(0.30, 0.18), Offset(0.30, 0.50), Offset(0.30, 0.82), Offset(0.68, 0.18), Offset(0.38, 0.50), Offset(0.68, 0.82)],
  'L': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.82), Offset(0.52, 0.82), Offset(0.70, 0.82)],
  'M': [Offset(0.22, 0.82), Offset(0.24, 0.48), Offset(0.26, 0.18), Offset(0.50, 0.54), Offset(0.74, 0.18), Offset(0.76, 0.48), Offset(0.78, 0.82)],
  'N': [Offset(0.28, 0.82), Offset(0.28, 0.48), Offset(0.28, 0.18), Offset(0.50, 0.50), Offset(0.72, 0.82), Offset(0.72, 0.48), Offset(0.72, 0.18)],
  'O': [Offset(0.50, 0.16), Offset(0.28, 0.34), Offset(0.28, 0.66), Offset(0.50, 0.84), Offset(0.72, 0.66), Offset(0.72, 0.34)],
  'P': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.82), Offset(0.58, 0.18), Offset(0.70, 0.34), Offset(0.58, 0.50), Offset(0.32, 0.50)],
  'Q': [Offset(0.50, 0.16), Offset(0.28, 0.34), Offset(0.28, 0.66), Offset(0.50, 0.84), Offset(0.72, 0.66), Offset(0.72, 0.34), Offset(0.58, 0.70), Offset(0.74, 0.86)],
  'R': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.82), Offset(0.58, 0.18), Offset(0.68, 0.34), Offset(0.46, 0.50), Offset(0.70, 0.82)],
  'S': [Offset(0.68, 0.22), Offset(0.48, 0.16), Offset(0.32, 0.30), Offset(0.50, 0.48), Offset(0.68, 0.66), Offset(0.50, 0.84), Offset(0.30, 0.76)],
  'T': [Offset(0.24, 0.18), Offset(0.50, 0.18), Offset(0.76, 0.18), Offset(0.50, 0.48), Offset(0.50, 0.82)],
  'U': [Offset(0.28, 0.18), Offset(0.28, 0.54), Offset(0.36, 0.78), Offset(0.50, 0.84), Offset(0.64, 0.78), Offset(0.72, 0.54), Offset(0.72, 0.18)],
  'V': [Offset(0.26, 0.18), Offset(0.38, 0.50), Offset(0.50, 0.82), Offset(0.62, 0.50), Offset(0.74, 0.18)],
  'W': [Offset(0.20, 0.18), Offset(0.32, 0.82), Offset(0.50, 0.46), Offset(0.68, 0.82), Offset(0.80, 0.18)],
  'X': [Offset(0.28, 0.18), Offset(0.50, 0.50), Offset(0.72, 0.82), Offset(0.72, 0.18), Offset(0.28, 0.82)],
  'Y': [Offset(0.26, 0.18), Offset(0.50, 0.50), Offset(0.74, 0.18), Offset(0.50, 0.50), Offset(0.50, 0.82)],
  'Z': [Offset(0.28, 0.20), Offset(0.72, 0.20), Offset(0.50, 0.50), Offset(0.28, 0.82), Offset(0.72, 0.82)],
  '0': [Offset(0.50, 0.16), Offset(0.30, 0.36), Offset(0.30, 0.64), Offset(0.50, 0.84), Offset(0.70, 0.64), Offset(0.70, 0.36)],
  '1': [Offset(0.38, 0.28), Offset(0.52, 0.18), Offset(0.52, 0.48), Offset(0.52, 0.82), Offset(0.36, 0.82), Offset(0.68, 0.82)],
  '2': [Offset(0.32, 0.28), Offset(0.52, 0.16), Offset(0.68, 0.30), Offset(0.52, 0.54), Offset(0.32, 0.82), Offset(0.68, 0.82)],
  '3': [Offset(0.34, 0.22), Offset(0.60, 0.18), Offset(0.62, 0.38), Offset(0.46, 0.48), Offset(0.64, 0.62), Offset(0.58, 0.82), Offset(0.34, 0.78)],
  '4': [Offset(0.60, 0.18), Offset(0.42, 0.42), Offset(0.26, 0.62), Offset(0.72, 0.62), Offset(0.60, 0.50), Offset(0.60, 0.82)],
  '5': [Offset(0.68, 0.18), Offset(0.34, 0.18), Offset(0.34, 0.46), Offset(0.58, 0.48), Offset(0.68, 0.66), Offset(0.56, 0.84), Offset(0.32, 0.78)],
  '6': [Offset(0.62, 0.18), Offset(0.38, 0.34), Offset(0.30, 0.62), Offset(0.48, 0.84), Offset(0.68, 0.68), Offset(0.56, 0.50), Offset(0.34, 0.58)],
  '7': [Offset(0.28, 0.20), Offset(0.72, 0.20), Offset(0.56, 0.50), Offset(0.40, 0.82)],
  '8': [Offset(0.50, 0.16), Offset(0.34, 0.32), Offset(0.50, 0.48), Offset(0.68, 0.66), Offset(0.50, 0.84), Offset(0.32, 0.66), Offset(0.66, 0.32)],
  '9': [Offset(0.66, 0.34), Offset(0.48, 0.16), Offset(0.32, 0.32), Offset(0.48, 0.50), Offset(0.66, 0.40), Offset(0.66, 0.64), Offset(0.58, 0.84)],
  'a': [Offset(0.64, 0.42), Offset(0.46, 0.36), Offset(0.32, 0.54), Offset(0.46, 0.74), Offset(0.66, 0.58), Offset(0.68, 0.78)],
  'b': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.78), Offset(0.56, 0.44), Offset(0.68, 0.62), Offset(0.52, 0.80)],
  'c': [Offset(0.66, 0.42), Offset(0.46, 0.36), Offset(0.30, 0.56), Offset(0.46, 0.78), Offset(0.66, 0.70)],
  'd': [Offset(0.68, 0.18), Offset(0.68, 0.50), Offset(0.68, 0.78), Offset(0.44, 0.44), Offset(0.32, 0.62), Offset(0.48, 0.80)],
  'e': [Offset(0.34, 0.56), Offset(0.66, 0.54), Offset(0.58, 0.38), Offset(0.36, 0.44), Offset(0.36, 0.72), Offset(0.62, 0.76)],
  'f': [Offset(0.66, 0.22), Offset(0.48, 0.18), Offset(0.44, 0.48), Offset(0.44, 0.82), Offset(0.30, 0.48), Offset(0.62, 0.48)],
  'g': [Offset(0.66, 0.42), Offset(0.46, 0.36), Offset(0.32, 0.54), Offset(0.50, 0.72), Offset(0.66, 0.50), Offset(0.64, 0.84), Offset(0.40, 0.88)],
  'h': [Offset(0.32, 0.18), Offset(0.32, 0.50), Offset(0.32, 0.80), Offset(0.50, 0.46), Offset(0.68, 0.58), Offset(0.68, 0.80)],
  'i': [Offset(0.50, 0.24), Offset(0.50, 0.44), Offset(0.50, 0.64), Offset(0.50, 0.82)],
  'j': [Offset(0.56, 0.22), Offset(0.56, 0.44), Offset(0.56, 0.72), Offset(0.44, 0.88), Offset(0.32, 0.80)],
  'k': [Offset(0.34, 0.18), Offset(0.34, 0.50), Offset(0.34, 0.80), Offset(0.66, 0.40), Offset(0.42, 0.58), Offset(0.68, 0.80)],
  'l': [Offset(0.50, 0.18), Offset(0.50, 0.48), Offset(0.50, 0.80)],
  'm': [Offset(0.22, 0.42), Offset(0.22, 0.78), Offset(0.38, 0.44), Offset(0.50, 0.78), Offset(0.66, 0.44), Offset(0.76, 0.78)],
  'n': [Offset(0.32, 0.42), Offset(0.32, 0.78), Offset(0.52, 0.42), Offset(0.68, 0.56), Offset(0.68, 0.78)],
  'o': [Offset(0.50, 0.38), Offset(0.32, 0.54), Offset(0.38, 0.76), Offset(0.62, 0.76), Offset(0.68, 0.54)],
  'p': [Offset(0.34, 0.38), Offset(0.34, 0.64), Offset(0.34, 0.88), Offset(0.58, 0.42), Offset(0.68, 0.58), Offset(0.52, 0.74)],
  'q': [Offset(0.66, 0.42), Offset(0.44, 0.38), Offset(0.32, 0.58), Offset(0.50, 0.74), Offset(0.66, 0.56), Offset(0.66, 0.88)],
  'r': [Offset(0.36, 0.40), Offset(0.36, 0.60), Offset(0.36, 0.80), Offset(0.52, 0.42), Offset(0.68, 0.44)],
  's': [Offset(0.64, 0.42), Offset(0.46, 0.36), Offset(0.36, 0.48), Offset(0.54, 0.60), Offset(0.64, 0.72), Offset(0.46, 0.80), Offset(0.34, 0.74)],
  't': [Offset(0.48, 0.22), Offset(0.48, 0.50), Offset(0.48, 0.78), Offset(0.62, 0.80), Offset(0.32, 0.44), Offset(0.66, 0.44)],
  'u': [Offset(0.32, 0.40), Offset(0.34, 0.66), Offset(0.50, 0.78), Offset(0.66, 0.66), Offset(0.68, 0.40)],
  'v': [Offset(0.30, 0.40), Offset(0.40, 0.60), Offset(0.50, 0.80), Offset(0.60, 0.60), Offset(0.70, 0.40)],
  'w': [Offset(0.22, 0.40), Offset(0.34, 0.78), Offset(0.50, 0.54), Offset(0.66, 0.78), Offset(0.78, 0.40)],
  'x': [Offset(0.32, 0.40), Offset(0.50, 0.60), Offset(0.68, 0.80), Offset(0.68, 0.40), Offset(0.32, 0.80)],
  'y': [Offset(0.32, 0.40), Offset(0.50, 0.66), Offset(0.68, 0.40), Offset(0.44, 0.84), Offset(0.34, 0.90)],
  'z': [Offset(0.32, 0.42), Offset(0.68, 0.42), Offset(0.50, 0.60), Offset(0.32, 0.78), Offset(0.68, 0.78)],
};

/// Waypoint indices where a second (or third) stroke starts for multi-stroke
/// characters, drawn as numbered orange badges (`1`, `2`, `3`).
const tracingStrokeStarts = <String, List<int>>{
  'A': [0, 3, 6],
  'E': [0, 3],
  'F': [0, 3],
  'H': [0, 3, 6],
  'I': [0, 2, 5],
  'K': [0, 3],
  'T': [0, 3],
  'X': [0, 3],
  'f': [0, 4],
  't': [0, 4],
  'x': [0, 3],
  '4': [0, 4],
};

/// Returns the fraction `[0.0..1.0]` of [guide] points covered within [hitRadius]
/// by any point in [strokes] (all in the same coordinate space).
double tracingCoverageRatio({
  required List<Offset> guide,
  required List<List<Offset>> strokes,
  double hitRadius = 38.0,
}) {
  if (guide.isEmpty) return 1.0;
  final drawn = <Offset>[for (final s in strokes) ...s];
  if (drawn.isEmpty) return 0.0;
  var hits = 0;
  for (final target in guide) {
    final covered = drawn.any((pt) => (pt - target).distance <= hitRadius);
    if (covered) hits++;
  }
  return hits / guide.length;
}

/// Guided A–Z & 0–9 pre-writing tracing tab for Creative Corner.
class LetterTracingTab extends ConsumerStatefulWidget {
  const LetterTracingTab({super.key});

  @override
  ConsumerState<LetterTracingTab> createState() => _LetterTracingTabState();
}

class _LetterTracingTabState extends ConsumerState<LetterTracingTab> {
  String _group = 'ABC';
  String _selected = 'A';
  final List<List<Offset>> _strokes = [];
  bool _celebrated = false;

  Iterable<String> get _visibleKeys => tracingGuides.keys.where((k) {
        final code = k.codeUnitAt(0);
        return switch (_group) {
          'abc' => code >= 97 && code <= 122,
          '123' => code >= 48 && code <= 57,
          _ => code >= 65 && code <= 90,
        };
      });

  void _selectChar(String ch) {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _selected = ch;
      _strokes.clear();
      _celebrated = false;
    });
    final lang = ref.read(localeProvider).languageCode;
    unawaited(ref.read(narrationProvider.notifier).speak(ch, lang));
  }

  void _evaluateCoverage(Size size) {
    if (_celebrated || size.isEmpty) return;
    final guide = [
      for (final p in tracingGuides[_selected]!)
        Offset(p.dx * size.width, p.dy * size.height),
    ];
    final ratio = tracingCoverageRatio(
      guide: guide,
      strokes: _strokes,
      hitRadius: math.min(size.width, size.height) * 0.14,
    );
    if (ratio >= 0.72) {
      setState(() => _celebrated = true);
      unawaited(HapticFeedback.mediumImpact());
      unawaited(ref.read(soundEffectsProvider).celebrate());
      final lang = ref.read(localeProvider).languageCode;
      unawaited(
        ref.read(narrationProvider.notifier).speak('Great $_selected!', lang),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              for (final g in const ['ABC', 'abc', '123'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(g),
                    selected: _group == g,
                    onSelected: (_) {
                      setState(() {
                        _group = g;
                        _selected = _visibleKeys.first;
                        _strokes.clear();
                        _celebrated = false;
                      });
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final ch in _visibleKeys)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        ch,
                        style: const TextStyle(
                          fontFamily: 'Baloo2',
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                        ),
                      ),
                      selected: _selected == ch,
                      onSelected: (_) => _selectChar(ch),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final canvasSize = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );
                return Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: _celebrated
                          ? WatotoColors.leaf
                          : WatotoColors.mango.withValues(alpha: 0.35),
                      width: 2.5,
                    ),
                  ),
                  child: Stack(
                    children: [
                      GestureDetector(
                        onPanStart: (details) {
                          unawaited(HapticFeedback.selectionClick());
                          setState(() {
                            _strokes.add([details.localPosition]);
                          });
                        },
                        onPanUpdate: (details) {
                          setState(() {
                            _strokes.last.add(details.localPosition);
                          });
                        },
                        onPanEnd: (_) => _evaluateCoverage(canvasSize),
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _TracingGuidePainter(
                            glyph: _selected,
                            guide: tracingGuides[_selected]!,
                            strokes: _strokes,
                            completed: _celebrated,
                          ),
                        ),
                      ),
                      if (_celebrated)
                        Positioned(
                          top: 12,
                          right: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: WatotoColors.leaf,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Nice job! ✨',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Follow the dots starting at the orange circle',
                  style: TextStyle(
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 48,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    setState(() {
                      _strokes.clear();
                      _celebrated = false;
                    });
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Clear'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TracingGuidePainter extends CustomPainter {
  const _TracingGuidePainter({
    required this.glyph,
    required this.guide,
    required this.strokes,
    required this.completed,
  });

  final String glyph;
  final List<Offset> guide;
  final List<List<Offset>> strokes;
  final bool completed;

  @override
  void paint(Canvas canvas, Size size) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: glyph,
        style: TextStyle(
          fontFamily: 'Baloo2',
          fontSize: math.min(size.width, size.height) * 0.65,
          fontWeight: FontWeight.w800,
          color: WatotoColors.deep.withValues(alpha: 0.08),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      Offset(
        (size.width - textPainter.width) / 2,
        (size.height - textPainter.height) / 2,
      ),
    );

    final strokeStarts = tracingStrokeStarts[glyph] ?? const [0];
    final dotPaint = Paint()
      ..color = WatotoColors.sky.withValues(alpha: 0.45)
      ..style = PaintingStyle.fill;
    for (var i = 0; i < guide.length; i++) {
      final pt = Offset(guide[i].dx * size.width, guide[i].dy * size.height);
      final startIdx = strokeStarts.indexOf(i);
      if (startIdx >= 0) {
        canvas.drawCircle(pt, 12, Paint()..color = WatotoColors.mango);
        final numPainter = TextPainter(
          text: TextSpan(
            text: '${startIdx + 1}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        numPainter.paint(
          canvas,
          pt - Offset(numPainter.width / 2, numPainter.height / 2),
        );
      } else {
        canvas.drawCircle(pt, 7, dotPaint);
      }
    }

    // Directional guide arrow from waypoint 0 toward waypoint 1.
    if (guide.length >= 2) {
      final p0 = Offset(guide[0].dx * size.width, guide[0].dy * size.height);
      final p1 = Offset(guide[1].dx * size.width, guide[1].dy * size.height);
      final dir = p1 - p0;
      if (dir.distance > 1) {
        final unit = dir / dir.distance;
        final tip = p0 + unit * math.min(34, dir.distance * 0.55);
        final arrowPaint = Paint()
          ..color = WatotoColors.mango.withValues(alpha: 0.85)
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(p0, tip, arrowPaint);
        final perp = Offset(-unit.dy, unit.dx);
        canvas.drawLine(tip, tip - unit * 8 + perp * 5, arrowPaint);
        canvas.drawLine(tip, tip - unit * 8 - perp * 5, arrowPaint);
      }
    }

    final strokePaint = Paint()
      ..color = completed ? WatotoColors.leaf : WatotoColors.sky
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (final stroke in strokes) {
      if (stroke.length < 2) {
        if (stroke.isNotEmpty) {
          canvas.drawCircle(stroke.first, 7, Paint()..color = strokePaint.color);
        }
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (var i = 1; i < stroke.length; i++) {
        path.lineTo(stroke[i].dx, stroke[i].dy);
      }
      canvas.drawPath(path, strokePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _TracingGuidePainter oldDelegate) => true;
}
