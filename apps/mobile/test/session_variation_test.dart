import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/features/library/content_i18n.dart';
import 'package:watoto_mobile/features/library/content_lexicon.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/play_quiz_view.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

import 'support/phone_viewport.dart';
import 'support/speech_engine.dart';

const _sampleQuiz = LibraryItem(
  id: 'test.variation.quiz',
  stage: 3,
  ages: '4-5',
  subject: 'Animals',
  type: LibraryType.quiz,
  title: 'Animal Variation Quiz',
  objective: '',
  designTier: 'guided',
  reading: false,
  interaction: 'single-select',
  questions: [
    LibQuestion(
      prompt: 'Which animal barks?',
      options: [
        LibOption(label: 'Dog'),
        LibOption(label: 'Cat'),
        LibOption(label: 'Cow'),
        LibOption(label: 'Duck'),
      ],
      answer: 0,
      correctFeedback: 'Yes, the dog barks!',
      retryFeedback: 'Try again!',
    ),
    LibQuestion(
      prompt: 'Which animal meows?',
      options: [
        LibOption(label: 'Dog'),
        LibOption(label: 'Cat'),
        LibOption(label: 'Cow'),
        LibOption(label: 'Duck'),
      ],
      answer: 1,
      correctFeedback: 'Yes, the cat meows!',
      retryFeedback: 'Try again!',
    ),
    LibQuestion(
      prompt: 'Which animal moos?',
      options: [
        LibOption(label: 'Dog'),
        LibOption(label: 'Cat'),
        LibOption(label: 'Cow'),
        LibOption(label: 'Duck'),
      ],
      answer: 2,
      correctFeedback: 'Yes, the cow moos!',
      retryFeedback: 'Try again!',
    ),
    LibQuestion(
      prompt: 'Which animal quacks?',
      options: [
        LibOption(label: 'Dog'),
        LibOption(label: 'Cat'),
        LibOption(label: 'Cow'),
        LibOption(label: 'Duck'),
      ],
      answer: 3,
      correctFeedback: 'Yes, the duck quacks!',
      retryFeedback: 'Try again!',
    ),
  ],
);

void main() {
  setUpAll(() {
    Hive.init(Directory.systemTemp.path);
  });

  setUp(() {
    usePhoneViewport();
    useInstantSpeechEngine();
  });

  tearDown(() {
    resetSpeechEngine();
    resetPhoneViewport();
  });

  test('choicePlanFor varies distractors/positions across sessionSeeds while keeping target valid', () {
    final signatures = <String>{};
    for (var seed = 1; seed <= 25; seed++) {
      final plan = choicePlanFor(
        'test.item',
        0,
        'Tap the elephant!',
        sessionSeed: seed * 997,
      );
      expect(plan, isNotNull);
      expect(plan!.targetIndex, inInclusiveRange(0, plan.options.length - 1));
      expect(plan.options[plan.targetIndex].word, 'elephant');
      signatures.add(
        '${plan.targetIndex}:${plan.options.map((o) => o.word).join(",")}',
      );
    }
    expect(signatures.length, greaterThan(1));
  });

  testWidgets('QuizView varies question/option order across runs and grades the right answer', (tester) async {
    final seenLayouts = <String>{};

    for (var run = 0; run < 6; run++) {
      final store = await OfflineStore.open(inMemory: true);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineStoreProvider.overrideWithValue(store),
            contentI18nProvider.overrideWith(
              (ref) async => ContentI18n(const {}),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: QuizView(key: ValueKey('quiz-run'), item: _sampleQuiz),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final promptFinder = find.byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').startsWith('Which animal '),
      );
      expect(promptFinder, findsOneWidget);
      final prompt = (tester.widget<Text>(promptFinder).data)!;

      final optionLabels = ['Dog', 'Cat', 'Cow', 'Duck'];
      final positions = optionLabels
          .map((l) => tester.getTopLeft(find.text(l)).dy)
          .toList();
      seenLayouts.add('$prompt:${positions.join(",")}');

      // Verify the true answer for whichever prompt was picked still grades
      // as correct.
      final expectedAnswer = switch (prompt) {
        'Which animal barks?' => 'Dog',
        'Which animal meows?' => 'Cat',
        'Which animal moos?' => 'Cow',
        _ => 'Duck',
      };
      await tester.ensureVisible(find.text(expectedAnswer));
      await tester.tap(find.text(expectedAnswer));
      await tester.pump(const Duration(milliseconds: 200));

      final expectedFeedback = switch (prompt) {
        'Which animal barks?' => 'Yes, the dog barks!',
        'Which animal meows?' => 'Yes, the cat meows!',
        'Which animal moos?' => 'Yes, the cow moos!',
        _ => 'Yes, the duck quacks!',
      };
      expect(find.text(expectedFeedback), findsOneWidget);

      // Clear pending timers by unmounting cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
      await store.close();
    }

    expect(seenLayouts.length, greaterThan(1));
  });
}
