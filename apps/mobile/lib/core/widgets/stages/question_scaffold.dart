/// The one skeleton every question, check, activity and story page renders on
/// (docs/26 §26.2).
///
/// Six parts, always in this order: chrome, progress, stage, prompt, response
/// zone, assist line. A screen may shrink the stage; it may never remove it.
/// That fixed reservation is the point — before it, a screen with little
/// content collapsed into a void at the top and a screen with a lot of content
/// crowded, because the column was centred in whatever space was left over.
///
/// Vertical slack is split around the response zone — half above it, half
/// below — so a sparse screen breathes rather than leaving a hole above.
///
/// It all used to collect in the single gap between the prompt and the
/// response. That was fine while the stage was always 300dp tall, and wrong as
/// soon as a screen gave the stage back: a staged choice puts the pictures in
/// the answers, so the stage collapses, and *every* spare pixel then pooled
/// into one gap. On a tall window the question sat at the top, the answers sat
/// near the bottom, and 500px of empty cream sat between them. Splitting it
/// reads as the answers being centred, which is what it is, and it pins the
/// assist line to the foot of the screen where a footer belongs.
///
/// The scaffold owns parts 1–3 and 6. Stage widgets supply only the prompt and
/// the response zone; that split is what keeps the skeleton honest, because a
/// stage widget has no way to move the chrome or drop the stage.
library;

import 'package:flutter/material.dart';

import '../../theme/watoto_theme.dart';
import 'question_band.dart';

/// Progress along an activity — dots for lesson steps, "n of m" for quizzes.
class QuestionProgress {
  const QuestionProgress({
    required this.index,
    required this.total,
    this.asCount = false,
    this.streak,
  });

  final int index;
  final int total;

  /// Quizzes count ("3 of 8"); lessons show dots.
  final bool asCount;

  /// Shown as a chip on the right when a streak is running.
  final int? streak;
}

class QuestionScaffold extends StatelessWidget {
  const QuestionScaffold({
    super.key,
    required this.stage,
    required this.stageVisual,
    required this.prompt,
    this.subPrompt,
    required this.response,
    this.progress,
    this.assist,
    this.promptAudio,
    this.textHeavy = false,
    this.stageSemanticLabel,
    this.stageBanner,
    this.stageInteractive = false,
    this.stageFitsContent = false,
    this.distributeSlack = true,
  });

  /// Curriculum stage 1–10; selects the band (§26.4).
  final int stage;

  /// Part 3. Never null — §26.3 allows no empty stage.
  final Widget stageVisual;

  /// Part 4. One sentence naming what the stage shows.
  final String prompt;

  /// Optional follow-up question shown right under [prompt] above [response],
  /// used when a step has both narration context and an authored question.
  final String? subPrompt;

  /// Part 5. Tiles, bins, an ordering rail, or a single pill.
  final Widget response;

  /// Part 2. Omitted on screens with nothing to count.
  final QuestionProgress? progress;

  /// The offer to hear the prompt again, directly under the sentence it
  /// replays. Sits with the prompt rather than in the assist line because it
  /// *is* the prompt — a second way to receive part 4, for a child who cannot
  /// yet read the first way.
  final Widget? promptAudio;

  /// Part 6. What to do next, or the audio-repeat offer. Never a scold.
  final Widget? assist;

  /// Comprehension and story screens shrink the stage to 180dp so the text has
  /// room; everything else keeps the full 300dp.
  final bool textHeavy;

  /// The visual's `alt`, announced in place of the artwork.
  final String? stageSemanticLabel;

  /// A short line directly above the stage, for what the stage has just done
  /// ("It grew!"). Reserved space rather than an insertion: it occupies its
  /// slot whether or not it has anything to say, so the card does not jump
  /// down the screen the moment a child presses it.
  final Widget? stageBanner;

  /// True when the stage itself is the tap target.
  ///
  /// [_Stage] otherwise labels the artwork and sets `excludeSemantics`, which
  /// is right for a picture and wrong for a button — it would swallow the
  /// child's only control. An interactive stage labels itself instead.
  final bool stageInteractive;

  /// Let the stage size to its content instead of the banded height.
  ///
  /// For the code editor and the circuit board the workspace *is* the stage,
  /// and those are taller than 300dp — the circuit board alone overflowed by
  /// 317 pixels when it was forced into the fixed reservation. §26.2 says a
  /// screen may shrink the stage and may never remove it; it does not require
  /// a workspace to be clipped, so these grow instead and the scaffold's
  /// scroll view takes up the slack.
  final bool stageFitsContent;

  /// Collect slack between the prompt and the response (§26.2).
  ///
  /// Separate from [stageFitsContent] because the two coincided once and the
  /// conflation showed: a collapsed stage kept its content pinned to the top
  /// and left the dead space at the *bottom* instead. Only a canvas-owning
  /// workspace turns this off, and for a mechanical reason rather than a
  /// visual one — the slack path measures through IntrinsicHeight, which
  /// throws on the LayoutBuilder those workspaces build with.
  final bool distributeSlack;

