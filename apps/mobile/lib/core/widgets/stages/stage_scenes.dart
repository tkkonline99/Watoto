/// The registered scene builders (docs/26 §26.3).
///
/// A scene is composed shapes that encode the maths or the structure —
/// counting arrays, base-ten columns, fraction bars — rather than a picture of
/// an object. They are drawn rather than bitmapped, so they localise and scale
/// for free, and an author can reach for one without commissioning art.
///
/// The ids here must match `SCENES` in `content/validate_content.py` and
/// `content/author_visuals.py`. A ref in the content with no builder here is a
/// validation error rather than an empty stage, which is what stops a scene
/// shipping with nothing behind it.
///
/// §26.6 holds throughout: colour never carries meaning alone. The fraction
/// bars differ in length as well as hue, the shapes differ in outline as well
/// as fill, and the sorting cues differ in border style.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/watoto_theme.dart';

/// One bar in a comparison bar-chart scene (e.g. Dog: 9, Cat: 5).
typedef BarDatum = ({String label, String glyph, int value});

/// What a scene knows about the part it is drawing for.
///
/// Steps carry `count`/`rows`/`cols` when the content stated them; questions
/// and story pages do not, so every field is optional and every builder has a
/// defensible default. A counting array with no count still has to draw
/// something a child can count.
class SceneData {
  const SceneData({
    this.count,
    this.rows,
    this.cols,
    this.text,
    this.itemGlyph,
    this.bars,
  });

  final int? count;
  final int? rows;
  final int? cols;

  /// The prompt or narration, for scenes that show words.
  final String? text;

  /// Concrete emoji/glyph for a counting array (e.g. 🦆, 🐱, 🍎) instead of
  /// plain yellow circles when the question discusses real things/animals.
  final String? itemGlyph;

  /// Optional bar-chart data when comparing quantities (e.g. Dog 9 vs Cat 5).
  final List<BarDatum>? bars;
}

const Set<String> registeredScenes = {
  'counting.array',
  'counting.tens-and-units',
  'arithmetic.number-sentence',
  'fraction.bars',
  'shape.loose-objects',
  'glyph.trace',
  'audio.waveform',
  'colour.field',
  'sentence.card',
  'clock.face',
};

/// The widget for [ref], or null when nothing is registered under that id —
/// or when a registered scene cannot honestly draw *this* part. The second
/// case is why the return stays nullable: `arithmetic.number-sentence` reads
/// its numbers out of the part's own text, and a scene that guessed when the
/// text held no sum would state something false. Both nulls land on the same
/// `?? _TokenDisc(...)` in VisualStage, so the stage is still never empty.
Widget? buildScene(String ref, {SceneData data = const SceneData()}) =>
    switch (ref) {
      'counting.array' => _buildCountingScene(data),
      'counting.tens-and-units' => _Scene(painter: _TensAndUnitsPainter(data)),
      'arithmetic.number-sentence' => _numberSentence(data),
      'fraction.bars' => _Scene(painter: _FractionBarsPainter(data)),
      'shape.loose-objects' => _Scene(painter: _LooseObjectsPainter(data)),
      'glyph.trace' => _Scene(painter: _GlyphTracePainter(data)),
      'audio.waveform' => _Scene(painter: _WaveformPainter(data)),
      'colour.field' => _Scene(painter: _ColourFieldPainter(data)),
      'sentence.card' => _SentenceCard(data: data),
      'clock.face' => _Scene(painter: _ClockFaceScenePainter(data)),
      _ => null,
    };

