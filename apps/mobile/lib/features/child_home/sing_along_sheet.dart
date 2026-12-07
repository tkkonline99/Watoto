import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/mascot_widget.dart';

/// A curriculum-aligned trilingual sing-along song for Kibo's Songbook.
class SingAlongSong {
  const SingAlongSong({
    required this.id,
    required this.emoji,
    required this.titleEn,
    required this.titleSw,
    required this.titleFr,
    required this.linesEn,
    required this.linesSw,
    required this.linesFr,
  });

  final String id;
  final String emoji;
  final String titleEn;
  final String titleSw;
  final String titleFr;
  final List<String> linesEn;
  final List<String> linesSw;
  final List<String> linesFr;

  String titleFor(String lang) => switch (lang) {
        'sw' => titleSw,
        'fr' => titleFr,
        _ => titleEn,
      };

  List<String> linesFor(String lang) => switch (lang) {
        'sw' => linesSw,
        'fr' => linesFr,
        _ => linesEn,
      };
}

const kWatotoSingAlongSongs = <SingAlongSong>[
  SingAlongSong(
    id: 'jambo_hello',
    emoji: '👋',
    titleEn: 'Jambo! Hello Friends',
    titleSw: 'Jambo! Habari Rafiki',
    titleFr: 'Jambo ! Bonjour les Amis',
    linesEn: [
      'Jambo, jambo, hello my friend!',
      'Wave your hands and smile again!',
      'How are you this sunny day?',
      'Very well, let us learn and play!',
    ],
    linesSw: [
      'Jambo, jambo, habari rafiki!',
      'Punga mkono na tabasamu sasa!',
      'U hali gani siku hii njema?',
      'Njema sana, tujifunze na tucheze!',
    ],
    linesFr: [
      'Jambo, jambo, bonjour mon ami !',
      'Fais coucou et souris aussi !',
      'Comment vas-tu sous le grand soleil ?',
      'Très bien, apprenons ensemble !',
    ],
  ),
  SingAlongSong(
    id: 'count_to_five',
    emoji: '🔢',
    titleEn: '1-2-3 Count With Kibo',
    titleSw: 'Moja, Mbili, Tatu na Kibo',
    titleFr: 'Un, Deux, Trois avec Kibo',
    linesEn: [
      'One little lion waking in the sun,',
      'Two tall giraffes having lots of fun,',
      'Three grey elephants marching in a line,',
      'Four, five stars make the night sky shine!',
    ],
    linesSw: [
      'Simba mmoja anaamka juani,',
      'Twiga wawili wanacheza uwanjani,',
      'Tembo watatu wanatembea kwa mstari,',
      'Nyota nne na tano zinang’aa angani!',
    ],
    linesFr: [
      'Un petit lion se réveille au soleil,',
      'Deux grandes girafes s’amusent à merveille,',
      'Trois éléphants marchent bien en rang,',
      'Quatre, cinq étoiles brillent au firmament !',
    ],
  ),
  SingAlongSong(
    id: 'savanna_vowels',
    emoji: '🔤',
    titleEn: 'A-E-I-O-U Savanna Vowels',
    titleSw: 'Irali Tano: A-E-I-O-U',
    titleFr: 'Les Voyelles : A-E-I-O-U',
    linesEn: [
      'A is for Acacia tree standing tall,',
      'E is for Elephant, biggest of all,',
      'I is for Ibis flying in the sky,',
      'O and U sing low and high: A, E, I, O, U!',
    ],
    linesSw: [
      'A ni ya Ardhi na anga la bluu,',
      'E ni ya Elimu tunayoipenda kuu,',
      'I ni ya Imba kwa sauti nzuri,',
      'O na U tukamilishe: A, E, I, O, U!',
    ],
    linesFr: [
      'A comme Arbre au milieu de la savane,',
      'E comme Éléphant qui marche avec calme,',
      'I comme Ibis qui vole dans les nuages,',
      'O et U chantent en cœur : A, E, I, O, U !',
    ],
  ),
  SingAlongSong(
    id: 'savanna_dance',
    emoji: '🦁',
    titleEn: 'Simba, Twiga, Tembo Dance',
    titleSw: 'Cheza na Simba, Twiga, Tembo',
    titleFr: 'La Danse de la Savane',
    linesEn: [
      'Roar like a lion, brave and strong!',
      'Stretch like a giraffe all day long!',
      'Stomp like an elephant, boom boom boom!',
      'Clap your hands across the room!',
    ],
    linesSw: [
      'Nguruma kama simba, hodari na imara!',
      'Nyoosha shingo kama twiga kila mara!',
      'Kanyaga kama tembo, mdundo mkuu!',
      'Piga makofi kwa furaha kuu!',
    ],
    linesFr: [
      'Rugis comme un lion, fort et courageux !',
      'Grandis comme une girafe jusqu’aux cieux !',
      'Marche comme un éléphant, boum boum boum !',
      'Frappe dans tes mains avec Kibo !',
    ],
  ),
];

