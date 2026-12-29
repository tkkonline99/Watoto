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
    this.narration,
    this.sourceNarration,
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

  /// Localized step narration (for contextual writing/typing/tracing inputs).
  final String? narration;

  /// Canonical English narration (for locale-independent mechanic signals).
  final String? sourceNarration;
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
      StepMechanic.celebrate => CelebrateStage(
          emoji: emoji,
          prompt: prompt,
          narration: narration,
          sourceNarration: sourceNarration,
          kind: plan.celebrateKind ?? 'takeaway',
          done: done,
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
          narration: narration,
          sourceNarration: sourceNarration,
          dragMode: plan.dragMode,
          traceTarget: plan.traceTarget,
          orderItems: plan.orderItems,
          placeTargetIndex: plan.placeTargetIndex,
          dragItemLabel: plan.dragItemLabel,
          dragTargetLabel: plan.dragTargetLabel,
          sortPlan: plan.sortPlan,
          targetNumber: plan.answer,
          writeSeedText: plan.writeSeedText,
          onWrong: onWrong,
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
  final TextEditingController _padController = TextEditingController();

  @override
  void dispose() {
    _padController.dispose();
    super.dispose();
  }

  void _syncPadText(String next) {
    _buf = next;
    if (_padController.text != next) {
      _padController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    }
  }

  void _evaluateBuffer() {
    final answer = widget.plan.answer;
    if (answer == null || _buf.isEmpty) return;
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
        if (mounted) {
          setState(() => _syncPadText(''));
        }
      });
    }
  }

  void _onKeyboardTyped(String raw) {
    if (widget.done) return;
    final digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
    final clipped =
        digitsOnly.length > 3 ? digitsOnly.substring(0, 3) : digitsOnly;
    setState(() => _syncPadText(clipped));
    _evaluateBuffer();
  }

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
    setState(() => _syncPadText(next));
    _evaluateBuffer();
  }

  void _backspace() {
    if (widget.done || _buf.isEmpty) return;
    setState(() => _syncPadText(_buf.substring(0, _buf.length - 1)));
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

    final lang = Localizations.localeOf(context).languageCode;
    final tapHint = switch (lang) {
      'sw' => 'Gusa hapa',
      'fr' => 'Touche ici',
      _ => 'Tap here',
    };

    return Column(
      children: [
        Container(
          width: 176,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: widget.done
                  ? WatotoColors.leaf
                  : WatotoColors.sky.withValues(alpha: 0.55),
              width: 2.5,
            ),
            boxShadow: [
              BoxShadow(
                color: WatotoColors.deep.withValues(alpha: 0.06),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: TextField(
            key: const ValueKey('number-answer-textfield'),
            controller: _padController,
            enabled: !widget.done,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(3),
            ],
            textAlign: TextAlign.center,
            onChanged: _onKeyboardTyped,
            style: const TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w900,
              color: WatotoColors.deep,
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: tapHint,
              hintStyle: TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: WatotoColors.sky.withValues(alpha: 0.7),
              ),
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
    this.badge,
    this.tintColor,
    this.repeatCount,
    this.glyphScale = 1.0,
  });

  final String glyph;
  final String? photoAsset;
  final double size;
  final String? badge;
  final Color? tintColor;
  final int? repeatCount;
  final double glyphScale;

  @override
  Widget build(BuildContext context) {
    final count = (repeatCount ?? 1).clamp(1, 6);
    final Widget innerContent;
    if (count > 1) {
      final miniSize = size * (count <= 2 ? 0.40 : (count <= 4 ? 0.34 : 0.28));
      innerContent = Padding(
        padding: EdgeInsets.all(size * 0.1),
        child: Wrap(
          spacing: 1.5,
          runSpacing: 1.5,
          alignment: WrapAlignment.center,
          runAlignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              IllustratedGlyph(glyph: glyph, size: miniSize),
          ],
        ),
      );
    } else {
      final scaledSize = size * 0.72 * glyphScale.clamp(0.45, 1.15);
      final glyphChild = IllustratedGlyph(glyph: glyph, size: scaledSize);
      innerContent = photoAsset == null
          ? glyphChild
          : Image.asset(
              photoAsset!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => glyphChild,
            );
    }

    final baseDiscColor = tintColor != null
        ? tintColor!.withValues(alpha: tintColor == WatotoColors.deep ? 0.82 : 0.24)
        : WatotoColors.sun.withValues(alpha: 0.2);

    final disc = Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: baseDiscColor,
        border: Border.all(
          color: (tintColor ?? WatotoColors.sun).withValues(alpha: 0.45),
          width: 1.8,
        ),
      ),
      alignment: Alignment.center,
      child: innerContent,
    );

    if (badge == null || badge!.isEmpty) return disc;
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          disc,
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: WatotoColors.deep.withValues(alpha: 0.14),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Text(
                badge!,
                style: TextStyle(fontSize: (size * 0.30).clamp(11.0, 17.0)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card every answer sits on, wherever the question came from.
///
/// Lessons and quizzes used to disagree about what an answer looked like — a
/// white card with a picture on one screen, a flat blue pill on the next —
/// which made two halves of the same activity read as two different apps.
BoxDecoration answerCardDecoration({
  bool highlight = false,
  bool wrong = false,
}) =>
    BoxDecoration(
      color: highlight
          ? const Color(0xFFF1FBF5)
          : wrong
              ? const Color(0xFFFFF4F1)
              : Colors.white,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(
        color: highlight
            ? WatotoColors.leaf
            : wrong
                ? WatotoColors.berry
                : WatotoColors.sky.withValues(alpha: 0.28),
        width: highlight || wrong ? 3.2 : 2.8,
      ),
      boxShadow: [
        BoxShadow(
          color: (highlight
                  ? WatotoColors.leaf
                  : wrong
                      ? WatotoColors.berry
                      : WatotoColors.deep)
              .withValues(alpha: highlight || wrong ? 0.16 : 0.08),
          blurRadius: 12,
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

/// Clear, honest completion stage for [StepMechanic.celebrate] steps:
/// off-screen challenges ("Sketch a three-part plan..."), real-world physical
/// breaks ("Wave back!"), and lesson wrap-up takeaways ("Every number you
/// write is tens and ones."). Replaces the ambiguous floating emoji circle
/// with an unmistakable pill badge and primary action button.
class CelebrateStage extends StatefulWidget {
  const CelebrateStage({
    super.key,
    required this.emoji,
    required this.onCompleted,
    this.prompt,
    this.narration,
    this.sourceNarration,
    this.kind = 'takeaway',
    this.done = false,
  });

  final String emoji;
  final String? prompt;
  final String? narration;
  final String? sourceNarration;
  final String kind; // 'offline' | 'physical' | 'action' | 'takeaway'
  final bool done;
  final VoidCallback onCompleted;

  @override
  State<CelebrateStage> createState() => _CelebrateStageState();
}

class _CelebrateStageState extends State<CelebrateStage> {
  late bool _done = widget.done;

  @override
  void didUpdateWidget(covariant CelebrateStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.done && !_done) _done = true;
  }

  void _complete() {
    if (_done) return;
    setState(() => _done = true);
    HapticFeedback.lightImpact();
    widget.onCompleted();
  }

  String _badgeLabel(String lang) => switch (widget.kind) {
        'offline' => switch (lang) {
            'sw' => '📝 Jaribu nje ya skrini',
            'fr' => '📝 Essaie hors écran',
            _ => '📝 Try it off-screen',
          },
        'physical' => switch (lang) {
            'sw' => '🙌 Fanya pamoja',
            'fr' => '🙌 À toi de jouer',
            _ => '🙌 Active break',
          },
        'action' => switch (lang) {
            'sw' => '✨ Gusa hapa',
            'fr' => '✨ Touche ici',
            _ => '✨ Try it',
          },
        _ => switch (lang) {
            'sw' => '⭐ Ulichojifunza',
            'fr' => '⭐ À retenir',
            _ => '⭐ Lesson takeaway',
          },
      };

  String _buttonLabel(String lang) {
    if (widget.kind == 'action' &&
        widget.prompt != null &&
        widget.prompt!.trim().isNotEmpty) {
      return widget.prompt!;
    }
    return switch (widget.kind) {
      'offline' => switch (lang) {
          'sw' => 'Sawa, nitajaribu!',
          'fr' => "Compris, j'essaie !",
          _ => "Got it — I'll try it!",
        },
      'physical' => switch (lang) {
          'sw' => 'Nimefanya! ⭐',
          'fr' => "C'est fait ! ⭐",
          _ => 'I did it! ⭐',
        },
      'action' => switch (lang) {
          'sw' => 'Gusa hapa!',
          'fr' => 'Touche ici !',
          _ => 'Tap to try!',
        },
      _ => switch (lang) {
          'sw' => 'Safi, nimeelewa! 🎉',
          'fr' => 'Super, compris ! 🎉',
          _ => 'Awesome, got it! 🎉',
        },
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final showSubtitle = widget.kind != 'action' &&
        widget.prompt != null &&
        widget.prompt!.trim().isNotEmpty;
    final wantsWriting = (widget.kind == 'offline' || widget.kind == 'action') &&
        (stepInvitesTyping(widget.sourceNarration ?? '') ||
            stepInvitesTyping(widget.narration ?? ''));

    return Column(
      key: ValueKey('celebrate-stage-${widget.kind}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: WatotoColors.sun.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: WatotoColors.mango.withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
          child: Text(
            _badgeLabel(lang),
            style: const TextStyle(
              fontFamily: 'Baloo2',
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: WatotoColors.deep,
            ),
          ),
        ),
        if (showSubtitle) ...[
          const SizedBox(height: 10),
          Text(
            widget.prompt!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: WatotoColors.sky,
            ),
          ),
        ],
        if (wantsWriting) ...[
          const SizedBox(height: 14),
          KidWritingPad(
            narration: widget.narration ?? widget.sourceNarration ?? '',
            sourceNarration: widget.sourceNarration ?? widget.narration ?? '',
            done: _done,
            onCompleted: _complete,
          ),
        ],
        const SizedBox(height: 14),
        if (_done)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            decoration: BoxDecoration(
              color: WatotoColors.leaf.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: WatotoColors.leaf, width: 2),
            ),
            child: Text(
              '✅ ${l10n.yesShort}',
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WatotoColors.leaf,
              ),
            ),
          )
        else
          FilledButton.icon(
            key: const ValueKey('celebrate-action-btn'),
            onPressed: _complete,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              textStyle: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            icon: Text(widget.emoji, style: const TextStyle(fontSize: 22)),
            label: Text(_buttonLabel(lang)),
          ),
        if (widget.kind == 'physical' &&
            SavannaRhythmPad.isMusicStep(widget.emoji, widget.prompt)) ...[
          const SizedBox(height: 14),
          SavannaRhythmPad(onCompleted: _complete),
        ],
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
    this.narration,
    this.sourceNarration,
    this.dragMode = 'basket',
    this.traceTarget,
    this.orderItems = const [],
    this.placeTargetIndex,
    this.dragItemLabel,
    this.dragTargetLabel,
    this.sortPlan,
    this.targetNumber,
    this.writeSeedText,
    this.onWrong,
  });
  final String emoji;
  final String? prompt;
  final String? narration;
  final String? sourceNarration;
  final String dragMode;
  final String? traceTarget;
  final List<String> orderItems;
  final int? placeTargetIndex;
  final String? dragItemLabel;
  final String? dragTargetLabel;
  final SortCategoryPlan? sortPlan;
  final int? targetNumber;
  final String? writeSeedText;
  final VoidCallback? onWrong;
  final VoidCallback onCompleted;
  @override
  State<DragStage> createState() => DragStageState();
}

class DragStageState extends State<DragStage> {
  bool _done = false;
  final List<Offset> _strokePoints = [];
  int _orderedCount = 0;
  int? _wrongFlash;
  final Set<int> _placedChipIndices = {};
  int _sortedCount = 0;
  final Map<int, List<String>> _sortedIntoBins = {};
  late List<String> _shuffledOrder;
  String? _customTraceLetter;
  final TextEditingController _traceLetterController = TextEditingController();
  final TextEditingController _spellingController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _shuffledOrder = _computeShuffledOrder(widget.orderItems);
  }

  @override
  void dispose() {
    _traceLetterController.dispose();
    _spellingController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DragStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderItems != widget.orderItems ||
        oldWidget.sortPlan != widget.sortPlan) {
      _shuffledOrder = _computeShuffledOrder(widget.orderItems);
      _orderedCount = 0;
      _placedChipIndices.clear();
      _sortedCount = 0;
      _sortedIntoBins.clear();
      _wrongFlash = null;
      _spellingController.clear();
    }
  }

  /// Deterministically scrambles [items] so the child actually has to order
  /// them, ensuring the initial presentation never equals the already-solved
  /// order when there are 2+ distinct items.
  static List<String> _computeShuffledOrder(List<String> items) {
    if (items.length < 2) return List<String>.of(items);
    final out = List<String>.of(items);
    var seed = items.join('|').hashCode & 0x7fffffff;
    for (var i = out.length - 1; i > 0; i--) {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      final j = seed % (i + 1);
      final tmp = out[i];
      out[i] = out[j];
      out[j] = tmp;
    }
    var same = true;
    for (var i = 0; i < out.length; i++) {
      if (out[i] != items[i]) {
        same = false;
        break;
      }
    }
    if (same) {
      final first = out.removeAt(0);
      out.add(first);
    }
    return out;
  }

  void _finish() {
    if (_done) return;
    setState(() => _done = true);
    HapticFeedback.mediumImpact();
    widget.onCompleted();
  }

  void _flashWrong(int idx) {
    setState(() => _wrongFlash = idx);
    HapticFeedback.heavyImpact();
    widget.onWrong?.call();
    Timer(const Duration(milliseconds: 450), () {
      if (mounted && _wrongFlash == idx) {
        setState(() => _wrongFlash = null);
      }
    });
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

  void _onLabeledOrderTap(int chipIdx, String label) {
    if (_done || _placedChipIndices.contains(chipIdx)) return;
    final expected = widget.orderItems[_orderedCount];
    if (label == expected) {
      HapticFeedback.selectionClick();
      setState(() {
        _placedChipIndices.add(chipIdx);
        _orderedCount++;
        _wrongFlash = null;
      });
      if (_orderedCount >= widget.orderItems.length) {
        _finish();
      }
    } else {
      _flashWrong(chipIdx);
    }
  }

  void _onPlaceAttempt(int slotIdx) {
    if (_done) return;
    final target = (widget.placeTargetIndex ?? 1).clamp(0, 2);
    if (slotIdx == target) {
      _finish();
    } else {
      _flashWrong(slotIdx);
    }
  }

  void _onSortAttempt(int binIdx) {
    final plan = widget.sortPlan;
    if (_done || plan == null || _sortedCount >= plan.items.length) return;
    final expectedBin = plan.answers[_sortedCount];
    if (binIdx == expectedBin) {
      HapticFeedback.selectionClick();
      final item = plan.items[_sortedCount];
      setState(() {
        _sortedIntoBins.putIfAbsent(binIdx, () => []).add(item);
        _sortedCount++;
        _wrongFlash = null;
      });
      if (_sortedCount >= plan.items.length) {
        _finish();
      }
    } else {
      _flashWrong(binIdx);
    }
  }

  List<String> _placeSlotLabels(String lang) => switch (lang) {
        'sw' => const ['Juu', 'Katikati', 'Mwisho'],
        'fr' => const ['Haut', 'Milieu', 'Fin'],
        _ => const ['Top', 'Middle', 'End'],
      };

  String _localizedPlacePrompt(String lang, int target) => switch (lang) {
        'sw' => switch (target) {
            0 => 'Vuta juu!',
            1 => 'Vuta katikati!',
            _ => 'Vuta mwishoni!',
          },
        'fr' => switch (target) {
            0 => 'Glisse en haut !',
            1 => 'Glisse au milieu !',
            _ => 'Glisse à la fin !',
          },
        _ => switch (target) {
            0 => 'Drag to the top!',
            1 => 'Drag to the middle!',
            _ => 'Drag to the end!',
          },
      };

  Widget _sortTokenCard(String label) => Container(
        key: const ValueKey('sort-active-token'),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: WatotoColors.mango.withValues(alpha: 0.75),
            width: 2.5,
          ),
          boxShadow: [
            BoxShadow(
              color: WatotoColors.deep.withValues(alpha: 0.08),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: 'Baloo2',
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: WatotoColors.deep,
          ),
        ),
      );

  Widget _draggableChip({bool forceCard = false}) {
    final hasLabel =
        widget.dragItemLabel != null && widget.dragItemLabel!.trim().isNotEmpty;
    if (!hasLabel && !forceCard) return bigEmoji(widget.emoji);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: WatotoColors.mango.withValues(alpha: 0.7),
          width: 2.5,
        ),
        boxShadow: [
          BoxShadow(
            color: WatotoColors.deep.withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.emoji, style: const TextStyle(fontSize: 28)),
          if (hasLabel) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.dragItemLabel!,
                style: const TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: WatotoColors.deep,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (widget.dragMode == 'write') {
      return KidWritingPad(
        narration: widget.narration ?? widget.sourceNarration ?? '',
        sourceNarration: widget.sourceNarration ?? widget.narration ?? '',
        seedText: widget.writeSeedText,
        done: _done,
        onCompleted: _finish,
      );
    }

    if (widget.dragMode == 'baseTen') {
      return BaseTenBuildStage(
        target: widget.targetNumber ?? 23,
        done: _done,
        onWrong: widget.onWrong,
        onCompleted: _finish,
      );
    }

    if (widget.dragMode == 'trace') {
      final combinedNarr =
          '${widget.sourceNarration ?? ''} ${widget.narration ?? ''}'
              .toLowerCase();
      final asksOwnLetter = widget.traceTarget == null &&
          (combinedNarr.contains('own name') ||
              combinedNarr.contains('first letter') ||
              combinedNarr.contains('herufi ya kwanza') ||
              combinedNarr.contains('première lettre'));
      final glyph = _customTraceLetter ??
          widget.traceTarget ??
          (asksOwnLetter ? 'A' : widget.emoji);
      final starsLit = _done
          ? 3
          : (_strokePoints.length ~/ 3).clamp(0, 3);
      final lang = Localizations.localeOf(context).languageCode;
      return Column(
        children: [
          Text(
            widget.prompt ?? l10n.dragToBasket,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
          ),
          if (asksOwnLetter) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: 240,
              child: TextField(
                key: const ValueKey('trace-own-letter-input'),
                controller: _traceLetterController,
                enabled: !_done,
                textCapitalization: TextCapitalization.characters,
                maxLength: 1,
                textAlign: TextAlign.center,
                onChanged: (val) {
                  final ch = val.trim();
                  if (ch.isNotEmpty) {
                    setState(() {
                      _customTraceLetter = ch.toUpperCase();
                      _strokePoints.clear();
                    });
                  }
                },
                style: const TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: WatotoColors.deep,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  prefixIcon: const Icon(
                    Icons.keyboard_rounded,
                    color: WatotoColors.sky,
                    size: 20,
                  ),
                  hintText: switch (lang) {
                    'sw' => 'Gusa hapa kuandika herufi…',
                    'fr' => 'Touche ici pour ta lettre…',
                    _ => 'Tap here to type your letter…',
                  },
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: WatotoColors.sky,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(
                      color: WatotoColors.sky.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ),
          ],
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

    if (widget.dragMode == 'sort' && widget.sortPlan != null) {
      final plan = widget.sortPlan!;
      final lang = Localizations.localeOf(context).languageCode;
      final heading = widget.prompt ??
          switch (lang) {
            'sw' => 'Panga kila kimoja kwenye kundi sahihi!',
            'fr' => 'Classe chaque élément dans le bon groupe !',
            _ => 'Sort each one into the right group!',
          };
      final currentItem =
          _sortedCount < plan.items.length ? plan.items[_sortedCount] : null;
      return Column(
        key: const ValueKey('sort-category-bins'),
        children: [
          Text(
            heading,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: WatotoColors.sky,
            ),
          ),
          const SizedBox(height: 12),
          if (currentItem != null) ...[
            Draggable<int>(
              data: _sortedCount,
              feedback: Material(
                color: Colors.transparent,
                child: _sortTokenCard(currentItem),
              ),
              childWhenDragging: Opacity(
                opacity: 0.35,
                child: _sortTokenCard(currentItem),
              ),
              child: _sortTokenCard(currentItem),
            ),
            const SizedBox(height: 6),
            Text(
              '${_sortedCount + 1} / ${plan.items.length}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: WatotoColors.sky,
              ),
            ),
            const SizedBox(height: 12),
          ],
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var b = 0; b < plan.bins.length; b++)
                DragTarget<int>(
                  onAcceptWithDetails: (_) => _onSortAttempt(b),
                  builder: (context, candidate, rejected) {
                    final placed = _sortedIntoBins[b] ?? const <String>[];
                    final isWrong = _wrongFlash == b;
                    final isHover = candidate.isNotEmpty;
                    final bg = _done
                        ? WatotoColors.leaf.withValues(alpha: 0.16)
                        : isWrong
                            ? WatotoColors.berry.withValues(alpha: 0.16)
                            : isHover
                                ? WatotoColors.sky.withValues(alpha: 0.22)
                                : Colors.white;
                    final border = _done
                        ? WatotoColors.leaf
                        : isWrong
                            ? WatotoColors.berry
                            : isHover
                                ? WatotoColors.sky
                                : WatotoColors.sky.withValues(alpha: 0.4);
                    return Semantics(
                      button: true,
                      label: plan.bins[b],
                      child: GestureDetector(
                        onTap: () => _onSortAttempt(b),
                        child: AnimatedContainer(
                          key: ValueKey('sort-bin-$b'),
                          duration: const Duration(milliseconds: 180),
                          constraints: const BoxConstraints(
                            minWidth: 124,
                            maxWidth: 168,
                            minHeight: 82,
                          ),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: border, width: 2.5),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                plan.bins[b],
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Baloo2',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: WatotoColors.deep,
                                ),
                              ),
                              if (placed.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                for (final p in placed)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      '✓ $p',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: WatotoColors.leaf,
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      );
    }

    if (widget.dragMode == 'place') {
      final lang = Localizations.localeOf(context).languageCode;
      final target = (widget.placeTargetIndex ?? 1).clamp(0, 2);
      final slots = _placeSlotLabels(lang);
      const slotIcons = ['⬆️', '↔️', '⬇️'];
      final heading = widget.prompt ?? _localizedPlacePrompt(lang, target);
      return Column(
        key: const ValueKey('place-position-stack'),
        children: [
          Text(
            heading,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: WatotoColors.sky,
            ),
          ),
          const SizedBox(height: 12),
          if (!_done) ...[
            Draggable<int>(
              data: 1,
              feedback: Material(
                color: Colors.transparent,
                child: _draggableChip(forceCard: true),
              ),
              childWhenDragging: Opacity(
                opacity: 0.35,
                child: _draggableChip(forceCard: true),
              ),
              child: _draggableChip(forceCard: true),
            ),
            const SizedBox(height: 14),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DragTarget<int>(
                      onAcceptWithDetails: (_) => _onPlaceAttempt(i),
                      builder: (context, candidate, rejected) {
                        final isSolvedSlot = _done && i == target;
                        final isWrong = _wrongFlash == i;
                        final isHover = candidate.isNotEmpty;
                        final bg = isSolvedSlot
                            ? WatotoColors.leaf.withValues(alpha: 0.18)
                            : isWrong
                                ? WatotoColors.berry.withValues(alpha: 0.16)
                                : isHover
                                    ? WatotoColors.sky.withValues(alpha: 0.22)
                                    : Colors.white;
                        final border = isSolvedSlot
                            ? WatotoColors.leaf
                            : isWrong
                                ? WatotoColors.berry
                                : isHover
                                    ? WatotoColors.sky
                                    : WatotoColors.sky.withValues(alpha: 0.35);
                        return Semantics(
                          button: true,
                          label: slots[i],
                          child: GestureDetector(
                            onTap: () => _onPlaceAttempt(i),
                            child: AnimatedContainer(
                              key: ValueKey('place-slot-$i'),
                              duration: const Duration(milliseconds: 180),
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: border, width: 2.5),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    isSolvedSlot ? '✅' : slotIcons[i],
                                    style: const TextStyle(fontSize: 20),
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      isSolvedSlot &&
                                              widget.dragItemLabel != null
                                          ? '${slots[i]} — ${widget.dragItemLabel}'
                                          : slots[i],
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontFamily: 'Baloo2',
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: WatotoColors.deep,
                                      ),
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
          ),
        ],
      );
    }

    if (widget.dragMode == 'order') {
      if (widget.orderItems.isNotEmpty) {
        final placed = widget.orderItems.take(_orderedCount).toList();
        final isSpellingWord = widget.orderItems.every(
          (s) => s.length <= 2 && RegExp(r'^[a-zA-Z\u00C0-\u024F]+$').hasMatch(s),
        );
        final targetWord = isSpellingWord ? widget.orderItems.join() : '';
        final lang = Localizations.localeOf(context).languageCode;
        return Column(
          children: [
            Text(
              widget.prompt ?? l10n.dragToBasket,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, color: WatotoColors.sky),
            ),
            const SizedBox(height: 12),
            Wrap(
              key: const ValueKey('order-sequence-rail'),
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < widget.orderItems.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: i < placed.length
                          ? WatotoColors.leaf.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: i < placed.length
                            ? WatotoColors.leaf
                            : WatotoColors.sky.withValues(alpha: 0.35),
                        width: 2,
                      ),
                    ),
                    child: Text(
                      isSpellingWord
                          ? (i < placed.length ? placed[i] : '_')
                          : (i < placed.length
                              ? '${i + 1}. ${placed[i]}'
                              : '${i + 1}. ___'),
                      style: TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: isSpellingWord ? 20 : 15,
                        fontWeight: FontWeight.w800,
                        color: i < placed.length
                            ? WatotoColors.deep
                            : WatotoColors.sky,
                      ),
                    ),
                  ),
              ],
            ),
            if (isSpellingWord && !_done) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: 250,
                child: TextField(
                  key: const ValueKey('spelling-type-input'),
                  controller: _spellingController,
                  textAlign: TextAlign.center,
                  autocorrect: false,
                  onChanged: (raw) {
                    if (_done) return;
                    final typed = raw.trim().toLowerCase();
                    final targetLower = targetWord.toLowerCase();
                    if (typed == targetLower) {
                      setState(() {
                        _orderedCount = widget.orderItems.length;
                        _placedChipIndices.addAll(
                          List<int>.generate(_shuffledOrder.length, (i) => i),
                        );
                      });
                      _finish();
                      return;
                    }
                    // Sync matching prefix slots live as they type!
                    var matchedSlots = 0;
                    var consumed = '';
                    final used = <int>{};
                    for (var s = 0; s < widget.orderItems.length; s++) {
                      final nextPart = widget.orderItems[s].toLowerCase();
                      if (typed.startsWith(consumed + nextPart)) {
                        consumed += nextPart;
                        matchedSlots++;
                        for (var c = 0; c < _shuffledOrder.length; c++) {
                          if (!used.contains(c) &&
                              _shuffledOrder[c].toLowerCase() == nextPart) {
                            used.add(c);
                            break;
                          }
                        }
                      } else {
                        break;
                      }
                    }
                    setState(() {
                      _orderedCount = matchedSlots;
                      _placedChipIndices
                        ..clear()
                        ..addAll(used);
                    });
                  },
                  style: const TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2,
                    color: WatotoColors.deep,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    prefixIcon: const Icon(
                      Icons.keyboard_rounded,
                      color: WatotoColors.sky,
                      size: 20,
                    ),
                    hintText: switch (lang) {
                      'sw' => 'Gusa hapa kuandika neno…',
                      'fr' => 'Touche ici pour écrire le mot…',
                      _ => 'Tap here to type the word…',
                    },
                    hintStyle: const TextStyle(
                      fontSize: 13,
                      letterSpacing: 0,
                      fontWeight: FontWeight.w700,
                      color: WatotoColors.sky,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                        color: WatotoColors.sky.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            if (!_done)
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _shuffledOrder.length; i++)
                    if (!_placedChipIndices.contains(i))
                      GestureDetector(
                        onTap: () => _onLabeledOrderTap(i, _shuffledOrder[i]),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: _wrongFlash == i
                                ? WatotoColors.berry.withValues(alpha: 0.16)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _wrongFlash == i
                                  ? WatotoColors.berry
                                  : WatotoColors.mango.withValues(alpha: 0.7),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: WatotoColors.deep.withValues(alpha: 0.06),
                                blurRadius: 6,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Text(
                            _shuffledOrder[i],
                            style: const TextStyle(
                              fontFamily: 'Baloo2',
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: WatotoColors.deep,
                            ),
                          ),
                        ),
                      ),
                ],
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

    final hasTargetLabel = widget.dragTargetLabel != null &&
        widget.dragTargetLabel!.trim().isNotEmpty;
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
            label: widget.dragItemLabel ?? l10n.dragToBasket,
            child: Draggable<int>(
              data: 1,
              feedback: Material(
                color: Colors.transparent,
                child: _draggableChip(),
              ),
              childWhenDragging: Opacity(
                opacity: 0.3,
                child: _draggableChip(),
              ),
              // Tap also completes, so the step is doable without a drag.
              child: GestureDetector(
                onTap: _finish,
                // The basket instruction is the label above; this is the token.
                child: ExcludeSemantics(
                  child: _draggableChip(),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        DragTarget<int>(
          onAcceptWithDetails: (_) => _finish(),
          builder: (context, candidate, rejected) => GestureDetector(
            onTap: _finish,
            child: Container(
              constraints: const BoxConstraints(minWidth: 132, minHeight: 88),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _done
                    ? WatotoColors.leaf.withValues(alpha: 0.18)
                    : WatotoColors.sky.withValues(
                        alpha: candidate.isNotEmpty ? 0.3 : 0.12,
                      ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _done
                      ? WatotoColors.leaf
                      : WatotoColors.sky.withValues(alpha: 0.4),
                  width: 2.5,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _done ? '✅' : '🎯',
                    style: const TextStyle(fontSize: 38),
                  ),
                  if (hasTargetLabel) ...[
                    const SizedBox(height: 4),
                    Text(
                      widget.dragTargetLabel!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: 'Baloo2',
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  ],
                ],
              ),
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

/// Interactive writing, punctuation, coding-draft, and optional finger-sketch
/// pad for any step that asks the child to write, type, describe, summarize,
/// punctuate, list, or sketch.
class KidWritingPad extends StatefulWidget {
  const KidWritingPad({
    super.key,
    required this.narration,
    required this.sourceNarration,
    required this.onCompleted,
    this.seedText,
    this.done = false,
  });

  final String narration;
  final String sourceNarration;
  final String? seedText;
  final bool done;
  final VoidCallback onCompleted;

  @override
  State<KidWritingPad> createState() => _KidWritingPadState();
}

class _KidWritingPadState extends State<KidWritingPad> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.seedText ?? '');
  bool _sketchMode = false;
  final List<Offset> _sketchPoints = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _insertSnippet(String snippet) {
    if (widget.done) return;
    final text = _controller.text;
    final sel = _controller.selection;
    final pos = sel.isValid ? sel.baseOffset.clamp(0, text.length) : text.length;
    final updated = text.replaceRange(pos, pos, snippet);
    _controller.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: pos + snippet.length),
    );
    setState(() {});
  }

  List<String> _helperChips() {
    final low = widget.sourceNarration.toLowerCase();
    if (low.contains('punctuate') ||
        low.contains('quotation') ||
        low.contains('dialogue') ||
        low.contains('comma') ||
        low.contains('contraction')) {
      return const ['"', ',', '.', '!', '?', "'"];
    }
    if (low.contains('if-else') ||
        low.contains('function') ||
        low.contains('program') ||
        low.contains('print')) {
      return const ['print("")', 'if ', 'else:', 'def greet():'];
    }
    if (low.contains('three-part') ||
        low.contains('four-step') ||
        low.contains('algorithm') ||
        low.contains('transition')) {
      return const ['1. ', '2. ', '3. ', 'First, ', 'Next, ', 'Finally, '];
    }
    return const [];
  }

  String _liveStats(String lang, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return '';
    final words =
        trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    final low = widget.sourceNarration.toLowerCase();
    if (low.contains('capital')) {
      final caps = RegExp(r'[A-Z]').allMatches(trimmed).length;
      return switch (lang) {
        'sw' => 'Maneno $words · Herufi kubwa $caps',
        'fr' => '$words mots · $caps majuscules',
        _ => '$words words · $caps capitals',
      };
    }
    if (low.contains('quotation') || low.contains('dialogue')) {
      final quotes = RegExp(r'["“”]').allMatches(trimmed).length;
      return switch (lang) {
        'sw' => 'Maneno $words · Alama za mnukuo $quotes',
        'fr' => '$words mots · $quotes guillemets',
        _ => '$words words · $quotes quote marks',
      };
    }
    return switch (lang) {
      'sw' => 'Maneno $words',
      'fr' => '$words mots',
      _ => '$words words',
    };
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final low = widget.sourceNarration.toLowerCase();
    final supportsSketch =
        low.contains('sketch') || low.contains('picture-signs');
    final chips = _helperChips();
    final text = _controller.text;
    final canSubmit =
        text.trim().length >= 2 || _sketchPoints.length >= 6;
    final hint = switch (lang) {
      'sw' => 'Gusa hapa kuandika jibu lako…',
      'fr' => 'Touche ici pour écrire ta réponse…',
      _ => 'Tap here to type your answer…',
    };
    final submitLabel = switch (lang) {
      'sw' => 'Nimemaliza kuandika! ✨',
      'fr' => "J'ai fini d'écrire ! ✨",
      _ => 'Submit my writing! ✨',
    };
    final stats = _liveStats(lang, text);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Column(
        key: const ValueKey('kid-writing-pad'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (supportsSketch) ...[
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ChoiceChip(
                  label: Text(switch (lang) {
                    'sw' => '⌨️ Andika',
                    'fr' => '⌨️ Écrire',
                    _ => '⌨️ Type',
                  }),
                  selected: !_sketchMode,
                  selectedColor: WatotoColors.sun,
                  onSelected: widget.done
                      ? null
                      : (_) => setState(() => _sketchMode = false),
                ),
                ChoiceChip(
                  label: Text(switch (lang) {
                    'sw' => '🎨 Chora',
                    'fr' => '🎨 Dessiner',
                    _ => '🎨 Sketch',
                  }),
                  selected: _sketchMode,
                  selectedColor: WatotoColors.sun,
                  onSelected: widget.done
                      ? null
                      : (_) => setState(() => _sketchMode = true),
                ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (_sketchMode)
            GestureDetector(
              onPanUpdate: widget.done
                  ? null
                  : (d) => setState(() => _sketchPoints.add(d.localPosition)),
              child: Container(
                key: const ValueKey('kid-writing-sketch-canvas'),
                width: double.infinity,
                height: 140,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: widget.done
                        ? WatotoColors.leaf
                        : WatotoColors.sky.withValues(alpha: 0.5),
                    width: 2.5,
                  ),
                ),
                child: Stack(
                  children: [
                    if (_sketchPoints.isEmpty)
                      Center(
                        child: Text(
                          switch (lang) {
                            'sw' => 'Chora kwa kidole chako hapa…',
                            'fr' => 'Dessine avec ton doigt ici…',
                            _ => 'Draw your sketch here with your finger…',
                          },
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: WatotoColors.sky.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _TraceStrokePainter(
                          points: List<Offset>.of(_sketchPoints),
                          done: widget.done,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: widget.done
                      ? WatotoColors.leaf
                      : WatotoColors.sky.withValues(alpha: 0.5),
                  width: 2.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: WatotoColors.deep.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: TextField(
                key: const ValueKey('kid-writing-textfield'),
                controller: _controller,
                enabled: !widget.done,
                minLines: 2,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.35,
                  fontWeight: FontWeight.w700,
                  color: WatotoColors.deep,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  icon: const Icon(
                    Icons.edit_note_rounded,
                    color: WatotoColors.mango,
                    size: 26,
                  ),
                  hintText: hint,
                  hintStyle: TextStyle(
                    fontFamily: 'Baloo2',
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: WatotoColors.sky.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ),
          if (!_sketchMode && chips.isNotEmpty && !widget.done) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                for (final chip in chips)
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: WatotoColors.sun.withValues(alpha: 0.22),
                    label: Text(
                      chip,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                    onPressed: () => _insertSnippet(chip),
                  ),
              ],
            ),
          ],
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              stats,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: WatotoColors.sky,
              ),
            ),
          ],
          if (!widget.done && canSubmit) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const ValueKey('kid-writing-submit-btn'),
              onPressed: () {
                HapticFeedback.lightImpact();
                widget.onCompleted();
              },
              style: FilledButton.styleFrom(
                backgroundColor: WatotoColors.leaf,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(submitLabel),
            ),
          ],
        ],
      ),
    );
  }
}

/// Interactive Place-Value Builder (ten-rods & unit cubes + keyboard input) for
/// steps like "Make the number 23. Drag 2 ten-rods and 3 ones."
class BaseTenBuildStage extends StatefulWidget {
  const BaseTenBuildStage({
    super.key,
    required this.target,
    required this.onCompleted,
    this.onWrong,
    this.done = false,
  });

  final int target;
  final bool done;
  final VoidCallback? onWrong;
  final VoidCallback onCompleted;

  @override
  State<BaseTenBuildStage> createState() => _BaseTenBuildStageState();
}

class _BaseTenBuildStageState extends State<BaseTenBuildStage> {
  int _tens = 0;
  int _ones = 0;
  bool _wrongFlash = false;
  final TextEditingController _numController = TextEditingController();

  @override
  void dispose() {
    _numController.dispose();
    super.dispose();
  }

  int get _total => _tens * 10 + _ones;

  void _updateBlocks(int tens, int ones) {
    if (widget.done) return;
    setState(() {
      _tens = tens.clamp(0, 9);
      _ones = ones.clamp(0, 9);
      _wrongFlash = false;
      final t = '${_tens * 10 + _ones}';
      if (_numController.text != t) {
        _numController.value = TextEditingValue(
          text: _total == 0 ? '' : t,
          selection: TextSelection.collapsed(offset: _total == 0 ? 0 : t.length),
        );
      }
    });
    if (_total == widget.target) {
      HapticFeedback.mediumImpact();
      widget.onCompleted();
    }
  }

  void _onTypedNumber(String raw) {
    if (widget.done) return;
    final clean = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.isEmpty) {
      setState(() {
        _tens = 0;
        _ones = 0;
      });
      return;
    }
    final v = int.tryParse(clean);
    if (v == null || v > 99) return;
    setState(() {
      _tens = v ~/ 10;
      _ones = v % 10;
      _wrongFlash = false;
    });
    if (v == widget.target) {
      HapticFeedback.mediumImpact();
      widget.onCompleted();
    } else if (clean.length >= '${widget.target}'.length &&
        !'${widget.target}'.startsWith(clean)) {
      setState(() => _wrongFlash = true);
      HapticFeedback.heavyImpact();
      widget.onWrong?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final solved = widget.done || _total == widget.target;
    final tensVal = solved ? widget.target ~/ 10 : _tens;
    final onesVal = solved ? widget.target % 10 : _ones;
    final shownTotal = tensVal * 10 + onesVal;

    return Column(
      key: const ValueKey('base-ten-build-stage'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: solved
                  ? WatotoColors.leaf
                  : _wrongFlash
                      ? WatotoColors.berry
                      : WatotoColors.sky.withValues(alpha: 0.4),
              width: 2.5,
            ),
          ),
          child: Column(
            children: [
              Text(
                switch (lang) {
                  'sw' => 'Jumla: $shownTotal (makumi $tensVal + mamoja $onesVal)',
                  'fr' => 'Total : $shownTotal ($tensVal dizaines + $onesVal unités)',
                  _ => 'Total: $shownTotal ($tensVal tens + $onesVal ones)',
                },
                style: const TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: WatotoColors.deep,
                ),
              ),
              const SizedBox(height: 10),
              if (tensVal == 0 && onesVal == 0)
                Text(
                  switch (lang) {
                    'sw' => 'Ongeza fimbo za 10 na mamoja ili kuunda ${widget.target}',
                    'fr' => 'Ajoute des barres de 10 et des unités pour faire ${widget.target}',
                    _ => 'Add 10-rods and 1-cubes below to build ${widget.target}',
                  },
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: WatotoColors.sky.withValues(alpha: 0.8),
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    for (var i = 0; i < tensVal; i++)
                      Container(
                        width: 16,
                        height: 52,
                        decoration: BoxDecoration(
                          color: WatotoColors.sky,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: WatotoColors.deep.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                      ),
                    for (var i = 0; i < onesVal; i++)
                      Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: WatotoColors.mango,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: WatotoColors.deep.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        if (!solved) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('base-ten-add-rod'),
                onPressed: _tens < 9
                    ? () => _updateBlocks(_tens + 1, _ones)
                    : null,
                icon: const Icon(Icons.view_week_rounded, size: 18),
                label: Text(switch (lang) {
                  'sw' => '+10 Fimbo',
                  'fr' => '+10 Barre',
                  _ => '+10 Rod',
                }),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('base-ten-add-cube'),
                onPressed: _ones < 9
                    ? () => _updateBlocks(_tens, _ones + 1)
                    : null,
                icon: const Icon(Icons.crop_square_rounded, size: 18),
                label: Text(switch (lang) {
                  'sw' => '+1 Mmoja',
                  'fr' => '+1 Unité',
                  _ => '+1 Cube',
                }),
              ),
              OutlinedButton(
                key: const ValueKey('base-ten-clear'),
                onPressed: (_tens > 0 || _ones > 0)
                    ? () => _updateBlocks(0, 0)
                    : null,
                child: Text(switch (lang) {
                  'sw' => 'Futa',
                  'fr' => 'Effacer',
                  _ => 'Clear',
                }),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: 210,
            child: TextField(
              key: const ValueKey('base-ten-type-input'),
              controller: _numController,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              textAlign: TextAlign.center,
              onChanged: _onTypedNumber,
              style: const TextStyle(
                fontFamily: 'Baloo2',
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: WatotoColors.deep,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                prefixIcon: const Icon(
                  Icons.keyboard_rounded,
                  color: WatotoColors.sky,
                  size: 18,
                ),
                hintText: switch (lang) {
                  'sw' => 'Au gusa hapa kuandika…',
                  'fr' => 'Ou touche ici pour taper…',
                  _ => 'Or tap here to type…',
                },
                hintStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: WatotoColors.sky,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: WatotoColors.sky.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