Widget _buildCountingScene(SceneData data) {
  if (data.bars != null && data.bars!.isNotEmpty) {
    return _ComparisonBarChart(bars: data.bars!);
  }
  final text = data.text ?? '';
  final lower = text.toLowerCase();

  // 1. Ten-frame ("How many counters are on the ten-frame?", "The frame holds 7. How many empty squares are left?")
  if (lower.contains('ten-frame') ||
      lower.contains('cadre de dix') ||
      RegExp(r'\bframe\s+holds\s+\d+\b').hasMatch(lower)) {
    final heldMatch = RegExp(r'\bholds\s+(\d{1,2})\b').firstMatch(lower);
    final filled = heldMatch != null
        ? int.parse(heldMatch.group(1)!).clamp(0, 10)
        : (data.count ?? 7).clamp(0, 10);
    return _TenFrameScene(filled: filled);
  }

  // 2. Two-number quantity comparison ("Which is more: 6 or 9?")
  final cmpMatch = RegExp(
    r'\b(?:more|fewer|bigger|smaller|greater|plus|moins|zaidi|chache)\s*:\s*(\d{1,2})\s+(?:or|ou|au)\s+(\d{1,2})\b',
    caseSensitive: false,
  ).firstMatch(text);
  if (cmpMatch != null) {
    final a = int.parse(cmpMatch.group(1)!);
    final b = int.parse(cmpMatch.group(2)!);
    if (a <= 15 && b <= 15) {
      return _TwoGroupCompareScene(left: a, right: b, glyph: data.itemGlyph);
    }
  }

  // 3. Unequal / ragged rows ("Rows of 4, 4 and 3", "3 rows of 4 but put 5 in the last row")
  if (lower.contains('not an array') || lower.contains('in the last row')) {
    final putLast = RegExp(
      r'(\d)\s+rows?\s+of\s+(\d)\b.*?\bput\s+(\d)\s+in\s+the\s+last\s+row',
    ).firstMatch(lower);
    if (putLast != null) {
      final r = int.parse(putLast.group(1)!).clamp(2, 5);
      final c = int.parse(putLast.group(2)!).clamp(1, 8);
      final last = int.parse(putLast.group(3)!).clamp(1, 8);
      return _RaggedRowsScene(
        rowCounts: [...List<int>.filled(r - 1, c), last],
      );
    }
    return const _RaggedRowsScene(rowCounts: [4, 4, 3]);
  }

  // 4. Skip-counting track ("5, 10, 15, ...", "10, 20, 30, 40, ___?", "Count by 5s")
  final skipSeq = RegExp(
    r'\b(\d{1,2})\s*,\s*(\d{1,2})\s*,\s*(\d{1,2})(?:\s*,\s*(\d{1,2}))?',
  ).firstMatch(text);
  if (skipSeq != null &&
      (lower.contains('skip') ||
          lower.contains('count by') ||
          lower.contains('counted') ||
          int.parse(skipSeq.group(2)!) - int.parse(skipSeq.group(1)!) >= 2)) {
    final nums = <String>[
      skipSeq.group(1)!,
      skipSeq.group(2)!,
      skipSeq.group(3)!,
      if (skipSeq.group(4) != null) skipSeq.group(4)!,
      if (text.contains('?') || text.contains('___')) '?',
    ];
    return _SkipCountTrackScene(labels: nums);
  }
  final countByMatch =
      RegExp(r'\bcount(?:ing)?\s+by\s+(\d{1,2})s?\b').firstMatch(lower);
  if (countByMatch != null && data.rows == null && data.count == null) {
    final stepVal = int.parse(countByMatch.group(1)!);
    if (stepVal >= 2 && stepVal <= 10) {
      return _SkipCountTrackScene(
        labels: [for (var i = 1; i <= 4; i++) '${stepVal * i}', '?'],
      );
    }
  }

  // 5. Explicit rows/cols in text ("3 rows of 4", "4 rows of 6", "5 columns of 4")
  if (data.rows == null || data.cols == null) {
    final rcMatch = RegExp(
      r'\b(\d)\s*(?:rows?|columns?|rangées?|safu)\s*(?:of|×|x|de|za)\s*(\d)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (rcMatch != null) {
      final r = int.parse(rcMatch.group(1)!);
      final c = int.parse(rcMatch.group(2)!);
      if (r >= 1 && c >= 1 && r * c <= 36) {
        final enriched = SceneData(
          rows: r,
          cols: c,
          count: r * c,
          text: data.text,
          itemGlyph: data.itemGlyph,
        );
        return data.itemGlyph != null
            ? _IllustratedArray(data: enriched, glyph: data.itemGlyph!)
            : _Scene(painter: _CountingArrayPainter(enriched));
      }
    }
  }

  // 6. Multiplication / division / 2-digit sums when no small count was given
  if (data.rows == null && data.cols == null && data.count == null) {
    final mulMatch =
        RegExp(r'\b(\d{1,2})\s*[×x*]\s*(\d{1,2})\b').firstMatch(text);
    if (mulMatch != null) {
      final a = int.parse(mulMatch.group(1)!);
      final b = int.parse(mulMatch.group(2)!);
      if (a >= 1 && b >= 1 && a <= 7 && b <= 8) {
        final enriched = SceneData(
          rows: a,
          cols: b,
          count: a * b,
          text: data.text,
          itemGlyph: data.itemGlyph,
        );
        return _Scene(painter: _CountingArrayPainter(enriched));
      }
      return _BigMathBoardScene(left: a, op: '×', right: b);
    }

    final divMatch = RegExp(
      r'\b(\d{1,3})\s*(?:÷|/|divided\s+by|divisé\s+par|gawanya\s+kwa)\s*(\d{1,2})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (divMatch != null) {
      final a = int.parse(divMatch.group(1)!);
      final b = int.parse(divMatch.group(2)!);
      return _BigMathBoardScene(left: a, op: '÷', right: b);
    }

    // Sharing word problem ("Eight children share 32 mangoes equally")
    final shareMatch = RegExp(
      r'\b(two|three|four|five|six|seven|eight|nine|ten|\d{1,2})\b[^.!?]{0,24}\bshare\s+(\d{1,3})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (shareMatch != null) {
      final divisor = _wordOrInt(shareMatch.group(1)!) ?? 4;
      final dividend = int.parse(shareMatch.group(2)!);
      return _BigMathBoardScene(
        left: dividend,
        op: '÷',
        right: divisor,
        glyph: data.itemGlyph,
      );
    }

    // 2-digit addition/subtraction ("What is 46 + 28?", "What is 52 - 17?")
    final sumWidget = _numberSentence(data);
    if (sumWidget != null) return sumWidget;

    // Infer explicit small count from text ("Tap the number 2", "Count 3 apples", "four times")
    final inferred = _inferSmallCountFromText(text);
    if (inferred != null) {
      final enriched = SceneData(
        count: inferred,
        text: data.text,
        itemGlyph: data.itemGlyph,
      );
      return data.itemGlyph != null
          ? _IllustratedArray(data: enriched, glyph: data.itemGlyph!)
          : _Scene(painter: _CountingArrayPainter(enriched));
    }
  }

  return data.itemGlyph != null
      ? _IllustratedArray(data: data, glyph: data.itemGlyph!)
      : _Scene(painter: _CountingArrayPainter(data));
}

int? _wordOrInt(String raw) {
  final parsed = int.tryParse(raw.trim());
  if (parsed != null) return parsed;
  return switch (raw.trim().toLowerCase()) {
    'one' => 1,
    'two' => 2,
    'three' => 3,
    'four' => 4,
    'five' => 5,
    'six' => 6,
    'seven' => 7,
    'eight' => 8,
    'nine' => 9,
    'ten' => 10,
    _ => null,
  };
}

int? _inferSmallCountFromText(String text) {
  final lower = text.toLowerCase();
  final numTarget = RegExp(
    r'\b(?:tap\s+the\s+number|number|count|here\s+are)\s+([1-9]|1[0-2])\b',
  ).firstMatch(lower);
  if (numTarget != null) {
    return int.parse(numTarget.group(1)!);
  }
  if (RegExp(r'\b1\s*,\s*(?:then\s+)?2\s*,\s*(?:then\s+)?3\b').hasMatch(lower) ||
      lower.contains('one, two, three') ||
      lower.contains('three, two, one')) {
    return 3;
  }
  for (final entry in const [
    ('ten', 10),
    ('nine', 9),
    ('eight', 8),
    ('seven', 7),
    ('six', 6),
    ('five', 5),
    ('four', 4),
    ('three', 3),
    ('two', 2),
    ('clap, clap', 2),
  ]) {
    if (RegExp('\\b${entry.$1}\\b').hasMatch(lower)) return entry.$2;
  }
  return null;
}

