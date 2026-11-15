import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/watoto_theme.dart';
import '../../router/return_to.dart';
import 'play_credits.dart';

/// Parent-gated screen for managing the daily play limit and buying Play Credits.
class CreditsScreen extends ConsumerStatefulWidget {
  const CreditsScreen({super.key});

  @override
  ConsumerState<CreditsScreen> createState() => _CreditsScreenState();
}

class _CreditsScreenState extends ConsumerState<CreditsScreen> {
  String? _busyPackId;

  Future<void> _buyWithCard(CreditPack pack) async {
    setState(() => _busyPackId = pack.id);
    final res =
        await ref.read(playCreditsProvider.notifier).startCardCheckout(pack);
    if (!mounted) return;
    setState(() => _busyPackId = null);

    if (!res.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Card checkout requires Firebase + Stripe configuration.',
          ),
        ),
      );
      return;
    }

    if (res.checkoutUrl != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Card checkout ready: ${res.checkoutUrl}'),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${pack.credits} Play Credits (Card Sandbox)!'),
      ),
    );
    final router = GoRouter.maybeOf(context);
    final ret = router != null ? returnTo(context) : null;
    if (ret != null && ret.isNotEmpty) {
      router!.go(ret);
    }
  }

  Future<void> _buy(CreditPack pack) async {
    setState(() => _busyPackId = pack.id);
    final ok = await ref.read(playCreditsProvider.notifier).buyPack(pack);
    if (!mounted) return;
    setState(() => _busyPackId = null);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Added ${pack.credits} Play Credits!'
              : 'Purchase could not be completed.',
        ),
      ),
    );

    if (ok) {
      final router = GoRouter.maybeOf(context);
      final ret = router != null ? returnTo(context) : null;
      if (ret != null && ret.isNotEmpty) {
        router!.go(ret);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final creditsState = ref.watch(playCreditsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Play Credits & Daily Limit'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            final router = GoRouter.maybeOf(context);
            final ret = router != null ? returnTo(context) : null;
            if (ret != null && ret.isNotEmpty) {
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
                  'Play Credits Balance: ${creditsState.credits}',
                  style: const TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: WatotoColors.deep,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  creditsState.isUnlimited
                      ? 'Daily limit: Unlimited free games per day'
                      : 'Today: ${creditsState.playsUsedToday} / ${creditsState.dailyLimit} free games used',
                  style: const TextStyle(fontSize: 15),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Daily Free Games Limit',
            style: TextStyle(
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
                  label: Text(limit == 0 ? 'Unlimited' : '$limit / day'),
                  selected: creditsState.dailyLimit == limit,
                  onSelected: (_) => ref
                      .read(playCreditsProvider.notifier)
                      .setDailyLimit(limit),
                ),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            'Buy Extra Play Credits',
            style: TextStyle(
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
                title: Row(
                  children: [
                    Text(
                      pack.title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    if (pack.badge != null) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: WatotoColors.mango.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          pack.badge!,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: WatotoColors.deep,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text('${pack.priceLabel} • Card or Store Pay'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton(
                      onPressed:
                          _busyPackId != null ? null : () => _buyWithCard(pack),
                      child: const Text('Card'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _busyPackId != null ? null : () => _buy(pack),
                      child: _busyPackId == pack.id
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Buy'),
                    ),
                  ],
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
              title: const Text(
                'Unlimited Monthly Subscription',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Unlock unlimited daily games across all stages.',
              ),
              trailing: FilledButton.tonal(
                onPressed: () {
                  final router = GoRouter.maybeOf(context);
                  final ret = router != null ? returnTo(context) : null;
                  final target = (ret != null && ret.isNotEmpty)
                      ? gateWithReturn('/paywall', ret)
                      : '/paywall';
                  router?.go(target);
                },
                child: const Text('Subscribe'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
