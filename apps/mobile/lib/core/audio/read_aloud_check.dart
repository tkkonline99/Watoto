import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../offline/offline_providers.dart';
import '../state/app_state.dart';
import '../theme/watoto_theme.dart';
import 'narration.dart';
import 'sound_effects.dart';
import 'speech_recognizer_stub.dart'
    if (dart.library.js_interop) 'speech_recognizer_web.dart';

/// Computes the fraction of target words found in [transcript] (`0.0..1.0`).
double transcriptMatchScore(String target, String transcript) {
  final words = RegExp(r'[a-zA-ZÀ-ÿ]+')
      .allMatches(target.toLowerCase())
      .map((m) => m.group(0)!)
      .toSet();
  if (words.isEmpty) return 0;
  final heard = RegExp(r'[a-zA-ZÀ-ÿ]+')
      .allMatches(transcript.toLowerCase())
      .map((m) => m.group(0)!)
      .toSet();
  final hits = words.where(heard.contains).length;
  return hits / words.length;
}

/// Kid-friendly "Your Turn to Read" practice bar for storybooks and early
/// reading steps. Plays the model line, animates a gentle listening wave while
/// the child reads aloud, and celebrates their turn.
class ReadAloudPracticeBar extends ConsumerStatefulWidget {
  const ReadAloudPracticeBar({
    super.key,
    required this.sentence,
  });

  final String sentence;

  @override
  ConsumerState<ReadAloudPracticeBar> createState() =>
      _ReadAloudPracticeBarState();
}

class _ReadAloudPracticeBarState extends ConsumerState<ReadAloudPracticeBar>
    with SingleTickerProviderStateMixin {
  bool _listening = false;
  bool _done = false;
  String? _heardText;
  final _recognizer = SpeechRecognizerHandle();
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
  }

  @override
  void didUpdateWidget(covariant ReadAloudPracticeBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sentence != widget.sentence) {
      _listening = false;
      _done = false;
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _recognizer.stop();
    _pulse.dispose();
    super.dispose();
  }

  void _startTurn() {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final store = ref.read(offlineStoreProvider);
    setState(() {
      _listening = true;
      _done = false;
      _heardText = null;
    });
    if (!reduce) {
      _pulse.repeat(reverse: true);
    }
    ref.read(soundEffectsProvider).tap();
    // Strictly honor COPPA parental consent (`consent.voiceRecording`) before
    // opening the OS/browser speech recognizer. Without mic consent, children
    // still practice self-paced read-aloud and tap "I read it!" manually.
    if (store.consent.voiceRecording) {
      final lang = ref.read(localeProvider).languageCode;
      unawaited(_listenMic(lang));
    }
  }

  Future<void> _listenMic(String lang) async {
    final heard = await _recognizer.listenOnce(langCode: lang);
    if (!mounted || !_listening || heard == null || heard.trim().isEmpty) {
      return;
    }
    final score = transcriptMatchScore(widget.sentence, heard);
    setState(() => _heardText = heard);
    if (score >= 0.4) {
      _finishTurn();
    }
  }

  void _finishTurn() {
    _recognizer.stop();
    _pulse.stop();
    ref.read(soundEffectsProvider).star();
    setState(() {
      _listening = false;
      _done = true;
    });
  }

  void _hearModel() {
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            widget.sentence,
            lang,
            style: SpeakStyle.lesson,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider).languageCode;
    final doneLabel = switch (lang) {
      'sw' => 'Umesoma vizuri sana! 🌟',
      'fr' => 'Bravo pour la lecture à voix haute ! 🌟',
      _ => 'Great reading aloud! 🌟',
    };
    final readNowLabel = switch (lang) {
      'sw' => _heardText != null ? 'Nimesikia: "$_heardText"' : 'Soma kwa sauti sasa…',
      'fr' => _heardText != null ? 'Entendu : « $_heardText »' : 'Lis à voix haute maintenant…',
      _ => _heardText != null ? 'Heard: "$_heardText"' : 'Read aloud now…',
    };
    final iReadItLabel = switch (lang) {
      'sw' => 'Nimesoma!',
      'fr' => 'J’ai lu !',
      _ => 'I read it!',
    };
    final myTurnLabel = switch (lang) {
      'sw' => 'Zamu yangu kusoma',
      'fr' => 'À mon tour de lire',
      _ => 'My turn to read',
    };
    final hearTooltip = switch (lang) {
      'sw' => 'Sikiliza sentensi',
      'fr' => 'Écouter la phrase',
      _ => 'Hear sentence',
    };

    if (_done) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: WatotoColors.leaf.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          doneLabel,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            color: WatotoColors.leaf,
          ),
        ),
      );
    }

    if (_listening) {
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, _) => Transform.scale(
              scale: 1.0 + 0.12 * _pulse.value,
              child: const Icon(
                Icons.mic_rounded,
                color: WatotoColors.mango,
              ),
            ),
          ),
          Text(
            readNowLabel,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: WatotoColors.deep,
            ),
          ),
          FilledButton.tonal(
            onPressed: _finishTurn,
            child: Text(iReadItLabel),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: _startTurn,
          icon: const Icon(Icons.mic_none_rounded, size: 18),
          label: Text(myTurnLabel),
        ),
        IconButton(
          tooltip: hearTooltip,
          onPressed: _hearModel,
          icon: const Icon(Icons.volume_up_rounded),
        ),
      ],
    );
  }
}
