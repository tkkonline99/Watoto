import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/play_stages.dart';
import 'package:watoto_mobile/features/library/step_play.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

Widget _host(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('resolveDragMode', () {
    test('routes essay/positioning prompts to place mode instead of order', () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration:
              'The introduction tells the main idea and grabs attention. Drag it to the top.',
        ),
        'place',
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration:
              'The body paragraphs give reasons and details. Drag them to the middle.',
        ),
        'place',
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration:
              'The conclusion wraps up and restates the big idea. Drag it to the end.',
        ),
        'place',
      );
      expect(
        extractPlaceTargetIndex(
          'Aya za mwili hutoa sababu na maelezo. Vuta katikati.',
        ),
        1,
      );
    });

    test('routes true sequencing prompts to order and extracts real items', () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'Line up the bears: small, medium, big.',
        ),
        'order',
      );
      expect(
        extractOrderItems(
          'Line up the bears: small, medium, big.',
          "'Small, medium, big!'",
        ),
        ['Small', 'Medium', 'Big'],
      );
      // Scrambled narration reconciled against feedback order.
      expect(
        extractOrderItems(
          'Put the four stages in order: condense, evaporate, collect, precipitate.',
          'Evaporate, condense, precipitate, collect — then round again.',
        ),
        ['Evaporate', 'Condense', 'Precipitate', 'Collect'],
      );
      // Localized Swahili list extraction.
      expect(
        extractOrderItems(
          'Panga mzunguko wa maisha ya chura: yai, kiluwiluwi, chura.',
          'Yai kwanza.',
        ),
        ['Yai', 'Kiluwiluwi', 'Chura'],
      );
    });

    test('routes single-item sorting and general drags to labeled basket', () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'Sort the apple into the fruits group.',
        ),
        'basket',
      );
      expect(
        extractDragLabels('Sort the apple into the fruits group.'),
        ('Apple', 'Fruits group'),
      );
      expect(
        extractDragLabels(
          'The body paragraphs give reasons and details. Drag them to the middle.',
        ),
        ('Body paragraphs', 'Middle'),
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'Trace the letter A with your finger.',
        ),
        'trace',
      );
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration: 'A baby dog is a puppy. Drag the puppy to the dog.',
        ),
        'basket',
      );
    });

    test('planStep aligns prompt and labels for Parts of an Essay', () {
      const item = LibraryItem(
        id: 's10.writing.lesson.01',
        stage: 10,
        ages: '9-10',
        subject: 'Writing',
        type: LibraryType.lesson,
        title: 'Parts of an Essay',
        objective: 'Identify the introduction, body, and conclusion.',
        designTier: 'grant-autonomy',
        reading: true,
        interaction: 'drag',
      );
      final plan = planStep(
        item: item,
        stepIndex: 1,
        step: const LessonStep(
          narration:
              'The body paragraphs give reasons and details. Drag them to the middle.',
          action: 'drag',
          feedback: 'The body proves your point.',
          mechanic: 'drag',
        ),
      );
      expect(plan.dragMode, 'place');
      expect(plan.placeTargetIndex, 1);
      expect(plan.dragItemLabel, 'Body paragraphs');
      expect(plan.promptHint, 'Drag to the middle!');
    });
  });

  group('DragStage place and labeled order UI', () {
    testWidgets('place mode rejects wrong slot and completes on target slot', (
      tester,
    ) async {
      var completed = false;
      var wrongs = 0;
      await tester.pumpWidget(
        _host(
          DragStage(
            emoji: '📄',
            dragMode: 'place',
            placeTargetIndex: 1,
            dragItemLabel: 'Body paragraphs',
            prompt: 'Drag to the middle!',
            onWrong: () => wrongs++,
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('place-position-stack')), findsOneWidget);
      expect(find.text('Body paragraphs'), findsOneWidget);
      expect(find.text('Top'), findsOneWidget);
      expect(find.text('Middle'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('place-slot-0')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(wrongs, 1);
      expect(completed, isFalse);

      await tester.tap(find.byKey(const ValueKey('place-slot-1')));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });

    testWidgets('place mode localizes slot labels in Swahili', (tester) async {
      await tester.pumpWidget(
        _host(
          DragStage(
            emoji: '📄',
            dragMode: 'place',
            placeTargetIndex: 1,
            onCompleted: () {},
          ),
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Juu'), findsOneWidget);
      expect(find.text('Katikati'), findsOneWidget);
      expect(find.text('Mwisho'), findsOneWidget);
    });

    testWidgets('order mode uses real labels when orderItems are supplied', (
      tester,
    ) async {
      var completed = false;
      var wrongs = 0;
      await tester.pumpWidget(
        _host(
          DragStage(
            emoji: '🐸',
            dragMode: 'order',
            orderItems: const ['Egg', 'Tadpole', 'Frog'],
            prompt: 'Put them in order!',
            onWrong: () => wrongs++,
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Egg'), findsOneWidget);
      expect(find.text('Tadpole'), findsOneWidget);
      expect(find.text('Frog'), findsOneWidget);

      // Tapping out of order triggers onWrong without completing.
      await tester.tap(find.text('Frog'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(wrongs, 1);
      expect(completed, isFalse);

      // Tapping in sequence completes.
      await tester.tap(find.text('Egg'));
      await tester.pump();
      await tester.tap(find.text('Tadpole'));
      await tester.pump();
      await tester.tap(find.text('Frog'));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });
  });

  group('CelebrateStage & corpus-wide physical prompt guard', () {
    test('essay sketch step is classified as offline challenge, never Sing along',
        () {
      const item = LibraryItem(
        id: 's10.writing.lesson.01',
        stage: 10,
        ages: '9-10',
        subject: 'Writing',
        type: LibraryType.lesson,
        title: 'Parts of an Essay',
        objective: '',
        designTier: 'grant-autonomy',
        reading: true,
        interaction: 'drag',
      );
      final plan = planStep(
        item: item,
        stepIndex: 7,
        step: const LessonStep(
          narration:
              'Sketch a three-part plan for an essay before writing a single sentence.',
          action: 'celebrate',
          feedback: 'Ten minutes of planning saves an hour of rewriting.',
          mechanic: 'celebrate',
        ),
      );
      expect(plan.mechanic, StepMechanic.celebrate);
      expect(plan.celebrateKind, 'offline');
      expect(plan.promptHint, isNull);
    });

    test('corpus guard: no lesson step gets a false Sing/Breathe/Wave/Shake hint',
        () {
      final raw = File('assets/content/watoto_content_library.json')
          .readAsStringSync();
      final content =
          (jsonDecode(raw) as Map<String, dynamic>)['content'] as List<dynamic>;
      final bad = <String>[];
      for (final entry in content.cast<Map<String, dynamic>>()) {
        if (entry['type'] != 'lesson') continue;
        final item = LibraryItem.fromJson(entry);
        for (var i = 0; i < item.steps.length; i++) {
          final step = item.steps[i];
          final plan = planStep(item: item, stepIndex: i, step: step);
          final hint = plan.promptHint ?? '';
          final narr = step.narration.toLowerCase();
          if (hint.startsWith('Sing along') &&
              !RegExp(r'\b(sing|hum)\b').hasMatch(narr)) {
            bad.add('${item.id}[$i] false Sing along: ${step.narration}');
          }
          if (hint.startsWith('Breathe with me') &&
              step.action.toLowerCase() == 'celebrate') {
            bad.add('${item.id}[$i] false Breathe on celebrate: ${step.narration}');
          }
          if (hint.startsWith('Wave') && narr.contains("'wave'")) {
            bad.add('${item.id}[$i] false Wave on coding func: ${step.narration}');
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    testWidgets('CelebrateStage renders clear offline badge and button', (
      tester,
    ) async {
      var completed = false;
      await tester.pumpWidget(
        _host(
          CelebrateStage(
            emoji: '📝',
            kind: 'offline',
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('📝 Try it off-screen'), findsOneWidget);
      expect(find.text("Got it — I'll try it!"), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('celebrate-action-btn')));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });

    testWidgets('CelebrateStage localizes badge and button in Swahili', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          CelebrateStage(
            emoji: '📝',
            kind: 'offline',
            onCompleted: () {},
          ),
          locale: const Locale('sw'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('📝 Jaribu nje ya skrini'), findsOneWidget);
      expect(find.text('Sawa, nitajaribu!'), findsOneWidget);
    });
  });

  group('Multi-bin sort mode', () {
    test('routes multi-category sort prompts to sort mode in EN, SW, and FR',
        () {
      expect(
        resolveDragMode(
          action: 'drag',
          interaction: 'drag',
          narration:
              'Sort these into character and setting: Amina, the market, midnight, the old dog.',
        ),
        'sort',
      );
      final enPlan = resolveSortCategoryPlan(
        itemId: 's08.reading.lesson.04',
        narration:
            'Sort these into character and setting: Amina, the market, midnight, the old dog.',
      );
      expect(enPlan?.bins, ['Character', 'Setting']);
      expect(enPlan?.items, ['Amina', 'The market', 'Midnight', 'The old dog']);
      expect(enPlan?.answers, [0, 1, 1, 0]);

      final swPlan = resolveSortCategoryPlan(
        itemId: 's08.science.lesson.04',
        narration: 'Panga hivi: jiwe, maziwa, mvuke, kijiko, hewa.',
        lang: 'sw',
      );
      expect(swPlan?.bins, ['Gumu', 'Kiowevu', 'Gesi']);
      expect(swPlan?.items.length, 5);
    });

    testWidgets('DragStage sort mode rejects wrong bin and completes when sorted',
        (tester) async {
      var completed = false;
      var wrongs = 0;
      const plan = SortCategoryPlan(
        bins: ['Character', 'Setting'],
        items: ['Amina', 'The market'],
        answers: [0, 1],
      );
      await tester.pumpWidget(
        _host(
          DragStage(
            emoji: '📖',
            dragMode: 'sort',
            sortPlan: plan,
            onWrong: () => wrongs++,
            onCompleted: () => completed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sort-category-bins')), findsOneWidget);
      expect(find.text('Amina'), findsOneWidget);

      // Wrong bin for Amina (Setting = bin 1)
      await tester.tap(find.byKey(const ValueKey('sort-bin-1')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(wrongs, 1);
      expect(completed, isFalse);

      // Right bin for Amina (Character = bin 0), then right bin for The market (bin 1)
      await tester.tap(find.byKey(const ValueKey('sort-bin-0')));
      await tester.pump();
      expect(find.text('The market'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sort-bin-1')));
      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });
  });
}
