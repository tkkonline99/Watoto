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
import '../../firebase_options.dart';
import 'entitlements.dart';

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
    final accountToken = store.deviceId;
    final bridge = ref.read(creditPurchaseBridgeProvider);

    analytics.log(AnalyticsEvents.purchaseAttempt, {'product': pack.id});

    try {
      await bridge.buy(pack.id, accountToken);
      await store.addPlayCredits(pack.credits);
      state = _snapshot(store);
      analytics.log(AnalyticsEvents.purchaseSuccess, {
        'product': pack.id,
        'credits': pack.credits,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Creates a Stripe Checkout Session for credit/debit card payment via
  /// Cloud Functions (`createCreditCheckoutSession`) when Firebase is live,
  /// or uses sandbox mode in debug builds.
  Future<({bool ok, String? checkoutUrl})> startCardCheckout(CreditPack pack) async {
    final store = ref.read(offlineStoreProvider);
    final analytics = ref.read(analyticsProvider);
    analytics.log(AnalyticsEvents.purchaseAttempt, {
      'product': pack.id,
      'method': 'card',
    });

    if (DefaultFirebaseOptions.isConfigured) {
      try {
        final callable = FirebaseFunctions.instance.httpsCallable(
          'createCreditCheckoutSession',
        );
        final res = await callable.call<Map<String, dynamic>>({
          'productId': pack.id,
        });
        final url = res.data['checkoutUrl'] as String?;
        return (ok: url != null && url.isNotEmpty, checkoutUrl: url);
      } catch (_) {
        return (ok: false, checkoutUrl: null);
      }
    }

    if (sandboxIapEnabled) {
      await store.addPlayCredits(pack.credits);
      state = _snapshot(store);
      analytics.log(AnalyticsEvents.purchaseSuccess, {
        'product': pack.id,
        'credits': pack.credits,
        'method': 'card_sandbox',
      });
      return (ok: true, checkoutUrl: null);
    }

    return (ok: false, checkoutUrl: null);
  }
}

final playCreditsProvider =
    NotifierProvider<PlayCreditsNotifier, PlayCreditsState>(
  PlayCreditsNotifier.new,
);
