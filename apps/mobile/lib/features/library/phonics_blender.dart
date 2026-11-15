import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';
import 'content_lexicon.dart';

/// Interactive phonics letter-tile blender (e.g. `c` + `a` + `t` -> `cat`).
///
/// Children tap each phoneme tile in order to place it into the blending tray,
/// hear each letter, and tap "Blend!" to slide the letters together and hear
/// the whole word.
class PhonicsBlender extends ConsumerStatefulWidget {
  const PhonicsBlender({
    super.key,
    required this.word,
    this.segments,
    this.onBlended,
  });

  final String word;

  /// Optional syllable/phoneme chunks (e.g. `['ba', 'ba']` for Swahili
  /// syllable blending); defaults to individual letters of [word].
  final List<String>? segments;
  final VoidCallback? onBlended;

  @override
  ConsumerState<PhonicsBlender> createState() => _PhonicsBlenderState();
}

class _PhonicsBlenderState extends ConsumerState<PhonicsBlender> {
  late List<String> _letters;
  late List<String?> _placed;
  late Set<int> _usedTileIndices;
  bool _blended = false;

  @override
  void initState() {
    super.initState();
    _resetFor(widget.word);
  }

  @override
  void didUpdateWidget(covariant PhonicsBlender oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word != widget.word) {
      _resetFor(widget.word);
    }
  }

  void _resetFor(String word) {
    final clean = word.trim().toLowerCase();
    final custom = widget.segments;
    _letters = (custom != null && custom.isNotEmpty)
        ? custom.map((s) => s.trim().toLowerCase()).toList()
        : clean.split('');
    _placed = List<String?>.filled(_letters.length, null);
    _usedTileIndices = <int>{};
    _blended = false;
  }

  int get _nextSlot => _placed.indexWhere((e) => e == null);

  void _tapTile(int index) {
    final slot = _nextSlot;
    if (slot < 0 || _usedTileIndices.contains(index)) return;
    final letter = _letters[index];
    final expected = _letters[slot];

    if (letter != expected) {
      ref.read(soundEffectsProvider).retry();
      return;
    }

    ref.read(soundEffectsProvider).tap();
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            letter,
            lang,
            style: SpeakStyle.lesson,
          ),
    );
    setState(() {
      _placed[slot] = letter;
      _usedTileIndices.add(index);
    });
  }

  void _blend() {
    if (_nextSlot >= 0 || _blended) return;
    setState(() => _blended = true);
    ref.read(soundEffectsProvider).correct();
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            widget.word,
            lang,
            style: SpeakStyle.lesson,
          ),
    );
    widget.onBlended?.call();
  }

  @override
  Widget build(BuildContext context) {
    final allPlaced = _nextSlot < 0;
    final emoji = lexiconLookup(widget.word.toLowerCase())?.emoji;

    // Present tiles in reverse/alternating order so tapping in spelling order
    // is an active choice rather than left-to-right autopilot.
    final displayOrder = [
      for (var i = _letters.length - 1; i >= 0; i--) i,
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: _blended
              ? WatotoColors.leaf
              : WatotoColors.sky.withValues(alpha: 0.35),
          width: 2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_blended && emoji != null) ...[
            IllustratedGlyph(glyph: emoji, size: 54),
            const SizedBox(height: 8),
          ],
          AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            padding: EdgeInsets.symmetric(
              horizontal: _blended ? 20 : 12,
              vertical: 12,
            ),
            decoration: BoxDecoration(
              color: _blended
                  ? WatotoColors.leaf.withValues(alpha: 0.14)
                  : WatotoColors.cloud,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < _placed.length; i++) ...[
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: _blended ? 36 : 48,
                    height: 52,
                    margin: EdgeInsets.symmetric(horizontal: _blended ? 1 : 4),
                    decoration: BoxDecoration(
                      color: _placed[i] != null
                          ? WatotoColors.mango
                          : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _placed[i] != null
                            ? WatotoColors.mango
                            : Colors.black26,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _placed[i] ?? '',
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!allPlaced) ...[
            const Text(
              'Tap each letter in order to build the word:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: WatotoColors.deep,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final idx in displayOrder)
                  Opacity(
                    opacity: _usedTileIndices.contains(idx) ? 0.3 : 1.0,
                    child: InkWell(
                      onTap: _usedTileIndices.contains(idx)
                          ? null
                          : () => _tapTile(idx),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        constraints: const BoxConstraints(
                          minWidth: 52,
                          minHeight: 52,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: WatotoColors.sky.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: WatotoColors.sky, width: 2),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          _letters[idx],
                          style: const TextStyle(
                            fontFamily: 'Baloo2',
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: WatotoColors.deep,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ] else if (!_blended) ...[
            FilledButton.icon(
              onPressed: _blend,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: const Text('Blend!'),
            ),
          ] else ...[
            Text(
              '${widget.word.toUpperCase()}! Nice blending!',
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WatotoColors.leaf,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
