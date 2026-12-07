import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/network/classroom_sync_service.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';
import '../library/phonics_blender.dart';
import 'letter_tracing_tab.dart';
import 'phonics_spelling_tab.dart';

/// Play-first Creative Corner with four tactile tabs:
/// 1. Savanna Drawing & Sticker Scene
/// 2. Interactive Number Line Hop
/// 3. Animal Memory Match
/// 4. Phonics Word Blender
class CreativeSandboxScreen extends ConsumerWidget {
  const CreativeSandboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider).languageCode;
    String tr(String en, String sw, String fr) => switch (lang) {
      'sw' => sw,
      'fr' => fr,
      _ => en,
    };
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        backgroundColor: WatotoColors.cloud,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/'),
          ),
          title: Text(
            tr('Creative Corner', 'Kona ya Ubunifu', 'Coin Créatif'),
            style: const TextStyle(
              fontFamily: 'Baloo2',
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            ),
          ),
          actions: [
            IconButton(
              tooltip: tr(
                'Savanna Habitat',
                'Makazi ya Savana',
                'Habitat de la Savane',
              ),
              onPressed: () => context.push('/habitat'),
              icon: const Icon(Icons.park_rounded),
            ),
            TextButton.icon(
              onPressed: () => context.push('/coplay'),
              icon: const Icon(Icons.group_rounded),
              label: Text(
                tr('Play Together', 'Cheza Pamoja', 'Jouer Ensemble'),
              ),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            labelColor: WatotoColors.deep,
            indicatorColor: WatotoColors.mango,
            tabs: [
              Tab(
                icon: const Icon(Icons.brush_rounded),
                text: tr('Draw & Stickers', 'Chora na Vibandiko', 'Dessin et Autocollants'),
              ),
              Tab(
                icon: const Icon(Icons.linear_scale_rounded),
                text: tr('Number Line', 'Mstari wa Nambari', 'Droite Numérique'),
              ),
              Tab(
                icon: const Icon(Icons.grid_view_rounded),
                text: tr('Memory Match', 'Kumbukumbu', 'Jeu de Mémoire'),
              ),
              Tab(
                icon: const Icon(Icons.extension_rounded),
                text: tr('Word Blender', 'Unganisha Sauti', 'Syllabes'),
              ),
              Tab(
                icon: const Icon(Icons.gesture_rounded),
                text: tr('Trace', 'Fuatilia Herufi', 'Tracer'),
              ),
              Tab(
                icon: const Icon(Icons.spellcheck_rounded),
                text: tr('Spell', 'Tahajia', 'Épeler'),
              ),
            ],
          ),
        ),
        body: const TabBarView(
          physics: NeverScrollableScrollPhysics(),
          children: [
            _DrawingStickerTab(),
            _NumberLineTab(),
            _MemoryMatchTab(),
            _WordBlenderTab(),
            LetterTracingTab(),
            PhonicsSpellingTab(),
          ],
        ),
      ),
    );
  }
}

class DrawingStroke {
  DrawingStroke(this.color, this.points);
  final Color color;
  final List<Offset> points;

  Map<String, dynamic> toJson() => {
        'c': color.toARGB32(),
        'p': [
          for (final pt in points) [pt.dx, pt.dy],
        ],
      };

  static DrawingStroke fromJson(Map<String, dynamic> json) => DrawingStroke(
        Color((json['c'] as num?)?.toInt() ?? 0xFF000000),
        [
          for (final pt in (json['p'] as List? ?? const []))
            if (pt is List && pt.length >= 2)
              Offset((pt[0] as num).toDouble(), (pt[1] as num).toDouble()),
        ],
      );
}

class PlacedSticker {
  const PlacedSticker(this.glyph, this.offset);
  final String glyph;
  final Offset offset;

  Map<String, dynamic> toJson() => {
        'g': glyph,
        'x': offset.dx,
        'y': offset.dy,
      };

  static PlacedSticker fromJson(Map<String, dynamic> json) => PlacedSticker(
        json['g'] as String? ?? '⭐',
        Offset(
          (json['x'] as num?)?.toDouble() ?? 0,
          (json['y'] as num?)?.toDouble() ?? 0,
        ),
      );
}

class SavedArtwork {
  const SavedArtwork({
    required this.title,
    required this.strokes,
    required this.stickers,
  });

  final String title;
  final List<DrawingStroke> strokes;
  final List<PlacedSticker> stickers;

  Map<String, dynamic> toJson() => {
        't': title,
        's': [for (final s in strokes) s.toJson()],
        'k': [for (final st in stickers) st.toJson()],
      };

