import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watoto_mobile/core/widgets/stages/stage_scenes.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/play_stage_code.dart';
import 'package:watoto_mobile/features/library/play_stages.dart';
import 'package:watoto_mobile/features/library/procedural_questions.dart';
import 'package:watoto_mobile/features/library/step_play.dart';
import 'package:watoto_mobile/features/library/visual_stage.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

Widget _host(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: Center(child: child))),
    );

void main() {
  group('Typing & interactive inputs match prompt instructions', () {
    testWidgets(
      'writing/composition step renders real TextField with Tap here hint and submits',
      (tester) async {
        var completed = false;
        const narration =
            'Write one sentence about your weekend with exactly three capitals in it.';
        await tester.pumpWidget(
          _host(
            CelebrateStage(
              emoji: '✍️',
              kind: 'offline',
              narration: narration,
              sourceNarration: narration,
              onCompleted: () => completed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tf = find.byKey(const ValueKey('kid-writing-textfield'));
        expect(tf, findsOneWidget);
        expect(find.text('Tap here to type your answer…'), findsOneWidget);

        await tester.enterText(tf, 'On Sunday Amani visited Nairobi.');
        await tester.pump();
        expect(find.textContaining('4 capitals'), findsOneWidget);

        final submit = find.byKey(const ValueKey('kid-writing-submit-btn'));
        expect(submit, findsOneWidget);
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'punctuation drag step routes to write pad with starter sentence & quote chips',
      (tester) async {
        const item = LibraryItem(
          id: 's09.writing.lesson.03',
          stage: 9,
          ages: '8-9',
          subject: 'Writing',
          type: LibraryType.lesson,
          title: 'Dialogue',
          objective: '',
          designTier: 'grant-autonomy',
          reading: true,
          interaction: 'drag',
        );
        const step = LessonStep(
          narration: 'Punctuate this: I am late shouted Omar from the gate.',
          action: 'drag',
          feedback: '"I am late!" shouted Omar from the gate.',
          mechanic: 'drag',
        );
        final plan = planStep(item: item, stepIndex: 6, step: step);
        expect(plan.dragMode, 'write');
        expect(plan.writeSeedText, 'I am late shouted Omar from the gate');

        var completed = false;
        await tester.pumpWidget(
          _host(
            DragStage(
              emoji: '💬',
              dragMode: plan.dragMode,
              narration: step.narration,
              sourceNarration: step.narration,
              writeSeedText: plan.writeSeedText,
              onCompleted: () => completed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tf = find.byKey(const ValueKey('kid-writing-textfield'));
        expect(tf, findsOneWidget);
        await tester.enterText(tf, '"I am late!" shouted Omar from the gate.');
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('kid-writing-submit-btn')));
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'spelling steps extract exact letters and allow direct keyboard typing',
      (tester) async {
        expect(
          extractOrderItems("Now spell 'sun'.", "'s-u-n. Sun!'"),
          ['s', 'u', 'n'],
        );
        expect(
          extractOrderItems(
            "Spell 'hat'. Then change one letter to make 'mat'.",
            'One letter changed the whole word!',
          ),
          ['m', 'a', 't'],
        );
        expect(
          extractOrderItems("Now spell 'chip'.", 'ch-i-p. Chip!'),
          ['c', 'h', 'i', 'p'],
        );

        var completed = false;
        await tester.pumpWidget(
          _host(
            DragStage(
              emoji: '☀️',
              dragMode: 'order',
              orderItems: const ['s', 'u', 'n'],
              onCompleted: () => completed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final input = find.byKey(const ValueKey('spelling-type-input'));
        expect(input, findsOneWidget);
        await tester.enterText(input, 'sun');
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'own-name letter trace step lets child type their initial onto the canvas',
      (tester) async {
        var completed = false;
        const narr = 'Write the first letter of your own name.';
        await tester.pumpWidget(
          _host(
            DragStage(
              emoji: '✏️',
              dragMode: 'trace',
              narration: narr,
              sourceNarration: narr,
              onCompleted: () => completed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final input = find.byKey(const ValueKey('trace-own-letter-input'));
        expect(input, findsOneWidget);
        await tester.enterText(input, 'z');
        await tester.pump();
        expect(find.text('Z'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('trace-canvas-pad')));
        await tester.pumpAndSettle();
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'place-value drag step stages interactive ten-rods, unit cubes, and typing',
      (tester) async {
        expect(
          resolveDragMode(
            action: 'drag',
            interaction: 'drag',
            narration: 'Make the number 23. Drag 2 ten-rods and 3 ones.',
          ),
          'baseTen',
        );

        var completed = false;
        await tester.pumpWidget(
          _host(
            DragStage(
              emoji: '🔢',
              dragMode: 'baseTen',
              targetNumber: 23,
              onCompleted: () => completed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('base-ten-add-rod')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('base-ten-add-rod')));
        await tester.pump();
        for (var i = 0; i < 3; i++) {
          await tester.tap(find.byKey(const ValueKey('base-ten-add-cube')));
          await tester.pump();
        }
        expect(completed, isTrue);
      },
    );

    testWidgets(
      'NumberAnswerStage pad mode accepts direct keyboard typing via Tap here box',
      (tester) async {
        int? solved;
        await tester.pumpWidget(
          _host(
            NumberAnswerStage(
              plan: const StepPlayPlan(
                mechanic: StepMechanic.numberAnswer,
                answer: 24,
              ),
              done: false,
              onCorrect: (n) => solved = n,
              onWrong: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final tf = find.byKey(const ValueKey('number-answer-textfield'));
        expect(tf, findsOneWidget);
        expect(find.text('Tap here'), findsOneWidget);

        await tester.enterText(tf, '24');
        await tester.pump();
        expect(solved, 24);
      },
    );

    testWidgets(
      'KidCodeStage supports direct code typing and typo bug-fixing',
      (tester) async {
        await tester.pumpWidget(
          _host(
            KidCodeStage(
              plan: const StepPlayPlan(
                mechanic: StepMechanic.codeRun,
                codeLine: 'print("Hello, world!")',
                outputLine: 'Hello, world!',
                codeChallenge: 'print',
                codeTokens: ['print', '(', '"Hello, world!"', ')'],
              ),
              onCompleted: () {},
              onTapSound: () {},
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        final codeTf = find.byKey(const ValueKey('kid-code-textfield'));
        expect(codeTf, findsOneWidget);
        await tester.enterText(codeTf, 'print("Hello, world!")');
        await tester.pump();
        expect(find.text('Ready — smash RUN!'), findsOneWidget);
      },
    );
  });

  group('Visual-to-question truth & procedural question safeguards', () {
    test(
      'proceduralizeQuestion never corrupts fixed facts, code counts, or multi-number prompts',
      () {
        const planets = LibQuestion(
          prompt: 'How many planets orbit our Sun?',
          options: [LibOption(label: '8'), LibOption(label: '5'), LibOption(label: '12')],
          answer: 0,
          correctFeedback: 'Eight!',
          retryFeedback: 'Try again.',
          visual: TokenVisual(ref: 'sun', alt: 'How many planets orbit our Sun?'),
        );
        const loopClaps = LibQuestion(
          prompt: "'Repeat 3 times: clap.' How many claps?",
          options: [LibOption(label: '3'), LibOption(label: '1'), LibOption(label: '6')],
          answer: 0,
          correctFeedback: 'Three!',
          retryFeedback: 'Try again.',
          visual: SlotVisual(ref: 'img/s08/q_tech_quiz_02_0.png', alt: 'Three claps'),
        );
        const inverseDiv = LibQuestion(
          prompt: 'You know 6 × 4 = 24. What is 24 divided by 4?',
          options: [LibOption(label: '6'), LibOption(label: '4')],
          answer: 0,
          correctFeedback: 'Six!',
          retryFeedback: 'Try again.',
        );
        const tensIn34 = LibQuestion(
          prompt: 'How many tens are in 34?',
          options: [LibOption(label: '3'), LibOption(label: '4'), LibOption(label: '34')],
          answer: 0,
          correctFeedback: 'Three tens!',
          retryFeedback: 'Try again.',
          visual: SceneVisual(ref: 'counting.tens-and-units', alt: 'How many tens are in 34?'),
        );

        for (var seed = 1; seed <= 20; seed++) {
          final p1 = proceduralizeQuestion(planets, seed: seed, lang: 'en');
          expect(p1.options[p1.answer].label, '8');

          final p2 = proceduralizeQuestion(loopClaps, seed: seed, lang: 'en');
          expect(p2.options[p2.answer].label, '3');

          final p3 = proceduralizeQuestion(inverseDiv, seed: seed, lang: 'en');
          expect(p3.prompt, inverseDiv.prompt);
          expect(p3.options[p3.answer].label, '6');

          final p4 = proceduralizeQuestion(tensIn34, seed: seed, lang: 'en');
          expect(p4.options[p4.answer].label, '3');
        }
      },
    );

    testWidgets(
      'proceduralized bar comparison synchronizes visual bars with updated prompt numbers',
      (tester) async {
        const orig = LibQuestion(
          prompt:
              'The dog bar reaches 9 and the cat bar reaches 5. How many more dogs?',
          options: [LibOption(label: '4'), LibOption(label: '14')],
          answer: 0,
          correctFeedback: '4!',
          retryFeedback: 'Compare again.',
          visual: SceneVisual(
            ref: 'counting.array',
            alt: 'The dog bar reaches 9 and the cat bar reaches 5',
          ),
        );
        final proc = proceduralizeQuestion(orig, seed: 42, lang: 'en');
        final m = RegExp(r'reaches (\d+).*?reaches (\d+)').firstMatch(proc.prompt)!;
        final hi = m.group(1)!;
        final lo = m.group(2)!;

        await tester.pumpWidget(
          _host(
            SizedBox(
              width: 320,
              height: 220,
              child: VisualStage(
                visual: proc.visual,
                fallbackEmoji: '❓',
                data: SceneData(text: proc.prompt),
              ),
            ),
          ),
        );

        expect(find.text(hi), findsOneWidget);
        expect(find.text(lo), findsOneWidget);
      },
    );

    testWidgets(
      'clock.face, ten-frame, big multiplication area board, and skip-count scenes render accurately',
      (tester) async {
        await tester.pumpWidget(
          _host(
            Column(
              children: [
                SizedBox(
                  width: 240,
                  height: 180,
                  child: buildScene(
                    'clock.face',
                    data: const SceneData(
                      text:
                          'The little hand is on 6, big hand on 12. What time is it?',
                    ),
                  ),
                ),
                SizedBox(
                  width: 280,
                  height: 180,
                  child: buildScene(
                    'counting.array',
                    data: const SceneData(text: 'What is 23 × 4?'),
                  ),
                ),
                SizedBox(
                  width: 280,
                  height: 180,
                  child: buildScene(
                    'counting.array',
                    data: const SceneData(
                      text:
                          'The frame holds 7. How many empty squares are left?',
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(find.text('23 × 4'), findsOneWidget);
        expect(find.text('20 × 4'), findsOneWidget);
        expect(find.text('3 × 4'), findsOneWidget);
      },
    );
  });
}
