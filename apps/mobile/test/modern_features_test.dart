import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/audio/narration.dart';
import 'package:watoto_mobile/core/audio/read_aloud_check.dart';
import 'package:watoto_mobile/core/network/classroom_sync_service.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/core/state/accessibility_settings.dart';
import 'package:watoto_mobile/core/widgets/confetti_burst.dart';
import 'package:watoto_mobile/core/widgets/illustrated_art.dart';
import 'package:watoto_mobile/core/widgets/mascot_widget.dart';
import 'package:watoto_mobile/domain/models/child_profile.dart';
import 'package:watoto_mobile/domain/rules/review.dart';
import 'package:watoto_mobile/features/child_home/sing_along_sheet.dart';
import 'package:watoto_mobile/features/gamification/coplay_duel_screen.dart';
import 'package:watoto_mobile/features/gamification/creative_sandbox_screen.dart';
import 'package:watoto_mobile/features/gamification/letter_tracing_tab.dart';
import 'package:watoto_mobile/features/gamification/micro_skill_diagnostics.dart';
import 'package:watoto_mobile/features/gamification/phonics_spelling_tab.dart';
import 'package:watoto_mobile/features/gamification/savanna_habitat_screen.dart';
import 'package:watoto_mobile/features/gamification/skill_mastery.dart';
import 'package:watoto_mobile/features/library/animated_story_scene.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/math_manipulatives.dart';
import 'package:watoto_mobile/features/library/phonics_blender.dart';
import 'package:watoto_mobile/features/library/play_story_view.dart';
import 'package:watoto_mobile/features/library/procedural_questions.dart';
import 'package:watoto_mobile/features/onboarding/placement_warmup_screen.dart';
import 'package:watoto_mobile/features/parent/classroom_mode_screen.dart';
import 'package:watoto_mobile/features/parent/parent_analytics_card.dart';
import 'package:watoto_mobile/features/parent/printable_worksheet.dart';

import 'support/phone_viewport.dart';
import 'support/speech_engine.dart';

