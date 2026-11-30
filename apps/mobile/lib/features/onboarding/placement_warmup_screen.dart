import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';
import '../../core/widgets/mascot_widget.dart';
import '../../domain/models/child_profile.dart';

class _WarmupQuestion {
  const _WarmupQuestion({
    required this.promptEn,
    required this.promptSw,
    required this.promptFr,
    required this.glyphs,
    required this.optionsEn,
    required this.optionsSw,
    required this.optionsFr,
    required this.answer,
  });

  final String promptEn;
  final String promptSw;
  final String promptFr;
  final List<String> glyphs;
  final List<String> optionsEn;
  final List<String> optionsSw;
  final List<String> optionsFr;
  final int answer;

  String promptFor(String lang) => switch (lang) {
        'sw' => promptSw,
        'fr' => promptFr,
        _ => promptEn,
      };

  List<String> optionsFor(String lang) => switch (lang) {
        'sw' => optionsSw,
        'fr' => optionsFr,
        _ => optionsEn,
      };
}

const _questions = <_WarmupQuestion>[
  _WarmupQuestion(
    promptEn: 'How many stars do you see?',
    promptSw: 'Unaona nyota ngapi?',
    promptFr: 'Combien d’étoiles vois-tu ?',
    glyphs: ['⭐', '⭐', '⭐'],
    optionsEn: ['2', '3', '4'],
    optionsSw: ['2', '3', '4'],
    optionsFr: ['2', '3', '4'],
    answer: 1,
  ),
  _WarmupQuestion(
    promptEn: 'Which animal starts with the letter D?',
    promptSw: 'Mnyama yupi anaanza na herufi M?',
    promptFr: 'Quel animal commence par la lettre C ?',
    glyphs: ['🐶'],
    optionsEn: ['Dog', 'Cat', 'Fish'],
    optionsSw: ['Mbwa', 'Paka', 'Samaki'],
    optionsFr: ['Chien', 'Oiseau', 'Poisson'],
    answer: 0,
  ),
  _WarmupQuestion(
    promptEn: 'What is 4 + 3?',
    promptSw: 'Hesabu 4 + 3 ni ngapi?',
    promptFr: 'Combien font 4 + 3 ?',
    glyphs: ['🍎', '🍎', '🍎', '🍎'],
    optionsEn: ['6', '7', '8'],
    optionsSw: ['6', '7', '8'],
    optionsFr: ['6', '7', '8'],
    answer: 1,
  ),
  _WarmupQuestion(
    promptEn: 'A lion has 8 berries and eats 3. How many are left?',
    promptSw: 'Simba ana matunda 8 na anakula 3. Yanabaki mangapi?',
    promptFr: 'Un lion a 8 baies et en mange 3. Combien en reste-t-il ?',
    glyphs: ['🦁'],
    optionsEn: ['4', '5', '6'],
    optionsSw: ['4', '5', '6'],
    optionsFr: ['4', '5', '6'],
    answer: 1,
  ),
];

/// Maps warm-up score (0..4) to the best starting [AgeBand].
AgeBand recommendedBandForScore(int correct) {
  if (correct <= 1) return AgeBand.b0_2;
  if (correct == 2) return AgeBand.b3_5;
  if (correct == 3) return AgeBand.b6_8;
  return AgeBand.b9_10;
}

/// Playful 4-question trilingual placement check that adjusts the child's
/// starting learning band based on what they already know, not just their age.
class PlacementWarmupScreen extends ConsumerStatefulWidget {
  const PlacementWarmupScreen({super.key});

  @override
  ConsumerState<PlacementWarmupScreen> createState() =>
      _PlacementWarmupScreenState();
}

class _PlacementWarmupScreenState
    extends ConsumerState<PlacementWarmupScreen> {
  int _index = 0;
  int _correct = 0;
  bool _done = false;
  AgeBand? _placedBand;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakCurrent());
  }

  void _speakCurrent() {
    if (!mounted || _done) return;
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            _questions[_index].promptFor(lang),
            lang,
            style: SpeakStyle.lesson,
          ),
    );
  }

  Future<void> _pick(int optionIndex) async {
    final q = _questions[_index];
    if (optionIndex == q.answer) {
      _correct++;
      unawaited(ref.read(soundEffectsProvider).correct());
    } else {
      unawaited(ref.read(soundEffectsProvider).tap());
    }

    if (_index + 1 < _questions.length) {
      setState(() => _index++);
      _speakCurrent();
      return;
    }

    final band = recommendedBandForScore(_correct);
    final child = ref.read(activeChildProvider);
    if (child != null && child.ageBand != band) {
      await ref
          .read(offlineStoreProvider)
          .updateChild(child.copyWith(ageBand: band));
      ref.invalidate(activeChildProvider);
    }
    unawaited(ref.read(soundEffectsProvider).celebrate());
    if (!mounted) return;
    setState(() {
      _done = true;
      _placedBand = band;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    if (_done) {
      final bandLabel = _placedBand?.label ?? '3-5';
      final doneTitle = switch (lang) {
        'sw' => 'Ngazi Yako ya Kuanzia Iko Tayari!',
        'fr' => 'Ton Niveau de Départ est Prêt !',
        _ => 'Your Starting Level is Ready!',
      };
      final doneBody = switch (lang) {
        'sw' =>
          'Umejibu maswali $_correct kati ya ${_questions.length} kwa usahihi — umewekwa kwenye Miaka $bandLabel.',
        'fr' =>
          'Tu as réussi $_correct sur ${_questions.length} — placé dans la tranche $bandLabel ans.',
        _ =>
          'You answered $_correct of ${_questions.length} right — placed in Ages $bandLabel.',
      };
      final startLabel = switch (lang) {
        'sw' => 'Anza Kujifunza',
        'fr' => 'Commencer à Apprendre',
        _ => 'Start Learning',
      };
      return Scaffold(
        backgroundColor: WatotoColors.cloud,
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MascotWidget(mood: MascotMood.cheer, size: 112),
                  const SizedBox(height: 16),
                  Text(
                    doneTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Baloo2',
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: WatotoColors.deep,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    doneBody,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: WatotoColors.deep,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: () => context.go('/'),
                    child: Text(startLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final q = _questions[_index];
    final options = q.optionsFor(lang);
    final appBarTitle = switch (lang) {
      'sw' => 'Majaribio ya Haraka (${_index + 1}/${_questions.length})',
      'fr' => 'Petit Échauffement (${_index + 1}/${_questions.length})',
      _ => 'Quick Warm-Up (${_index + 1}/${_questions.length})',
    };

    return Scaffold(
      backgroundColor: WatotoColors.cloud,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/'),
        ),
        title: Text(appBarTitle),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              LinearProgressIndicator(
                value: (_index + 1) / _questions.length,
                minHeight: 8,
                borderRadius: BorderRadius.circular(999),
              ),
              const SizedBox(height: 20),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  children: [
                    Wrap(
                      spacing: 12,
                      children: [
                        for (final g in q.glyphs)
                          IllustratedGlyph(glyph: g, size: 54),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      q.promptFor(lang),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              for (var i = 0; i < options.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: () => _pick(i),
                      child: Text(
                        options[i],
                        style: const TextStyle(
                          fontFamily: 'Baloo2',
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
