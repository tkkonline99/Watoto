import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/sound_effects.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/confetti_burst.dart';
import '../../core/widgets/illustrated_art.dart';

/// Same-device 2-player cooperative puzzle game:
/// Siblings or parent + child take turns answering quick math/animal
/// challenges to fill a shared 6-star Savanna Star Jar together.
class CoPlayDuelScreen extends ConsumerStatefulWidget {
  const CoPlayDuelScreen({super.key});

  @override
  ConsumerState<CoPlayDuelScreen> createState() => _CoPlayDuelScreenState();
}

class _CoPlayDuelScreenState extends ConsumerState<CoPlayDuelScreen> {
  final _rng = math.Random();
  int _stars = 0;
  int _player = 1; // 1 = Kibo, 2 = Tembo
  late String _prompt;
  late List<String> _options;
  late int _answerIndex;

  static const _goal = 6;

  @override
  void initState() {
    super.initState();
    _nextRound();
  }

  void _nextRound() {
    final a = 1 + _rng.nextInt(8);
    final b = 1 + _rng.nextInt(8);
    final sum = a + b;
    final set = <int>{sum};
    while (set.length < 3) {
      final delta = _rng.nextInt(5) - 2;
      final c = (sum + delta).clamp(2, 18);
      set.add(c);
    }
    final list = set.toList()..shuffle(_rng);
    _prompt = '$a + $b = ?';
    _options = [for (final v in list) '$v'];
    _answerIndex = list.indexOf(sum);
  }

  void _pick(int i) {
    if (i == _answerIndex) {
      ref.read(soundEffectsProvider).correct();
      setState(() {
        _stars++;
        if (_stars < _goal) {
          _player = _player == 1 ? 2 : 1;
          _nextRound();
        } else {
          ref.read(soundEffectsProvider).celebrate();
        }
      });
    } else {
      ref.read(soundEffectsProvider).retry();
    }
  }

  @override
  Widget build(BuildContext context) {
    final won = _stars >= _goal;
    final lang = ref.watch(localeProvider).languageCode;
    String tr(String en, String sw, String fr) => switch (lang) {
      'sw' => sw,
      'fr' => fr,
      _ => en,
    };
    return Scaffold(
      backgroundColor: WatotoColors.cloud,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(
          tr('Play Together', 'Cheza Pamoja', 'Jouer Ensemble'),
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
      ),
      body: Stack(
        children: [
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _goal; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Opacity(
                            opacity: i < _stars ? 1 : 0.22,
                            child: const IllustratedGlyph(glyph: '⭐', size: 32),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (won) ...[
                    const Spacer(),
                    const IllustratedGlyph(glyph: '🦁', size: 72),
                    const SizedBox(height: 12),
                    Text(
                      tr(
                        'Teamwork! You filled the Star Jar!',
                        'Ushirikiano! Mmejaza Chupa ya Nyota!',
                        'Travail d’équipe ! Le pot d’étoiles est plein !',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => setState(() {
                        _stars = 0;
                        _player = 1;
                        _nextRound();
                      }),
                      child: Text(
                        tr('Play Again', 'Cheza Tena', 'Rejouer'),
                      ),
                    ),
                    const Spacer(),
                  ] else ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: _player == 1
                              ? WatotoColors.mango
                              : WatotoColors.sky,
                          width: 3,
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IllustratedGlyph(
                                glyph: _player == 1 ? '🦁' : '🐘',
                                size: 42,
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  _player == 1
                                      ? tr(
                                          "Player 1 (Kibo)'s Turn",
                                          'Zamu ya Mchezaji 1 (Kibo)',
                                          'Au tour du Joueur 1 (Kibo)',
                                        )
                                      : tr(
                                          "Player 2 (Tembo)'s Turn",
                                          'Zamu ya Mchezaji 2 (Tembo)',
                                          'Au tour du Joueur 2 (Tembo)',
                                        ),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontFamily: 'Baloo2',
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: WatotoColors.deep,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _prompt,
                            style: const TextStyle(
                              fontFamily: 'Baloo2',
                              fontSize: 38,
                              fontWeight: FontWeight.w800,
                              color: WatotoColors.deep,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (var i = 0; i < _options.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                            ),
                            onPressed: () => _pick(i),
                            child: Text(
                              _options[i],
                              style: const TextStyle(
                                fontFamily: 'Baloo2',
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          if (won) const Positioned.fill(child: ConfettiBurst()),
        ],
      ),
    );
  }
}