  double get _stageHeight => textHeavy ? 180 : 300;

  /// [stageSemanticLabel], unless it only repeats the prompt sitting under it.
  ///
  /// 478 parts describe their picture with the very question being asked —
  /// "Which animal says 'moo'?" is both the prompt and the visual's alt,
  /// because for a question there is often nothing truer to say about the
  /// picture. Labelling the artwork with it made a screen reader reach the
  /// answers having said the question twice. Where the alt adds nothing, the
  /// stage is better left silent: the prompt below is a liveRegion and is
  /// announced on its own.
  String? get _stageLabel {
    final label = stageSemanticLabel?.trim();
    if (label == null || label.isEmpty) return null;
    return label == prompt.trim() ? null : label;
  }

  @override
  Widget build(BuildContext context) {
    final band = bandForStage(stage);
    // A canvas-owning stage (the code editor, the circuit board) has no slack
    // to distribute — the workspace is what fills the screen — so it simply
    // scrolls. It also cannot go through IntrinsicHeight: those workspaces
    // build with a LayoutBuilder, and asking a LayoutBuilder for its intrinsic
    // height throws.
    if (!distributeSlack) {
      return SafeArea(
        child: SingleChildScrollView(child: _body(band, slack: false)),
      );
    }
    // Otherwise the stage is a fixed reservation, so on a short viewport the
    // six parts can exceed the height available. Rather than clip or overflow,
    // the whole column scrolls — and because the inner column is still forced
    // to at least the viewport height, the Spacer keeps collecting slack in
    // the middle whenever there *is* room. Shrinking the stage instead would
    // break the one rule §26.2 states outright.
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: _body(band, slack: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(QuestionBand band, {required bool slack}) {
    return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (progress case final p?) ...[
              _Progress(progress: p),
              const SizedBox(height: 12),
            ],
            ?stageBanner,
            _Stage(
              height: stageFitsContent ? null : _stageHeight,
              label: stageInteractive ? null : _stageLabel,
              child: stageVisual,
            ),
            const SizedBox(height: 20),
            // liveRegion so a screen reader announces the new sentence when
            // the step advances. Without it the prompt changes silently and a
            // child using TalkBack is left on the previous question.
            Semantics(
              liveRegion: true,
              child: Text(
                prompt,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: band.promptSize,
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                  color: WatotoColors.deep,
                ),
              ),
            ),
            if (subPrompt case final sub? when sub.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                sub,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Baloo2',
                  fontSize: (band.promptSize - 3).clamp(16.0, 22.0),
                  fontWeight: FontWeight.w800,
                  height: 1.25,
                  color: WatotoColors.sky,
                ),
              ),
            ],
            if (promptAudio case final a?) ...[
              const SizedBox(height: 14),
              Center(child: a),
            ],
            // The slack is split around the response, half above and half
            // below — see the library docstring.
            if (slack) const Spacer() else const SizedBox(height: 24),
            response,
            if (slack) const Spacer(),
            if (assist case final a?) ...[
              const SizedBox(height: 12),
              DefaultTextStyle.merge(
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: WatotoColors.sky,
                ),
                child: a,
              ),
            ],
          ],
        ),
      );
  }
}

class _Stage extends StatelessWidget {
  const _Stage({required this.height, required this.child, this.label});

  /// Null lets the stage size to its content (see `stageFitsContent`).
  final double? height;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final isCollapsed =
        height == null && child is SizedBox && (child as SizedBox).height == 0.0;
    final Widget stage;
    if (isCollapsed) {
      stage = SizedBox(width: double.infinity, child: child);
    } else {
      stage = Container(
        height: height,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: WatotoColors.sky.withValues(alpha: 0.22),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: WatotoColors.deep.withValues(alpha: 0.06),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Center(child: child),
        ),
      );
    }
    if (label == null || label!.isEmpty) return stage;
    // The stage is not tappable, so the short form is safe here — see the
    // note in subject_island.dart about never using it on a tap target.
    return Semantics(
      label: label,
      image: true,
      excludeSemantics: true,
      child: stage,
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.progress});

  final QuestionProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Expanded(
          child: Center(
            child: p.asCount
                ? Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: WatotoColors.sky.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${p.index + 1} of ${p.total}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: WatotoColors.deep,
                      ),
                    ),
                  )
                : Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      for (var i = 0; i < p.total; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: i == p.index ? 20 : 9,
                          height: 9,
                          margin: const EdgeInsets.symmetric(horizontal: 3.5),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: i < p.index
                                ? WatotoColors.leaf
                                : i == p.index
                                    ? WatotoColors.mango
                                    : WatotoColors.sun.withValues(alpha: 0.28),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        if (p.streak case final s? when s > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: WatotoColors.sun.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '🔥 $s',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
      ],
    );
  }
}
