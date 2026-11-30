import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/audio/sound_effects.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/core/offline/store_error.dart';
import 'package:watoto_mobile/core/offline/sync_op.dart';
import 'package:watoto_mobile/core/widgets/mascot_widget.dart';
import 'package:watoto_mobile/data/cloud/cloud_sync.dart';
import 'package:watoto_mobile/domain/models/consent.dart';
import 'package:watoto_mobile/domain/rules/review.dart';
import 'package:watoto_mobile/features/ai/ask_kibo_sheet.dart';
import 'package:watoto_mobile/features/auth/iap_bridge.dart';
import 'package:watoto_mobile/features/gamification/word_of_the_day.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/library_repository.dart';
import 'package:watoto_mobile/features/onboarding/placement_warmup_screen.dart';
import 'package:watoto_mobile/features/onboarding/savanna_background.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

class _RecordingExtendedWriter implements FirestoreExtendedSyncWriter {
  final List<String> ops = [];

  @override
  Future<void> setProfile({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  }) async {
    ops.add('profile:$uid/$profileId');
  }

  @override
  Future<void> setProgress({
    required String uid,
    required String profileId,
    required String itemId,
    required Map<String, Object?> data,
  }) async {
    ops.add('progress:$uid/$profileId/$itemId');
  }

  @override
  Future<void> setClassroomFocus({
    required String uid,
    required String classCode,
    required String focusSubject,
  }) async {
    ops.add('classroom:$classCode:$focusSubject');
  }

  @override
  Future<void> setCreativeState({
    required String uid,
    required String profileId,
    required Map<String, Object?> data,
  }) async {
    ops.add('creative:$uid/$profileId');
  }

  @override
  Future<void> setRosterCheckIn({
    required String uid,
    required String classCode,
    required String studentId,
    required Map<String, Object?> data,
  }) async {
    ops.add('roster:$classCode/$studentId');
  }