class _Scene extends StatelessWidget {
  const _Scene({required this.painter});

  final CustomPainter painter;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: CustomPaint(painter: painter, size: Size.infinite),
      );
}

// --------------------------------------------------------------- counting

class _CountingArrayPainter extends CustomPainter {
  _CountingArrayPainter(this.data);

  final SceneData data;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = data.rows ?? 1;
    final cols = data.cols ?? data.count ?? 5;
    final total = data.rows != null && data.cols != null
        ? rows * cols
        : (data.count ?? 5);
    final perRow = data.cols ?? math.min(total, 5);
    final rowCount = (total / perRow).ceil();

    final cell = math.min(size.width / (perRow + 1), size.height / (rowCount + 1));
    final r = cell * 0.34;
    final originX = (size.width - (perRow - 1) * cell) / 2;
    final originY = (size.height - (rowCount - 1) * cell) / 2;

    final fill = Paint()..color = WatotoColors.sun;
    final edge = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    var drawn = 0;
    for (var row = 0; row < rowCount; row++) {
      for (var col = 0; col < perRow && drawn < total; col++, drawn++) {
        final c = Offset(originX + col * cell, originY + row * cell);
        canvas.drawCircle(c, r, fill);
        canvas.drawCircle(c, r, edge);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CountingArrayPainter old) =>
      old.data.count != data.count ||
      old.data.rows != data.rows ||
      old.data.cols != data.cols;
}

class _IllustratedArray extends StatelessWidget {
  const _IllustratedArray({required this.data, required this.glyph});

  final SceneData data;
  final String glyph;

  @override
  Widget build(BuildContext context) {
    final rows = data.rows ?? 1;
    final total = data.rows != null && data.cols != null
        ? rows * data.cols!
        : (data.count ?? 5).clamp(1, 20);
    final perRow = data.cols ?? math.min(total, 5);
    final rowCount = (total / perRow).ceil();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          final maxW = box.maxWidth / math.max(perRow, 1);
          final maxH = box.maxHeight / math.max(rowCount, 1);
          final fontSize = math.min(maxW, maxH).clamp(22.0, 52.0) * 0.72;
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var r = 0; r < rowCount; r++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var c = 0;
                            c < perRow && r * perRow + c < total;
                            c++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              glyph,
                              style: TextStyle(fontSize: fontSize),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ComparisonBarChart extends StatelessWidget {
  const _ComparisonBarChart({required this.bars});

  final List<BarDatum> bars;

  static const _barColors = [
    WatotoColors.sky,
    WatotoColors.sun,
    WatotoColors.leaf,
    Color(0xFFE86F52),
  ];

  @override
  Widget build(BuildContext context) {
    final maxVal = bars.fold<int>(1, (m, b) => math.max(m, b.value));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, bar) in bars.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        bar.glyph,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 30),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final fraction = (bar.value / maxVal).clamp(0.1, 1.0);
                          final barW = math.max(24.0, box.maxWidth * fraction);
                          final color = _barColors[i % _barColors.length];
                          return Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              width: barW,
                              height: 30,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: WatotoColors.deep.withValues(alpha: 0.4),
                                  width: 2,
                                ),
                              ),
                              alignment: Alignment.centerRight,
                              child: Text(
                                '${bar.value}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: WatotoColors.deep,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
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

class _TensAndUnitsPainter extends CustomPainter {
  _TensAndUnitsPainter(this.data);

  final SceneData data;

  int get _value {
    if (data.count != null) return data.count!;
    final t = data.text;
    if (t != null) {
      final m = RegExp(r'\b([1-9]\d)\b').firstMatch(t);
      if (m != null) return int.parse(m.group(1)!);
    }
    return 34;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final value = _value;
    final tens = (value ~/ 10).clamp(0, 9);
    final units = value % 10;

    final rodW = size.width * 0.055;
    final rodH = size.height * 0.62;
    final gap = rodW * 0.55;
    final unitS = rodW * 0.82;

    final totalW = tens * (rodW + gap) + (units > 0 ? unitS * 2.6 : 0);
    var x = (size.width - totalW) / 2;
    final baseY = size.height * 0.78;

    final rod = Paint()..color = WatotoColors.sky;
    final unit = Paint()..color = WatotoColors.mango;
    final edge = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (var i = 0; i < tens; i++) {
      final rect = RRect.fromLTRBR(
        x, baseY - rodH, x + rodW, baseY, const Radius.circular(5));
      canvas.drawRRect(rect, rod);
      canvas.drawRRect(rect, edge);
      // Ten notches, so the rod reads as ten and not as a colour.
      for (var n = 1; n < 10; n++) {
        final y = baseY - rodH * n / 10;
        canvas.drawLine(Offset(x, y), Offset(x + rodW, y), edge);
      }
      x += rodW + gap;
    }
    x += gap;
    for (var i = 0; i < units; i++) {
      final col = i % 2, row = i ~/ 2;
      final left = x + col * (unitS + 4);
      final top = baseY - (row + 1) * (unitS + 4);
      final rect = RRect.fromLTRBR(
        left, top, left + unitS, top + unitS, const Radius.circular(4));
      canvas.drawRRect(rect, unit);
      canvas.drawRRect(rect, edge);
    }
  }

  @override
  bool shouldRepaint(covariant _TensAndUnitsPainter old) =>
      old.data.count != data.count || old.data.text != data.text;
}

/// The first `a + b` or `a − b` in [text], when both operands fit base-ten
/// blocks.
///
/// Two digits is the ceiling because a third rank stops being countable at
/// stage size, and `×`/`÷` are deliberately not read: an array says those,
/// and `math.multiplication-division` already proposes `counting.array`.
///
/// The `/` guards keep fractions out. Without them "1/2 + 1/4" reads as
/// "2 + 1" and the stage would draw two blocks beside one for a question
/// about quarters.
({int a, String op, int b})? _sumInText(String? text) {
  if (text == null) return null;
  final m = RegExp(r'(?<![\d/])(\d{1,2})\s*([+\-−])\s*(\d{1,2})(?![\d/])')
      .firstMatch(text);
  if (m == null) return null;
  return (
    a: int.parse(m.group(1)!),
    op: m.group(2)! == '+' ? '+' : '−',
    b: int.parse(m.group(3)!),
  );
}

Widget? _numberSentence(SceneData data) {
  final sum = _sumInText(data.text);
  if (sum == null) return null;
  return _NumberSentence(a: sum.a, op: sum.op, b: sum.b);
}

/// A number sentence drawn as quantity: each operand in tens rods and unit
/// squares, with the operator between them.
///
/// It draws the *problem* and never the result — finding that is what the
/// child is being asked to do. This is also why the operands are read out of
/// the part's own text instead of [SceneData.count]: on a quiz `count` is
/// derived from the correct answer, so drawing it would hand the answer over.
class _NumberSentence extends StatelessWidget {
  const _NumberSentence({required this.a, required this.op, required this.b});

  final int a;
  final String op;
  final int b;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, box) {
            // One rod width for both operands, worked out here rather than
            // inside each painter. Sized apart, "63 − 28" drew a wider ten on
            // the small side than on the big one, and a rod that changes size
            // between the two halves of a sum stops reading as ten.
            const opW = 44.0;
            final blocks = math.max(box.maxHeight - 30, 24.0);
            final rodW = math.min(
              (box.maxWidth - opW) / (_slotsFor(a) + _slotsFor(b) + 1.2),
              blocks * 0.2,
            );
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _Operand(value: a, rodW: rodW),
                SizedBox(
                  width: opW,
                  child: Center(
                    child: Text(
                      op,
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ),
                ),
                _Operand(value: b, rodW: rodW),
              ],
            );
          },
        ),
      );
}