void main() {
  setUpAll(() {
    Hive.init(Directory.systemTemp.path);
    debugDisableMascotAnimation = true;
  });

  setUp(() {
    usePhoneViewport();
    useInstantSpeechEngine();
  });

  tearDown(() {
    resetSpeechEngine();
    resetPhoneViewport();
  });

  test('proceduralizeQuestion generates varied valid arithmetic and counting problems', () {
    const mathQ = LibQuestion(
      prompt: 'What is 3 + 4?',
      options: [
        LibOption(label: '6'),
        LibOption(label: '7'),
        LibOption(label: '8'),
        LibOption(label: '9'),
      ],
      answer: 1,
      correctFeedback: 'Nice!',
      retryFeedback: 'Try again!',
    );

    final prompts = <String>{};
    for (var s = 1; s <= 15; s++) {
      final v = proceduralizeQuestion(mathQ, seed: s * 131, lang: 'en');
      prompts.add(v.prompt);
      final match = RegExp(r'(\d+)\s*\+\s*(\d+)').firstMatch(v.prompt)!;
      final expected =
          int.parse(match.group(1)!) + int.parse(match.group(2)!);
      expect(v.options[v.answer].label, '$expected');
      expect(v.options.map((o) => o.label).toSet().length, 4);
    }
    expect(prompts.length, greaterThan(1));

    // Non-English arithmetic prompts also proceduralize with localized feedback.
    final fr = proceduralizeQuestion(
      const LibQuestion(
        prompt: 'Combien font 3 + 4 ?',
        options: [
          LibOption(label: '6'),
          LibOption(label: '7'),
          LibOption(label: '8'),
          LibOption(label: '9'),
        ],
        answer: 1,
        correctFeedback: 'Bravo !',
        retryFeedback: 'Essaie encore !',
      ),
      seed: 42,
      lang: 'fr',
    );
    expect(fr.correctFeedback, startsWith('Bravo ! La réponse est '));

    final sw = proceduralizeQuestion(
      const LibQuestion(
        prompt: 'Hesabu 3 + 4 ni ngapi?',
        options: [
          LibOption(label: '6'),
          LibOption(label: '7'),
          LibOption(label: '8'),
          LibOption(label: '9'),
        ],
        answer: 1,
        correctFeedback: 'Vizuri!',
        retryFeedback: 'Jaribu tena!',
      ),
      seed: 42,
      lang: 'sw',
    );
    expect(sw.correctFeedback, startsWith('Vizuri! Jibu ni '));
  });

  test('computeSubjectMastery maps ReviewRecord reps to Learning/Practiced/Mastered', () {
    const items = [
      LibraryItem(
        id: 'm1',
        stage: 1,
        ages: '3-5',
        subject: 'Math',
        type: LibraryType.lesson,
        title: 'Count',
        objective: '',
        designTier: 'guided',
        reading: false,
        interaction: 'tap',
      ),
      LibraryItem(
        id: 'm2',
        stage: 1,
        ages: '3-5',
        subject: 'Math',
        type: LibraryType.quiz,
        title: 'Add',
        objective: '',
        designTier: 'guided',
        reading: false,
        interaction: 'single-select',
      ),
    ];
    final records = [
      ReviewRecord(
        itemId: 'm1',
        type: 'lesson',
        subject: 'Math',
        stage: 1,
        lastScore: 100,
        retries: 0,
        reps: 3,
        lastAt: DateTime(2026),
      ),
      ReviewRecord(
        itemId: 'm2',
        type: 'quiz',
        subject: 'Math',
        stage: 1,
        lastScore: 100,
        retries: 0,
        reps: 3,
        lastAt: DateTime(2026),
      ),
    ];
    final summary = computeSubjectMastery(items: items, records: records);
    expect(summary, hasLength(1));
    expect(summary.first.tier, MasteryTier.mastered);
  });

  testWidgets('IllustratedGlyph and MascotWidget render vector art cleanly', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              IllustratedGlyph(glyph: '⚽', size: 48),
              IllustratedGlyph(glyph: '🐘', size: 48),
              MascotWidget(mood: MascotMood.cheer, size: 72),
              MascotWidget(mood: MascotMood.speak, size: 72),
              ConfettiBurst(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('⚽'), findsOneWidget);
    expect(find.byType(MascotWidget), findsNWidgets(2));
  });

  testWidgets('PhonicsBlender builds and blends a word in order', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    var blended = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          home: Scaffold(
            body: PhonicsBlender(
              word: 'cat',
              onBlended: () => blended = true,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('c'));
    await tester.pump();
    await tester.tap(find.text('a'));
    await tester.pump();
    await tester.tap(find.text('t'));
    await tester.pump();
    await tester.tap(find.text('Blend!'));
    await tester.pumpAndSettle();

    expect(blended, isTrue);
    expect(find.text('CAT! Nice blending!'), findsOneWidget);
    await store.close();
  });

  testWidgets('CreativeSandboxScreen number line hops cleanly', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: CreativeSandboxScreen()),
      ),
    );
    await tester.tap(find.text('Number Line'));
    await tester.pumpAndSettle();

    expect(find.text('Kibo is on 0!'), findsOneWidget);
    await tester.tap(find.text('+2 Big Hop'));
    await tester.pumpAndSettle();
    expect(find.text('Kibo is on 2!'), findsOneWidget);
    await store.close();
  });

  testWidgets('PlacementWarmupScreen completes 4 questions and shows band', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    expect(recommendedBandForScore(0), AgeBand.b0_2);
    expect(recommendedBandForScore(2), AgeBand.b3_5);
    expect(recommendedBandForScore(3), AgeBand.b6_8);
    expect(recommendedBandForScore(4), AgeBand.b9_10);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: PlacementWarmupScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dog'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('5'));
    await tester.pumpAndSettle();

    expect(find.text('Your Starting Level is Ready!'), findsOneWidget);
    await store.close();
  });

  testWidgets('Swahili syllable blending, math manipulatives, ReadAloudPracticeBar, CoPlayDuelScreen, and AccessibilitySettings work', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(accessibilitySettingsProvider).calmMode, isFalse);
    container.read(accessibilitySettingsProvider.notifier).toggleCalmMode(true);
    expect(container.read(accessibilitySettingsProvider).calmMode, isTrue);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  PhonicsBlender(word: 'kiti', segments: ['ki', 'ti']),
                  FractionPieManipulative(),
                  ClockHandManipulative(),
                  BaseTenBlocksManipulative(),
                  ReadAloudPracticeBar(sentence: 'The sun is warm.'),
                  AnimatedStoryScene(child: Text('Story Scene')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('ki'));
    await tester.pump();
    await tester.tap(find.text('ti'));
    await tester.pump();
    await tester.tap(find.text('Blend!'));
    await tester.pumpAndSettle();
    expect(find.text('KITI! Nice blending!'), findsOneWidget);

    await tester.ensureVisible(find.text('My turn to read'));
    await tester.tap(find.text('My turn to read'));
    await tester.pump();
    await tester.ensureVisible(find.text('I read it!'));
    await tester.tap(find.text('I read it!'));
    await tester.pumpAndSettle();
    expect(find.text('Great reading aloud! 🌟'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: CoPlayDuelScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text("Player 1 (Kibo)'s Turn"), findsOneWidget);
    await store.close();
  });

  testWidgets('PDF generator, transcriptMatchScore, persistence, SavannaHabitatScreen, and ClassroomModeScreen work', (tester) async {
    expect(transcriptMatchScore('The sun is warm', 'the sun is warm'), 1.0);
    expect(transcriptMatchScore('The sun is warm', 'sun'), 0.25);

    final pdf = buildPracticePdfBytes(
      title: 'Watoto Sheet',
      lines: ['3 + 4 = ___', '5 - 2 = ___'],
    );
    final pdfStr = latin1.decode(pdf);
    expect(pdfStr, startsWith('%PDF-1.4'));
    expect(pdfStr.trim(), endsWith('%%EOF'));

    final store = await OfflineStore.open(inMemory: true);
    final c1 = ProviderContainer(
      overrides: [offlineStoreProvider.overrideWithValue(store)],
    );
    c1.read(accessibilitySettingsProvider.notifier).toggleCalmMode(true);
    c1.read(creativeGalleryProvider.notifier).save(
          const SavedArtwork(title: 'Art 1', strokes: [], stickers: []),
        );
    c1.dispose();

    final c2 = ProviderContainer(
      overrides: [offlineStoreProvider.overrideWithValue(store)],
    );
    expect(c2.read(accessibilitySettingsProvider).calmMode, isTrue);
    expect(c2.read(creativeGalleryProvider), hasLength(1));
    c2.dispose();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: SavannaHabitatScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Savanna Habitat'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: ClassroomModeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Classroom Mode'), findsOneWidget);
    await store.close();
  });

  test('ClassroomSyncService queues classroom_focus and creative_state ops', () async {
    final dir = Directory.systemTemp.createTempSync('watoto_sync_test_');
    Hive.init(dir.path);
    final store = await OfflineStore.open();
    final svc = ClassroomSyncService(store);

    await svc.pushClassroomFocus(classCode: 'wat202', focusSubject: 'Science');
    await svc.pushRosterCheckIn(
      classCode: 'wat202',
      studentId: 'child-1',
      nickname: 'Amani',
      completedCount: 5,
    );
    await svc.pushCreativeState(
      profileId: 'child-1',
      habitatItems: [
        {'g': '🦁', 'n': 'Kibo', 'x': 0.3, 'y': 0.6},
      ],
    );

    final types = store.pendingOps.map((op) => op.opType).toList();
    expect(types, containsAll(['classroom_focus', 'classroom_roster_checkin', 'creative_state']));
    final classOp = store.pendingOps.firstWhere((op) => op.opType == 'classroom_focus');
    expect(classOp.payload['classCode'], 'WAT202');
    expect(classOp.payload['focusSubject'], 'Science');
    await store.close();
  });

  test('storyPageSpeakStyle picks cheer for dialogue, gentle for bedtime', () {
    expect(
      storyPageSpeakStyle('"Hello, Kibo!" said Zuri.', bedtimeMode: false),
      SpeakStyle.cheer,
    );
    expect(
      storyPageSpeakStyle('"Hello, Kibo!" said Zuri.', bedtimeMode: true),
      SpeakStyle.gentle,
    );
    expect(
      storyPageSpeakStyle('The sun rose quietly over the hills.', bedtimeMode: false),
      SpeakStyle.lesson,
    );
  });

  testWidgets('AnimatedStoryScene shows ambient backdrop and respects calmMode', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedStoryScene(
            calmMode: false,
            child: SizedBox(width: 120, height: 120, child: Text('Story')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('☁️'), findsOneWidget);
    expect(find.text('🌤️'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedStoryScene(
            calmMode: true,
            child: SizedBox(width: 120, height: 120, child: Text('Story')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('☁️'), findsNothing);
  });

  test('tracingCoverageRatio covers full A-Z, a-z, and 0-9 curriculum', () {
    expect(tracingGuides.length, 62);
    expect(tracingGuides.containsKey('Z'), isTrue);
    expect(tracingGuides.containsKey('a'), isTrue);
    expect(tracingGuides.containsKey('z'), isTrue);
    expect(tracingGuides.containsKey('0'), isTrue);
    expect(tracingGuides.containsKey('9'), isTrue);
    expect(tracingStrokeStarts['A'], [0, 3, 6]);
    const guide = [Offset(0, 0), Offset(50, 0), Offset(100, 0), Offset(150, 0)];
    final partial = tracingCoverageRatio(
      guide: guide,
      strokes: [
        [const Offset(5, 5), const Offset(52, 2)],
      ],
    );
    expect(partial, 0.5);

    final complete = tracingCoverageRatio(
      guide: guide,
      strokes: [
        [
          const Offset(0, 0),
          const Offset(50, 0),
          const Offset(100, 0),
          const Offset(150, 0),
        ],
      ],
    );
    expect(complete, 1.0);
  });

  testWidgets('LetterTracingTab renders guided letter selector and canvas', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: LetterTracingTab())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A'), findsOneWidget);
    expect(find.text('Clear'), findsOneWidget);
    expect(find.textContaining('Follow the dots'), findsOneWidget);
  });

  test('computeMicroSkillDiagnostics flags skills below 80% accuracy', () {
    const items = [
      LibraryItem(
        id: 'm_count',
        stage: 1,
        ages: '3-5',
        subject: 'Math',
        type: LibraryType.quiz,
        title: 'Count the Stars',
        objective: 'Count 1 to 5',
        designTier: 'guided',
        reading: false,
        interaction: 'single-select',
      ),
      LibraryItem(
        id: 'r_phonics',
        stage: 2,
        ages: '5-7',
        subject: 'Reading',
        type: LibraryType.quiz,
        title: 'Phonics Blends',
        objective: 'Sound out sh and ch',
        designTier: 'guided',
        reading: true,
        interaction: 'single-select',
      ),
    ];
    final records = [
      ReviewRecord(
        itemId: 'm_count',
        type: 'quiz',
        subject: 'Math',
        stage: 1,
        lastScore: 95,
        retries: 0,
        reps: 2,
        lastAt: DateTime(2026),
      ),
      ReviewRecord(
        itemId: 'r_phonics',
        type: 'quiz',
        subject: 'Reading',
        stage: 2,
        lastScore: 60,
        retries: 1,
        reps: 1,
        lastAt: DateTime(2026),
      ),
    ];
    final stats = computeMicroSkillDiagnostics(items: items, records: records);
    expect(stats, hasLength(2));
    expect(stats.first.id, 'read_phonics');
    expect(stats.first.needsFocus, isTrue);
    expect(stats.last.id, 'math_count');
    expect(stats.last.needsFocus, isFalse);

    final boost = recommendedFocusItem(items: items, records: records);
    expect(boost?.item.id, 'r_phonics');
    expect(boost?.skill.id, 'read_phonics');

    expect(
      storySceneThemeFor('star_night', 'The stars shine bright.'),
      StorySceneTheme.nightSky,
    );
    expect(
      storySceneThemeFor(null, 'Little duck swims in the river.'),
      StorySceneTheme.river,
    );
    expect(
      storySceneThemeFor(null, 'Kibo walks in the grass.'),
      StorySceneTheme.savanna,
    );
  });

  testWidgets('PhonicsSpellingTab solves missing-vowel word on tap', (tester) async {
    // In-memory: real disk I/O never completes inside testWidgets' fake clock,
    // which made this test hang until the 10-minute timeout.
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: Scaffold(body: PhonicsSpellingTab())),
      ),
    );
    await tester.pump();
    expect(find.text('Hear Word'), findsOneWidget);
    expect(find.text('Next Word'), findsNothing);
    await tester.tap(find.text('A'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Next Word'), findsOneWidget);
  });

  test('buildAchievementCertificatePdfBytes builds valid framed PDF 1.4', () {
    final bytes = buildAchievementCertificatePdfBytes(
      childName: 'Zuri',
      xp: 120,
      streakDays: 5,
      masteredLabels: ['Math', 'Reading'],
    );
    final raw = String.fromCharCodes(bytes);
    expect(raw.startsWith('%PDF-1.4'), isTrue);
    expect(raw.contains('WATOTO ACHIEVEMENT CERTIFICATE'), isTrue);
    expect(raw.contains('Zuri'), isTrue);
    expect(raw.trim().endsWith('%%EOF'), isTrue);
  });

  testWidgets('SingAlongSheet switches songs and languages cleanly', (tester) async {
    debugDisableMascotAnimation = true;
    addTearDown(() => debugDisableMascotAnimation = false);
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: Scaffold(body: SingAlongSheet())),
      ),
    );
    await tester.pump();
    expect(find.text('Jambo, jambo, hello my friend!'), findsOneWidget);

    await tester.tap(find.text('SW'));
    await tester.pump();
    expect(find.text('Jambo, jambo, habari rafiki!'), findsOneWidget);

    await tester.tap(find.text('FR'));
    await tester.pump();
    expect(find.text('Jambo, jambo, bonjour mon ami !'), findsOneWidget);
  });

  testWidgets('ParentAnalyticsCard shows pre/post learning gain', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ParentAnalyticsCard(
            childName: 'Amani',
            attempts: [
              (scorePct: 90, retries: 0, at: DateTime(2026, 7, 2)),
              (scorePct: 60, retries: 1, at: DateTime(2026, 7, 1)),
            ],
            records: const [],
          ),
        ),
      ),
    );
    expect(find.textContaining('Gain: +30%'), findsOneWidget);
  });
}
