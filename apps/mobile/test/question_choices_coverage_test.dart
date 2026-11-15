import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:watoto_mobile/features/library/content_lexicon.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/step_play.dart';

void main() {
  final raw =
      File('assets/content/watoto_content_library.json').readAsStringSync();
  final content =
      (jsonDecode(raw) as Map<String, dynamic>)['content'] as List<dynamic>;
  final lessons = [
    for (final e in content)
      if ((e as Map<String, dynamic>)['type'] == 'lesson')
        LibraryItem.fromJson(e),
  ];

  test('no lesson step asks "Tap your answer" without staged choices', () {
    final broken = <String>[];
    for (final item in lessons) {
      for (var i = 0; i < item.steps.length; i++) {
        final step = item.steps[i];
        final plan = planStep(item: item, stepIndex: i, step: step);
        if (plan.mechanic != StepMechanic.tap) continue;
        final cp = choicePlanFor(item.id, i, step.narration);
        if (cp != null) continue;
        final low = step.narration.toLowerCase();
        if (low.contains('tap your answer') ||
            RegExp(r'\bwhich\b', caseSensitive: false).hasMatch(low) ||
            RegExp(r'\btap (yes|no)\b', caseSensitive: false).hasMatch(low) ||
            RegExp(
              r'\btap (the|a|an) [a-z -]+ (that|who) (makes|decides|takes|proves|needs|repeats|looks|tells|shows|means|fits|solves|protects|contradicts)\b',
              caseSensitive: false,
            ).hasMatch(low)) {
          broken.add('${item.id}[$i]: "${step.narration}"');
        }
      }
    }
    expect(
      broken,
      isEmpty,
      reason: 'Steps asking a question without choices:\n${broken.join('\n')}',
    );
  });

  test('key previously-broken question steps now stage multiChoice', () {
    final byId = {for (final l in lessons) l.id: l};
    for (final entry in {
      's04.arts.lesson.01': 4,
      's04.math.lesson.04': 3,
      's08.reading.lesson.05': 3,
      's06.science.lesson.04': 6,
      's09.social.lesson.01': 0,
      's08.science.lesson.04': 4,
      's10.writing.lesson.05': 4,
    }.entries) {
      final item = byId[entry.key]!;
      final step = item.steps[entry.value];
      final plan = planStep(item: item, stepIndex: entry.value, step: step);
      expect(plan.mechanic, StepMechanic.multiChoice, reason: entry.key);
      expect(plan.choices.length, greaterThanOrEqualTo(2), reason: entry.key);
      expect(plan.choiceIndex, inInclusiveRange(0, plan.choices.length - 1));
    }
    final gov3 = byId['s09.social.lesson.01']!;
    final gov3Plan =
        planStep(item: gov3, stepIndex: 3, step: gov3.steps[3]);
    expect(gov3Plan.mechanic, StepMechanic.multiChoice);
    expect(gov3Plan.choices.length, greaterThanOrEqualTo(2));
  });
}