Future<void> showSingAlongSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: WatotoColors.cloud,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const SingAlongSheet(),
  );
}

class SingAlongSheet extends ConsumerStatefulWidget {
  const SingAlongSheet({super.key});

  @override
  ConsumerState<SingAlongSheet> createState() => _SingAlongSheetState();
}

class _SingAlongSheetState extends ConsumerState<SingAlongSheet> {
  int _songIndex = 0;
  int _activeLine = 0;
  String? _langOverride;
  late final NarrationController _narration;

  @override
  void initState() {
    super.initState();
    _narration = ref.read(narrationProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) => _singLine(0));
  }

  @override
  void dispose() {
    unawaited(_narration.stop());
    super.dispose();
  }

  String _currentLang() =>
      _langOverride ?? ref.read(localeProvider).languageCode;

  Future<void> _singLine(int lineIndex) async {
    if (!mounted) return;
    final song = kWatotoSingAlongSongs[_songIndex];
    final lang = _currentLang();
    final lines = song.linesFor(lang);
    if (lineIndex < 0 || lineIndex >= lines.length) return;
    setState(() => _activeLine = lineIndex);
    unawaited(ref.read(soundEffectsProvider).star());
    await ref.read(narrationProvider.notifier).speak(
          lines[lineIndex],
          lang,
          style: SpeakStyle.cheer,
        );
  }

  Future<void> _singAll() async {
    final song = kWatotoSingAlongSongs[_songIndex];
    final lang = _currentLang();
    final lines = song.linesFor(lang);
    setState(() => _activeLine = 0);
    unawaited(ref.read(soundEffectsProvider).celebrate());
    await ref.read(narrationProvider.notifier).speak(
          lines.join(' '),
          lang,
          style: SpeakStyle.cheer,
        );
  }

  @override
  Widget build(BuildContext context) {
    final lang = _langOverride ?? ref.watch(localeProvider).languageCode;
    final song = kWatotoSingAlongSongs[_songIndex];
    final lines = song.linesFor(lang);

    return SafeArea(
      child: Padding(
        key: const ValueKey('sing-along-sheet'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ValueListenableBuilder<bool>(
                    valueListenable:
                        ref.read(narrationProvider.notifier).isSpeaking,
                    builder: (context, speaking, _) => MascotWidget(
                      mood: speaking ? MascotMood.speak : MascotMood.cheer,
                      size: 48,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      song.titleFor(lang),
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ),
                  for (final code in const ['en', 'sw', 'fr'])
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: ChoiceChip(
                        label: Text(code.toUpperCase()),
                        selected: lang == code,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() => _langOverride = code);
                          unawaited(_singLine(_activeLine));
                        },
                      ),
                    ),
                  IconButton(
                    tooltip: switch (lang) {
                      'sw' => 'Funga',
                      'fr' => 'Fermer',
                      _ => 'Close',
                    },
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < kWatotoSingAlongSongs.length; i++)
                    ChoiceChip(
                      key: ValueKey('song-chip-${kWatotoSingAlongSongs[i].id}'),
                      avatar: Text(kWatotoSingAlongSongs[i].emoji),
                      label: Text(kWatotoSingAlongSongs[i].titleFor(lang)),
                      selected: _songIndex == i,
                      onSelected: (_) {
                        setState(() {
                          _songIndex = i;
                          _activeLine = 0;
                        });
                        unawaited(_singLine(0));
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: _activeLine == i
                        ? WatotoColors.sun.withValues(alpha: 0.32)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      key: ValueKey('song-line-$i'),
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => unawaited(_singLine(i)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _activeLine == i
                                  ? Icons.music_note_rounded
                                  : Icons.play_circle_outline_rounded,
                              color: WatotoColors.deep,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                lines[i],
                                style: TextStyle(
                                  fontFamily: 'Baloo2',
                                  fontSize: 15.5,
                                  fontWeight: _activeLine == i
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: WatotoColors.deep,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              FilledButton.icon(
                key: const ValueKey('sing-all-button'),
                onPressed: () => unawaited(_singAll()),
                icon: const Icon(Icons.queue_music_rounded),
                label: Text(
                  switch (lang) {
                    'sw' => 'Imba Wimbo Mzima 🎵',
                    'fr' => 'Chanter toute la chanson 🎵',
                    _ => 'Sing Full Song 🎵',
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