/// How wide [v] is in rod-widths: a rod and its gap each, plus the two-column
/// stack the loose units sit in. Mirrors the geometry [_BaseTenPainter] draws.
double _slotsFor(int v) => (v ~/ 10) * 1.55 + (v % 10 > 0 ? 2.13 : 0);

/// One operand: its blocks, and its numeral underneath.
///
/// The numeral is here so the symbol and the quantity are learned against each
/// other, and so the scene still says something exact to a child who cannot
/// yet count six rods at a glance.
class _Operand extends StatelessWidget {
  const _Operand({required this.value, required this.rodW});

  final int value;
  final double rodW;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: _slotsFor(value) * rodW,
        child: Column(
          children: [
            Expanded(
              child: CustomPaint(
                painter: _BaseTenPainter(value, rodW),
                size: Size.infinite,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$value',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
            ),
          ],
        ),
      );
}

/// [value] as tens rods and unit squares, centred in the space it is given.
///
/// Proportions and notching follow [_TensAndUnitsPainter] so a child meets the
/// same rod in both scenes.
class _BaseTenPainter extends CustomPainter {
  _BaseTenPainter(this.value, this.rodW);

  final int value;

  /// Handed down by [_NumberSentence] so both operands share one scale.
  final double rodW;

  @override
  void paint(Canvas canvas, Size size) {
    final tens = (value ~/ 10).clamp(0, 9);
    final units = value % 10;

    final slots = tens * 1.55 + (units > 0 ? 2.13 : 0);
    if (slots <= 0) return;
    final gap = rodW * 0.55;
    final unitS = rodW * 0.82;
    final rodH = size.height * 0.84;
    final baseY = size.height;

    var x = (size.width - slots * rodW) / 2;

    final rod = Paint()..color = WatotoColors.sky;
    final unit = Paint()..color = WatotoColors.mango;
    final edge = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    for (var i = 0; i < tens; i++) {
      final rect = RRect.fromLTRBR(
          x, baseY - rodH, x + rodW, baseY, const Radius.circular(5));
      canvas.drawRRect(rect, rod);
      canvas.drawRRect(rect, edge);
      // Ten notches, so the rod reads as ten and not as a colour (§26.6).
      for (var n = 1; n < 10; n++) {
        final y = baseY - rodH * n / 10;
        canvas.drawLine(Offset(x, y), Offset(x + rodW, y), edge);
      }
      x += rodW + gap;
    }
    for (var i = 0; i < units; i++) {
      final col = i % 2, row = i ~/ 2;
      final left = x + col * (unitS + 4);
      final top = baseY - (row + 1) * (unitS + 4);
      final rect = RRect.fromLTRBR(
          left, top, left + unitS, top + unitS, const Radius.circular(4));
      canvas.drawRRect(rect, unit);
      canvas.drawRRect(rect, edge);
    }
  }

  @override
  bool shouldRepaint(covariant _BaseTenPainter old) =>
      old.value != value || old.rodW != rodW;
}

// -------------------------------------------------------------- fractions

class _FractionBarsPainter extends CustomPainter {
  _FractionBarsPainter(this.data);

  final SceneData data;

