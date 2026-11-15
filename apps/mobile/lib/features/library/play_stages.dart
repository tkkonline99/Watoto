/// The interactive stages a lesson step can be played as.
///
/// One widget per [StepMechanic]: tap, count, drag, choose, type a number,
/// build an array, or read an explanation. Each is a leaf — it takes a plan and
/// some callbacks and knows nothing about lessons, progress or XP — which is
/// what lets the lesson player stay a dispatcher rather than a 3,000-line file.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/illustrated_art.dart';
import '../../l10n/gen/app_localizations.dart';
import 'circuit_figures.dart';
import 'content_lexicon.dart';
import 'option_photos.dart';
import 'option_words.dart';
import 'play_stage_circuit.dart';
import 'play_stage_code.dart';
import 'step_motion.dart';
import 'step_play.dart';

class DivisionWorkspace extends StatelessWidget {
  const DivisionWorkspace({
    super.key,
    required this.workspace,
    this.filledDigit,
  });

  final MathWorkspace workspace;
  final int? filledDigit;

  @override
  Widget build(BuildContext context) {
    final divStr = '${workspace.dividend}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: WatotoColors.deep.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // Quotient line
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const SizedBox(width: 36),
              ...List.generate(divStr.length, (i) {
                final show = filledDigit != null && i == 0;
                return Container(
                  width: 28,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: WatotoColors.deep.withValues(alpha: 0.25),
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    show ? '$filledDigit' : '',
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w900,
                      color: WatotoColors.mango,
                    ),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${workspace.divisor}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: WatotoColors.deep,
                ),
              ),
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
                decoration: const BoxDecoration(
                  border: Border(
                    left: BorderSide(color: WatotoColors.deep, width: 3),
                    top: BorderSide(color: WatotoColors.deep, width: 3),
                  ),
                ),
                child: Text(
                  divStr,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: WatotoColors.deep,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Routes a [StepPlayPlan] to the matching fun mechanic.
class SmartInteractionStage extends StatelessWidget {
  const SmartInteractionStage({
    super.key,
    this.prompt,
    required this.plan,
    required this.emoji,
    required this.onCompleted,
    required this.onTapSound,
    required this.onWrong,
    required this.done,
    this.choice,
  });

  final StepPlayPlan plan;

  /// The localized instruction for this step, already resolved by the view.
  /// The plan's own hint is English — using it here would put an English line
  /// under a Swahili caption.
  final String? prompt;
  final String emoji;
  final void Function({int? answer}) onCompleted;
  final VoidCallback onTapSound;
  final VoidCallback onWrong;
  final bool done;
  final ChoicePlan? choice;

  @override
  Widget build(BuildContext context) {
    if (choice != null) {
      return ChoiceStage(
        plan: choice!,
        onCompleted: () => onCompleted(),
      );
    }
    return switch (plan.mechanic) {
      StepMechanic.numberAnswer => NumberAnswerStage(
          plan: plan,
          done: done,
          onCorrect: (n) => onCompleted(answer: n),
          onWrong: onWrong,
        ),
      StepMechanic.buildArray => ArrayBuildStage(
          rows: plan.rows,
          cols: plan.cols,
          onCompleted: () => onCompleted(answer: plan.answer),
        ),
      StepMechanic.codeRun => KidCodeStage(
          plan: plan,
          onCompleted: () => onCompleted(),
          onTapSound: onTapSound,
        ),
      StepMechanic.buildCircuit => CircuitBuildStage(
          gap: plan.circuitMode == 'gap',
          onCompleted: () => onCompleted(),
          onTapSound: onTapSound,
        ),
      StepMechanic.explain => ExplainStage(
          emoji: emoji,
          prompt: prompt,
          onCompleted: () => onCompleted(),
        ),
      StepMechanic.celebrate => TapStage(
          emoji: emoji,
          prompt: prompt,
          onCompleted: () => onCompleted(),
        ),
      StepMechanic.count => CountStage(
          emoji: emoji,
          prompt: prompt,
          count: plan.count,
          onCompleted: () => onCompleted(),
          onTapSound: onTapSound,
        ),
      StepMechanic.drag => DragStage(
          emoji: emoji,
          prompt: prompt,
          dragMode: plan.dragMode,
          traceTarget: plan.traceTarget,
          onCompleted: () => onCompleted(),
        ),
      StepMechanic.tap || StepMechanic.multiChoice => TapStage(
          emoji: emoji,
          prompt: prompt,
          onCompleted: () => onCompleted(),
        ),
    };
  }
}

/// Big digit buttons or a mini pad — never a dead "write it" prompt.
class NumberAnswerStage extends StatefulWidget {
  const NumberAnswerStage({
    super.key,
    required this.plan,
    required this.onCorrect,
    required this.onWrong,
    required this.done,
  });

  final StepPlayPlan plan;
  final void Function(int answer) onCorrect;
  final VoidCallback onWrong;
  final bool done;

  @override
  State<NumberAnswerStage> createState() => NumberAnswerStageState();
}

class NumberAnswerStageState extends State<NumberAnswerStage> {
  String _buf = '';
  int? _wrongFlash;

  void _pickDigit(int d) {
    if (widget.done) return;
    final answer = widget.plan.answer;
    if (answer == null) return;

    // Choice mode (big buttons with pre-made options).
    if (widget.plan.choices.isNotEmpty) {
      if (d == answer) {
        HapticFeedback.lightImpact();
        widget.onCorrect(d);
      } else {
        setState(() => _wrongFlash = d);
        HapticFeedback.heavyImpact();
        widget.onWrong();
        Timer(const Duration(milliseconds: 400), () {
          if (mounted) setState(() => _wrongFlash = null);
        });
      }
      return;
    }

    // Pad mode — build multi-digit then check.
    final next = _buf.length < 3 ? '$_buf$d' : _buf;
    setState(() => _buf = next);
    final typed = int.tryParse(_buf);
    if (typed == null) return;
    final target = '$answer';
    if (typed == answer) {
      HapticFeedback.lightImpact();
      widget.onCorrect(typed);
      return;
    }
    // Not a prefix of the answer, or already as long as the answer → reset.
    // (Avoids the stuck "typed 1, answer is 21" dead-end.)
    final isPrefix = target.startsWith(_buf);
    if (!isPrefix || _buf.length >= target.length) {
      HapticFeedback.heavyImpact();
      widget.onWrong();
      Timer(const Duration(milliseconds: 350), () {
        if (mounted) setState(() => _buf = '');
      });
    }
  }

  void _backspace() {
    if (widget.done || _buf.isEmpty) return;
    setState(() => _buf = _buf.substring(0, _buf.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final answer = widget.plan.answer ?? 0;
    final useChoices = widget.plan.choices.isNotEmpty;

    if (useChoices) {
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: [
          for (final c in widget.plan.choices)
            DigitChip(
              label: c,
              highlight: widget.done && c == '$answer',
              wrong: _wrongFlash != null && c == '$_wrongFlash',
              onTap: widget.done ? null : () => _pickDigit(int.parse(c)),
            ),
        ],
      );
    }

    return Column(
      children: [
        Container(
          width: 120,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: WatotoColors.sky.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            _buf.isEmpty ? '·' : _buf,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w900,
              color: WatotoColors.deep,
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final row in [
          [1, 2, 3],
          [4, 5, 6],
          [7, 8, 9],
          [-1, 0, -2], // -1 spacer visual, -2 backspace
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final d in row)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: d == -1
                        ? const SizedBox(width: 64)
                        : d == -2
                            ? DigitChip(
                                label: '⌫',
                                onTap: widget.done ? null : _backspace,
                              )
                            : DigitChip(
                                label: '$d',
                                onTap:
                                    widget.done ? null : () => _pickDigit(d),
                              ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class DigitChip extends StatelessWidget {
  const DigitChip({
    super.key,
    required this.label,
    this.onTap,
    this.highlight = false,
    this.wrong = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool highlight;
  final bool wrong;

  @override
  Widget build(BuildContext context) {
    final bg = highlight
        ? WatotoColors.leaf
        : wrong
            ? WatotoColors.berry
            : WatotoColors.sky;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 64,
          height: 64,
          child: Center(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap empty cells to fill an m×n array — multiplication made tactile.
class ArrayBuildStage extends StatefulWidget {
  const ArrayBuildStage({
    super.key,
    required this.rows,
    required this.cols,
    required this.onCompleted,
  });

  final int rows;
  final int cols;
  final VoidCallback onCompleted;

  @override
  State<ArrayBuildStage> createState() => ArrayBuildStageState();
}

class ArrayBuildStageState extends State<ArrayBuildStage> {
  late final List<bool> _filled =
      List.filled(widget.rows * widget.cols, false);

  void _tap(int i) {
    if (_filled[i]) return;
    setState(() => _filled[i] = true);
    HapticFeedback.selectionClick();
    if (_filled.every((f) => f)) {
      HapticFeedback.lightImpact();
      widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _filled.where((f) => f).length;
    final total = widget.rows * widget.cols;
    return Column(
      children: [
        Text(
          '$n / $total',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: WatotoColors.mango,
          ),
        ),
        const SizedBox(height: 10),
        for (var r = 0; r < widget.rows; r++)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var c = 0; c < widget.cols; c++)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: GestureDetector(
                    onTap: () => _tap(r * widget.cols + c),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: _filled[r * widget.cols + c]
                            ? WatotoColors.mango
                            : WatotoColors.sky.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: WatotoColors.deep.withValues(alpha: 0.15),
                        ),
                      ),
                      child: _filled[r * widget.cols + c]
                          ? const Icon(Icons.circle, size: 16, color: Colors.white)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class ChoiceStage extends StatefulWidget {
  const ChoiceStage({
    super.key,
    required this.plan,
    required this.onCompleted,
    this.onWrong,
  });

  final ChoicePlan plan;
  final VoidCallback onCompleted;

  /// Fired on each new wrong pick, so callers can score first-attempt
  /// accuracy. The child is never blocked — they keep trying either way.
  final VoidCallback? onWrong;

  @override
  State<ChoiceStage> createState() => ChoiceStageState();
}

class ChoiceStageState extends State<ChoiceStage> {
  final _wrong = <int>{};
  bool _done = false;

  void _pick(int i) {
    if (_done) return;
    if (i == widget.plan.targetIndex) {
      setState(() => _done = true);
      HapticFeedback.lightImpact();
      widget.onCompleted();
    } else if (_wrong.add(i)) {
      setState(() {});
      widget.onWrong?.call();
      HapticFeedback.heavyImpact();
    }
  }

  /// The name written on an option, or null when the option is its own name.
  ///
  /// Authored choices arrive already localized, so their own word is the
  /// caption. Lexicon-staged ones carry an English key, which [optionLabel]
  /// translates — and deliberately declines to translate for the nonsense of a
  /// reading minimal pair, where there is nothing to name.
  String? _labelFor(ChoiceOption option, String lang) {
    if (option.figure != null || option.hero != null) return option.word;
    return optionLabel(option.word, lang);
  }

  /// What one option looks like.
  ///
  /// Three interiors in one card. A picture gets its name written beside it,
  /// because three bare emoji told the child nothing about what they were
  /// choosing between — 🧑 😠 😊 on a first-words lesson is a guess, not a
  /// question. A drawn diagram keeps its caption underneath, since shrinking
  /// one into a 60dp disc would hide the very difference it asks about. And an
  /// option that *is* its word — a quiz answer, 'cap' against 'cape' — stays
  /// centred text, with nothing to caption it with.
  Widget _optionChild(ChoiceOption option, String lang) {
    if (option.figure case final figure?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircuitFigureView(figure: figure),
          const SizedBox(height: 8),
          Text(
            option.word,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: WatotoColors.deep,
            ),
          ),
        ],
      );
    }

    final label = _labelFor(option, lang);
    if (option.isPictorial) {
      final glyph = option.hero ?? option.emoji;
      // No name for this picture in this language: show it alone rather than
      // captioning it in English.
      if (label == null) {
        return Text(glyph, style: const TextStyle(fontSize: 48));
      }
      return Row(
        children: [
          AnswerPictureDisc(
            glyph: glyph,
            photoAsset: optionPhotoAsset(option.word),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(label, style: answerLabelStyle)),
        ],
      );
    }

    return Text(
      option.emoji,
      textAlign: TextAlign.center,
      style: isWordOption(option.emoji)
          ? const TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            )
          : const TextStyle(fontSize: 48),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The two-letter app language. Taken from the localizations rather than
    // plumbed down from the player because every caller already builds one,
    // and a stage that has to be handed its locale is a stage someone will
    // eventually forget to hand it to.
    final lang = l10n.localeName.split('_').first;
    return Column(
      children: [
        Wrap(
          spacing: 14,
          runSpacing: 14,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < widget.plan.options.length; i++)
              Semantics(
                button: true,
                // The reader announces what the card says, so a Swahili child
                // hears "Mtu mzima", not the lexicon's English key.
                label: _labelFor(widget.plan.options[i], lang) ??
                    widget.plan.options[i].word,
                child: GestureDetector(
                  onTap: () => _pick(i),
                  // The option's word is the Semantics label above; the glyph inside
                  // is how it looks. Excluded here, not on the Semantics, so the
                  // GestureDetector keeps the tap action a reader activates.
                  child: ExcludeSemantics(
                    child: AnimatedScale(
                      scale: _done && i == widget.plan.targetIndex
                          ? 1.2
                          : (_wrong.contains(i) ? 0.85 : 1.0),
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutBack,
                      child: AnimatedOpacity(
                        opacity:
                            _wrong.contains(i) ||
                                (_done && i != widget.plan.targetIndex)
                            ? 0.35
                            : 1.0,
                        duration: const Duration(milliseconds: 180),
                        child: Container(
                          constraints: BoxConstraints(
                            minWidth: 92,
                            minHeight: 92,
                            // A diagram needs room to be read; a glyph does
                            // not, and stretching every option to fit one
                            // would leave a wall of white space.
                            maxWidth: widget.plan.options[i].figure != null
                                ? 220
                                : double.infinity,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          alignment: Alignment.center,
                          decoration: answerCardDecoration(
                            highlight: _done && i == widget.plan.targetIndex,
                          ),
                          child: _optionChild(widget.plan.options[i], lang),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_wrong.isNotEmpty && !_done) ...[
          const SizedBox(height: 12),
          Text(
            l10n.tryAgain,
            style: const TextStyle(fontSize: 15, color: WatotoColors.berry),
          ),
        ],
      ],
    );
  }
}

/// The picture half of a labelled option: the glyph on a soft disc, so the
/// answer reads as one object rather than an emoji floating in a white card.
///
/// Sized to match the stage's own token disc in visual_stage.dart, scaled down
/// — the same shape at the same tint, so a picture the child saw on the stage
/// is recognisably the same picture when it turns up as an answer.
///
/// [size] shrinks for a quiz, which offers up to four answers and cannot spend
/// a lesson's height on each one.
///
/// A word with a bundled photograph (option_photos.dart) shows that instead of
/// the glyph, filling the disc. The glyph stays the fallback for everything
/// else and for a photo that will not load, so the disc is never empty.
class AnswerPictureDisc extends StatelessWidget {
  const AnswerPictureDisc({
    super.key,
    required this.glyph,
    this.photoAsset,
    this.size = 58,
  });

  final String glyph;
  final String? photoAsset;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyphChild = IllustratedGlyph(glyph: glyph, size: size * 0.72);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: WatotoColors.sun.withValues(alpha: 0.18),
      ),
      alignment: Alignment.center,
      child: photoAsset == null
          ? glyphChild
          : Image.asset(
              photoAsset!,
              width: size,
              height: size,
              // The crop already centres the animal; cover fills the circle so
              // there is no pale wedge between photo and rim.
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => glyphChild,
            ),
    );
  }
}

/// The card every answer sits on, wherever the question came from.
///
/// Lessons and quizzes used to disagree about what an answer looked like — a
/// white card with a picture on one screen, a flat blue pill on the next —
/// which made two halves of the same activity read as two different apps.
BoxDecoration answerCardDecoration({bool highlight = false}) => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: highlight
            ? WatotoColors.leaf
            : WatotoColors.sky.withValues(alpha: 0.25),
        width: 3,
      ),
      boxShadow: [
        BoxShadow(
          color: WatotoColors.deep.withValues(alpha: 0.08),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ],
    );

/// The name written on an answer card.
const answerLabelStyle = TextStyle(
  fontFamily: 'Baloo2',
  fontSize: 21,
  fontWeight: FontWeight.w800,
  height: 1.2,
  color: WatotoColors.deep,
);

/// A multi-letter alphabetic option is a word to read, not an emoji/symbol.
/// True for anything meant to be *read* — a word, a number, "80 and 12" — as
/// opposed to a single pictorial glyph.
bool isWordOption(String s) =>
    s.length > 1 && RegExp(r'[A-Za-z0-9]').hasMatch(s);

/// The stage's hero glyph. Breathes, because on most steps this *is* the
/// picture — the decorative slot above it is empty until per-step art exists.
///
/// Only the hero: the choice options render their own [Text] and stay still, so
/// a grid of answers does not shimmer while a child is trying to read it. The
/// swing is 9% and 9px at 88pt — clearly alive, while the glyph's centre stays
/// put so it is no harder to hit; reduce-motion stops it entirely.
Widget bigEmoji(String emoji) => BreathingArt(
      child: Text(emoji, style: const TextStyle(fontSize: 88)),
    );


class ExplainStage extends StatelessWidget {
  const ExplainStage({
    super.key,
    required this.emoji,
    required this.onCompleted,
    this.prompt,
  });
  final String emoji;
  final VoidCallback onCompleted;

  /// Button label when the step asks for something specific ("Think… then tap
  /// to check!"). Plain exposition just says "Got it!".
  final String? prompt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        ExcludeSemantics(child: bigEmoji(emoji)),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: onCompleted,
          child: Text(prompt ?? l10n.gotIt),
        ),
      ],
    );
  }
}

/// Tap the big picture to make it pop — bounce + stars so plain taps still feel fun.
class TapStage extends StatefulWidget {
  const TapStage({
    super.key,
    required this.emoji,
    required this.onCompleted,
    this.prompt,
  });
  final String emoji;
  final VoidCallback onCompleted;

  /// What the child is being asked to do, from the step plan ("Tap the little
  /// a!", "Shake it — then tap!"). Falls back to the generic invitation only
  /// when the step named nothing.
  final String? prompt;
  @override
  State<TapStage> createState() => TapStageState();
}

class TapStageState extends State<TapStage> {
  bool _done = false;

  void _tap() {
    if (_done) return;
    setState(() => _done = true);
    HapticFeedback.lightImpact();
    widget.onCompleted();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final prompt = widget.prompt;
    return Column(
      children: [
        Semantics(
          button: true,
          // Screen readers still need a name for the target even when the
          // caption above carries the visible instruction.
          label: prompt ?? l10n.tapEachPrompt,
          child: GestureDetector(
            onTap: _tap,
            // Decoration only below this point — the prompt is the label above.
            child: ExcludeSemantics(
              child: AnimatedScale(
                scale: _done ? 1.28 : 1.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutBack,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: (_done ? WatotoColors.leaf : WatotoColors.sun)
                            .withValues(alpha: 0.18),
                      ),
                    ),
                    bigEmoji(widget.emoji),
                    if (_done)
                      const Positioned(
                        top: 0,
                        right: 8,
                        child: Text('⭐', style: TextStyle(fontSize: 28)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_done || prompt != null) ...[
          const SizedBox(height: 12),
          Text(
            _done ? l10n.yesShort : prompt!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _done ? WatotoColors.leaf : WatotoColors.sky,
            ),
          ),
        ],
        if (SavannaRhythmPad.isMusicStep(widget.emoji, prompt)) ...[
          const SizedBox(height: 14),
          SavannaRhythmPad(onCompleted: _tap),
        ],
      ],
    );
  }
}

/// Interactive 4-bar African Marimba & Djembe rhythm pad for music/rhythm play.
class SavannaRhythmPad extends StatefulWidget {
  const SavannaRhythmPad({
    super.key,
    this.onCompleted,
    this.onNotePlayed,
    this.targetBeats = 3,
  });

  final VoidCallback? onCompleted;
  final void Function(int barIndex)? onNotePlayed;
  final int targetBeats;

  static bool isMusicStep(String emoji, String? prompt) {
    if (const {'🥁', '🎵', '🎶', '🪇', '🎺', '🎸'}.contains(emoji)) {
      return true;
    }
    if (prompt == null) return false;
    final lower = prompt.toLowerCase();
    return lower.contains('drum') ||
        lower.contains('rhythm') ||
        lower.contains('marimba') ||
        lower.contains('ngoma') ||
        lower.contains('tambour');
  }

  @override
  State<SavannaRhythmPad> createState() => _SavannaRhythmPadState();
}

class _SavannaRhythmPadState extends State<SavannaRhythmPad> {
  static const _bars = <({String icon, String note, Color color})>[
    (icon: '🥁', note: 'Do', color: Color(0xFFEE6C5A)),
    (icon: '🎶', note: 'Re', color: WatotoColors.mango),
    (icon: '🎵', note: 'Mi', color: WatotoColors.leaf),
    (icon: '✨', note: 'Sol', color: WatotoColors.sky),
  ];

  int? _activeBar;
  int _beatsPlayed = 0;

  void _tapBar(int index) {
    HapticFeedback.lightImpact();
    setState(() {
      _activeBar = index;
      _beatsPlayed++;
    });
    widget.onNotePlayed?.call(index);
    if (_beatsPlayed >= widget.targetBeats) {
      widget.onCompleted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Row(
        key: const ValueKey('savanna-rhythm-pad'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _bars.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: GestureDetector(
                key: ValueKey('marimba-bar-$i'),
                onTap: () => _tapBar(i),
                child: AnimatedScale(
                  scale: _activeBar == i ? 1.16 : 1.0,
                  duration: const Duration(milliseconds: 140),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 60,
                    height: 68,
                    decoration: BoxDecoration(
                      color: _activeBar == i
                          ? _bars[i].color
                          : _bars[i].color.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _bars[i].color,
                        width: 2.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RichText(
                          text: TextSpan(
                            text: _bars[i].icon,
                            style: const TextStyle(fontSize: 22),
                          ),
                        ),
                        const SizedBox(height: 2),
                        RichText(
                          text: TextSpan(
                            text: _bars[i].note,
                            style: TextStyle(
                              fontFamily: 'Baloo2',
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: _activeBar == i
                                  ? Colors.white
                                  : WatotoColors.deep,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Tap every object to count it — the `tap-to-count` / number family.
class CountStage extends StatefulWidget {
  const CountStage({
    super.key,
    required this.emoji,
    required this.count,
    required this.onCompleted,
    required this.onTapSound,
    this.prompt,
  });
  final String emoji;
  final String? prompt;
  final int count;
  final VoidCallback onCompleted;
  final VoidCallback onTapSound;
  @override
  State<CountStage> createState() => CountStageState();
}

class CountStageState extends State<CountStage> {
  late final List<bool> _counted = List.filled(widget.count, false);
  int get _n => _counted.where((c) => c).length;

  void _tap(int i) {
    if (_counted[i]) return;
    setState(() => _counted[i] = true);
    HapticFeedback.lightImpact();
    if (_n == widget.count) {
      widget.onCompleted(); // completion chime handled by the parent
    } else {
      widget.onTapSound();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      children: [
        Text(
          widget.prompt ?? l10n.tapEachPrompt,
          style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < widget.count; i++)
              Semantics(
                button: true,
                label: '${i + 1}',
                child: GestureDetector(
                  onTap: () => _tap(i),
                  // The item's number is the label; the emoji and its badge are decor.
                  child: ExcludeSemantics(
                    child: AnimatedScale(
                      scale: _counted[i] ? 1.2 : 1.0,
                      duration: const Duration(milliseconds: 150),
                      child: Badge(
                        isLabelVisible: _counted[i],
                        backgroundColor: WatotoColors.leaf,
                        label: Text(
                          '${_counted.take(i + 1).where((c) => c).length}',
                        ),
                        child: Text(
                          widget.emoji,
                          style: const TextStyle(fontSize: 56),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Interactive stage for the `drag` / `order` / `trace` family.
///
/// Renders one of three tactile sub-modes:
/// - `'trace'`: finger-tracing canvas with glowing stroke ink and star checkpoints.
/// - `'order'`: sequence-building rail (`1 → 2 → 3`).
/// - `'basket'`: classic drag-into-basket sorting.
///
/// All three sub-modes also complete on tap so the activity stays reachable for
/// screen-reader users and young toddlers.
class DragStage extends StatefulWidget {
  const DragStage({
    super.key,
    required this.emoji,
    required this.onCompleted,
    this.prompt,
    this.dragMode = 'basket',
    this.traceTarget,
  });
  final String emoji;
  final String? prompt;
  final String dragMode;
  final String? traceTarget;
  final VoidCallback onCompleted;
  @override
  State<DragStage> createState() => DragStageState();
}

class DragStageState extends State<DragStage> {
  bool _done = false;
  final List<Offset> _strokePoints = [];
  int _orderedCount = 0;

  void _finish() {
    if (_done) return;
    setState(() => _done = true);
    HapticFeedback.mediumImpact();
    widget.onCompleted();
  }

  void _onTracePanUpdate(DragUpdateDetails details) {
    if (_done) return;
    setState(() {
      _strokePoints.add(details.localPosition);
    });
    if (_strokePoints.length >= 10) {
      _finish();
    }
  }

  void _onOrderTapStep(int stepIdx) {
    if (_done) return;
    if (stepIdx == _orderedCount) {
      HapticFeedback.selectionClick();
      setState(() => _orderedCount++);
      if (_orderedCount >= 3) {
        _finish();
      }
    } else {
      // Tapping the main token or any chip when assisted still advances
      // gently for younger bands.
      HapticFeedback.selectionClick();
      setState(() => _orderedCount++);
      if (_orderedCount >= 3) {
        _finish();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (widget.dragMode == 'trace') {
      final glyph = widget.traceTarget ?? widget.emoji;
      final starsLit = _done
          ? 3
          : (_strokePoints.length ~/ 3).clamp(0, 3);
      return Column(
        children: [
          Text(
            widget.prompt ?? l10n.dragToBasket,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: ExcludeSemantics(
                    child: Icon(
                      i < starsLit ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: i < starsLit ? WatotoColors.sun : WatotoColors.sky,
                      size: 26,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(
            button: true,
            label: widget.prompt ?? l10n.dragToBasket,
            child: GestureDetector(
              onTap: _finish,
              onPanUpdate: _onTracePanUpdate,
              onPanEnd: (_) {
                if (_strokePoints.isNotEmpty) _finish();
              },
              child: ExcludeSemantics(
                child: Container(
                  key: const ValueKey('trace-canvas-pad'),
                  width: 180,
                  height: 160,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: _done
                          ? WatotoColors.leaf
                          : WatotoColors.mango.withValues(alpha: 0.45),
                      width: 3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: WatotoColors.deep.withValues(alpha: 0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: _done ? 1.0 : 0.35,
                        child: Text(
                          glyph,
                          style: const TextStyle(
                            fontFamily: 'Baloo2',
                            fontSize: 84,
                            fontWeight: FontWeight.w900,
                            color: WatotoColors.deep,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _TraceStrokePainter(
                            points: List<Offset>.of(_strokePoints),
                            done: _done,
                          ),
                        ),
                      ),
                      if (_done)
                        const Positioned(
                          top: 8,
                          right: 10,
                          child: Text('✅', style: TextStyle(fontSize: 26)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (widget.dragMode == 'order') {
      return Column(
        children: [
          Text(
            widget.prompt ?? l10n.dragToBasket,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
          ),
          const SizedBox(height: 14),
          Semantics(
            button: true,
            label: widget.prompt ?? l10n.dragToBasket,
            child: GestureDetector(
              onTap: _finish,
              child: ExcludeSemantics(
                child: Row(
                  key: const ValueKey('order-sequence-rail'),
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: GestureDetector(
                          onTap: () => _onOrderTapStep(i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 76,
                            height: 88,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: (_done || i < _orderedCount)
                                  ? WatotoColors.leaf.withValues(alpha: 0.18)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: (_done || i < _orderedCount)
                                    ? WatotoColors.leaf
                                    : WatotoColors.sky.withValues(alpha: 0.35),
                                width: 3,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    widget.emoji,
                                    style: TextStyle(
                                      fontSize: 20 + (i * 5).toDouble(),
                                    ),
                                  ),
                                  Text(
                                    '${i + 1}',
                                    style: const TextStyle(
                                      fontFamily: 'Baloo2',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: WatotoColors.deep,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Text(
          widget.prompt ?? l10n.dragToBasket,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
        ),
        const SizedBox(height: 16),
        if (!_done)
          Semantics(
            button: true,
            label: l10n.dragToBasket,
            child: Draggable<int>(
              data: 1,
              feedback: bigEmoji(widget.emoji),
              childWhenDragging: Opacity(
                opacity: 0.3,
                child: bigEmoji(widget.emoji),
              ),
              // Tap also completes, so the step is doable without a drag.
              child: GestureDetector(
                onTap: _finish,
                // The basket instruction is the label above; this is the token.
                child: ExcludeSemantics(
                  child: bigEmoji(widget.emoji),
                ),
              ),
            ),
          ),
        const SizedBox(height: 24),
        DragTarget<int>(
          onAcceptWithDetails: (_) => _finish(),
          builder: (context, candidate, rejected) => Container(
            width: 120,
            height: 88,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: WatotoColors.sky.withValues(
                alpha: candidate.isNotEmpty ? 0.3 : 0.12,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              _done ? '✅' : '🎯',
              style: const TextStyle(fontSize: 44),
            ),
          ),
        ),
      ],
    );
  }
}

class _TraceStrokePainter extends CustomPainter {
  const _TraceStrokePainter({required this.points, required this.done});

  final List<Offset> points;
  final bool done;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final paint = Paint()
      ..color = done ? WatotoColors.leaf : WatotoColors.mango
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TraceStrokePainter oldDelegate) =>
      oldDelegate.points.length != points.length || oldDelegate.done != done;
}
