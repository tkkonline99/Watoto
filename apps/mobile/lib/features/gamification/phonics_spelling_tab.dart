import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';

/// Audio-first CVC spelling puzzle entry.
class SpellingPrompt {
  const SpellingPrompt({
    required this.word,
    required this.glyph,
    required this.missingIndex,
    required this.choices,
  });

  final String word;
  final String glyph;
  final int missingIndex;
  final List<String> choices;

  String get targetLetter => word[missingIndex];
}

const spellingDeck = <SpellingPrompt>[
  SpellingPrompt(word: 'CAT', glyph: '🐱', missingIndex: 1, choices: ['A', 'E', 'I', 'O']),
  SpellingPrompt(word: 'SUN', glyph: '☀️', missingIndex: 1, choices: ['A', 'I', 'O', 'U']),
  SpellingPrompt(word: 'DOG', glyph: '🐶', missingIndex: 1, choices: ['A', 'E', 'O', 'U']),
  SpellingPrompt(word: 'HAT', glyph: '👒', missingIndex: 1, choices: ['A', 'E', 'I', 'U']),
  SpellingPrompt(word: 'CUP', glyph: '🥤', missingIndex: 1, choices: ['A', 'E', 'O', 'U']),
  SpellingPrompt(word: 'BUS', glyph: '🚌', missingIndex: 1, choices: ['A', 'I', 'O', 'U']),
  SpellingPrompt(word: 'PIG', glyph: '🐷', missingIndex: 1, choices: ['A', 'E', 'I', 'O']),
  SpellingPrompt(word: 'MAP', glyph: '🗺️', missingIndex: 1, choices: ['A', 'E', 'I', 'O']),
];

/// Audio-first missing-letter phonics spelling tab for Creative Corner.
class PhonicsSpellingTab extends ConsumerStatefulWidget {
  const PhonicsSpellingTab({super.key});

  @override
  ConsumerState<PhonicsSpellingTab> createState() => _PhonicsSpellingTabState();
}

class _PhonicsSpellingTabState extends ConsumerState<PhonicsSpellingTab> {
  int _idx = 0;
  String? _picked;
  bool _solved = false;

  SpellingPrompt get _current => spellingDeck[_idx % spellingDeck.length];

  void _speakWord() {
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            _current.word.toLowerCase(),
            lang,
            style: SpeakStyle.cheer,
          ),
    );
  }

  void _pickLetter(String letter) {
    if (_solved) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _picked = letter);
    if (letter == _current.targetLetter) {
      setState(() => _solved = true);
      unawaited(HapticFeedback.mediumImpact());
      unawaited(ref.read(soundEffectsProvider).celebrate());
      _speakWord();
    } else {
      unawaited(ref.read(soundEffectsProvider).retry());
    }
  }

  void _nextWord() {
    setState(() {
      _idx = (_idx + 1) % spellingDeck.length;
      _picked = null;
      _solved = false;
    });
    _speakWord();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = _current;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IllustratedGlyph(glyph: prompt.glyph, size: 84),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton.tonalIcon(
              onPressed: _speakWord,
              icon: const Icon(Icons.volume_up_rounded),
              label: const Text('Hear Word'),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < prompt.word.length; i++)
                Container(
                  width: 58,
                  height: 68,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == prompt.missingIndex
                        ? (_solved
                            ? WatotoColors.leaf.withValues(alpha: 0.20)
                            : WatotoColors.mango.withValues(alpha: 0.16))
                        : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: i == prompt.missingIndex
                          ? (_solved ? WatotoColors.leaf : WatotoColors.mango)
                          : WatotoColors.deep.withValues(alpha: 0.2),
                      width: 2.5,
                    ),
                  ),
                  child: Text(
                    i == prompt.missingIndex
                        ? (_solved ? prompt.targetLetter : (_picked ?? '_'))
                        : prompt.word[i],
                    style: const TextStyle(
                      fontFamily: 'Baloo2',
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: WatotoColors.deep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              for (final ch in prompt.choices)
                SizedBox(
                  width: 64,
                  height: 56,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _solved && ch == prompt.targetLetter
                          ? WatotoColors.leaf
                          : WatotoColors.sky,
                    ),
                    onPressed: () => _pickLetter(ch),
                    child: Text(
                      ch,
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          if (_solved)
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: _nextWord,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Next Word'),
              ),
            ),
        ],
      ),
    );
  }
}