  List<({int num, int den})> get _fractions {
    final t = (data.text ?? '').toLowerCase();
    final out = <({int num, int den})>[];
    for (final m in RegExp(r'(\d)\s*/\s*(\d{1,2})').allMatches(t)) {
      final n = int.parse(m.group(1)!);
      final d = int.parse(m.group(2)!);
      if (d >= 2 && d <= 10 && n >= 1 && n <= d) {
        out.add((num: n, den: d));
      }
    }
    if (out.isEmpty) {
      if (t.contains('three quarter') || t.contains('three fourth')) {
        out.add((num: 3, den: 4));
      } else if (t.contains('quarter') || t.contains('fourth')) {
        out.add((num: 1, den: 4));
      }
      if (t.contains('two third')) {
        out.add((num: 2, den: 3));
      } else if (t.contains('third')) {
        out.add((num: 1, den: 3));
      }
      if (t.contains('half') || t.contains('halves')) {
        out.add((num: 1, den: 2));
      }
      if (t.contains('tenth')) {
        out.add((num: 1, den: 10));
      }
    }
    if (out.length >= 2) return out.take(2).toList();
    if (out.length == 1) {
      final first = out.first;
      final second = first.den == 2 ? (num: 1, den: 4) : (num: 1, den: 2);
      return [first, second];
    }
    return const [(num: 1, den: 2), (num: 1, den: 4)];
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Two bars of the same whole cut differently, so the comparison is visible
    // as length. §26.6: never hue alone.
    final bars = _fractions;
    final barH = size.height * 0.2;
    final barW = size.width * 0.82;
    final left = (size.width - barW) / 2;

    final edge = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;

    for (var b = 0; b < bars.length; b++) {
      final top = size.height * (b == 0 ? 0.22 : 0.56);
      final parts = bars[b].den;
      final shadedCount = bars[b].num;
      final partW = barW / parts;
      for (var i = 0; i < parts; i++) {
        final rect = Rect.fromLTWH(left + i * partW, top, partW, barH);
        final shaded = i < shadedCount;
        canvas.drawRect(
          rect,
          Paint()
            ..color = shaded
                ? (b == 0 ? WatotoColors.leaf : WatotoColors.mango)
                : Colors.white,
        );
        canvas.drawRect(rect, edge);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FractionBarsPainter old) =>
      old.data.text != data.text;
}

// ----------------------------------------------------------------- shapes

class _LooseObjectsPainter extends CustomPainter {
  _LooseObjectsPainter(this.data);

  final SceneData data;

  @override
  void paint(Canvas canvas, Size size) {
    final t = (data.text ?? '').toLowerCase();
    final edge = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    // 1. 2D flat vs 3D solid contrast ("A circle is flat (2D). A ball is solid (3D).")
    if (t.contains('2d') || t.contains('3d') || t.contains('solid')) {
      final r = math.min(size.width, size.height) * 0.17;
      final cy = size.height * 0.5;
      final leftC = Offset(size.width * 0.3, cy);
      final rightC = Offset(size.width * 0.7, cy);

      if (t.contains('square') || t.contains('box')) {
        final sq = Rect.fromCenter(center: leftC, width: r * 1.8, height: r * 1.8);
        canvas.drawRect(sq, Paint()..color = WatotoColors.sky);
        canvas.drawRect(sq, edge);
        // 3D Isometric Cube on right
        final s = r * 1.5;
        final front = Rect.fromCenter(
          center: rightC + Offset(-s * 0.15, s * 0.12),
          width: s,
          height: s,
        );
        final off = Offset(s * 0.36, -s * 0.32);
        final topFace = Path()
          ..moveTo(front.left, front.top)
          ..lineTo(front.left + off.dx, front.top + off.dy)
          ..lineTo(front.right + off.dx, front.top + off.dy)
          ..lineTo(front.right, front.top)
          ..close();
        final sideFace = Path()
          ..moveTo(front.right, front.top)
          ..lineTo(front.right + off.dx, front.top + off.dy)
          ..lineTo(front.right + off.dx, front.bottom + off.dy)
          ..lineTo(front.right, front.bottom)
          ..close();
        canvas.drawPath(topFace, Paint()..color = WatotoColors.sun);
        canvas.drawPath(topFace, edge);
        canvas.drawPath(sideFace, Paint()..color = WatotoColors.mango);
        canvas.drawPath(sideFace, edge);
        canvas.drawRect(front, Paint()..color = WatotoColors.berry);
        canvas.drawRect(front, edge);
      } else {
        // Flat 2D circle vs shaded 3D sphere
        canvas.drawCircle(leftC, r, Paint()..color = WatotoColors.sky.withValues(alpha: 0.3));
        canvas.drawCircle(leftC, r, edge);
        // 3D shaded ball with shadow & specular highlight
        canvas.drawOval(
          Rect.fromCenter(
            center: rightC + Offset(0, r * 1.05),
            width: r * 1.7,
            height: r * 0.38,
          ),
          Paint()..color = WatotoColors.deep.withValues(alpha: 0.14),
        );
        canvas.drawCircle(rightC, r, Paint()..color = WatotoColors.mango);
        canvas.drawCircle(
          rightC + Offset(-r * 0.3, -r * 0.3),
          r * 0.35,
          Paint()..color = Colors.white.withValues(alpha: 0.55),
        );
        canvas.drawCircle(rightC, r, edge);
      }
      return;
    }

    // 2. Odd-one-out ("Two are the same. Tap the one that is different." / "does not belong")
    if (t.contains('two are the same') || t.contains('does not belong')) {
      final r = math.min(size.width, size.height) * 0.13;
      final cy = size.height / 2;
      final xs = [size.width * 0.24, size.width * 0.5, size.width * 0.76];
      for (var i = 0; i < 2; i++) {
        canvas.drawCircle(
          Offset(xs[i], cy),
          r,
          Paint()..color = WatotoColors.berry,
        );
        canvas.drawCircle(Offset(xs[i], cy), r, edge);
      }
      final tri = Path()
        ..moveTo(xs[2], cy - r)
        ..lineTo(xs[2] + r, cy + r * 0.85)
        ..lineTo(xs[2] - r, cy + r * 0.85)
        ..close();
      canvas.drawPath(tri, Paint()..color = WatotoColors.sun);
      canvas.drawPath(tri, edge);
      return;
    }

    // 3. Four shapes when rectangle is named ("triangle and the rectangle", "Four shapes")
    if (t.contains('rectangle') || t.contains('four shapes')) {
      final r = math.min(size.width, size.height) * 0.105;
      final cy = size.height / 2;
      final xs = [
        size.width * 0.15,
        size.width * 0.37,
        size.width * 0.59,
        size.width * 0.83,
      ];
      canvas.drawCircle(Offset(xs[0], cy), r, Paint()..color = WatotoColors.berry);
      canvas.drawCircle(Offset(xs[0], cy), r, edge);

      final sq = Rect.fromCenter(
          center: Offset(xs[1], cy), width: r * 1.85, height: r * 1.85);
      canvas.drawRect(sq, Paint()..color = WatotoColors.sky);
      canvas.drawRect(sq, edge);

      final tri = Path()
        ..moveTo(xs[2], cy - r)
        ..lineTo(xs[2] + r, cy + r * 0.88)
        ..lineTo(xs[2] - r, cy + r * 0.88)
        ..close();
      canvas.drawPath(tri, Paint()..color = WatotoColors.sun);
      canvas.drawPath(tri, edge);

      final rect = Rect.fromCenter(
          center: Offset(xs[3], cy), width: r * 2.5, height: r * 1.45);
      canvas.drawRect(rect, Paint()..color = WatotoColors.leaf);
      canvas.drawRect(rect, edge);
      return;
    }

    // Default: Circle, Square, Triangle
    final r = math.min(size.width, size.height) * 0.13;
    final cy = size.height / 2;
    final xs = [size.width * 0.24, size.width * 0.5, size.width * 0.76];

    // Circle
    canvas.drawCircle(Offset(xs[0], cy), r, Paint()..color = WatotoColors.berry);
    canvas.drawCircle(Offset(xs[0], cy), r, edge);
    // Square
    final sq = Rect.fromCenter(
        center: Offset(xs[1], cy), width: r * 1.9, height: r * 1.9);
    canvas.drawRect(sq, Paint()..color = WatotoColors.sky);
    canvas.drawRect(sq, edge);
    // Triangle
    final tri = Path()
      ..moveTo(xs[2], cy - r)
      ..lineTo(xs[2] + r, cy + r * 0.85)
      ..lineTo(xs[2] - r, cy + r * 0.85)
      ..close();
    canvas.drawPath(tri, Paint()..color = WatotoColors.sun);
    canvas.drawPath(tri, edge);
  }

  @override
  bool shouldRepaint(covariant _LooseObjectsPainter old) =>
      old.data.text != data.text;
}

// ------------------------------------------------------------------ trace

class _GlyphTracePainter extends CustomPainter {
  _GlyphTracePainter(this.data);

  final SceneData data;

  @override
  void paint(Canvas canvas, Size size) {
    // A stroke with start and end markers: a dotted guide the child follows.
    // Adapts to straight lines, circles, zigzags, wiggly paths, or curves
    // named in the prompt. Tracing is never scored and never timed (§26.4).
    final w = size.width, h = size.height;
    final t = (data.text ?? '').toLowerCase();
    final path = Path();
    late final Offset startPt;
    late final Offset endPt;

    if (t.contains('zigzag') || t.contains('mountain')) {
      startPt = Offset(w * 0.16, h * 0.72);
      endPt = Offset(w * 0.84, h * 0.24);
      path
        ..moveTo(startPt.dx, startPt.dy)
        ..lineTo(w * 0.38, h * 0.24)
        ..lineTo(w * 0.62, h * 0.72)
        ..lineTo(endPt.dx, endPt.dy);
    } else if (t.contains('circle') || t.contains('round')) {
      final r = math.min(w, h) * 0.3;
      final center = Offset(w * 0.5, h * 0.5);
      startPt = Offset(center.dx, center.dy - r);
      endPt = Offset(center.dx - 4, center.dy - r);
      path.addOval(Rect.fromCircle(center: center, radius: r));
    } else if (t.contains('straight') ||
        t.contains('road') ||
        t.contains('edge')) {
      startPt = Offset(w * 0.18, h * 0.5);
      endPt = Offset(w * 0.82, h * 0.5);
      path
        ..moveTo(startPt.dx, startPt.dy)
        ..lineTo(endPt.dx, endPt.dy);
    } else if (t.contains('wiggly') || t.contains('dotted path')) {
      startPt = Offset(w * 0.16, h * 0.55);
      endPt = Offset(w * 0.84, h * 0.45);
      path
        ..moveTo(startPt.dx, startPt.dy)
        ..cubicTo(
          w * 0.36,
          h * 0.12,
          w * 0.64,
          h * 0.88,
          endPt.dx,
          endPt.dy,
        );
    } else {
      startPt = Offset(w * 0.22, h * 0.74);
      endPt = Offset(w * 0.78, h * 0.74);
      path
        ..moveTo(startPt.dx, startPt.dy)
        ..cubicTo(w * 0.34, h * 0.16, w * 0.66, h * 0.16, endPt.dx, endPt.dy);
    }

    final guide = Paint()
      ..color = WatotoColors.sky.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, guide);

    final dash = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final metrics = path.computeMetrics().first;
    for (var d = 0.0; d < metrics.length; d += 18) {
      final seg = metrics.extractPath(d, math.min(d + 9, metrics.length));
      canvas.drawPath(seg, dash);
    }

    canvas.drawCircle(startPt, 11, Paint()..color = WatotoColors.leaf);
    canvas.drawCircle(endPt, 11, Paint()..color = WatotoColors.berry);
  }

  @override
  bool shouldRepaint(covariant _GlyphTracePainter old) =>
      old.data.text != data.text;
}

// --------------------------------------------------------------- waveform

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.data);

  final SceneData data;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 21;
    final gap = size.width / (bars * 1.7);
    final barW = gap * 0.7;
    final cy = size.height / 2;
    final paint = Paint()
      ..color = WatotoColors.sky
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barW;
    final startX = (size.width - (bars - 1) * gap * 1.7) / 2;
    for (var i = 0; i < bars; i++) {
      // Deterministic envelope — a waveform, not noise, so it looks the same
      // every rebuild.
      final t = i / (bars - 1);
      final amp = (math.sin(t * math.pi) * 0.8 + 0.2) *
          (0.55 + 0.45 * math.sin(t * math.pi * 6));
      final half = (size.height * 0.34) * amp.abs().clamp(0.08, 1.0);
      final x = startX + i * gap * 1.7;
      canvas.drawLine(Offset(x, cy - half), Offset(x, cy + half), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) => false;
}

