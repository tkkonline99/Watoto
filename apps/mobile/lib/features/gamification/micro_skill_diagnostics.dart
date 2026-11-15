import '../../domain/rules/review.dart';
import '../library/library_models.dart';

/// Granular micro-skill mastery summary derived from a child's completed
/// library items and review attempts.
class MicroSkillStat {
  const MicroSkillStat({
    required this.id,
    required this.label,
    required this.attempts,
    required this.accuracyPct,
    required this.needsFocus,
  });

  final String id;
  final String label;
  final int attempts;
  final int accuracyPct;
  final bool needsFocus;
}

(String id, String label) _classifyMicroSkill(LibraryItem item) {
  final sub = item.subject.toLowerCase();
  final text = '${item.title} ${item.objective}'.toLowerCase();
  if (sub == 'math') {
    if (text.contains('add') || text.contains('sum') || item.stage >= 3) {
      return ('math_add', 'Addition & Sums');
    }
    return ('math_count', 'Counting & Numbers');
  }
  if (sub == 'reading') {
    if (text.contains('phon') ||
        text.contains('sound') ||
        text.contains('blend') ||
        text.contains('letter')) {
      return ('read_phonics', 'Phonics & Blends');
    }
    return ('read_words', 'Sight Words & Reading');
  }
  if (sub == 'coding') {
    return ('coding_logic', 'Logic & Patterns');
  }
  return ('science_nature', 'Nature & Animals');
}

/// Computes per-micro-skill accuracy and flags skills below 80% accuracy for
/// targeted practice in the Parent Dashboard / Kibo coach.
List<MicroSkillStat> computeMicroSkillDiagnostics({
  required List<LibraryItem> items,
  required List<ReviewRecord> records,
}) {
  final byId = {for (final item in items) item.id: item};
  final acc = <String, ({String label, int scoreSum, int count})>{};

  for (final rec in records) {
    final item = byId[rec.itemId];
    if (item == null) continue;
    final (skillId, label) = _classifyMicroSkill(item);
    final prev = acc[skillId];
    acc[skillId] = (
      label: label,
      scoreSum: (prev?.scoreSum ?? 0) + rec.lastScore,
      count: (prev?.count ?? 0) + 1,
    );
  }

  final out = <MicroSkillStat>[
    for (final entry in acc.entries)
      MicroSkillStat(
        id: entry.key,
        label: entry.value.label,
        attempts: entry.value.count,
        accuracyPct: (entry.value.scoreSum / entry.value.count).round(),
        needsFocus: (entry.value.scoreSum / entry.value.count) < 80,
      ),
  ];
  out.sort((a, b) => a.accuracyPct.compareTo(b.accuracyPct));
  return out;
}

/// Returns the first flagged micro-skill (`needsFocus`) and a matching
/// [LibraryItem] to practice, or `null` when all practiced skills are >= 80%.
({MicroSkillStat skill, LibraryItem item})? recommendedFocusItem({
  required List<LibraryItem> items,
  required List<ReviewRecord> records,
}) {
  final stats = computeMicroSkillDiagnostics(items: items, records: records);
  final flagged = stats.where((s) => s.needsFocus).firstOrNull;
  if (flagged == null) return null;
  for (final item in items) {
    final (skillId, _) = _classifyMicroSkill(item);
    if (skillId == flagged.id) {
      return (skill: flagged, item: item);
    }
  }
  return null;
}