  static SavedArtwork fromJson(Map<String, dynamic> json) => SavedArtwork(
        title: json['t'] as String? ?? 'Savanna Art',
        strokes: [
          for (final s in (json['s'] as List? ?? const []))
            if (s is Map) DrawingStroke.fromJson(s.cast<String, dynamic>()),
        ],
        stickers: [
          for (final st in (json['k'] as List? ?? const []))
            if (st is Map) PlacedSticker.fromJson(st.cast<String, dynamic>()),
        ],
      );
}

class CreativeGalleryNotifier extends Notifier<List<SavedArtwork>> {
  static const _storageKey = 'creative_gallery_v1';

  String _scopedKey(String? childId) =>
      (childId == null || childId.isEmpty) ? _storageKey : '$_storageKey:$childId';

  @override
  List<SavedArtwork> build() {
    try {
      final store = ref.watch(offlineStoreProvider);
      final childId = ref.watch(activeChildProvider)?.id;
      var raw = store.getCustomSetting(_scopedKey(childId));
      if ((raw == null || raw.isEmpty) &&
          childId != null &&
          store.children.length <= 1) {
        raw = store.getCustomSetting(_storageKey);
      }
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return [
            for (final item in decoded)
              if (item is Map)
                SavedArtwork.fromJson(item.cast<String, dynamic>()),
          ];
        }
      }
    } catch (_) {}
    return const [];
  }

  void save(SavedArtwork art) {
    final next = [art, ...state].take(40).toList();
    state = next;
    try {
      final store = ref.read(offlineStoreProvider);
      final child = ref.read(activeChildProvider);
      final encoded = [for (final a in next) a.toJson()];
      final jsonStr = jsonEncode(encoded);
      unawaited(store.setCustomSetting(_scopedKey(child?.id), jsonStr));
      if (child == null || store.children.length <= 1) {
        unawaited(store.setCustomSetting(_storageKey, jsonStr));
      }
      if (child != null) {
        unawaited(
          ClassroomSyncService(store).pushCreativeState(
            profileId: child.id,
            galleryItems: encoded,
          ),
        );
      }
    } catch (_) {}
  }
}

final creativeGalleryProvider =
    NotifierProvider<CreativeGalleryNotifier, List<SavedArtwork>>(
  CreativeGalleryNotifier.new,
);

class _DrawingStickerTab extends ConsumerStatefulWidget {
  const _DrawingStickerTab();

  @override
  ConsumerState<_DrawingStickerTab> createState() => _DrawingStickerTabState();
}

class _DrawingStickerTabState extends ConsumerState<_DrawingStickerTab> {
  final List<DrawingStroke> _strokes = [];
  final List<PlacedSticker> _stickers = [];
  Color _color = WatotoColors.sky;
  String? _activeSticker;

  static const _palette = [
    WatotoColors.sky,
    WatotoColors.mango,
    WatotoColors.leaf,
    Color(0xFFE63946),
    Color(0xFF7B2CBF),
    WatotoColors.deep,
  ];