// ----------------------------------------------------------------- colour

class _ColourFieldPainter extends CustomPainter {
  _ColourFieldPainter(this.data);

  final SceneData data;

  List<Color> get _namedColours {
    final t = (data.text ?? '').toLowerCase();
    final pairs = <(String, Color)>[
      ('purple', const Color(0xFF9B6ADE)),
      ('pink', const Color(0xFFFF8FAB)),
      ('brown', const Color(0xFFA66E48)),
      ('black', WatotoColors.deep),
      ('white', Colors.white),
      ('red', WatotoColors.berry),
      ('blue', WatotoColors.sky),
      ('green', WatotoColors.leaf),
      ('orange', WatotoColors.mango),
      ('yellow', WatotoColors.sun),
    ];
    final hits = <(int, Color)>[];
    for (final (word, col) in pairs) {
      final m = RegExp('\\b$word\\b').firstMatch(t);
      if (m != null) hits.add((m.start, col));
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final h in hits) h.$2];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cols = _namedColours;
    final stroke = Paint()
      ..color = WatotoColors.deep.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;

    if (cols.isEmpty) {
      // Multi-swatch palette quad when no single colour is named ("colour of your cup").
      const quad = [
        WatotoColors.berry,
        WatotoColors.sky,
        WatotoColors.sun,
        WatotoColors.leaf,
      ];
      final r = math.min(size.width, size.height) * 0.16;
      final c = size.center(Offset.zero);
      final offsets = [
        Offset(-r * 1.15, -r * 1.15),
        Offset(r * 1.15, -r * 1.15),
        Offset(-r * 1.15, r * 1.15),
        Offset(r * 1.15, r * 1.15),
      ];
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(c + offsets[i], r, Paint()..color = quad[i]);
        canvas.drawCircle(c + offsets[i], r, stroke);
      }
      return;
    }

    if (cols.length >= 2) {
      final r = math.min(size.width, size.height) * 0.24;
      final c = size.center(Offset.zero);
      final left = c + Offset(-r * 0.68, 0);
      final right = c + Offset(r * 0.68, 0);
      canvas.drawCircle(left, r, Paint()..color = cols[0].withValues(alpha: 0.88));
      canvas.drawCircle(right, r, Paint()..color = cols[1].withValues(alpha: 0.88));
      canvas.drawCircle(left, r, stroke);
      canvas.drawCircle(right, r, stroke);
      return;
    }

    final side = math.min(size.width, size.height) * 0.72;
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: size.center(Offset.zero), width: side, height: side),
      const Radius.circular(28),
    );
    canvas.drawRRect(rect, Paint()..color = cols.first);
    canvas.drawRRect(rect, stroke);
  }

  @override
  bool shouldRepaint(covariant _ColourFieldPainter old) =>
      old.data.text != data.text;
}

