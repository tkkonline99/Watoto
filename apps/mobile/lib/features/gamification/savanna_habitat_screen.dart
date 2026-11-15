import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/network/classroom_sync_service.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';

class HabitatItem {
  const HabitatItem({
    required this.glyph,
    required this.name,
    required this.x,
    required this.y,
  });

  final String glyph;
  final String name;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {
        'g': glyph,
        'n': name,
        'x': x,
        'y': y,
      };

  static HabitatItem fromJson(Map<String, dynamic> json) => HabitatItem(
        glyph: json['g'] as String? ?? '🦁',
        name: json['n'] as String? ?? 'Lion',
        x: (json['x'] as num?)?.toDouble() ?? 0.5,
        y: (json['y'] as num?)?.toDouble() ?? 0.6,
      );
}

/// Interactive Savanna Habitat where children spend coins to place and tap
/// animated animals and nature items, persisted across sessions.
class SavannaHabitatScreen extends ConsumerStatefulWidget {
  const SavannaHabitatScreen({super.key});

  @override
  ConsumerState<SavannaHabitatScreen> createState() =>
      _SavannaHabitatScreenState();
}

class _SavannaHabitatScreenState extends ConsumerState<SavannaHabitatScreen> {
  static const _storageKey = 'savanna_habitat_v1';
  static const _catalog = <(String glyph, String name, int cost)>[
    ('🦁', 'Kibo the Lion', 0),
    ('🌳', 'Acacia Tree', 0),
    ('🐘', 'Tembo the Elephant', 5),
    ('🐶', 'Savanna Pup', 5),
    ('🦆', 'River Duck', 5),
    ('🏠', 'Cozy Hut', 10),
    ('☀️', 'Warm Sun', 0),
    ('🌸', 'Wildflower', 3),
  ];

  late List<HabitatItem> _placed;
  (String glyph, String name, int cost)? _selected;

  @override
  void initState() {
    super.initState();
    _placed = _load();
  }

  List<HabitatItem> _load() {
    try {
      final raw = ref.read(offlineStoreProvider).getCustomSetting(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw);
        if (list is List) {
          return [
            for (final e in list)
              if (e is Map) HabitatItem.fromJson(e.cast<String, dynamic>()),
          ];
        }
      }
    } catch (_) {}
    return const [
      HabitatItem(glyph: '🦁', name: 'Kibo the Lion', x: 0.3, y: 0.68),
      HabitatItem(glyph: '🌳', name: 'Acacia Tree', x: 0.72, y: 0.52),
    ];
  }

  void _persist() {
    try {
      final store = ref.read(offlineStoreProvider);
      final encoded = [for (final item in _placed) item.toJson()];
      unawaited(store.setCustomSetting(_storageKey, jsonEncode(encoded)));
      final child = ref.read(activeChildProvider);
      if (child != null) {
        unawaited(
          ClassroomSyncService(store).pushCreativeState(
            profileId: child.id,
            habitatItems: encoded,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _placeAt(Offset local, Size size) async {
    final chosen = _selected;
    if (chosen == null) return;
    final store = ref.read(offlineStoreProvider);
    final child = ref.read(activeChildProvider);
    if (chosen.$3 > 0 && child != null) {
      final ok = await store.spendCoins(child.id, chosen.$3);
      if (!ok) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Need ${chosen.$3} coins!')),
        );
        return;
      }
      ref.read(economyTickProvider.notifier).state++;
    }
    unawaited(HapticFeedback.selectionClick());
    unawaited(ref.read(soundEffectsProvider).star());
    setState(() {
      _placed = [
        ..._placed,
        HabitatItem(
          glyph: chosen.$1,
          name: chosen.$2,
          x: (local.dx / size.width).clamp(0.1, 0.9),
          y: (local.dy / size.height).clamp(0.15, 0.88),
        ),
      ];
    });
    _persist();
  }

  void _tapPlaced(HabitatItem item) {
    unawaited(ref.read(soundEffectsProvider).tap());
    final lang = ref.read(localeProvider).languageCode;
    unawaited(
      ref.read(narrationProvider.notifier).speak(
            item.name,
            lang,
            style: SpeakStyle.cheer,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final coins = ref.watch(coinsProvider);

    return Scaffold(
      backgroundColor: WatotoColors.cloud,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/'),
        ),
        title: const Text(
          'Savanna Habitat',
          style: TextStyle(
            fontFamily: 'Baloo2',
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                '🪙 $coins',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 82,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              itemCount: _catalog.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final item = _catalog[i];
                final active = _selected?.$1 == item.$1;
                return ChoiceChip(
                  label: Text(
                    item.$3 == 0 ? '${item.$1} Free' : '${item.$1} ${item.$3}🪙',
                  ),
                  selected: active,
                  onSelected: (_) => setState(() {
                    _selected = active ? null : item;
                  }),
                );
              },
            ),
          ),
          if (_selected != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Tap the savanna below to place ${_selected!.$2}!',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: WatotoColors.deep,
                ),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxHeight);
                  return GestureDetector(
                    onTapDown: (d) => _placeAt(d.localPosition, size),
                    child: Container(
                      width: size.width,
                      height: size.height,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xFFBAE6FD),
                            Color(0xFFFEF3C7),
                            Color(0xFF86EFAC),
                          ],
                          stops: [0.0, 0.55, 1.0],
                        ),
                      ),
                      child: Stack(
                        children: [
                          for (final item in _placed)
                            Positioned(
                              left: item.x * size.width - 28,
                              top: item.y * size.height - 28,
                              child: GestureDetector(
                                onTap: () => _tapPlaced(item),
                                child: IllustratedGlyph(
                                  glyph: item.glyph,
                                  size: 56,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
