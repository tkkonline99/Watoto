import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/domain/models/consent.dart';
import 'package:watoto_mobile/features/curriculum/curriculum_data.dart';
import 'package:watoto_mobile/features/curriculum/curriculum_screen.dart';
import 'package:watoto_mobile/features/curriculum/subject_catalog.dart';
import 'package:watoto_mobile/features/curriculum/subject_detail_screen.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

void main() {
  setUpAll(() {
    Hive.init(Directory.systemTemp.path);
  });

  group('Age-scoped subjects & stages', () {
    test('subjectsForStage excludes subjects absent from that stage', () {
      final stage1Subjects =
          subjectsForStage(curriculumStages.first).map((s) => s.key).toSet();
      expect(stage1Subjects, equals({'literacy', 'science', 'social'}));
      expect(stage1Subjects, isNot(contains('math')));
      expect(stage1Subjects, isNot(contains('tech')));
    });

    testWidgets('CurriculumScreen hides other age chips when child is active', (
      tester,
    ) async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await store.completeOnboarding(
        consent: const ConsentRecord(
          coreData: true,
          aiFeatures: false,
          voiceRecording: false,
          recordedAt: null,
        ),
        pin: '1234',
        nickname: 'Amani',
        avatarKey: 'lion',
        birthYear: DateTime.now().year - 5,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [offlineStoreProvider.overrideWithValue(store)],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CurriculumScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Should show only the child's own stage (Stage 6 for age 5), not Stage 1/10 chips.
      expect(find.textContaining('Stage 6'), findsOneWidget);
      expect(find.textContaining('Stage 1 ·'), findsNothing);
      expect(find.textContaining('Stage 10 ·'), findsNothing);
    });

    testWidgets('SubjectDetailScreen blocks access to a different age stage', (
      tester,
    ) async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await store.completeOnboarding(
        consent: const ConsentRecord(
          coreData: true,
          aiFeatures: false,
          voiceRecording: false,
          recordedAt: null,
        ),
        pin: '1234',
        nickname: 'Amani',
        avatarKey: 'lion',
        birthYear: DateTime.now().year - 5,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [offlineStoreProvider.overrideWithValue(store)],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: SubjectDetailScreen(stage: 10, subject: 'Math'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('For a Different Age Group'), findsOneWidget);
      expect(find.text('Back to My Subjects'), findsOneWidget);
    });
  });
}