// --------------------------------------------------------------- sentence

class _SentenceCard extends StatelessWidget {
  const _SentenceCard({required this.data});

  final SceneData data;

  static List<String> _extractCardWords(String raw) {
    // Prefer a quoted example sentence ('The small bird sings', 'I goed home')
    // over the outer question prose ("In '...', which word describes...").
    for (final m in RegExp(r"'([^']{4,64})'").allMatches(raw)) {
      final candidate = m.group(1)!.trim();
      final ws = candidate.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (ws.length >= 2) return ws.take(8).toList();
    }
    return raw
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(7)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final words = _extractCardWords(data.text ?? '');
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        decoration: BoxDecoration(
          color: WatotoColors.deep,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Center(
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final w in words)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    w,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: WatotoColors.deep,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------- extra math & clock scenes

class _TenFrameScene extends StatelessWidget {
  const _TenFrameScene({required this.filled});
  final int filled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: WatotoColors.cloud,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: WatotoColors.deep, width: 3),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var r = 0; r < 2; r++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var c = 0; c < 5; c++)
                        Container(
                          width: 42,
                          height: 42,
                          margin: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: WatotoColors.deep.withValues(alpha: 0.45),
                              width: 2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: (r * 5 + c) < filled
                              ? Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: WatotoColors.mango,
                                    border: Border.all(
                                      color: WatotoColors.deep,
                                      width: 2,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TwoGroupCompareScene extends StatelessWidget {
  const _TwoGroupCompareScene({
    required this.left,
    required this.right,
    this.glyph,
  });

  final int left;
  final int right;
  final String? glyph;

  Widget _cluster(int count, Color color) {
    return Container(
      width: 118,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: 2.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 5,
            alignment: WrapAlignment.center,
            children: [
              for (var i = 0; i < count; i++)
                glyph != null
                    ? Text(glyph!, style: const TextStyle(fontSize: 18))
                    : Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: color,
                          border: Border.all(
                            color: WatotoColors.deep,
                            width: 1.5,
                          ),
                        ),
                      ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '$count',
            style: const TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: WatotoColors.deep,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _cluster(left, WatotoColors.sky),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'vs',
              style: TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
            ),
          ),
          _cluster(right, WatotoColors.mango),
        ],
      ),
    );
  }
}

class _RaggedRowsScene extends StatelessWidget {
  const _RaggedRowsScene({required this.rowCounts});
  final List<int> rowCounts;