  static const _stickerChoices = ['🦁', '🐘', '🐶', '🐱', '🌳', '☀️', '⭐', '🌸'];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final c in _palette)
                GestureDetector(
                  onTap: () => setState(() {
                    _color = c;
                    _activeSticker = null;
                  }),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _activeSticker == null && _color == c
                            ? Colors.black
                            : Colors.white,
                        width: 2.5,
                      ),
                    ),
                  ),
                ),
              IconButton.filledTonal(
                tooltip: 'Undo',
                onPressed: _strokes.isEmpty && _stickers.isEmpty
                    ? null
                    : () => setState(() {
                          if (_stickers.isNotEmpty) {
                            _stickers.removeLast();
                          } else if (_strokes.isNotEmpty) {
                            _strokes.removeLast();
                          }
                        }),
                icon: const Icon(Icons.undo_rounded),
              ),
              IconButton.filledTonal(
                tooltip: 'Save to Gallery',
                onPressed: _strokes.isEmpty && _stickers.isEmpty
                    ? null
                    : () {
                        final count =
                            ref.read(creativeGalleryProvider).length + 1;
                        ref.read(creativeGalleryProvider.notifier).save(
                              SavedArtwork(
                                title: 'Savanna Art #$count',
                                strokes: [
                                  for (final s in _strokes)
                                    DrawingStroke(s.color, List.of(s.points)),
                                ],
                                stickers: List.of(_stickers),
                              ),
                            );
                        ref.read(soundEffectsProvider).star();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Saved to My Gallery!'),
                          ),
                        );
                      },
                icon: const Icon(Icons.bookmark_add_rounded),
              ),
              IconButton.filledTonal(
                tooltip: 'My Gallery',
                onPressed: () {
                  final saved = ref.read(creativeGalleryProvider);
                  showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (_) => Padding(
                      padding: const EdgeInsets.all(20),
                      child: saved.isEmpty
                          ? const Text(
                              'No saved art yet — draw a scene and tap Save!',
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: saved.length,
                              itemBuilder: (_, i) {
                                final item = saved[i];
                                return ListTile(
                                  leading: const Icon(Icons.image_rounded),
                                  title: Text(item.title),
                                  subtitle: Text(
                                    '${item.strokes.length} strokes • ${item.stickers.length} stickers',
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _strokes
                                        ..clear()
                                        ..addAll(item.strokes);
                                      _stickers
                                        ..clear()
                                        ..addAll(item.stickers);
                                    });
                                    Navigator.pop(context);
                                  },
                                );
                              },
                            ),
                    ),
                  );
                },
                icon: const Icon(Icons.photo_library_rounded),
              ),
              IconButton.filledTonal(
                tooltip: 'Clear',
                onPressed: _strokes.isEmpty && _stickers.isEmpty
                    ? null
                    : () => setState(() {
                          _strokes.clear();
                          _stickers.clear();
                        }),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final s in _stickerChoices)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(s, style: const TextStyle(fontSize: 20)),
                      selected: _activeSticker == s,
                      onSelected: (_) {
                        ref.read(soundEffectsProvider).tap();
                        setState(() {
                          _activeSticker = _activeSticker == s ? null : s;
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return GestureDetector(
                  onTapDown: _activeSticker == null
                      ? null
                      : (d) {
                          ref.read(soundEffectsProvider).tap();
                          setState(() {
                            _stickers.add(
                              PlacedSticker(_activeSticker!, d.localPosition),
                            );
                          });
                        },
                  onPanStart: _activeSticker != null
                      ? null
                      : (d) {
                          setState(() {
                            _strokes.add(
                              DrawingStroke(_color, [d.localPosition]),
                            );
                          });
                        },
                  onPanUpdate: _activeSticker != null
                      ? null
                      : (d) {
                          if (_strokes.isEmpty) return;
                          setState(() {
                            _strokes.last.points.add(d.localPosition);
                          });
                        },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      width: constraints.maxWidth,
                      height: constraints.maxHeight,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: WatotoColors.sky.withValues(alpha: 0.3),
                          width: 2,
                        ),
                      ),
                      child: Stack(
                        children: [
                          CustomPaint(
                            size: Size(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            ),
                            painter: _DrawingPainter(_strokes),
                          ),
                          for (final st in _stickers)
                            Positioned(
                              left: st.offset.dx - 24,
                              top: st.offset.dy - 24,
                              child: IllustratedGlyph(
                                glyph: st.glyph,
                                size: 48,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawingPainter extends CustomPainter {
  const _DrawingPainter(this.strokes);
  final List<DrawingStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final p = Paint()
        ..color = s.color
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, 3.5, p..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (var i = 1; i < s.points.length; i++) {
        path.lineTo(s.points[i].dx, s.points[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _DrawingPainter old) => true;
}

class _NumberLineTab extends ConsumerStatefulWidget {
  const _NumberLineTab();

  @override
  ConsumerState<_NumberLineTab> createState() => _NumberLineTabState();
}

class _NumberLineTabState extends ConsumerState<_NumberLineTab> {
  int _pos = 0;

  void _hopTo(int next) {
    final clamped = next.clamp(0, 10);
    if (clamped == _pos) return;
    ref.read(soundEffectsProvider).tap();
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            '$clamped',
            lang,
            style: SpeakStyle.lesson,
          ),
    );
    setState(() => _pos = clamped);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'Kibo is on $_pos!',
            style: const TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: WatotoColors.sky.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var n = 0; n <= 10; n++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => _hopTo(n),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 34,
                            child: n == _pos
                                ? const IllustratedGlyph(glyph: '🦁', size: 32)
                                : null,
                          ),
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: n == _pos
                                  ? WatotoColors.mango
                                  : WatotoColors.cloud,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$n',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: n == _pos
                                    ? WatotoColors.deep
                                    : Colors.black54,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            children: [
              FilledButton.tonal(
                onPressed: _pos > 0 ? () => _hopTo(_pos - 1) : null,
                child: const Text('-1 Hop'),
              ),
              FilledButton(
                onPressed: _pos < 10 ? () => _hopTo(_pos + 1) : null,
                child: const Text('+1 Hop'),
              ),
              FilledButton(
                onPressed: _pos < 10 ? () => _hopTo(_pos + 2) : null,
                child: const Text('+2 Big Hop'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MemoryMatchTab extends ConsumerStatefulWidget {
  const _MemoryMatchTab();

  @override
  ConsumerState<_MemoryMatchTab> createState() => _MemoryMatchTabState();
}

class _MemoryMatchTabState extends ConsumerState<_MemoryMatchTab> {
  static const _pairs = ['🐘', '🐶', '🐱', '🍎'];
  late List<String> _cards;
  final Set<int> _matched = {};
  final List<int> _flipped = [];
  int _moves = 0;

  @override
  void initState() {
    super.initState();
    _newGame();
  }

  void _newGame() {
    final list = [..._pairs, ..._pairs];
    list.shuffle(math.Random());
    setState(() {
      _cards = list;
      _matched.clear();
      _flipped.clear();
      _moves = 0;
    });
  }

  void _tapCard(int index) {
    if (_matched.contains(index) ||
        _flipped.contains(index) ||
        _flipped.length >= 2) {
      return;
    }
    ref.read(soundEffectsProvider).tap();
    setState(() => _flipped.add(index));

    if (_flipped.length == 2) {
      _moves++;
      final a = _flipped[0];
      final b = _flipped[1];
      if (_cards[a] == _cards[b]) {
        ref.read(soundEffectsProvider).correct();
        setState(() {
          _matched.addAll([a, b]);
          _flipped.clear();
        });
        if (_matched.length == _cards.length) {
          ref.read(soundEffectsProvider).celebrate();
        }
      } else {
        Future<void>.delayed(const Duration(milliseconds: 650), () {
          if (!mounted) return;
          setState(() => _flipped.clear());
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final won = _matched.length == _cards.length;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                won ? 'All matched in $_moves moves!' : 'Moves: $_moves',
                style: TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: won ? WatotoColors.leaf : WatotoColors.deep,
                ),
              ),
              FilledButton.tonal(
                onPressed: _newGame,
                child: const Text('New Game'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
              ),
              itemCount: _cards.length,
              itemBuilder: (context, index) {
                final open =
                    _matched.contains(index) || _flipped.contains(index);
                return GestureDetector(
                  onTap: () => _tapCard(index),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    decoration: BoxDecoration(
                      color: open ? Colors.white : WatotoColors.sky,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: _matched.contains(index)
                            ? WatotoColors.leaf
                            : WatotoColors.sky,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: open
                        ? IllustratedGlyph(glyph: _cards[index], size: 44)
                        : const Text(
                            '?',
                            style: TextStyle(
                              fontFamily: 'Baloo2',
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WordBlenderTab extends StatefulWidget {
  const _WordBlenderTab();

  @override
  State<_WordBlenderTab> createState() => _WordBlenderTabState();
}

class _WordBlenderTabState extends State<_WordBlenderTab> {
  static const _decks = <String, List<(String, List<String>?)>>{
    'EN': [
      ('cat', null),
      ('dog', null),
      ('sun', null),
      ('cap', null),
      ('star', null),
    ],
    'SW': [
      ('baba', ['ba', 'ba']),
      ('mama', ['ma', 'ma']),
      ('kuku', ['ku', 'ku']),
      ('kiti', ['ki', 'ti']),
    ],
    'FR': [
      ('papa', ['pa', 'pa']),
      ('maman', ['ma', 'man']),
      ('chat', ['cha', 't']),
      ('lune', ['lu', 'ne']),
    ],
  };

  String _deck = 'EN';
  int _idx = 0;

  @override
  Widget build(BuildContext context) {
    final words = _decks[_deck]!;
    final current = words[_idx % words.length];
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'EN', label: Text('English')),
              ButtonSegment(value: 'SW', label: Text('Kiswahili')),
              ButtonSegment(value: 'FR', label: Text('Français')),
            ],
            selected: {_deck},
            onSelectionChanged: (s) => setState(() {
              _deck = s.first;
              _idx = 0;
            }),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < words.length; i++)
                ChoiceChip(
                  label: Text(words[i].$1),
                  selected: _idx == i,
                  onSelected: (_) => setState(() => _idx = i),
                ),
            ],
          ),
          const SizedBox(height: 20),
          PhonicsBlender(
            word: current.$1,
            segments: current.$2,
          ),
        ],
      ),
    );
  }
}