  @override
  Future<void> deleteProfile({
    required String uid,
    required String profileId,
  }) async {
    ops.add('deleteProfile:$uid/$profileId');
  }
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('watoto_audit_hardening_');
    Hive.init(tempDir.path);
    debugDisableMascotAnimation = true;
    debugDisableSavannaAmbient = true;
  });

  tearDownAll(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('replaying a passed quiz with a lower score preserves best scorePct and passed', () async {
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);

    await store.recordQuizAttempt(
      childId: 'c1',
      quizId: 's04.math.quiz.01',
      scorePct: 100,
      passed: true,
      answers: const [],
      durationS: 30,
      xpEarned: 20,
      stars: 3,
    );
    expect(store.lastQuizAttempt('c1', 's04.math.quiz.01')?['scorePct'], 100);
    expect(store.lastQuizAttempt('c1', 's04.math.quiz.01')?['passed'], isTrue);

    await store.recordQuizAttempt(
      childId: 'c1',
      quizId: 's04.math.quiz.01',
      scorePct: 50,
      passed: false,
      answers: const [],
      durationS: 15,
      xpEarned: 5,
      stars: 1,
    );
    final after = store.lastQuizAttempt('c1', 's04.math.quiz.01')!;
    expect(after['scorePct'], 100);
    expect(after['passed'], isTrue);
    expect(after['stars'], 3);
  });

  test('isCueCompatibleWithLocale gates English-spoken cues out of SW and FR', () {
    expect(isCueCompatibleWithLocale('audio/s01/twinkle.mp3', 'sw'), isTrue);
    expect(isCueCompatibleWithLocale('audio/s01/lullaby_bed.mp3', 'fr'), isTrue);
    expect(isCueCompatibleWithLocale('audio/s01/mama.mp3', 'en'), isTrue);
    expect(isCueCompatibleWithLocale('audio/s01/mama.mp3', 'sw'), isFalse);
    expect(isCueCompatibleWithLocale('audio/s03/rhyme_cat.mp3', 'fr'), isFalse);
  });

  test('uidToStoreAccountToken produces deterministic RFC 4122 UUIDv5', () {
    final u1 = uidToStoreAccountToken('firebase-uid-abc123');
    final u2 = uidToStoreAccountToken('firebase-uid-abc123');
    expect(u1, u2);
    expect(
      RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')
          .hasMatch(u1),
      isTrue,
    );
  });

  test('local password reset locks out after 5 wrong code guesses', () async {
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);

    await store.createAccount('parent@watoto.app', 'secret123');
    final realCode = await store.beginPasswordReset('parent@watoto.app');
    expect(realCode, isNotEmpty);

    for (var i = 0; i < 5; i++) {
      await expectLater(
        store.completePasswordReset(
          email: 'parent@watoto.app',
          code: '999999',
          newPassword: 'newpassword123',
        ),
        throwsA(isA<StoreError>()),
      );
    }

    // Even the real code is invalidated once 5 wrong attempts have occurred.
    await expectLater(
      store.completePasswordReset(
        email: 'parent@watoto.app',
        code: realCode,
        newPassword: 'newpassword123',
      ),
      throwsA(isA<StoreError>()),
    );
  });

  test('FirestoreSyncApi applies classroom, creative, roster, and profile_delete ops', () async {
    final writer = _RecordingExtendedWriter();
    final api = FirestoreSyncApi(
      uidProvider: () => 'uid-teacher-1',
      writer: writer,
    );
    final now = DateTime.utc(2026, 11, 30);
    final results = await api.syncBatch([
      SyncOp(
        clientOpId: 'op-1',
        opType: 'classroom_focus',
        payload: const {'classCode': 'kibo01', 'focusSubject': 'Math'},
        clientUpdatedAt: now,
      ),
      SyncOp(
        clientOpId: 'op-2',
        opType: 'creative_state',
        payload: const {'profileId': 'child-1', 'habitatItems': ['tree']},
        clientUpdatedAt: now,
      ),
      SyncOp(
        clientOpId: 'op-3',
        opType: 'classroom_roster_checkin',
        payload: const {
          'classCode': 'kibo01',
          'studentId': 's1',
          'nickname': 'Zuri',
          'completedCount': 7,
        },
        clientUpdatedAt: now,
      ),
      SyncOp(
        clientOpId: 'op-4',
        opType: 'profile_delete',
        payload: const {'profileId': 'child-removed'},
        clientUpdatedAt: now,
      ),
    ]);

    expect(results, {
      'op-1': 'applied',
      'op-2': 'applied',
      'op-3': 'applied',
      'op-4': 'applied',
    });
    expect(writer.ops, [
      'classroom:KIBO01:Math',
      'creative:uid-teacher-1/child-1',
      'roster:KIBO01/s1',
      'deleteProfile:uid-teacher-1/child-removed',
    ]);
  });

  test('completeLibraryStory records screen time and prevents coin/XP farming on re-reads', () async {
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);
    final child = await store.completeOnboarding(
      consent: const ConsentRecord(
        coreData: true,
        aiFeatures: false,
        voiceRecording: false,
        recordedAt: null,
      ),
      pin: '1234',
      nickname: 'Amani',
      avatarKey: 'lion',
      birthYear: 2020,
    );

    const story = LibraryItem(
      id: 's02.animals.story.01',
      stage: 2,
      ages: '1-2',
      subject: 'Animals',
      type: LibraryType.story,
      title: 'Little Giraffe',
      objective: '',
      designTier: 'parent-led',
      reading: false,
      interaction: 'tap',
      pages: [LibPage(narration: 'Hello giraffe!')],
    );

    final container = ProviderContainer(
      overrides: [
        offlineStoreProvider.overrideWithValue(store),
        libraryProvider.overrideWith((_) async => LibraryRepository(const [story])),
      ],
    );
    addTearDown(container.dispose);

    final svc = container.read(learningServiceProvider);
    await svc.completeLibraryStory(story, durationS: 45);
    final coinsAfterFirst = store.coinsFor(child.id);
    expect(store.xpFor(child.id), story.xp);
    expect(coinsAfterFirst, greaterThan(0));
    expect(store.screenTimeUsedSeconds(), 45);

    // Re-reading grants 0 extra XP and 0 extra story coins while still logging screen time.
    await svc.completeLibraryStory(story, durationS: 30);
    expect(store.xpFor(child.id), story.xp);
    expect(store.coinsFor(child.id), coinsAfterFirst);
    expect(store.screenTimeUsedSeconds(), 75);
  });

  testWidgets('PlacementWarmupScreen localizes questions in Swahili and French', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);
    await store.setLocaleCode('sw');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(
          locale: Locale('sw'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: PlacementWarmupScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Unaona nyota ngapi?'), findsOneWidget);
    expect(find.textContaining('Majaribio ya Haraka'), findsOneWidget);
  });

  testWidgets('interactive child controls meet Flutter labeled & 48dp tap target guidelines', (tester) async {
    final store = await OfflineStore.open(inMemory: true);
    addTearDown(store.close);

    const sampleItem = LibraryItem(
      id: 's02.math.quiz.01',
      stage: 2,
      ages: '2-3',
      subject: 'Numeracy',
      type: LibraryType.quiz,
      title: 'Count Lions',
      objective: '',
      designTier: 'parent-led',
      reading: false,
      interaction: 'tap',
    );
    final rec = MemoryBoostRecommendation(
      item: sampleItem,
      record: ReviewRecord(
        itemId: sampleItem.id,
        type: 'quiz',
        subject: 'Numeracy',
        stage: 2,
        lastScore: 60,
        retries: 2,
        reps: 1,
        lastAt: DateTime(2026, 11, 27),
      ),
      bonusCoins: 5,
    );

    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineStoreProvider.overrideWithValue(store),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SavannaLockButton(
                          tooltip: 'Parent Zone',
                          onTap: () {},
                        ),
                        const SizedBox(width: 16),
                        const AskKiboButton(
                          subject: 'Numeracy',
                          stage: 2,
                          promptContext: 'Count 3 lions',
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    KiboMemoryBoostCard(
                      recommendation: rec,
                      locale: 'sw',
                      localizedTitle: 'Hesabu Simba',
                      onLaunch: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      handle.dispose();
    }
  });
}
