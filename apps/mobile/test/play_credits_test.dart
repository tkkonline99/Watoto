import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:watoto_mobile/core/offline/offline_providers.dart';
import 'package:watoto_mobile/features/auth/credits_screen.dart';
import 'package:watoto_mobile/features/auth/entitlements.dart';
import 'package:watoto_mobile/features/auth/play_credits.dart';
import 'package:watoto_mobile/features/library/library_models.dart';
import 'package:watoto_mobile/features/library/library_play_screen.dart';
import 'package:watoto_mobile/features/library/library_repository.dart';
import 'package:watoto_mobile/l10n/gen/app_localizations.dart';

class _FakePurchaseBridge implements PurchaseBridge {
  @override
  Future<({String platform, String receipt})> buy(
    String productId,
    String accountToken,
  ) async => (platform: 'ios', receipt: 'fake-receipt-$productId');

  @override
  Future<({String platform, String receipt})?> restore(
    String accountToken,
  ) async => null;
}

void main() {
  setUpAll(() {
    Hive.init(Directory.systemTemp.path);
  });

  group('Daily Play Limit & Play Credits', () {
    test('enforces daily free limit, resets next day, and consumes credits after limit', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      final day1 = DateTime(2026, 11, 12, 10, 0);
      expect(store.dailyPlayLimit(), 5);
      expect(store.dailyPlaysUsed(now: day1), 0);
      expect(store.canPlayActivity(now: day1), isTrue);

      for (var i = 0; i < 5; i++) {
        expect(await store.consumePlayAllowance(now: day1), 'free');
      }
      expect(store.dailyPlaysUsed(now: day1), 5);
      expect(store.canPlayActivity(now: day1), isFalse);
      expect(await store.consumePlayAllowance(now: day1), isNull);

      // Buying credits lets the child continue playing the same day.
      await store.addPlayCredits(2);
      expect(store.canPlayActivity(now: day1), isTrue);
      expect(await store.consumePlayAllowance(now: day1), 'credit');
      expect(store.playCredits, 1);

      // Next day resets free plays while keeping remaining credits.
      final day2 = DateTime(2026, 11, 13, 9, 0);
      expect(store.dailyPlaysUsed(now: day2), 0);
      expect(await store.consumePlayAllowance(now: day2), 'free');
      expect(store.playCredits, 1);
    });

    test('PlayCreditsNotifier.buyPack adds credits via PurchaseBridge', () async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      final container = ProviderContainer(
        overrides: [
          offlineStoreProvider.overrideWithValue(store),
          creditPurchaseBridgeProvider.overrideWithValue(_FakePurchaseBridge()),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(playCreditsProvider).credits, 0);
      final ok = await container
          .read(playCreditsProvider.notifier)
          .buyPack(creditCatalog.first);
      expect(ok, isTrue);
      expect(container.read(playCreditsProvider).credits, 10);
    });

    testWidgets('LibraryPlayScreen shows Daily Play Limit Reached when exhausted', (
      tester,
    ) async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await store.setDailyPlayLimit(1);
      expect(await store.consumePlayAllowance(), 'free');
      expect(store.canPlayActivity(), isFalse);

      final item = LibraryItem.fromJson({
        'id': 's01.num.lesson.01',
        'stage': 1,
        'subject': 'Numeracy',
        'type': 'lesson',
        'title': 'Counting 1 to 3',
        'steps': [
          {'narration': 'Tap one zebra', 'action': 'tap', 'feedback': 'Great!'},
        ],
      });
      final repo = LibraryRepository([item]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineStoreProvider.overrideWithValue(store),
            libraryProvider.overrideWith((_) async => repo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LibraryPlayScreen(id: item.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily Play Limit Reached'), findsOneWidget);
      expect(find.text('Get Play Credits (Ask a Grown-Up)'), findsOneWidget);
      expect(
        find.text('Unlimited Monthly Plan (Ask a Grown-Up)'),
        findsOneWidget,
      );
    });

    testWidgets('Monthly subscription bypasses daily play limit', (
      tester,
    ) async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await store.setDailyPlayLimit(1);
      expect(await store.consumePlayAllowance(), 'free');
      expect(store.canPlayActivity(), isFalse);

      await store.setLocalPremium(true);

      final item = LibraryItem.fromJson({
        'id': 's01.num.lesson.01',
        'stage': 1,
        'subject': 'Numeracy',
        'type': 'lesson',
        'title': 'Counting 1 to 3',
        'steps': [
          {'narration': 'Tap one zebra', 'action': 'tap', 'feedback': 'Great!'},
        ],
      });
      final repo = LibraryRepository([item]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineStoreProvider.overrideWithValue(store),
            libraryProvider.overrideWith((_) async => repo),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: LibraryPlayScreen(id: item.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Daily Play Limit Reached'), findsNothing);
    });

    testWidgets('CreditsScreen renders balance, limit chips, and credit packs', (
      tester,
    ) async {
      final store = await OfflineStore.open(inMemory: true);
      addTearDown(store.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineStoreProvider.overrideWithValue(store),
            creditPurchaseBridgeProvider.overrideWithValue(_FakePurchaseBridge()),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CreditsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Play Credits Balance: 0'), findsOneWidget);
      expect(find.text('10 Play Credits'), findsOneWidget);
      expect(find.text('30 Play Credits'), findsOneWidget);
      expect(find.text('100 Play Credits'), findsOneWidget);

      await tester.tap(find.text('Buy').first);
      await tester.pumpAndSettle();

      expect(find.text('Play Credits Balance: 10'), findsOneWidget);
    });
  });
}
