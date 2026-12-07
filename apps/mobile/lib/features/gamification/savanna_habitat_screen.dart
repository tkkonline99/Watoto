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
  String? _loadedChildId;
  late final NarrationController _narration;

  String _scopedKey(String? childId) =>
      (childId == null || childId.isEmpty) ? _storageKey : '$_storageKey:$childId';

  static String _localizedItemName(String enName, String lang) {
    if (lang == 'sw') {
      return switch (enName) {
        'Kibo the Lion' => 'Simba Kibo',
        'Acacia Tree' => 'Mti wa Mshita',
        'Tembo the Elephant' => 'Tembo',
        'Savanna Pup' => 'Mbwa wa Savana',
        'River Duck' => 'Bata wa Mtoni',
        'Cozy Hut' => 'Kibanda cha Joto',
        'Warm Sun' => 'Jua la Uchangamfu',
        'Wildflower' => 'Ua la Pori',
        _ => enName,
      };
    }
    if (lang == 'fr') {
      return switch (enName) {
        'Kibo the Lion' => 'Kibo le Lion',
        'Acacia Tree' => 'Acacia',
        'Tembo the Elephant' => 'Tembo l’Éléphant',
        'Savanna Pup' => 'Chiot de la Savane',
        'River Duck' => 'Canard de Rivière',
        'Cozy Hut' => 'Case Douillette',
        'Warm Sun' => 'Soleil Chaud',
        'Wildflower' => 'Fleur Sauvage',
        _ => enName,
      };
    }
    return enName;
  }

  @override
  void initState() {
    super.initState();
    _narration = ref.read(narrationProvider.notifier);
    final childId = ref.read(activeChildProvider)?.id;
    _loadedChildId = childId;
    _placed = _loadFor(childId);
  }

  @override
  void dispose() {
    unawaited(_narration.stop());
    super.dispose();
  }

  List<HabitatItem> _loadFor(String? childId) {
    try {
      final store = ref.read(offlineStoreProvider);
      var raw = store.getCustomSetting(_scopedKey(childId));
      if ((raw == null || raw.isEmpty) &&
          childId != null &&
          store.children.length <= 1) {
        // Migrate or fall back to legacy global key in single-child households.
        raw = store.getCustomSetting(_storageKey);
      }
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
      final child = ref.read(activeChildProvider);
      final encoded = [for (final item in _placed.take(60)) item.toJson()];
      final jsonStr = jsonEncode(encoded);
      unawaited(store.setCustomSetting(_scopedKey(child?.id), jsonStr));
      if (child == null || store.children.length <= 1) {
        unawaited(store.setCustomSetting(_storageKey, jsonStr));
      }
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
    final lang = ref.read(localeProvider).languageCode;
    if (chosen.$3 > 0 && child != null) {
      final ok = await store.spendCoins(child.id, chosen.$3);
      if (!ok) {
        if (!mounted) return;
        final msg = switch (lang) {
          'sw' => 'Unahitaji sarafu ${chosen.$3}!',
          'fr' => 'Il faut ${chosen.$3} pièces !',
          _ => 'Need ${chosen.$3} coins!',
        };
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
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
            _localizedItemName(item.name, lang),
            lang,
            style: SpeakStyle.cheer,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeChildId = ref.watch(activeChildProvider)?.id;
    if (activeChildId != _loadedChildId) {
      _loadedChildId = activeChildId;
      _placed = _loadFor(activeChildId);
    }
    final coins = ref.watch(coinsProvider);
    final lang = ref.watch(localeProvider).languageCode;
    final screenTitle = switch (lang) {
      'sw' => 'Makazi ya Savana',
      'fr' => 'Habitat de la Savane',
      _ => 'Savanna Habitat',
    };
    final freeLabel = switch (lang) {
      'sw' => 'Bure',
      'fr' => 'Gratuit',
      _ => 'Free',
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
          screenTitle,
          style: const TextStyle(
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
                    item.$3 == 0
                        ? '${item.$1} $freeLabel'
                        : '${item.$1} ${item.$3}🪙',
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
                switch (lang) {
                  'sw' =>
                    'Gusa savana hapa chini kuweka ${_localizedItemName(_selected!.$2, lang)}!',
                  'fr' =>
                    'Touche la savane ci-dessous pour placer ${_localizedItemName(_selected!.$2, lang)} !',
                  _ => 'Tap the savanna below to place ${_selected!.$2}!',
                },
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
