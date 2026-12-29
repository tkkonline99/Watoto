/// The quiz runner: one question at a time, scored, with stars at the end.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../core/audio/narration.dart';
import '../../core/audio/sound_effects.dart';
import '../../core/offline/offline_providers.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/watoto_theme.dart';
import '../../core/widgets/stages/question_scaffold.dart';
import '../../core/widgets/stages/stage_scenes.dart';
import '../../domain/rules/stars.dart';
import '../../l10n/gen/app_localizations.dart';
import 'content_i18n.dart';
import 'content_lexicon.dart';
import 'library_models.dart';
import 'option_photos.dart';
import 'play_celebration.dart';
import 'play_shared.dart';
import 'play_stages.dart';
import 'procedural_questions.dart';
import 'quiz_review.dart';
import 'visual_stage.dart';

class QuizView extends ConsumerStatefulWidget {
  const QuizView({super.key, required this.item});
  final LibraryItem item;
  @override
  ConsumerState<QuizView> createState() => QuizViewState();
}

class QuizViewState extends ConsumerState<QuizView> {
  int _q = 0;
  bool _wrongThisQ = false;
  bool _answeredThisQ = false;
  int? _pickedCorrectIndex;
  final Set<int> _pickedWrongIndices = {};
  int _firstTryCorrect = 0;
  int _retries = 0;
  String? _feedback;
  bool _feedbackGood = false;
  bool _done = false;
  int _stars = 0;
  int? _hintHideIndex; // dim one wrong option after a miss
  bool _hintShown = false;
  final _answers = <Map<String, dynamic>>[];
  final _elapsed = Stopwatch()..start();
  late final AnalyticsService _analytics;
  late final NarrationController _narration;

  /// The questions actually played, already localized.
  ///
  /// Per-run seed so question order and option positions vary on every
  /// login/play while staying fixed during a single quiz attempt.
  late final int _runSeed =
      DateTime.now().microsecondsSinceEpoch ^ identityHashCode(this);

  /// Resolved once per run: rebuilding it mid-quiz could change the question
  /// under a child's finger. This used to top short quizzes up with borrowed
  /// recap questions; every quiz is now authored to its tier's depth, so it
  /// only localizes what the quiz already asks (see quiz_review.dart).
  List<LibQuestion>? _questionsCache;
  List<int> _origQuestionIndices = const [];
  List<List<int>> _canonicalOptionIndices = const [];

  List<LibQuestion> get _questions {
    final cached = _questionsCache;
    if (cached != null) return cached;
    final i18n = ref.read(contentI18nProvider).asData?.value;
    final built = localizedQuizQuestions(
      quiz: widget.item,
      i18n: i18n,
      lang: ref.read(localeProvider).languageCode,
    );
    final shuffled = _shuffleQuestions(built);
    // Freeze it only once the overlay is really loaded. Caching the list built
    // from a null overlay is what kept a French child's first quiz of the
    // session in English for its whole run — `build` watches the bundle and
    // rebuilds when it lands, but the cache meant the rebuild changed nothing.
    if (i18n != null) _questionsCache = shuffled;
    return shuffled;
  }

  List<LibQuestion> _shuffleQuestions(List<LibQuestion> built) {
    final lang = ref.read(localeProvider).languageCode;
    final order = List<int>.generate(built.length, (i) => i);
    order.shuffle(math.Random(_runSeed));
    _origQuestionIndices = order;
    final canonicalMaps = <List<int>>[];
    final out = <LibQuestion>[];
    for (final origIdx in order) {
      final origQ = built[origIdx];
      final procQ = proceduralizeQuestion(
        origQ,
        seed: _runSeed ^ (origIdx + 17),
        lang: lang,
      );
      final (shuffledQ, optOrder) = _shuffleOptionsWithOrder(
        procQ,
        _runSeed ^ (origIdx + 1),
      );
      if (identical(procQ, origQ)) {
        canonicalMaps.add(optOrder);
      } else {
        // Procedural variant rewrote option values: map displayed answer index
        // back to the authored question's canonical answer index for server sync.
        final wrongOrig = [
          for (var i = 0; i < origQ.options.length; i++)
            if (i != origQ.answer) i,
        ];
        var wCursor = 0;
        canonicalMaps.add([
          for (var disp = 0; disp < shuffledQ.options.length; disp++)
            if (disp == shuffledQ.answer)
              origQ.answer
            else if (wrongOrig.isNotEmpty)
              wrongOrig[(wCursor++) % wrongOrig.length]
            else
              0,
        ]);
      }
      out.add(shuffledQ);
    }
    _canonicalOptionIndices = canonicalMaps;
    return out;
  }

