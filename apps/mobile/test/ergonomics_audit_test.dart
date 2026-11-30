import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/audio/speech_recognizer_stub.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/domain/rules/review.dart';
import 'package:watoto_mobile/features/gamification/coplay_duel_screen.dart';
import 'package:watoto_mobile/features/library/math_manipulatives.dart';
import 'package:watoto_mobile/features/library/phonics_blender.dart';
import 'package:watoto_mobile/features/onboarding/placement_warmup_screen.dart';
import 'package:watoto_mobile/features/parent/parent_analytics_card.dart';
import 'package:watoto_mobile/features/parent/pdf_download_io.dart';
import 'package:watoto_mobile/features/parent/printable_worksheet.dart';

import 'support/phone_viewport.dart';
import 'support/speech_engine.dart';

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

  test('SpeechRecognizerHandle degrades gracefully and saveOrDownloadPdf writes valid PDF', () async {
    final rec = SpeechRecognizerHandle();
    expect(await rec.listenOnce(langCode: 'en'), isNull);
    rec.stop();

    final bytes = buildPracticePdfBytes(
      title: 'Test Worksheet',
      lines: ['2 + 3 = ___'],
    );
    final path = await saveOrDownloadPdf(
      bytes: bytes,
      filename: 'watoto_ergonomics_test.pdf',
    );
    final f = File(path);
    expect(f.existsSync(), isTrue);
    expect(f.lengthSync(), bytes.length);
    f.deleteSync();
  });

  testWidgets('Primary interactive buttons meet >= 48dp touch-target ergonomics', (tester) async {
    final store = await OfflineStore.open(inMemory: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: PlacementWarmupScreen()),
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['2', '3', '4']) {
      final size = tester.getSize(find.widgetWithText(FilledButton, label));
      expect(size.height, greaterThanOrEqualTo(48));
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(home: CoPlayDuelScreen()),
      ),
    );
    await tester.pumpAndSettle();
    for (final el in find.byType(FilledButton).evaluate()) {
      expect(el.size!.height, greaterThanOrEqualTo(48));
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [offlineStoreProvider.overrideWithValue(store)],
        child: const MaterialApp(
          home: Scaffold(body: PhonicsBlender(word: 'cat')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tileSize = tester.getSize(find.text('c'));
    expect(tileSize.height, greaterThanOrEqualTo(20));

    await store.close();
  });

  testWidgets('Graded BaseTenBlocksManipulative and ParentAnalyticsCard work cleanly', (tester) async {
    var solved = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BaseTenBlocksManipulative(
                targetValue: 12,
                onSolved: () => solved = true,
              ),
              ParentAnalyticsCard(
                childName: 'Amina',
                attempts: [
                  (scorePct: 60, retries: 2, at: DateTime(2026, 11, 1)),
                  (scorePct: 90, retries: 0, at: DateTime(2026, 11, 2)),
                ],
                records: [
                  ReviewRecord(
                    itemId: 'math.1',
                    type: 'quiz',
                    subject: 'Math',
                    stage: 2,
                    lastScore: 60,
                    retries: 2,
                    reps: 0,
                    lastAt: DateTime(2026, 11, 1),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check Blocks'));
    await tester.pump();
    expect(solved, isTrue);
    expect(find.text('Accuracy & Practice Focus — Amina'), findsOneWidget);
    expect(find.text('Avg Accuracy: 75% • Retries: 2 • Gain: +30%'), findsOneWidget);
  });
}
