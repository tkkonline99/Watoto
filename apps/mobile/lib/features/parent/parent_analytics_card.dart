import 'package:flutter/material.dart';

import '../../core/theme/watoto_theme.dart';
import '../../domain/rules/review.dart';

/// Displays accuracy trendline, average score, and specific items needing
/// extra practice for a child.
class ParentAnalyticsCard extends StatelessWidget {
  const ParentAnalyticsCard({
    super.key,
    required this.childName,
    required this.attempts,
    required this.records,
  });

  final String childName;
  final List<({int scorePct, int retries, DateTime at})> attempts;
  final List<ReviewRecord> records;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    String tr(String en, String sw, String fr) => switch (lang) {
      'sw' => sw,
      'fr' => fr,
      _ => en,
    };
    final newestFirst = [...attempts]..sort((a, b) => b.at.compareTo(a.at));
    final recent = newestFirst.take(10).toList().reversed.toList();
    final avg = recent.isEmpty
        ? 0
        : (recent.map((a) => a.scorePct).reduce((a, b) => a + b) /
                recent.length)
            .round();
    final gain = recent.length >= 2
        ? recent.last.scorePct - recent.first.scorePct
        : 0;
    final gainWord = tr('Gain', 'Ongezeko', 'Progrès');
    final gainLabel = recent.length >= 2
        ? ' • $gainWord: ${gain >= 0 ? '+$gain%' : '$gain%'}'
        : '';
    final totalRetries = recent.fold<int>(0, (sum, a) => sum + a.retries);
    final shaky = records
        .where((r) => r.lastScore < 75 || r.retries > 0)
        .take(3)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${tr('Accuracy & Practice Focus', 'Usahihi na Maeneo ya Mazoezi', 'Précision et axes de révision')} — $childName',
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    recent.isEmpty
                        ? tr(
                            'No graded quizzes yet',
                            'Bado hakuna majaribio yaliyosahihishwa',
                            'Aucun quiz noté pour le moment',
                          )
                        : '${tr('Avg Accuracy', 'Wastani wa Usahihi', 'Précision moy.')}: $avg% • ${tr('Retries', 'Marudio', 'Essais')}: $totalRetries$gainLabel',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (recent.length >= 2)
                  SizedBox(
                    width: 96,
                    height: 32,
                    child: CustomPaint(
                      painter: _SparklinePainter(
                        [for (final a in recent) a.scorePct.toDouble()],
                      ),
                    ),
                  ),
              ],
            ),
            if (shaky.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                tr(
                  'Needs Extra Practice:',
                  'Inahitaji Mazoezi ya Ziada:',
                  'À retravailler :',
                ),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: WatotoColors.mango,
                ),
              ),
              const SizedBox(height: 4),
              for (final r in shaky)
                Text(
                  '• ${r.subject} (${tr('Stage', 'Hatua', 'Étape')} ${r.stage}): ${r.lastScore}% (${r.retries} ${tr('retries', 'marudio', 'essais')})',
                  style: const TextStyle(fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter(this.values);
  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final norm = (values[i].clamp(0, 100)) / 100;
      final y = size.height - norm * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = WatotoColors.sky
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) => old.values != values;
}
