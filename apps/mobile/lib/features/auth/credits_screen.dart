import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/publish_config.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../router/return_to.dart';
import 'entitlements.dart';
import 'play_credits.dart';

/// Parent-gated screen for managing the daily play limit and buying Play Credits
/// via native App Store / Google Play in-app purchases.
class CreditsScreen extends ConsumerStatefulWidget {
  const CreditsScreen({super.key});

  @override
  ConsumerState<CreditsScreen> createState() => _CreditsScreenState();
}

class _CreditsScreenState extends ConsumerState<CreditsScreen> {
  String? _busyPackId;

  String _packTitle(CreditPack pack, String lang) {
    return switch (lang) {
      'sw' => 'Salio la Michezo ${pack.credits}',
      'fr' => '${pack.credits} crédits de jeu',
      _ => pack.title,
    };
  }

  String? _packBadge(CreditPack pack, String lang) {
    final b = pack.badge;
    if (b == null) return null;
    return switch ((b, lang)) {
      ('Popular', 'sw') => 'Maarufu',
      ('Popular', 'fr') => 'Populaire',
      ('Best Value', 'sw') => 'Thamani Bora',
      ('Best Value', 'fr') => 'Meilleure offre',
      _ => b,
    };
  }

  Future<void> _buy(CreditPack pack) async {
    final lang = ref.read(localeProvider).languageCode;
    setState(() => _busyPackId = pack.id);
    final ok = await ref.read(playCreditsProvider.notifier).buyPack(pack);
    if (!mounted) return;
    setState(() => _busyPackId = null);

    final msg = switch ((ok, lang)) {
      (true, 'sw') => 'Umeongeza Salio la Michezo ${pack.credits}!',
      (true, 'fr') => '${pack.credits} crédits de jeu ajoutés !',
      (true, _) => 'Added ${pack.credits} Play Credits!',
      (false, 'sw') => 'Ununuzi haukuweza kukamilika.',
      (false, 'fr') => 'L’achat n’a pas pu être finalisé.',
      (false, _) => 'Purchase could not be completed.',
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

    if (ok) {
      final router = GoRouter.maybeOf(context);
      final ret = router != null ? returnTo(context) : null;
      if (ret != null && ret.isNotEmpty) {
        if (!isAdultGuardedLocation(ret)) {
          ref.read(sessionProvider.notifier).lockParent();
        }
        router!.go(ret);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final creditsState = ref.watch(playCreditsProvider);
    final showStorePacks = !publishFreeOnly || sandboxIapEnabled;

    final appBarTitle = switch (lang) {
      'sw' => 'Salio la Michezo na Kikomo cha Siku',
      'fr' => 'Crédits de jeu et limite quotidienne',
      _ => 'Play Credits & Daily Limit',
    };
    final balanceTitle = switch (lang) {
      'sw' => 'Salio la Michezo: ${creditsState.credits}',
      'fr' => 'Solde de crédits : ${creditsState.credits}',
      _ => 'Play Credits Balance: ${creditsState.credits}',
    };
    final usageSubtitle = creditsState.isUnlimited
        ? switch (lang) {
            'sw' => 'Kikomo cha siku: Michezo isiyo na kikomo kila siku',
            'fr' => 'Limite quotidienne : Jeux gratuits illimités par jour',
            _ => 'Daily limit: Unlimited free games per day',
          }
        : switch (lang) {
            'sw' =>
              'Leo: Michezo ${creditsState.playsUsedToday} / ${creditsState.dailyLimit} ya bure imetumika',
            'fr' =>
              'Aujourd’hui : ${creditsState.playsUsedToday} / ${creditsState.dailyLimit} jeux gratuits utilisés',
            _ =>
              'Today: ${creditsState.playsUsedToday} / ${creditsState.dailyLimit} free games used',
          };
    final limitHeading = switch (lang) {
      'sw' => 'Kikomo cha Michezo ya Bure kwa Siku',
      'fr' => 'Limite quotidienne de jeux gratuits',
      _ => 'Daily Free Games Limit',
    };
    final buyHeading = switch (lang) {
      'sw' => 'Nunua Salio la Ziada la Michezo',
      'fr' => 'Acheter des crédits supplémentaires',
      _ => 'Buy Extra Play Credits',
    };
    final buyLabel = switch (lang) {
      'sw' => 'Nunua',
      'fr' => 'Acheter',
      _ => 'Buy',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(appBarTitle),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            final ret = router != null ? returnTo(context) : null;
            if (ret != null && ret.isNotEmpty) {
              if (!isAdultGuardedLocation(ret)) {
                ref.read(sessionProvider.notifier).lockParent();
              }
              router!.go(ret);
            } else {
              router?.go('/parent');
            }
          },
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: WatotoColors.sky.withValues(alpha: 0.25),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  balanceTitle,
                  style: const TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: WatotoColors.deep,
                  ),
                ),
                const SizedBox(height: 6),
                Text(usageSubtitle, style: const TextStyle(fontSize: 15)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            limitHeading,
            style: const TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final limit in const [3, 5, 10, 0])
                ChoiceChip(
                  label: Text(
                    limit == 0
                        ? switch (lang) {
                            'sw' => 'Bila kikomo',
                            'fr' => 'Illimité',
                            _ => 'Unlimited',
                          }
                        : switch (lang) {
                            'sw' => '$limit / siku',
                            'fr' => '$limit / jour',
                            _ => '$limit / day',
                          },
                  ),
                  selected: creditsState.dailyLimit == limit,
                  onSelected: (_) => ref
                      .read(playCreditsProvider.notifier)
                      .setDailyLimit(limit),
                ),
            ],
          ),
          if (showStorePacks) ...[
            const SizedBox(height: 24),
            Text(
              buyHeading,
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 8),
            for (final pack in creditCatalog) ...[
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: const Text('🎟️', style: TextStyle(fontSize: 28)),
                  title: Builder(
                    builder: (_) {
                      final badge = _packBadge(pack, lang);
                      return Row(
                        children: [
                          Flexible(
                            child: Text(
                              _packTitle(pack, lang),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: WatotoColors.mango.withValues(
                                  alpha: 0.2,
                                ),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                badge,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: WatotoColors.deep,
                                ),
                              ),
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                  subtitle: Text(switch (lang) {
                    'sw' => '${pack.priceLabel} • Ununuzi wa Duka la Programu',
                    'fr' => '${pack.priceLabel} • Achat intégré à la boutique',
                    _ => '${pack.priceLabel} • In-App Store Purchase',
                  }),
                  trailing: FilledButton(
                    onPressed: _busyPackId != null ? null : () => _buy(pack),
                    child: _busyPackId == pack.id
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(buyLabel),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                leading: const Text('🌟', style: TextStyle(fontSize: 28)),
                title: Text(
                  switch (lang) {
                    'sw' => 'Usajili wa Kila Mwezi Usio na Kikomo',
                    'fr' => 'Abonnement mensuel illimité',
                    _ => 'Unlimited Monthly Subscription',
                  },
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                subtitle: Text(switch (lang) {
                  'sw' => 'Fungua michezo isiyo na kikomo kwa hatua zote.',
                  'fr' =>
                    'Débloquez des jeux quotidiens illimités à tous les niveaux.',
                  _ => 'Unlock unlimited daily games across all stages.',
                }),
                trailing: FilledButton.tonal(
                  onPressed: () {
                    final router = GoRouter.maybeOf(context);
                    final ret = router != null ? returnTo(context) : null;
                    final target = (ret != null && ret.isNotEmpty)
                        ? gateWithReturn('/paywall', ret)
                        : '/paywall';
                    router?.go(target);
                  },
                  child: Text(switch (lang) {
                    'sw' => 'Jiunge',
                    'fr' => 'S’abonner',
                    _ => 'Subscribe',
                  }),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