  @override
  Widget build(BuildContext context) {
    final firstLen = rowCounts.isEmpty ? 0 : rowCounts.first;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var r = 0; r < rowCounts.length; r++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var c = 0; c < rowCounts[r]; c++)
                    Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: rowCounts[r] == firstLen
                            ? WatotoColors.sun
                            : WatotoColors.berry,
                        border: Border.all(
                          color: WatotoColors.deep,
                          width: 2,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SkipCountTrackScene extends StatelessWidget {
  const _SkipCountTrackScene({required this.labels});
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Center(
        child: Wrap(
          spacing: 6,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0)
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: WatotoColors.sky,
                ),
              Container(
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: labels[i] == '?'
                      ? WatotoColors.sun.withValues(alpha: 0.35)
                      : WatotoColors.sky.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: labels[i] == '?'
                        ? WatotoColors.mango
                        : WatotoColors.sky,
                    width: 2.5,
                  ),
                ),
                child: Text(
                  labels[i],
                  style: const TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: WatotoColors.deep,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BigMathBoardScene extends StatelessWidget {
  const _BigMathBoardScene({
    required this.left,
    required this.op,
    required this.right,
    this.glyph,
  });

  final int left;
  final String op;
  final int right;
  final String? glyph;

  @override
  Widget build(BuildContext context) {
    // Area-model decomposition for 2-digit × 1-digit (e.g. 23 × 4 -> [20 × 4] + [3 × 4])
    if (op == '×' && left > 10 && left < 100 && left % 10 != 0 && right <= 9) {
      final tensPart = (left ~/ 10) * 10;
      final onesPart = left % 10;
      return Padding(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$left × $right',
                  style: const TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    color: WatotoColors.deep,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 7,
                      child: Container(
                        height: 68,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: WatotoColors.sky.withValues(alpha: 0.2),
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(14),
                          ),
                          border: Border.all(color: WatotoColors.sky, width: 2.5),
                        ),
                        child: Text(
                          '$tensPart × $right',
                          style: const TextStyle(
                            fontFamily: 'Baloo2',
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: WatotoColors.deep,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Container(
                        height: 68,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: WatotoColors.mango.withValues(alpha: 0.22),
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(14),
                          ),
                          border:
                              Border.all(color: WatotoColors.mango, width: 2.5),
                        ),
                        child: Text(
                          '$onesPart × $right',
                          style: const TextStyle(
                            fontFamily: 'Baloo2',
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: WatotoColors.deep,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        decoration: BoxDecoration(
          color: WatotoColors.cloud,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: WatotoColors.sky.withValues(alpha: 0.5),
            width: 2.5,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (glyph != null) ...[
              Text(glyph!, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 10),
            ],
            Text(
              '$left $op $right = ?',
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 30,
                fontWeight: FontWeight.w900,
                color: WatotoColors.deep,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClockFaceScenePainter extends CustomPainter {
  _ClockFaceScenePainter(this.data);

  final SceneData data;

  ({int hour, int minute}) get _time {
    final t = (data.text ?? '').toLowerCase();
    final colon = RegExp(r'\b(1[0-2]|[1-9]):([0-5]\d)\b').firstMatch(t);
    if (colon != null) {
      return (
        hour: int.parse(colon.group(1)!),
        minute: int.parse(colon.group(2)!),
      );
    }
    final little =
        RegExp(r'\blittle\s+hand\s+(?:is\s+)?(?:on|past)\s+(1[0-2]|[1-9])\b')
            .firstMatch(t);
    final big =
        RegExp(r'\bbig\s+hand\s+(?:is\s+)?on\s+(1[0-2]|[1-9])\b').firstMatch(t);
    if (little != null || big != null) {
      final h = little != null ? int.parse(little.group(1)!) : 3;
      final bigNum = big != null ? int.parse(big.group(1)!) : 12;
      final m = (bigNum % 12) * 5;
      return (hour: h, minute: m);
    }
    final oclock =
        RegExp(r"\b(1[0-2]|[1-9])\s*o['’]?clock\b").firstMatch(t);
    if (oclock != null) {
      return (hour: int.parse(oclock.group(1)!), minute: 0);
    }
    return (hour: 3, minute: 0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final (hour: hour, minute: minute) = _time;
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.44;

    // Outer bezel + white dial
    canvas.drawCircle(c, r, Paint()..color = WatotoColors.sky);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = WatotoColors.deep
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );
    canvas.drawCircle(c, r * 0.87, Paint()..color = Colors.white);
    canvas.drawCircle(
      c,
      r * 0.87,
      Paint()
        ..color = WatotoColors.deep.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // 1..12 numerals + ticks
    for (var n = 1; n <= 12; n++) {
      final a = n * (math.pi / 6) - math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        c + dir * (r * 0.78),
        c + dir * (r * 0.84),
        Paint()
          ..color = WatotoColors.deep.withValues(alpha: 0.55)
          ..strokeWidth = n % 3 == 0 ? 3 : 1.8
          ..strokeCap = StrokeCap.round,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '$n',
          style: TextStyle(
            fontFamily: 'Baloo2',
            fontSize: (r * 0.17).clamp(11.0, 17.0),
            fontWeight: FontWeight.w900,
            color: WatotoColors.deep,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final numCenter = c + dir * (r * 0.65);
      tp.paint(canvas, numCenter - Offset(tp.width / 2, tp.height / 2));
    }

    // Minute hand (long, mango)
    final mAngle = (minute / 60.0) * 2 * math.pi - math.pi / 2;
    canvas.drawLine(
      c,
      c + Offset(math.cos(mAngle), math.sin(mAngle)) * (r * 0.64),
      Paint()
        ..color = WatotoColors.mango
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );

    // Hour hand (shorter, thick navy)
    final hAngle =
        (((hour % 12) + minute / 60.0) / 12.0) * 2 * math.pi - math.pi / 2;
    canvas.drawLine(
      c,
      c + Offset(math.cos(hAngle), math.sin(hAngle)) * (r * 0.43),
      Paint()
        ..color = WatotoColors.deep
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );

    // Center cap
    canvas.drawCircle(c, 6, Paint()..color = WatotoColors.deep);
    canvas.drawCircle(c, 2.5, Paint()..color = WatotoColors.sun);
  }

  @override
  bool shouldRepaint(covariant _ClockFaceScenePainter old) =>
      old.data.text != data.text;
}
