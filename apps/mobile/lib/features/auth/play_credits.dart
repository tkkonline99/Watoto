/// Daily play allowance & consumable Play Credits system.
///
/// Children get a configurable number of free games/activities per day
/// ([OfflineStoreSettings.dailyPlayLimit], default 5). Once the daily free
/// allowance is used, they can keep playing by using Play Credits purchased
/// by a grown-up behind the FTC Parent Gate.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/offline/offline_providers.dart';
import '../../firebase/firebase_bootstrap.dart';
import 'auth_service.dart';
import 'entitlements.dart';
import 'iap_bridge.dart';

final creditPurchaseBridgeProvider = Provider<PurchaseBridge>(
  (ref) => productionAwarePurchaseBridge(),
);

const credits10Id = 'watoto.credits.10';
const credits30Id = 'watoto.credits.30';
const credits100Id = 'watoto.credits.100';

class CreditPack {
  const CreditPack({
    required this.id,
    required this.credits,
    required this.title,
    required this.priceLabel,
    this.badge,
  });

  final String id;
  final int credits;
  final String title;
  final String priceLabel;
  final String? badge;
}

const creditCatalog = <CreditPack>[
  CreditPack(
    id: credits10Id,
    credits: 10,
    title: '10 Play Credits',
    priceLabel: '\$1.99',
  ),
  CreditPack(
    id: credits30Id,
    credits: 30,
    title: '30 Play Credits',
    priceLabel: '\$4.99',
    badge: 'Popular',
  ),
  CreditPack(
    id: credits100Id,
    credits: 100,
    title: '100 Play Credits',
    priceLabel: '\$12.99',
    badge: 'Best Value',
  ),
];

class PlayCreditsState {
  const PlayCreditsState({
    required this.dailyLimit,
    required this.playsUsedToday,
    required this.credits,
  });

  final int dailyLimit;
  final int playsUsedToday;
  final int credits;

  int get freeRemaining =>
      dailyLimit == 0 ? 0 : (dailyLimit - playsUsedToday).clamp(0, dailyLimit);

  bool get isUnlimited => dailyLimit == 0;

  bool get canPlay => isUnlimited || playsUsedToday < dailyLimit || credits > 0;
}

class PlayCreditsNotifier extends Notifier<PlayCreditsState> {
  @override
  PlayCreditsState build() {
    final store = ref.watch(offlineStoreProvider);
    return _snapshot(store);
  }

  PlayCreditsState _snapshot(OfflineStore store) => PlayCreditsState(
        dailyLimit: store.dailyPlayLimit(),
        playsUsedToday: store.dailyPlaysUsed(),
        credits: store.playCredits,
      );

  void refresh() {
    state = _snapshot(ref.read(offlineStoreProvider));
  }

  Future<void> setDailyLimit(int limit) async {
    final store = ref.read(offlineStoreProvider);
    await store.setDailyPlayLimit(limit);
    state = _snapshot(store);
  }

  /// Consumes 1 free daily play or 1 Play Credit. Returns `'free'`, `'credit'`,
  /// or `null` if the daily limit is reached and no credits remain.
  Future<String?> consumeForActivity() async {
    final store = ref.read(offlineStoreProvider);
    final result = await store.consumePlayAllowance();
    state = _snapshot(store);
    return result;
  }

  /// Purchases a consumable Play Credit pack via [PurchaseBridge] (StoreKit 2,
  /// Google Play Billing, or [SandboxPurchaseBridge] in debug/sandbox builds).
  Future<bool> buyPack(CreditPack pack) async {
    final store = ref.read(offlineStoreProvider);
    final analytics = ref.read(analyticsProvider);
    final auth = ref.read(authServiceProvider);
    final accountToken = auth.current?.uid ?? store.deviceId;
    final bridge = ref.read(creditPurchaseBridgeProvider);

    analytics.log(AnalyticsEvents.purchaseAttempt, {'product': pack.id});

    try {
      final purchase = await bridge.buy(pack.id, accountToken);
      var creditsToGrant = pack.credits;
      if (purchase.platform == 'sandbox') {
        if (!sandboxIapEnabled) return false;
      } else if (isFirebaseInitialized) {
        final callable = FirebaseFunctions.instance.httpsCallable('verifyPurchase');
        final res = await callable.call<dynamic>({
          'platform': normalizeStorePlatform(purchase.platform),
          'productId': pack.id,
          'receipt': purchase.receipt,
          'accountToken': accountToken,
        });
        final data = res.data is Map
            ? Map<String, dynamic>.from(res.data as Map)
            : const <String, dynamic>{};
        if (data['ok'] != true) return false;
        creditsToGrant =
            (data['creditsGranted'] as num?)?.toInt() ?? pack.credits;
        if (creditsToGrant <= 0) return false;
      } else if (!sandboxIapEnabled) {
        // Release builds must never grant store credits without server verification.
        return false;
      }
      await store.addPlayCredits(creditsToGrant);
      state = _snapshot(store);
      analytics.log(AnalyticsEvents.purchaseSuccess, {
        'product': pack.id,
        'credits': creditsToGrant,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}

final playCreditsProvider =
    NotifierProvider<PlayCreditsNotifier, PlayCreditsState>(
  PlayCreditsNotifier.new,
);
