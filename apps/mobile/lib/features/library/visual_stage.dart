/// Renders a declared [Visual] into the stage of the question skeleton
/// (docs/26 §26.3).
///
/// Three modes, one fallback. The fallback matters as much as the modes: for
/// content authored before the visual contract, and for any part whose mode
/// this build does not understand, the old `step_visuals.dart` ladder still
/// produces a glyph — so a stage is never empty, which §26.3 forbids.
///
/// A `slot` whose file is not bundled is the *normal* case, not an error:
/// 1,573 parts carry a brief for art nobody has drawn. Those render as the
/// striped placeholder carrying the brief text, so an unfinished asset looks
/// unfinished instead of silently resolving to something wrong. That is the
/// whole reason the mode exists.
library;

import 'package:flutter/material.dart';

import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';
import '../../core/widgets/stages/stage_scenes.dart';
import 'content_lexicon.dart';
import 'library_models.dart';
import 'option_photos.dart';

class VisualStage extends StatelessWidget {
  const VisualStage({
    super.key,
    required this.visual,
    required this.fallbackEmoji,
    this.data = const SceneData(),
  });

  final Visual? visual;

  /// What the step_visuals ladder produced — used when nothing was declared.
  final String fallbackEmoji;

  /// Numbers and text a scene needs to draw itself.
  final SceneData data;

  @override
  Widget build(BuildContext context) => switch (visual) {
        // A photographed word shows its photograph here too. `dog` is a token
        // visual on 28 parts, so without this a lesson would put a real dog in
        // the answers and 🐶 on the stage above them — the same animal, twice,
        // in two registers.
        TokenVisual(:final ref) => _TokenDisc(
            glyph: tokenGlyph(ref) ?? fallbackEmoji,
            photoAsset: optionPhotoAsset(ref),
          ),
        SceneVisual(:final ref, :final alt) =>
          buildScene(
                ref,
                data: ref == 'counting.array'
                    ? _enrichCountingScene(data, alt)
                    : data,
              ) ??
              _TokenDisc(glyph: fallbackEmoji),
        SlotVisual(:final assetPath, :final alt) =>
          _Slot(path: assetPath, brief: alt),
        _ => _TokenDisc(glyph: fallbackEmoji),
      };
}

/// A vetted glyph on a tinted disc, 150dp (§26.3) — or the word's photograph,
/// where one is bundled. The glyph remains the fallback, so the stage still
/// cannot be empty.
class _TokenDisc extends StatelessWidget {
  const _TokenDisc({required this.glyph, this.photoAsset});

  final String glyph;
  final String? photoAsset;

  @override
  Widget build(BuildContext context) {
    final glyphChild = IllustratedGlyph(glyph: glyph, size: 112);
    return Container(
      width: 156,
      height: 156,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            Colors.white,
            WatotoColors.sun.withValues(alpha: 0.24),
          ],
          radius: 0.85,
        ),
        border: Border.all(
          color: WatotoColors.sun.withValues(alpha: 0.55),
          width: 3,
        ),
        boxShadow: [
          BoxShadow(
            color: WatotoColors.deep.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: photoAsset == null
          ? glyphChild
          : Image.asset(
              photoAsset!,
              width: 156,
              height: 156,
              cacheWidth: (156 * MediaQuery.devicePixelRatioOf(context)).round().clamp(156, 512),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => glyphChild,
            ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({required this.path, required this.brief});

  final String path;
  final String brief;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Image.asset(
      path,
      cacheWidth: (260 * dpr).round().clamp(256, 512),
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => StripedPlaceholder(brief: brief),
    );
  }
}

/// The framed brief for art that has not been drawn yet.
///
/// Deliberately plain and deliberately visible. It carries the brief so the
/// screen is still usable — the alt text describes what the picture would show
/// — and so anyone looking at the app can see exactly what is outstanding.
class StripedPlaceholder extends StatelessWidget {
  const StripedPlaceholder({super.key, required this.brief});

  final String brief;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _StripePainter(),
        child: Container(
          width: double.infinity,
          height: double.infinity,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          child: Text(
            brief,
            textAlign: TextAlign.center,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              fontWeight: FontWeight.w700,
              color: WatotoColors.deep.withValues(alpha: 0.75),
            ),
          ),
        ),
      );
}

class _StripePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = WatotoColors.cloud,
    );
    final stripe = Paint()
      ..color = WatotoColors.sun.withValues(alpha: 0.16)
      ..strokeWidth = 12;
    for (var x = -size.height; x < size.width; x += 26) {
      canvas.drawLine(
          Offset(x, size.height), Offset(x + size.height, 0), stripe);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

final _barMention = RegExp(
  r'\b([a-z]+)\s+bar\b[^0-9]{0,24}?(\d{1,3})\b',
  caseSensitive: false,
);

/// Enriches a `counting.array` [SceneData] with concrete animal/object glyphs
/// or comparison bars when the step/question discusses specific things.
SceneData _enrichCountingScene(SceneData data, String alt) {
  final text = data.text ?? '';
  final source = text.isNotEmpty ? text : alt;
  if (source.isEmpty) return data;

  // Prefer data.text for bar numbers so proceduralized prompts draw the live
  // numbers; fall back to alt when localized text uses non-English bar syntax.
  var barMatches = _barMention.allMatches(text).toList();
  if (barMatches.length < 2 && alt.isNotEmpty) {
    barMatches = _barMention.allMatches(alt).toList();
  }
  if (barMatches.length >= 2) {
    final bars = <BarDatum>[];
    for (final m in barMatches) {
      final word = m.group(1)!.toLowerCase();
      final val = int.tryParse(m.group(2)!);
      if (val == null || val <= 0) continue;
      final glyph =
          lexiconLookup(word)?.emoji ?? illustrationFor(word) ?? '📊';
      bars.add((label: word, glyph: glyph, value: val));
    }
    if (bars.length >= 2) {
      return SceneData(
        count: data.count,
        rows: data.rows,
        cols: data.cols,
        text: data.text,
        bars: bars,
      );
    }
  }

  final glyph = _concreteGlyphFor(source) ??
      (data.text != null ? _concreteGlyphFor(data.text!) : null);
  if (glyph != null) {
    return SceneData(
      count: data.count,
      rows: data.rows,
      cols: data.cols,
      text: data.text,
      itemGlyph: glyph,
    );
  }
  return data;
}

String? _concreteGlyphFor(String text) {
  final entry = lexiconEntryFor(text);
  if (entry != null && entry.category != lexDigitCategory) {
    return entry.emoji;
  }
  // Check singular forms of plural nouns like "balls", "kittens", "ducks".
  for (final m in RegExp(r'\b([a-z]{3,})s\b', caseSensitive: false)
      .allMatches(text)) {
    final singular = m.group(1)!.toLowerCase();
    final e = lexiconLookup(singular);
    if (e != null && e.category != lexDigitCategory) {
      return e.emoji;
    }
  }
  return null;
}