  static (LibQuestion, List<int>) _shuffleOptionsWithOrder(
    LibQuestion q,
    int seed,
  ) {
    final identity = List<int>.generate(q.options.length, (i) => i);
    if (q.options.length < 2 || q.answer < 0 || q.answer >= q.options.length) {
      return (q, identity);
    }
    final optOrder = List<int>.from(identity)..shuffle(math.Random(seed));
    return (
      LibQuestion(
        prompt: q.prompt,
        options: [for (final i in optOrder) q.options[i]],
        answer: optOrder.indexOf(q.answer),
        correctFeedback: q.correctFeedback,
        retryFeedback: q.retryFeedback,
        visual: q.visual,
      ),
      optOrder,
    );
  }

  /// Pending move to the next question once the praise has been heard.
  SpeechBeat? _advance;

  @override
  void initState() {
    super.initState();
    _analytics = ref.read(analyticsProvider);
    _narration = ref.read(narrationProvider.notifier);
    _analytics.log(AnalyticsEvents.activityStart, {
      'stage': widget.item.stage,
      'type': widget.item.type.name,
      'steps': widget.item.questions.length,
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakPrompt());
  }

  @override
  void dispose() {
    _advance?.cancel();
    unawaited(_narration.stop());
    if (!_done) {
      _analytics.log(AnalyticsEvents.activityAbandon, {
        'stage': widget.item.stage,
        'type': widget.item.type.name,
        'atStep': _q,
        'ofSteps': widget.item.questions.length,
        'secondsIn': _elapsed.elapsed.inSeconds,
      });
    }
    super.dispose();
  }

  Future<void> _speakPrompt() async {
    final lang = ref.read(localeProvider).languageCode;
    // Wait for the locale bundle. This fires from a post-frame callback, which
    // on a cold start is a frame *before* the bundle has finished loading.
    await ref.read(contentI18nProvider.future);
    if (!mounted) return;
    final origQ = _origQuestionIndices.length > _q
        ? _origQuestionIndices[_q]
        : _q;
    unawaited(ref.read(narrationProvider.notifier).speak(
          _questions[_q].prompt,
          lang,
          style: SpeakStyle.lesson,
          audioKey: '${widget.item.id}.questions.$origQ.prompt',
        ));
  }

  void _offerHint() {
    final question = _questions[_q];
    final lang = ref.read(localeProvider).languageCode;
    final l10n = AppLocalizations.of(context);
    // Hide one incorrect option (first wrong index).
    int? hide;
    for (var i = 0; i < question.options.length; i++) {
      if (i != question.answer) {
        hide = i;
        break;
      }
    }
    setState(() {
      _hintHideIndex = hide;
      _hintShown = true;
      _feedback = l10n.quizHintBody;
      _feedbackGood = false;
    });
    ref.read(narrationProvider.notifier).speak(
          l10n.quizHintBody,
          lang,
          style: SpeakStyle.hint,
        );
  }

  void _pick(int index) {
    if (_done || _answeredThisQ) return;
    final question = _questions[_q];
    final lang = ref.read(localeProvider).languageCode;
    final l10n = AppLocalizations.of(context);
    if (index == question.answer) {
      _answeredThisQ = true;
      _pickedCorrectIndex = index;
      final origQ = _origQuestionIndices.length > _q
          ? _origQuestionIndices[_q]
          : _q;
      final canonicalIdx = (_canonicalOptionIndices.length > _q &&
              index >= 0 &&
              index < _canonicalOptionIndices[_q].length)
          ? _canonicalOptionIndices[_q][index]
          : index;
      _answers.add({
        'questionId': '${widget.item.id}.q$origQ',
        'selectedIndex': canonicalIdx,
      });
      if (!_wrongThisQ) _firstTryCorrect++;
      final praise = _wrongThisQ ? l10n.quizNiceTry : question.correctFeedback;
      setState(() {
        _feedback = praise;
        _feedbackGood = true;
      });
      ref.read(soundEffectsProvider).correct();
      // Move on once the praise has been heard; a fixed 900 ms cut it off,
      // because the next question's prompt stops the voice.
      _advance?.cancel();
      _advance = SpeechBeat(
        speech: ref.read(narrationProvider.notifier).speak(
              praise,
              lang,
              style: SpeakStyle.cheer,
            ),
        minimum: const Duration(milliseconds: 900),
        onDone: _next,
      );
    } else {
      setState(() {
        _wrongThisQ = true;
        _pickedWrongIndices.add(index);
        _retries++;
        _feedback = question.retryFeedback;
        _feedbackGood = false;
      });
      ref.read(soundEffectsProvider).retry();
      ref.read(narrationProvider.notifier).speak(
            question.retryFeedback,
            lang,
            style: SpeakStyle.hint,
          );
    }
  }

  void _next() {
    if (!mounted || _done) return;
    if (_q < _questions.length - 1) {
      setState(() {
        _q++;
        _wrongThisQ = false;
        _answeredThisQ = false;
        _pickedCorrectIndex = null;
        _pickedWrongIndices.clear();
        _feedback = null;
        _hintHideIndex = null;
        _hintShown = false;
      });
      _speakPrompt();
    } else {
      _elapsed.stop();
      final total = _questions.length;
      final scorePct = total == 0
          ? 0
          : ((_firstTryCorrect / total) * 100).round().clamp(0, 100);
      final stars = starsFromScorePct(scorePct);
      setState(() {
        _done = true;
        _stars = stars;
      });
      ref.read(soundEffectsProvider).celebrate();
      final lang = ref.read(localeProvider).languageCode;
      final l10n = AppLocalizations.of(context);
      ref.read(narrationProvider.notifier).speak(
            stars >= 3
                ? l10n.quizPerfect
                : l10n.greatJob,
            lang,
            style: SpeakStyle.cheer,
          );
      unawaited(
        ref
            .read(learningServiceProvider)
            .completeLibraryQuiz(
              widget.item,
              scorePct: scorePct,
              passed: scorePct >= 40,
              answers: _answers,
              durationS: _elapsed.elapsed.inSeconds,
              retries: _retries,
            ),
      );
    }
  }

  /// The number a counting scene should draw, taken from the correct answer.
  ///
  /// For "How many balls?" the answer *is* the count, so this is the only
  /// honest source — the prompt never states it. Null when the answer is not
  /// a bare number, which is most questions; the scene then keeps whatever
  /// the content declared.
  /// Read from the English source rather than the localized copy: a French
  /// build shows "deux", which parses as nothing, and the scene would fall
  /// back to a default count that is simply wrong.
  int? _countFromQuestion(LibQuestion question, int origIndex) {
    if (question.answer >= 0 && question.answer < question.options.length) {
      final n = int.tryParse(question.options[question.answer].label.trim());
      if (n != null && n > 0 && n <= 20) return n;
    }
    return _countFromAnswer(origIndex);
  }

  int? _countFromAnswer(int index) {
    final source = widget.item.questions;
    if (index < 0 || index >= source.length) return null;
    final q = source[index];
    if (q.answer < 0 || q.answer >= q.options.length) return null;
    final n = int.tryParse(q.options[q.answer].label.trim());
    return (n != null && n > 0 && n <= 20) ? n : null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final loc = localizedItem(ref, widget.item);
    if (_done) {
      return Celebration(
        emoji: '🎉',
        title: _stars >= 3 ? l10n.quizPerfect : l10n.greatJob,
        xp: widget.item.xp,
        stars: _stars,
        nextId: nextInSubject(ref, widget.item)?.id,
      );
    }
    final question = _questions[_q];
    final origQ = _origQuestionIndices.length > _q
        ? _origQuestionIndices[_q]
        : _q;
    final sourcePrompt = origQ < widget.item.questions.length
        ? widget.item.questions[origQ].prompt
        : '';
    // Keep live procedural numbers from question.prompt while supplying
    // non-numeric English keywords from sourcePrompt so scenes (colours,
    // fractions, clock hands, ten-frames, animal counts) match in FR and SW too.
    final sceneText = sourcePrompt.isEmpty || sourcePrompt == question.prompt
        ? question.prompt
        : '${question.prompt} ${sourcePrompt.replaceAll(RegExp(r'\d+'), '')}';
    final optionAssetsDistinct = question.options.every(
          (o) => o.asset != null && o.asset!.trim().isNotEmpty,
        ) &&
        question.options.map((o) => o.asset!.trim()).toSet().length ==
            question.options.length;
    return Scaffold(
      appBar: playAppBar(
        context,
        loc.title,
        subject: widget.item.subject,
        stage: widget.item.stage,
        promptContext: question.prompt,
      ),
      body: QuestionScaffold(
        stage: widget.item.stage,
        // A quiz a child reads is text-heavy by definition: the prompt and
        // four full-width answers need the room more than the picture does.
        textHeavy: widget.item.reading,
        progress: QuestionProgress(
          index: _q,
          total: _questions.length,
          asCount: true,
        ),
        stageVisual: ExcludeSemantics(
          child: VisualStage(
            visual: question.visual,
            fallbackEmoji: illustrationFor(sceneText) ?? '❓',
            data: SceneData(
              count: _countFromQuestion(question, origQ),
              text: sceneText,
            ),
          ),
        ),
        stageSemanticLabel: question.visual?.alt,
        prompt: question.prompt,
        promptAudio: ReplayNarrationButton(onReplay: _speakPrompt),
        response: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < question.options.length; i++)
              if (i != _hintHideIndex)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  // Same card as a lesson's answers (play_stages.dart), so the
                  // quiz half of an activity does not look like a different
                  // app from the lesson half. Smaller disc: a quiz offers up
                  // to four answers under a 300dp stage.
                  child: Semantics(
                    button: true,
                    label: question.options[i].label,
                    child: InkWell(
                      onTap: () => _pick(i),
                      borderRadius: BorderRadius.circular(22),
                      // Excluded inside the InkWell, never on the Semantics
                      // above it — the short form drops the tap action and
                      // leaves a button a reader cannot activate.
                      child: ExcludeSemantics(
                        child: Container(
                          width: double.infinity,
                          constraints: const BoxConstraints(minHeight: 64),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: answerCardDecoration(
                            highlight: _pickedCorrectIndex == i,
                            wrong: _pickedWrongIndices.contains(i),
                          ),
                          child: Row(
                            children: [
                              // Illustrate concrete answers ("Ball" → ⚽, "The dog" → 🐶,
                              // "Clapping bunny" → 🐰+👏, "Four apples" → 4×🍎) from the
                              // canonical English label so EN, FR, and SW all match.
                              if (_quizOptionPicture(
                                        question.options[i].sourceLabel ??
                                            question.options[i].label,
                                        promptContext: sourcePrompt,
                                      )
                                      case final pic?
                                  when !widget.item.reading) ...[
                                AnswerPictureDisc(
                                  glyph: pic.glyph,
                                  photoAsset: pic.photo,
                                  badge: pic.badge,
                                  tintColor: pic.tint,
                                  repeatCount: pic.count,
                                  glyphScale: pic.scale,
                                  size: 46,
                                ),
                                const SizedBox(width: 14),
                              ] else if (optionAssetsDistinct) ...[
                                AnswerPictureDisc(
                                  glyph: illustrationFor(
                                        question.options[i].sourceLabel ??
                                            question.options[i].label,
                                      ) ??
                                      '⭐',
                                  photoAsset:
                                      'assets/images/${question.options[i].asset!.trim()}',
                                  size: 46,
                                ),
                                const SizedBox(width: 14),
                              ],
                              Expanded(
                                child: Text(
                                  question.options[i].label,
                                  style: answerLabelStyle,
                                ),
                              ),
                              if (_pickedCorrectIndex == i)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: WatotoColors.leaf,
                                  size: 24,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
        assist: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_feedback != null)
              // Announced rather than merely shown: it appears in response to
              // a tap, so a reader that only speaks on focus never reaches it.
              // §26.6 — retry is berry, never red and never a cross.
              Semantics(
                liveRegion: true,
                child: Text(
                  _feedback!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color:
                        _feedbackGood ? WatotoColors.leaf : WatotoColors.berry,
                  ),
                ),
              ),
            if (_wrongThisQ && !_hintShown)
              TextButton.icon(
                onPressed: _offerHint,
                icon: const Icon(Icons.lightbulb_outline),
                label: Text(l10n.quizHint),
              ),
          ],
        ),
      ),
    );
  }
}

typedef _QuizOptionVisual = ({
  String glyph,
  String? photo,
  String? badge,
  Color? tint,
  int? count,
  double scale,
});

_QuizOptionVisual? _quizOptionPicture(
  String label, {
  String promptContext = '',
}) {
  final exact = label.trim().toLowerCase();
  if (exact.isEmpty) return null;

  // Modifier cues (state, side, brightness, color, size, quantity) so contrast
  // pairs ("Clapping bunny" vs "Sleeping bunny", "Plate with 3" vs "Plate with 1")
  // never render two identical icons.
  String? badge;
  Color? tint;
  double scale = 1.0;

  if (RegExp(r'\b(sleeping|asleep)\b').hasMatch(exact)) {
    badge = '💤';
    tint = const Color(0xFF8E9AAF);
  } else if (RegExp(r'\bawake\b').hasMatch(exact)) {
    badge = '☀️';
    tint = WatotoColors.sun;
  } else if (RegExp(r'\bclapping\b').hasMatch(exact)) {
    badge = '👏';
    tint = WatotoColors.mango;
  } else if (RegExp(r'\bwaving\b').hasMatch(exact)) {
    badge = '👋';
    tint = WatotoColors.sky;
  } else if (RegExp(r'\bring(?:ing)?\b').hasMatch(exact)) {
    badge = '✨';
    tint = WatotoColors.sun;
  } else if (RegExp(r'\bquiet\b').hasMatch(exact)) {
    badge = '🤫';
    tint = const Color(0xFF94A3B8);
  } else if (RegExp(r'\b(?:open)\b').hasMatch(exact)) {
    badge = '🔓';
    tint = WatotoColors.leaf;
  } else if (RegExp(r'\b(?:closed|shut)\b').hasMatch(exact)) {
    badge = '🔒';
  } else if (RegExp(r'\bleft\b').hasMatch(exact)) {
    badge = '⬅️';
    tint = WatotoColors.sky;
  } else if (RegExp(r'\bright\b').hasMatch(exact)) {
    badge = '➡️';
    tint = WatotoColors.mango;
  }

  if (RegExp(r'\b(light\s+off|dim)\b').hasMatch(exact)) {
    tint = WatotoColors.deep;
  } else if (RegExp(r'\b(light\s+on|bright)\b').hasMatch(exact)) {
    badge ??= '✨';
    tint = WatotoColors.sun;
  }

  // Named colour overrides disc tint so "Red balloon" vs "Blue balloon" match!
  if (RegExp(r'\bred\b').hasMatch(exact)) tint = WatotoColors.berry;
  if (RegExp(r'\bblue\b').hasMatch(exact)) tint = WatotoColors.sky;
  if (RegExp(r'\bgreen\b').hasMatch(exact)) tint = WatotoColors.leaf;
  if (RegExp(r'\byellow\b').hasMatch(exact)) tint = WatotoColors.sun;
  if (RegExp(r'\borange\b').hasMatch(exact)) tint = WatotoColors.mango;
  if (RegExp(r'\bpurple\b').hasMatch(exact)) tint = const Color(0xFF9B6ADE);

  // Relative size scaling ("Long snake" vs "Short snake", "The big bear" vs "The small bear")
  if (RegExp(r'\b(big|bigger|biggest|long|longer|tall|taller)\b').hasMatch(exact)) {
    scale = 1.12;
  } else if (RegExp(r'\b(small|smaller|smallest|short|shorter|little|tiny)\b').hasMatch(exact)) {
    scale = 0.62;
  }

  // Explicit quantity in option ("Four apples", "Two apples", "Plate with 3", "Group of 4", "Many flowers")
  int? count;
  final digitMatch = RegExp(r'\b([1-6])\b').firstMatch(exact);
  if (digitMatch != null) {
    count = int.parse(digitMatch.group(1)!);
  } else {
    for (final (w, n) in const [
      ('one', 1),
      ('two', 2),
      ('three', 3),
      ('four', 4),
      ('five', 5),
      ('six', 6),
      ('many', 4),
    ]) {
      if (RegExp('\\b$w\\b').hasMatch(exact)) {
        count = n;
        break;
      }
    }
  }

  // Special explicit glyphs that lexicon alone conflates
  if (exact == 'empty cup') {
    return (
      glyph: '🫙',
      photo: null,
      badge: null,
      tint: const Color(0xFFCBD5E1),
      count: null,
      scale: 1.0,
    );
  }
  if (exact == 'light off') {
    return (
      glyph: '🌑',
      photo: null,
      badge: null,
      tint: WatotoColors.deep,
      count: null,
      scale: 0.9,
    );
  }
  if (exact == 'light on') {
    return (
      glyph: '💡',
      photo: null,
      badge: '✨',
      tint: WatotoColors.sun,
      count: null,
      scale: 1.05,
    );
  }
  if (exact == 'music button') {
    return (
      glyph: '🎵',
      photo: null,
      badge: '🔊',
      tint: WatotoColors.mango,
      count: null,
      scale: 1.0,
    );
  }
  if (exact == 'quiet button') {
    return (
      glyph: '🔕',
      photo: null,
      badge: null,
      tint: const Color(0xFF94A3B8),
      count: null,
      scale: 0.95,
    );
  }
  if (exact.contains('feather')) {
    return (
      glyph: '🪶',
      photo: null,
      badge: null,
      tint: tint,
      count: null,
      scale: scale,
    );
  }
  if (exact.contains('bush')) {
    return (
      glyph: '🌿',
      photo: null,
      badge: badge,
      tint: WatotoColors.leaf,
      count: null,
      scale: scale,
    );
  }

  // When option says "Plate with 3" or "Group of 4", recover the counted item
  // ("cookies", "stars", "apples") from promptContext!
  if ((exact.startsWith('plate with ') || exact.startsWith('group of ')) &&
      count != null) {
    final ctxLower = promptContext.toLowerCase();
    String? itemGlyph;
    if (ctxLower.contains('cookie')) itemGlyph = '🍪';
    if (ctxLower.contains('apple')) itemGlyph = '🍎';
    if (ctxLower.contains('star')) itemGlyph = '⭐';
    itemGlyph ??= illustrationFor(promptContext);
    if (itemGlyph != null) {
      return (
        glyph: itemGlyph,
        photo: null,
        badge: null,
        tint: tint,
        count: count,
        scale: 1.0,
      );
    }
  }

  final exactEntry = lexiconLookup(exact);
  if (exactEntry != null) {
    return (
      glyph: exactEntry.emoji,
      photo: optionPhotoAsset(exact),
      badge: badge,
      tint: tint,
      count: count,
      scale: scale,
    );
  }
  final entry = lexiconEntryFor(exact);
  if (entry == null || entry.category == lexDigitCategory) return null;
  String? matchedWord;
  for (final m in RegExp(r'[a-z]+', caseSensitive: false).allMatches(exact)) {
    final w = m.group(0)!;
    if (lexiconLookup(w)?.emoji == entry.emoji) {
      matchedWord = w;
      break;
    }
  }
  // Suppress static photo when a modifier badge/count/tint transforms the item
  // (e.g. "Sleeping puppy" should show sleeping puppy art + 💤 rather than an
  // awake daytime dog crop filling the circle).
  final usePhoto = badge == null && (count == null || count <= 1) && matchedWord != null
      ? optionPhotoAsset(matchedWord)
      : null;
  return (
    glyph: entry.emoji,
    photo: usePhoto,
    badge: badge,
    tint: tint,
    count: count,
    scale: scale,
  );
}
