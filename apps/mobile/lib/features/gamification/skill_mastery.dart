import 'package:flutter/material.dart';

import '../../core/theme/watoto_theme.dart';
import '../../domain/rules/review.dart';
import '../library/library_models.dart';

enum MasteryTier { learning, practiced, mastered }

class SubjectMastery {
  const SubjectMastery({
    required this.subject,
    required this.totalItems,
    required this.masteredCount,
    required this.practicedCount,
    required this.needsReviewCount,
  });

  final String subject;
  final int totalItems;
  final int masteredCount;
  final int practicedCount;
  final int needsReviewCount;

  double get masteryRatio =>
      totalItems == 0 ? 0 : (masteredCount + practicedCount * 0.5) / totalItems;

  MasteryTier get tier {
    if (totalItems > 0 && masteredCount >= (totalItems * 0.7).ceil()) {
      return MasteryTier.mastered;
    }
    if (masteredCount + practicedCount > 0) {
      return MasteryTier.practiced;
    }
    return MasteryTier.learning;
  }
}

/// Summarizes a child's [ReviewRecord] ladder across subjects for [items].
List<SubjectMastery> computeSubjectMastery({
  required List<LibraryItem> items,
  required List<ReviewRecord> records,
}) {
  final byId = {for (final r in records) r.itemId: r};
  final grouped = <String, List<LibraryItem>>{};
  for (final item in items) {
    grouped.putIfAbsent(item.subject, () => []).add(item);
  }

  final out = <SubjectMastery>[];
  for (final entry in grouped.entries) {
    var mastered = 0;
    var practiced = 0;
    var review = 0;
    for (final item in entry.value) {
      final rec = byId[item.id];
      if (rec == null) continue;
      if (rec.reps >= 3) {
        mastered++;
      } else if (rec.reps >= 1) {
        practiced++;
      } else {
        review++;
      }
    }
    out.add(
      SubjectMastery(
        subject: entry.key,
        totalItems: entry.value.length,
        masteredCount: mastered,
        practicedCount: practiced,
        needsReviewCount: review,
      ),
    );
  }
  out.sort((a, b) => b.masteryRatio.compareTo(a.masteryRatio));
  return out;
}

/// Compact visual mastery card showing Learning / Practiced / Mastered pills.
class SkillMasteryCard extends StatelessWidget {
  const SkillMasteryCard({super.key, required this.subjects});

  final List<SubjectMastery> subjects;

  @override
  Widget build(BuildContext context) {
    final active = subjects.where((s) => s.totalItems > 0).take(4).toList();
    if (active.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: WatotoColors.sky.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Skill Mastery',
            style: TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            ),
          ),
          const SizedBox(height: 10),
          for (final s in active) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.subject,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: WatotoColors.deep,
                    ),
                  ),
                ),
                _TierPill(tier: s.tier),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: s.masteryRatio.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: WatotoColors.cloud,
                valueColor: AlwaysStoppedAnimation(
                  switch (s.tier) {
                    MasteryTier.mastered => WatotoColors.leaf,
                    MasteryTier.practiced => WatotoColors.mango,
                    MasteryTier.learning => WatotoColors.sky,
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _TierPill extends StatelessWidget {
  const _TierPill({required this.tier});
  final MasteryTier tier;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (tier) {
      MasteryTier.mastered => ('Mastered', WatotoColors.leaf),
      MasteryTier.practiced => ('Practiced', WatotoColors.mango),
      MasteryTier.learning => ('Learning', WatotoColors.sky),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
