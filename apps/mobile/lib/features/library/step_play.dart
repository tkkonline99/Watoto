/// Resolves what the child should *do* on a lesson step — never a dead prompt.
///
/// Content often says "write", "type", or "how many?" while the item-level
/// interaction is only `tap`. This planner reads narration + action + feedback
/// and produces a concrete mechanic (number answer, multi-choice, array build,
/// or a real gesture).
library;

import 'comprehension_check.dart';
import 'library_models.dart';

/// Mechanics the player can render for one step.
enum StepMechanic {
  /// Big picture tap (default).
  tap,

  /// Tap N objects to count them.
  count,

  /// Drag into basket.
  drag,

  /// Enter a number (pad or big digit buttons).
  numberAnswer,

  /// Pick among emoji/word options (lexicon choice).
  multiChoice,

  /// Build an m×n array of dots.
  buildArray,

  /// Drag a battery, wire and bulb into a loop until the bulb lights.
  buildCircuit,

  /// Watch/celebrate — animated beat then one big "Go!" tap.
  celebrate,

  /// Fake code editor + RUN button.
  codeRun,

  /// Nothing to hunt for: the step explains, demonstrates or celebrates, and
  /// the child reads/listens then continues. Gets a plain "Got it!" button —
  /// pretending an emoji is a puzzle would be dishonest here.
  explain,
}

class StepPlayPlan {
  const StepPlayPlan({
    required this.mechanic,
    this.answer,
    this.choices = const [],
    this.figures = const [],
    this.choiceIndex = 0,
    this.count = 3,
    this.rows = 0,
    this.cols = 0,
    this.promptHint,
    this.workspace,
    this.codeLine,
    this.outputLine,
    this.codeTokens = const [],
    this.messageChoices = const [],
    this.codeChallenge,
    this.circuitMode,
    this.dragMode = 'basket',
    this.traceTarget,
    this.orderItems = const [],
    this.placeTargetIndex,
    this.dragItemLabel,
    this.dragTargetLabel,
    this.celebrateKind,
    this.sortPlan,
    this.writeSeedText,
  });

  final StepMechanic mechanic;

  /// Correct numeric answer when [mechanic] is [StepMechanic.numberAnswer].
  final int? answer;

  /// Labels for multi-choice (digits as strings or words).
  final List<String> choices;

  /// Picture ids parallel to [choices], when the options are drawn.
  final List<String> figures;
  final int choiceIndex;

  final int count;
  final int rows;
  final int cols;

  /// Short kid-facing hint under the prompt ("Type the number").
  final String? promptHint;

  /// Optional math workspace (long division / equation).
  final MathWorkspace? workspace;

  /// Coding mini-game: full line, printed output, tokens to assemble.
  final String? codeLine;
  final String? outputLine;
  final List<String> codeTokens;
  final List<String> messageChoices;
  final String? codeChallenge; // 'print' | 'variable' | 'loop' | 'if' | 'fix'

  /// Circuit builder direction: 'build' closes the loop, 'gap' opens it.
  /// The same board runs both ways — "Now open a gap in the wire" is the
  /// second half of the same idea, not a different exercise.
  final String? circuitMode;

  /// Sub-mode when [mechanic] is [StepMechanic.drag]:
  /// `'basket'` (drag item to target), `'place'` (place item into Top / Middle
  /// / End position slot), `'sort'` (multi-bin category sorting), `'trace'`
  /// (finger-tracing canvas), or `'order'` (sequence ordering rail).
  final String dragMode;

  /// Optional glyph/letter/shape to trace when [dragMode] is `'trace'`.
  final String? traceTarget;

  /// Ordered labels for [dragMode] == `'order'` (in the correct final order).
  /// Empty falls back to numbered `1, 2, 3` tiles.
  final List<String> orderItems;

  /// Target slot index when [dragMode] is `'place'`:
  /// `0` = Top, `1` = Middle, `2` = End / Bottom.
  final int? placeTargetIndex;

  /// Concrete label for the draggable token when extracted from the step.
  final String? dragItemLabel;

  /// Concrete label for the drop target when extracted from the step.
  final String? dragTargetLabel;

  /// Sub-kind when [mechanic] is [StepMechanic.celebrate]:
  /// `'physical'` (real movement/breath/song in the room),
  /// `'offline'` (real-world / off-screen challenge),
  /// `'action'` (on-screen interactive tap beat), or
  /// `'takeaway'` (lesson summary / reflection).
  final String? celebrateKind;

  /// Category bins and items when [dragMode] is `'sort'`.
  final SortCategoryPlan? sortPlan;

  /// Optional starter text to pre-offer in `'write'` mode (e.g. an unpunctuated
  /// sentence the child is asked to punctuate).
  final String? writeSeedText;
}

/// Multi-bin category sorting plan ("Sort into character and setting: ...").
class SortCategoryPlan {
  const SortCategoryPlan({
    required this.bins,
    required this.items,
    required this.answers,
  });

  final List<String> bins;
  final List<String> items;
  final List<int> answers;
}

/// Visual scaffold for place-value / division problems.
class MathWorkspace {
  const MathWorkspace({
    required this.dividend,
    required this.divisor,
    this.quotientSlots = 2,
  });

  final int dividend;
  final int divisor;
  final int quotientSlots;
}

/// Extract the first sensible integer answer from feedback or narration.
///
/// Content authors often put the *step* answer first ("1. So 84 ÷ 4 = 21") and
/// the final quotient later — prefer the leading pedagogical token so kids
/// aren't stuck typing a number that only appears later in the sentence.
int? extractNumericAnswer(String feedback, String narration) {
  // "2. Write it…" / "1. So 84 ÷ 4 = 21" / "6! Multiplication…"
  final lead = RegExp(r'^\s*(\d+)\s*[.!]').firstMatch(feedback);
  if (lead != null) return int.tryParse(lead.group(1)!);

  // Equation in *narration* for the current ask ("Divide 4 ÷ 4") before feedback
  // spoilers like the full quotient.
  final narrDiv = RegExp(
    r'(\d+)\s*[÷/]\s*(\d+)',
  ).firstMatch(narration);
  if (narrDiv != null &&
      !narration.contains('?') &&
      RegExp(r'divide|÷|/', caseSensitive: false).hasMatch(narration)) {
    final a = int.tryParse(narrDiv.group(1)!);
    final b = int.tryParse(narrDiv.group(2)!);
    if (a != null && b != null && b != 0 && a % b == 0) {
      // Prefer this only when feedback also starts with that quotient later.
      final q = a ~/ b;
      if (feedback.contains('$q') || feedback.isEmpty) return q;
    }
  }

  // "8 - 8 = 0" → last equation result when no leading "N." token.
  final eqAll = RegExp(r'=\s*(\d+)').allMatches(feedback).toList();
  if (eqAll.isNotEmpty) {
    return int.tryParse(eqAll.last.group(1)!);
  }

  final leadLoose = RegExp(r'^\s*(\d+)\b').firstMatch(feedback.trim());
  if (leadLoose != null) return int.tryParse(leadLoose.group(1)!);

  // "how many Xs in Y?" → Y ~/ X
  final howMany = RegExp(
    r'how many\s+(\d+)\s*\w*\s+in\s+(\d+)',
    caseSensitive: false,
  ).firstMatch(narration);
  if (howMany != null) {
    final a = int.tryParse(howMany.group(1)!);
    final b = int.tryParse(howMany.group(2)!);
    if (a != null && b != null && a > 0) return b ~/ a;
  }

  // "N × M = ?" → product
  final mul = RegExp(r'(\d+)\s*[×x*]\s*(\d+)\s*=\s*\?').firstMatch(narration);
  if (mul != null) {
    final a = int.tryParse(mul.group(1)!);
    final b = int.tryParse(mul.group(2)!);
    if (a != null && b != null) return a * b;
  }

  final div = RegExp(r'(\d+)\s*[÷/]\s*(\d+)\s*=\s*\?').firstMatch(narration);
  if (div != null) {
    final a = int.tryParse(div.group(1)!);
    final b = int.tryParse(div.group(2)!);
    if (a != null && b != null && b != 0) return a ~/ b;
  }

  // Bare "4 ÷ 4" / "4 / 4" in the prompt (no ?)
  if (narrDiv != null) {
    final a = int.tryParse(narrDiv.group(1)!);
    final b = int.tryParse(narrDiv.group(2)!);
    if (a != null && b != null && b != 0 && a % b == 0) return a ~/ b;
  }

  final eqNarr = RegExp(r'=\s*(\d+)').allMatches(narration).toList();
  if (eqNarr.isNotEmpty) {
    return int.tryParse(eqNarr.last.group(1)!);
  }

  return null;
}

MathWorkspace? _workspaceFrom(String narration) {
  final m = RegExp(r'(\d+)\s*[÷/]\s*(\d+)').firstMatch(narration);
  if (m == null) return null;
  final dividend = int.tryParse(m.group(1)!);
  final divisor = int.tryParse(m.group(2)!);
  if (dividend == null || divisor == null) return null;
  return MathWorkspace(dividend: dividend, divisor: divisor);
}

(int, int)? _arrayDims(String narration) {
  // "3 rows of 4" / "3 rows × 4"
  final m = RegExp(
    r'(\d+)\s*rows?\s*(?:of|×|x|\*)\s*(\d+)',
    caseSensitive: false,
  ).firstMatch(narration);
  if (m != null) {
    return (int.parse(m.group(1)!), int.parse(m.group(2)!));
  }
  final m2 = RegExp(r'(\d+)\s*[×x*]\s*(\d+)').firstMatch(narration);
  if (m2 != null) {
    return (int.parse(m2.group(1)!), int.parse(m2.group(2)!));
  }
  return null;
}

List<String> _digitChoices(int answer, {required int seed}) {
  final set = <int>{answer};
  var s = seed;
  final deltas = [1, -1, 2, -2, 3, 5, 10, answer + 1];
  for (final d in deltas) {
    final v = answer + d;
    if (v >= 0 && v <= 99 && v != answer) set.add(v);
    if (set.length >= 4) break;
    s = (s * 1103515245 + 12345) & 0x7fffffff;
  }
  while (set.length < 4) {
    s = (s * 1103515245 + 12345) & 0x7fffffff;
    set.add(s % 20);
  }
  final list = set.toList();
  s = seed;
  for (var i = list.length - 1; i > 0; i--) {
    s = (s * 1103515245 + 12345) & 0x7fffffff;
    final j = s % (i + 1);
    final tmp = list[i];
    list[i] = list[j];
    list[j] = tmp;
  }
  // Ensure answer present
  if (!list.contains(answer)) {
    list[0] = answer;
  }
  return list.map((e) => '$e').toList();
}

/// Pull a print("…") string or Output: line from content text.
String? extractPrintedText(String text) {
  final q = RegExp(r'print\s*\(\s*"([^"]*)"\s*\)').firstMatch(text);
  if (q != null) return q.group(1);
  final out = RegExp(
    r'(?:output(?:\s*box)?\s*shows?|output:|prints?:)\s*["“]?([^"”.\n]+)["”]?',
    caseSensitive: false,
  ).firstMatch(text);
  if (out != null) return out.group(1)!.trim();
  return null;
}

StepPlayPlan _codePlan(String narration, String feedback, int seed) {
  final lower = narration.toLowerCase();
  final printed = extractPrintedText(narration) ??
      extractPrintedText(feedback) ??
      'Hello, world!';

  // Order matters: more specific challenges first. ("your name AND your age"
  // must not fall into the generic "change the message" branch.)

  // Name + age on two lines.
  final wantsTwoLines = lower.contains('two lines') ||
      lower.contains('two line') ||
      (lower.contains('name') && lower.contains('age')) ||
      (lower.contains('name') && lower.contains('and') && lower.contains('age'));
  if (wantsTwoLines) {
    return const StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: 'print("Amani")\nprint(8)',
      outputLine: 'Amani\n8',
      codeChallenge: 'twoLines',
      messageChoices: ['Amani', 'Sam', 'Ada', 'Kibo', 'Zuri', 'Leo'],
      promptHint: '1) Pick your name  2) Set your age  3) Press RUN!',
    );
  }

  // Customize message inside quotes (not name+age).
  if (lower.contains('your own message') ||
      lower.contains('change the words') ||
      lower.contains('inside the quotes') ||
      (lower.contains('message') && lower.contains('run'))) {
    const msgs = [
      'Hello, world!',
      'Hi friend!',
      'I code!',
      'Yay robots!',
      'Be kind!',
    ];
    return StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: 'print("$printed")',
      outputLine: printed,
      messageChoices: msgs,
      codeChallenge: 'message',
      promptHint: 'Pick what the computer should say, then RUN!',
    );
  }

  // Variable lessons.
  if (lower.contains('name =') ||
      lower.contains('variable') ||
      lower.contains('age =') ||
      RegExp(r'\b\w+\s*=\s*"').hasMatch(narration) ||
      RegExp(r'\b\w+\s*=\s*\d+').hasMatch(narration)) {
    final name = RegExp(r'=\s*"([^"]+)"').firstMatch(narration)?.group(1) ??
        'Sam';
    return StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: 'name = "$name"\nprint(name)',
      outputLine: name,
      codeChallenge: 'variable',
      messageChoices: [name, 'Ada', 'Sam', 'Zuri', 'Kibo'],
      promptHint: 'Choose what the box remembers, then RUN!',
    );
  }

  // Loops.
  if (lower.contains('for ') ||
      lower.contains('range') ||
      lower.contains('loop') ||
      lower.contains('times')) {
    final loopMatch = RegExp(
      r'(?:range\s*\(\s*(\d+)\s*\)|(\d+)\s*times|\bx(\d+)\b)',
      caseSensitive: false,
    ).firstMatch(narration);
    final n = int.tryParse(
          loopMatch?.group(1) ??
              loopMatch?.group(2) ??
              loopMatch?.group(3) ??
              '',
        ) ??
        3;
    final line = List.filled(n, 'Hi').join('\n');
    return StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: 'for i in range($n):\n  print("Hi")',
      outputLine: line,
      codeChallenge: 'loop',
      answer: n,
      promptHint: 'Set how many times — then RUN the loop!',
    );
  }

  // If / else.
  if (lower.contains('if ') || lower.contains('else') || lower.contains('score')) {
    final win = !lower.contains('score to 4') && !lower.contains('score = 4');
    return StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: win
          ? 'score = 12\nif score >= 10:\n  print("You win!")'
          : 'score = 4\nif score >= 10:\n  print("You win!")\nelse:\n  print("Try again")',
      outputLine: win ? 'You win!' : 'Try again',
      codeChallenge: 'if',
      promptHint: 'Set the score, then RUN to see the decision!',
    );
  }

  // Debug / fix a typo (e.g. prnt("Hello") -> print("Hello")).
  if (lower.contains('typo') ||
      lower.contains('prnt') ||
      lower.contains('tap the bug') ||
      lower.contains('prints nothing')) {
    final typoMsg =
        RegExp(r'prnt\s*\(\s*"([^"]*)"\s*\)').firstMatch(narration)?.group(1) ??
            printed;
    return StepPlayPlan(
      mechanic: StepMechanic.codeRun,
      codeLine: 'prnt("$typoMsg")',
      outputLine: typoMsg,
      codeTokens: <String>['print', '(', '"$typoMsg"', ')'],
      codeChallenge: 'fix',
      promptHint: 'Fix the typo or type print("$typoMsg"), then RUN!',
    );
  }

  // Default first print() lesson — assemble tokens or type code, then run.
  final tokens = <String>['print', '(', '"$printed"', ')'];
  return StepPlayPlan(
    mechanic: StepMechanic.codeRun,
    codeLine: 'print("$printed")',
    outputLine: printed,
    codeTokens: tokens,
    codeChallenge: 'print',
    promptHint: 'Tap the blocks in order, then smash RUN!',
  );
}

/// Build the play plan for one step of a library lesson.
StepPlayPlan planStep({
  required LibraryItem item,
  required int stepIndex,
  required LessonStep step,
}) {
  final action = step.action.toLowerCase();
  final narration = step.narration;
  final feedback = step.feedback;
  final interaction = item.interaction.toLowerCase();
  final seed = item.id.hashCode ^ (stepIndex * 9973);

  // --- Explicit schema fields (locale-safe; preferred over EN heuristics) ---
  final explicit = _planFromExplicit(
    step,
    itemId: item.id,
    interaction: interaction,
    seed: seed,
  );
  if (explicit != null) return explicit;

  // --- Circuit builder ---
  // Matched on the *step* action only. The item-level interaction is
  // `build-circuit` for the whole lesson, and its later steps are ordinary
  // taps about what was just built — staging those as a board too would make
  // the child rebuild the circuit to answer a question about it.
  if (action.contains('circuit')) {
    return StepPlayPlan(
      mechanic: StepMechanic.buildCircuit,
      circuitMode: _circuitModeFrom(narration),
    );
  }

  // --- Explicit code-run (kid mini-game, not a vague RUN button) ---
  if (action.contains('code') || interaction.contains('code-run')) {
    return _codePlan(narration, feedback, seed);
  }

  // --- Build array ---
  if (action.contains('build-array') ||
      action.contains('array') ||
      narration.toLowerCase().contains('rows of') ||
      narration.toLowerCase().contains('build the array')) {
    final dims = _arrayDims(narration) ?? (3, 4);
    return StepPlayPlan(
      mechanic: StepMechanic.buildArray,
      rows: dims.$1,
      cols: dims.$2,
      answer: dims.$1 * dims.$2,
      promptHint: 'Tap to place every dot!',
    );
  }

  // --- Numeric input (write / type / how many / = ?) ---
  final wantsNumber = action == 'input' ||
      action.contains('input') ||
      narration.contains('?') ||
      RegExp(r'\b(how many|write|type|enter|fill)\b', caseSensitive: false)
          .hasMatch(narration) ||
      RegExp(r'=\s*\?').hasMatch(narration);

  final answer = extractNumericAnswer(feedback, narration);
  if (wantsNumber && answer != null) {
    final workspace = _workspaceFrom(narration) ??
        (item.title.toLowerCase().contains('division')
            ? _workspaceFrom('${item.title} $narration')
            : null);

    // Small answers → big tappable digits (more fun for little kids).
    // Larger → pad so multi-digit works.
    if (answer <= 12) {
      final choices = _digitChoices(answer, seed: seed);
      final idx = choices.indexOf('$answer');
      return StepPlayPlan(
        mechanic: StepMechanic.numberAnswer,
        answer: answer,
        choices: choices,
        choiceIndex: idx < 0 ? 0 : idx,
        promptHint: 'Tap the number!',
        workspace: workspace,
      );
    }
    return StepPlayPlan(
      mechanic: StepMechanic.numberAnswer,
      answer: answer,
      promptHint: 'Type your answer',
      workspace: workspace,
    );
  }

  // --- Count family ---
  if (action.contains('count') ||
      interaction.contains('count') ||
      interaction.contains('number-line')) {
    final n = answer ?? (2 + (stepIndex % 3));
    return StepPlayPlan(
      mechanic: StepMechanic.count,
      count: n.clamp(2, 6),
      promptHint: 'Tap each one to count!',
    );
  }

  // --- Drag family ---
  if (action.startsWith('drag') ||
      interaction.startsWith('drag') ||
      action.contains('order') ||
      action.contains('trace') ||
      interaction.contains('trace')) {
    return _buildDragPlan(
      itemId: item.id,
      action: action,
      interaction: interaction,
      narration: narration,
      feedback: feedback,
    );
  }

  // --- On-screen finger gestures ---
  // The narration promises a swipe / slide / drawn line; a plain tap would be
  // telling the child one thing and accepting another. The drag stage takes a
  // real finger movement (and still completes on a tap, so it stays doable for
  // the youngest hands).
  final gesture = _gesturePrompt(action, interaction, narration);
  if (gesture != null) {
    return _buildDragPlan(
      itemId: item.id,
      action: action,
      interaction: interaction,
      narration: narration,
      feedback: feedback,
      fallbackPrompt: gesture,
    );
  }

  // --- Off-screen actions (shake, clap, wave, breathe, sing) ---
  // These happen in the room, not on the glass. Staging them as "do it, then
  // tap when you're ready" is honest; a bare tap is not.
  final physical = _physicalPrompt(action, interaction, narration);
  if (physical != null) {
    return StepPlayPlan(
      mechanic: StepMechanic.celebrate,
      celebrateKind: action.contains('real-world') ? 'offline' : 'physical',
      promptHint: physical,
    );
  }

  // --- Celebrate / watch ---
  // Only once the gesture and body-action checks above have had their say:
  // a "watch" step that tells the child to clap is a clapping step, not a
  // watching one. What is left really is exposition, and gets an honest
  // "Got it!" rather than an anonymous picture to poke at.
  if (action.contains('celebrate') ||
      action.contains('watch') ||
      action == 'real-world') {
    return const StepPlayPlan(mechanic: StepMechanic.explain);
  }

  // --- Rhythm / along: tap N times with the beat ---
  if (action.contains('rhythm') ||
      action.contains('along') ||
      interaction.contains('rhythm') ||
      interaction.contains('along')) {
    return StepPlayPlan(
      mechanic: StepMechanic.count,
      count: (answer ?? 3).clamp(2, 6),
      promptHint: 'Tap along with the beat!',
    );
  }

  // A tap step only makes sense when the narration actually asks for one.
  if (_hasDirective(narration)) {
    return StepPlayPlan(
      mechanic: StepMechanic.tap,
      promptHint: _tapPrompt(narration),
    );
  }

  // Everything left either asks a question ("Ice is hard. What state is it?")
  // or teaches a fact ("23 × 4 … 20×4=80, 3×4=12."). Both become a real
  // multiple choice built from the step's own answer plus honest distractors,
  // so the child answers and finds out whether they were right.
  final check = comprehensionCheck(item: item, stepIndex: stepIndex);
  if (check != null) {
    return StepPlayPlan(
      mechanic: StepMechanic.multiChoice,
      choices: check.options,
      choiceIndex: check.answerIndex,
      promptHint: check.prompt,
    );
  }

  // Only when the step offers nothing checkable (a pure celebration, a
  // sound-effect beat) does it fall back to a continue button.
  return const StepPlayPlan(mechanic: StepMechanic.explain);
}

/// Verbs that ask the child to act on something on screen. Kept wide — the
/// content says "Pop the bubble", "Mix RED and BLUE", "Read the word" as often
/// as it says "Tap" — but only counted in *imperative* position.
///
/// Position matters more than the word: "The bottoms match, so add the tops"
/// and "Maps use a key to help us read them" are statements, and staging them
/// as something to tap is exactly the fake exercise this planner avoids. So the
/// verb must open a sentence or follow a connector ("Now open a gap…").
/// The verb alternation on its own, without the position rule.
///
/// Public because `step_coverage_test.dart` enforces a deliberately weaker
/// version of this rule (verb anywhere, not just in imperative position) and
/// used to keep its own hand-copied duplicate of the list. The two drifted the
/// moment a verb was added here, and the test failed on content that was
/// correct. One list, two rules built from it.
const directiveVerbs =
    r'tap|touch|press|find|point to|pick|choose|show me|can you find'
    r'|pop|mix|pour|push|pull|roll|ring|knock|squeeze|stack|build|match'
    r'|sort|read|open|close|feed|wash|catch|put|place|move'
    // Peekaboo verbs. Stage 1 spends six lessons hiding and revealing things,
    // and "lift the box" is as much an on-screen instruction as "pop it".
    r'|lift|cover|uncover|reach|shut|peek'
    // Hand verbs the foundation band leans on: "pat the tummy", "trace the
    // circle", "count the ducks", "wiggle your fingers".
    r'|pat|trace|count|wiggle|shake|clap|stomp|wave';

final _directiveVerb = RegExp(
  r'(?:^|[.!?]\s+|\b(?:and|then|now|next|first|also)\s+)'
  '($directiveVerbs)'
  r'\b',
  caseSensitive: false,
);

/// Whether the narration asks the child to do something on screen.
bool _hasDirective(String narration) =>
    _directiveVerb.hasMatch(narration.trimLeft());


/// A prompt naming the on-screen gesture the narration asks for, or null.
String? _gesturePrompt(String action, String interaction, String narration) {
  final n = narration.toLowerCase();
  final a = action.toLowerCase();
  final ai = '$a ${interaction.toLowerCase()}';
  if (ai.contains('swipe') || RegExp(r'\bswipe\b').hasMatch(n)) {
    return 'Swipe across the picture!';
  }
  if (ai.contains('slide') ||
      (RegExp(r'\bslide\b').hasMatch(n) &&
          !RegExp(r'\b(?:on|a|the)\s+slide\b').hasMatch(n))) {
    return 'Slide them together!';
  }
  if (a != 'celebrate' &&
      a != 'watch' &&
      (a.contains('draw') ||
          (RegExp(r'\b(draw|paint)\b').hasMatch(n) &&
              !RegExp(r'\bdraw\s+(?:a\s+)?conclusions?\b').hasMatch(n)))) {
    return 'Drag your finger to draw!';
  }
  if (RegExp(r'\broll\b').hasMatch(n)) return 'Swipe to roll it!';
  return null;
}

/// A prompt for an action the child does with their body, or null.
///
/// Uses properly grouped whole-word boundaries (`\b(sing|hum)\b`, never
/// `\bsing|hum\b`, which matched "single"!) and ignores non-physical science
/// facts, quoted coding function names (`'wave'`), and explicit on-screen taps.
String? _physicalPrompt(String action, String interaction, String narration) {
  final n = narration.toLowerCase();
  final a = action.toLowerCase();

  // Explicit physical step actions always win (check step action, NOT item
  // interaction, so a lesson's closing takeaway never inherits `tap-breathe`).
  if (a.contains('shake')) return 'Shake it — then tap!';
  if (a.contains('wave')) return 'Wave — then tap!';
  if (a.contains('breathe')) return 'Breathe with me — then tap!';
  if (a.contains('stretch')) return 'Stretch up tall — then tap!';

  // An explicit on-screen tap targeting a picture/button ("Tap the lungs",
  // "Tap the drum", "Tap to explore", "Tap to call 'wave'") is not a room
  // exercise unless it specifically asks to tap-and-clap/stomp/wave/sing.
  if (a == 'tap' &&
      RegExp(r'\btap\s+(?:the|to\s+(?!clap|stomp|wave\b|stretch|blow|sing))')
          .hasMatch(n)) {
    return null;
  }

  // Strip single-quoted identifiers (e.g. coding function `'wave'`).
  final unquoted = n.replaceAll(RegExp(r"'[^']*'"), '');

  if (RegExp(r'\bshake\b').hasMatch(unquoted) &&
      !RegExp(r'make it shake').hasMatch(unquoted)) {
    return 'Shake it — then tap!';
  }
  if (RegExp(r'\bwave\b').hasMatch(unquoted) &&
      !RegExp(r'(?:see it|tap to)\s+wave').hasMatch(unquoted)) {
    return 'Wave — then tap!';
  }
  if (RegExp(r'\bblow\s+(?:a\s+|one\s+more\s+)?(?:real\s+)?kiss\b')
      .hasMatch(unquoted)) {
    return 'Blow a kiss — then tap!';
  }
  if (RegExp(r'\b(breathe|blow)\b').hasMatch(unquoted) &&
      !RegExp(r'(?:help us|eat and|grow,\s*eat and)\s+breathe')
          .hasMatch(unquoted)) {
    return 'Breathe with me — then tap!';
  }
  if (RegExp(r'\b(clap|stomp|dance|wiggle|stretch)\b').hasMatch(unquoted) &&
      !RegExp(r'(?:music,\s*and\s*dance|it\s+wiggles)').hasMatch(unquoted)) {
    return 'Do it with me — then tap!';
  }
  if (RegExp(r'\b(sing|hum)\b').hasMatch(unquoted)) {
    return 'Sing along — then tap!';
  }
  // "real-world" steps send the child away from the glass ("Now touch YOUR
  // nose!"). Echo the instruction so the tap clearly means "I did it".
  if (a.contains('real-world')) {
    final clause = _instructionClause(narration);
    return clause == null ? 'Do it for real — then tap!' : '$clause — then tap!';
  }
  return null;
}

final _offlineChallengeStart = RegExp(
  r'^(?:sketch|write|find|name|ask|draw|run|test|measure|make|count|read|say|share|work out|describe|summari[sz]e|retell|give|check|watch|put|list|cut|fold|catch|look|argue|decide|listen|take|trace|next time|before you|at the end|add up|pick|point|roll|turn|pat|open|hide|peek|cover|crinkle|do you know|try|play|use|tell|show|help|choose|keep|practi[cs]e|plan|build|sort|spot|round|slide|press)\b',
  caseSensitive: false,
);

/// Classifies a [StepMechanic.celebrate] step so the UI presents an honest,
/// clear badge and action button rather than a mystery emoji circle.
String classifyCelebrateKind({
  required String action,
  required String narration,
  String? physicalPrompt,
}) {
  final a = action.toLowerCase();
  if (a.contains('real-world')) return 'offline';
  if (physicalPrompt != null) return 'physical';
  if (a == 'tap') return 'action';
  if (_offlineChallengeStart.hasMatch(narration.trimLeft())) return 'offline';
  return 'takeaway';
}

/// "Now touch YOUR nose!" -> "Touch YOUR nose". Null when no instruction is
/// recognisable.
String? _instructionClause(String narration) {
  final m = RegExp(
    r'\b(tap|touch|press|find|point to|pick|choose|hold|clap|wave|shake)\b'
    r'([^.!?]{2,32})',
    caseSensitive: false,
  ).firstMatch(narration);
  if (m == null) return null;
  final verb = m.group(1)!;
  final tail = m.group(2)!.trim();
  if (tail.isEmpty) return null;
  return '${verb[0].toUpperCase()}${verb.substring(1).toLowerCase()} $tail';
}

/// "Tap the little a." → "Tap the little a!" — echo what the child was asked
/// to find. Falls back to a friendly generic only when the sentence names no
/// target at all.
/// The prompt under the picture, or **null** when the caption above already
/// carries the instruction.
///
/// "Tap the cow." needs no second line: repeating it is noise, and replacing
/// it with an anonymous "Tap the picture!" is worse — it throws away the one
/// word the child needs. Only a directive buried inside a longer sentence
/// earns its own prompt.
String? _tapPrompt(String narration) {
  final match = RegExp(
    r'\b(?:tap|touch|press|find|point to|pick|choose)\b([^.!?]{2,40})',
    caseSensitive: false,
  ).firstMatch(narration);
  var tail = match?.group(1)?.trim() ?? '';
  // Keep the first clause only: "east (right), then south, then west" would be
  // a mouthful under a picture.
  final comma = tail.indexOf(',');
  if (comma > 1) tail = tail.substring(0, comma).trim();
  if (tail.isEmpty ||
      tail.toLowerCase().startsWith('to ') ||
      tail.length > 24) {
    return null;
  }
  // "A VERB is an action. Tap it." — "it" names nothing on its own. The
  // content marks the target with CAPS or quotes earlier in the sentence, so
  // say that instead: "Tap VERB!".
  if (_pronoun.hasMatch(tail)) {
    final referent = _referentIn(narration);
    return referent == null ? null : 'Tap $referent!';
  }

  final prompt = 'Tap $tail!';
  return _same(prompt, narration) ? null : prompt;
}

final _pronoun = RegExp(
  r'^(it|them|they|one|each|all|these|those)$',
  caseSensitive: false,
);

/// The thing an instruction like "Tap it" is pointing at: a quoted word, or a
/// SHOUTED concept the content is teaching. Null when the sentence names
/// neither — better a silent picture than a meaningless prompt.
String? _referentIn(String narration) {
  final quoted = RegExp("'([^']{1,20})'").firstMatch(narration);
  if (quoted != null) return "'${quoted.group(1)}'";
  final shouted = RegExp(r'\b([A-Z]{2,}(?:\s+[A-Z]{2,})?)\b').firstMatch(
    // Drop a leading capitalised sentence start so "HOT" wins over "The".
    narration,
  );
  final caps = shouted?.group(1);
  if (caps != null && caps.length > 1) return caps;
  return null;
}

final _punctuation = RegExp(r'[^a-z0-9]+');

bool _same(String a, String b) =>
    a.toLowerCase().replaceAll(_punctuation, '') ==
    b.toLowerCase().replaceAll(_punctuation, '');

/// Which way the circuit board runs for this step.
///
/// "Now open a gap in the wire" hands the child a lit loop to break; anything
/// else hands them loose parts to join. Getting this backwards would put an
/// empty board under an instruction to open a gap in it.
String _circuitModeFrom(String narration) =>
    RegExp(r'\b(gap|break|open|cut|remove|disconnect)\b', caseSensitive: false)
            .hasMatch(narration)
        ? 'gap'
        : 'build';

/// Whether a step's narration asks the child to write, type, punctuate,
/// describe, summarize, retell, list, or sketch a response.
bool stepInvitesTyping(String narration) {
  final t = narration.trim();
  if (t.isEmpty) return false;
  // Exclude finger-tracing a single letter ("Write the first letter of your own name").
  if (RegExp(
    r'\b(?:first\s+letter|herufi\s+ya\s+kwanza|première\s+lettre)\b',
    caseSensitive: false,
  ).hasMatch(t)) {
    return false;
  }
  // Imperative composition / reflection prompts in EN, SW, and FR.
  if (RegExp(
    r'^(?:write|type|punctuate|describe|summari[sz]e|retell|list\s+(?:three|two|four)|sketch|replace\s+the\s+weak\s+adjective|rewrite\s+this|andika|weka\s+alama|eleza|fupisha|simulia|orodhesha|chora\s+mpango|écris|ecris|tape|ponctue|décris|decris|résume|resume|raconte|dessine\s+un\s+plan)\b',
    caseSensitive: false,
  ).hasMatch(t)) {
    // "Rewrite this with a loop: forward, forward..." is a drag/order or code block step, keep write if no colon list or allow typing!
    if (RegExp(r'^rewrite\s+this\s+with\s+a\s+loop', caseSensitive: false)
        .hasMatch(t)) {
      return false;
    }
    return true;
  }
  // Mid-sentence directive to write/log a result, note, or equivalent fraction.
  if (RegExp(
    r'(?:\band\s+write\s+(?:the\s+|your\s+)?(?:result|answer|sentence|plan|story|note)\b|\b(?:record\s+results|log\s+your\s+data|make\s+a\s+fraction\s+equal\s+to|rekodi\s+matokeo|weka\s+data|tengeneza\s+sehemu\s+sawa|note\s+les\s+r[ée]sultats|enregistre\s+tes\s+donn[ée]es|fais\s+une\s+fraction\s+[ée]gale)\b)',
    caseSensitive: false,
  ).hasMatch(t)) {
    return true;
  }
  return false;
}

/// Extracts a starter sentence to edit/punctuate when a writing prompt supplies
/// one after a colon (e.g. `"Punctuate this: I am late shouted Omar from the gate."`).
String? extractWriteSeedText(String narration) {
  final m = RegExp(
    r'^(?:punctuate(?:\s+this)?|weka\s+alama[^:]*|ponctue[^:]*):\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(narration.trim());
  if (m == null) return null;
  var seed = m.group(1)!.trim();
  if (seed.endsWith('.')) {
    seed = seed.substring(0, seed.length - 1).trim();
  }
  return seed.isEmpty ? null : seed;
}

/// Extracts the target 2-digit number when a drag step asks the child to build
/// a place-value number out of ten-rods / ten-sticks and ones / cubes.
int? extractBaseTenTarget(String narration, [String feedback = '']) {
  final n = narration.toLowerCase();
  final mentionsBlocks = RegExp(
    r'\b(ten-rods?|ten-sticks?|fimbo\s+za\s+makumi|dizaines?)\b',
  ).hasMatch(n);
  final makeTwoDigit = RegExp(
    r'^(?:now\s+)?(?:make|build|unda|tengeneza|forme|fais)\s+(?:the\s+number\s+|nambari\s+|le\s+nombre\s+)?([1-9]\d)\b',
  ).firstMatch(n);
  if (!mentionsBlocks && makeTwoDigit == null) return null;

  if (makeTwoDigit != null) {
    return int.tryParse(makeTwoDigit.group(1)!);
  }
  final leadTwoDigit = RegExp(r'\b([1-9]\d)\b').firstMatch(n);
  if (leadTwoDigit != null) {
    return int.tryParse(leadTwoDigit.group(1)!);
  }
  // Recover from feedback ("1 ten, 7 ones. That is 17!").
  final fbMatch = RegExp(r'\b([1-9]\d)\b').allMatches(feedback).toList();
  if (fbMatch.isNotEmpty) {
    return int.tryParse(fbMatch.last.group(1)!);
  }
  return null;
}

/// Resolves which interactive sub-mechanic a [StepMechanic.drag] step should
/// render: `'write'` (interactive text pad), `'baseTen'` (ten-rods & ones
/// builder), `'trace'` (finger-tracing canvas), `'place'` (Top / Middle / End
/// positional placement), `'sort'` (multi-bin category sorting), `'order'`
/// (sequence rail), or `'basket'` (labeled drag-to-target).
String resolveDragMode({
  required String action,
  required String interaction,
  required String narration,
  String feedback = '',
}) {
  final a = action.toLowerCase();
  final i = interaction.toLowerCase();
  final n = narration.toLowerCase();
  if (a != 'trace' && a != 'draw' && stepInvitesTyping(narration)) {
    return 'write';
  }
  if (extractBaseTenTarget(narration, feedback) != null) {
    return 'baseTen';
  }
  final isIdiomOrCodeDraw =
      RegExp(r'\bdraw\s+(?:a\s+)?conclusions?\b').hasMatch(n) ||
      RegExp(r'\b(?:to\s+draw|draws?)\s+a\s+(?:square|triangle)\b').hasMatch(n);
  if (!isIdiomOrCodeDraw &&
      (a.contains('trace') ||
          a.contains('draw') ||
          i.contains('trace') ||
          RegExp(r'\b(trace|draw|paint|fuata|chora|tracer|dessine)\b')
              .hasMatch(n) ||
          RegExp(r'\bfirst\s+letter\s+of\s+your\s+own\s+name\b').hasMatch(n))) {
    return 'trace';
  }
  if (extractPlaceTargetIndex(narration) != null) {
    return 'place';
  }
  if (RegExp(
    r'\b(?:sort\s+(?:these|into)|panga\s+(?:haya|hivi|hawa|kwa kawaida)|trie\b[^.!?]*:)\b',
  ).hasMatch(n) && n.contains(':')) {
    return 'sort';
  }
  if (a.contains('order') ||
      a.contains('sequence') ||
      i.contains('order') ||
      RegExp(
        r'''\b(in order|into order|order the|order these|sequence|line up|arrange|big to small|small to big|small.*medium.*big|sort by height|oldest first|pyramid|backwards|build (a |the )?(sea )?chain|first,\s*next|spell\s+['"“”‘’]|épelle\s+['"“”‘’]|tahajia\s+['"“”‘’]|mpangilio|kwa mpangilio|dans l['’]ordre|en ordre|mets-les en ordre|aligne|rangez le cycle)\b''',
      ).hasMatch(n)) {
    return 'order';
  }
  return 'basket';
}

/// Returns the localized category bins, items, and expected bin indices for
/// multi-item category sorting steps across EN / SW / FR.
SortCategoryPlan? resolveSortCategoryPlan({
  required String itemId,
  required String narration,
  String lang = 'en',
}) {
  final nl = narration.toLowerCase();
  final isSortStep = nl.contains(':') &&
      RegExp(r'\b(sort\s+(?:these|into)|panga\s+(?:haya|hivi|hawa|kwa kawaida)|trie)\b')
          .hasMatch(nl);
  if (!isSortStep) return null;

  return switch (itemId) {
    's08.reading.lesson.04' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Mhusika', 'Mandhari'],
            items: ['Amina', 'Soko', 'Usiku wa manane', 'Mbwa mzee'],
            answers: [0, 1, 1, 0],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Personnage', 'Lieu / Temps'],
            items: ['Amina', 'Le marché', 'Minuit', 'Le vieux chien'],
            answers: [0, 1, 1, 0],
          ),
        _ => const SortCategoryPlan(
            bins: ['Character', 'Setting'],
            items: ['Amina', 'The market', 'Midnight', 'The old dog'],
            answers: [0, 1, 1, 0],
          ),
      },
    's08.science.lesson.04' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Gumu', 'Kiowevu', 'Gesi'],
            items: ['Jiwe', 'Maziwa', 'Mvuke', 'Kijiko', 'Hewa'],
            answers: [0, 1, 2, 0, 2],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Solide', 'Liquide', 'Gaz'],
            items: ['Une pierre', 'Du lait', 'De la vapeur', 'Une cuillère', "De l'air"],
            answers: [0, 1, 2, 0, 2],
          ),
        _ => const SortCategoryPlan(
            bins: ['Solid', 'Liquid', 'Gas'],
            items: ['A stone', 'Milk', 'Steam', 'A spoon', 'Air'],
            answers: [0, 1, 2, 0, 2],
          ),
      },
    's08.social.lesson.03' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Mji mzima huamua', 'Familia moja huamua'],
            items: ['Bustani mpya', 'Muda wa kulala', 'Njia ya basi'],
            answers: [0, 1, 0],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Toute la ville décide', 'Une famille décide'],
            items: ['Un parc', "L'heure du coucher", 'Une ligne de bus'],
            answers: [0, 1, 0],
          ),
        _ => const SortCategoryPlan(
            bins: ['Whole town decides', 'One family decides'],
            items: ['A new park', 'Bedtime', 'A bus route'],
            answers: [0, 1, 0],
          ),
      },
    's08.social.lesson.05' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Mzalishaji', 'Mlaji'],
            items: [
              'Mkulima analima mahindi',
              'Familia inakula',
              'Mshonaji anashona',
            ],
            answers: [0, 1, 0],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Producteur', 'Consommateur'],
            items: [
              'Un agriculteur',
              'Une famille qui dîne',
              'Un tailleur qui coud',
            ],
            answers: [0, 1, 0],
          ),
        _ => const SortCategoryPlan(
            bins: ['Producer', 'Consumer'],
            items: [
              'A farmer growing maize',
              'A family eating dinner',
              'A tailor sewing',
            ],
            answers: [0, 1, 0],
          ),
      },
    's08.writing.lesson.01' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Kawaida', 'Si kawaida'],
            items: ['walked', 'ran', 'jumped', 'ate'],
            answers: [0, 1, 0, 1],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Régulier', 'Irrégulier'],
            items: ['walked', 'ran', 'jumped', 'ate'],
            answers: [0, 1, 0, 1],
          ),
        _ => const SortCategoryPlan(
            bins: ['Regular', 'Irregular'],
            items: ['walked', 'ran', 'jumped', 'ate'],
            answers: [0, 1, 0, 1],
          ),
      },
    's09.social.lesson.01' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Hutungwa sheria', 'Hutekeleza', 'Huamua'],
            items: [
              'Kupitisha bajeti',
              'Kumkamata mwizi',
              'Kuamua sheria si ya haki',
            ],
            answers: [0, 1, 2],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Législatif', 'Exécutif', 'Judiciaire'],
            items: [
              'Voter un budget',
              'Arrêter un voleur',
              'Juger une loi injuste',
            ],
            answers: [0, 1, 2],
          ),
        _ => const SortCategoryPlan(
            bins: ['Makes laws', 'Carries out', 'Decides'],
            items: [
              'Passing a budget',
              'Arresting a thief',
              'Ruling a law unfair',
            ],
            answers: [0, 1, 2],
          ),
      },
    's09.social.lesson.03' => switch (lang) {
        'sw' => const SortCategoryPlan(
            bins: ['Haki', 'Wajibu'],
            items: ['Kwenda shule', 'Kuweka darasa safi', 'Kuwa salama'],
            answers: [0, 1, 0],
          ),
        'fr' => const SortCategoryPlan(
            bins: ['Droit', 'Devoir'],
            items: ["Aller à l'école", 'Ranger la classe', 'Être en sécurité'],
            answers: [0, 1, 0],
          ),
        _ => const SortCategoryPlan(
            bins: ['Right', 'Responsibility'],
            items: ['Going to school', 'Keeping the classroom tidy', 'Being safe'],
            answers: [0, 1, 0],
          ),
      },
    _ => null,
  };
}

/// Detects a positional placement instruction ("Drag it to the top",
/// "Drag them to the middle", "Drag it to the end", plus SW/FR equivalents).
/// Returns `0` (Top), `1` (Middle), `2` (End/Bottom), or `null` when the step
/// is not placing an item into a position slot.
int? extractPlaceTargetIndex(String narration) {
  final n = narration.toLowerCase();
  // Don't hijack explicit multi-item ordering prompts ("beginning, middle, end").
  if (RegExp(r'\b(in order|into order|pyramid|sequence|mpangilio|en ordre)\b')
      .hasMatch(n)) {
    return null;
  }
  final en = RegExp(
    r'\b(?:drag|put|place|move|pull|slide)\b[^.!?]{0,42}\b(?:to|at|in)\s+(?:the\s+)?(top|middle|center|centre|bottom|end)\b',
  ).firstMatch(n);
  if (en != null) {
    return switch (en.group(1)) {
      'top' => 0,
      'middle' || 'center' || 'centre' => 1,
      'bottom' || 'end' => 2,
      _ => null,
    };
  }
  final sw = RegExp(
    r'\b(?:vuta|buruta|weka|sogeza)\b[^.!?]{0,30}\b(juu|katikati|chini|mwisho|mwishoni)\b',
  ).firstMatch(n);
  if (sw != null) {
    return switch (sw.group(1)) {
      'juu' => 0,
      'katikati' => 1,
      'chini' || 'mwisho' || 'mwishoni' => 2,
      _ => null,
    };
  }
  final fr = RegExp(
    r'\b(?:glisse|déplace|place|mets)\b[^.!?]{0,35}\b(en haut|au milieu|en bas|à la fin)\b',
  ).firstMatch(n);
  if (fr != null) {
    return switch (fr.group(1)) {
      'en haut' => 0,
      'au milieu' => 1,
      'en bas' || 'à la fin' => 2,
      _ => null,
    };
  }
  return null;
}

String _titleCaseChip(String raw) {
  var s = raw.trim();
  // Strip wrapping quotes and trailing punctuation.
  s = s.replaceAll(RegExp(r"""^['"“”‘’]+|['"“”‘’.,!?…]+$"""), '').trim();
  if (s.isEmpty) return '';
  // Preserve single lowercase letters for spelling tasks ("c", "a", "t").
  if (s.length == 1) return s;
  return s[0].toUpperCase() + s.substring(1);
}

String _cleanOrderToken(String raw) {
  var s = raw.trim();
  s = s.replaceAll(
    RegExp(
      r'^(?:first|then|next|finally|and|last|a|an|kwanza|kisha|mwisho|na|puis|ensuite|enfin|et)\s+',
      caseSensitive: false,
    ),
    '',
  );
  s = s.replaceAll(
    RegExp(r'\s+at the (?:top|bottom|middle|end)$', caseSensitive: false),
    '',
  );
  return _titleCaseChip(s);
}

/// Reorders [items] to match the order they are confirmed in [feedback] when
/// the narration deliberately presented them scrambled (e.g., water cycle or
/// algorithm steps). Keeps [items] unchanged if [feedback] doesn't name them.
List<String> _reconcileOrderWithFeedback(List<String> items, String feedback) {
  if (items.length < 2 || feedback.trim().isEmpty) return items;
  final fb = feedback.toLowerCase();
  final positions = <int, int>{};
  for (var i = 0; i < items.length; i++) {
    final itemLower = items[i].toLowerCase();
    var pos = fb.indexOf(itemLower);
    if (pos < 0) {
      // Try distinctive words (length >= 3) from the item.
      final words = itemLower
          .split(RegExp(r'[^a-z0-9\u00C0-\u024F]+'))
          .where((w) => w.length >= 3 && !_orderStopWords.contains(w))
          .toList();
      for (final w in words) {
        final idx = fb.indexOf(w);
        if (idx >= 0 && (pos < 0 || idx < pos)) {
          pos = idx;
        }
      }
    }
    if (pos >= 0) positions[i] = pos;
  }
  // Only reorder when every item is uniquely located in feedback.
  if (positions.length != items.length) return items;
  if (positions.values.toSet().length != items.length) return items;
  final indices = List<int>.generate(items.length, (i) => i)
    ..sort((a, b) => positions[a]!.compareTo(positions[b]!));
  return [for (final i in indices) items[i]];
}

const _orderStopWords = <String>{
  'the',
  'and',
  'for',
  'you',
  'your',
  'them',
  'into',
  'from',
  'with',
  'that',
  'this',
  'were',
  'out',
  'two',
  'one',
  'are',
  'was',
};

/// Extracts the concrete sequence items from an ordering step's [narration]
/// and [feedback] (works in EN, SW, and FR). Returns an empty list when no
/// explicit sequence can be parsed cleanly.
List<String> extractOrderItems(String narration, String feedback) {
  final n = narration.trim();
  final lower = n.toLowerCase();

  // 1. Number range: "numbers 1 to 5", "from 1 to 3".
  final range = RegExp(r'\b(\d)\s+to\s+(\d)\b').firstMatch(lower);
  if (range != null) {
    final start = int.parse(range.group(1)!);
    final end = int.parse(range.group(2)!);
    if (end > start && end - start <= 5) {
      return [for (var v = start; v <= end; v++) '$v'];
    }
  }

  // 2. Reversed size prompt without explicit list: "big to small".
  if (lower.contains('big to small')) {
    return const ['Big', 'Medium', 'Small'];
  }

  // 3. Spelling letters: "Drag c, a, t in order." or "Now spell 'sun'."
  final spell = RegExp(
    r'\bdrag\s+([a-z0-9](?:\s*,\s*[a-z0-9]){1,5})\s+in\s+order\b',
    caseSensitive: false,
  ).firstMatch(n);
  if (spell != null) {
    return spell
        .group(1)!
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
  if (RegExp(r'\b(spell|épelle|tahajia)\b', caseSensitive: false).hasMatch(n)) {
    final makeWord = RegExp(
      r"""\b(?:make|fais|unda)\s+['"‘’]([A-Za-z]{2,8})['"‘’]""",
      caseSensitive: false,
    ).firstMatch(n);
    final spellWord = makeWord ??
        RegExp(
          r"""\b(?:spell|épelle|tahajia)\s+['"‘’]([A-Za-z]{2,8})['"‘’]""",
          caseSensitive: false,
        ).firstMatch(n);
    if (spellWord != null) {
      return spellWord.group(1)!.toLowerCase().split('');
    }
  }

  // 4. Colon-introduced list (EN/SW/FR): "Put ... in order: egg, tadpole, frog."
  final colonIdx = n.indexOf(':');
  if (colonIdx >= 0 && colonIdx + 2 < n.length) {
    var tail = n.substring(colonIdx + 1).trim();
    // Slash-separated quotes/clauses: "'A.' / 'B.' / 'C.'"
    if (tail.contains(' / ')) {
      final parts = tail
          .split(' / ')
          .map(_cleanOrderToken)
          .where((s) => s.isNotEmpty)
          .toList();
      if (parts.length >= 2 && parts.length <= 5) {
        return _reconcileOrderWithFeedback(parts, feedback);
      }
    }
    // Trim to the first sentence ending unless it's ellipsis ("1, 2, 3...").
    final sentEnd = RegExp(r'[.!?](?:\s|$)').firstMatch(tail);
    if (sentEnd != null) {
      tail = tail.substring(0, sentEnd.start).trim();
    }
    if (tail.contains(',')) {
      final rawParts = tail.split(',');
      final parts = <String>[];
      for (final p in rawParts) {
        final cleaned = _cleanOrderToken(p);
        if (cleaned.isNotEmpty) parts.add(cleaned);
      }
      if (parts.length >= 2 && parts.length <= 5) {
        return _reconcileOrderWithFeedback(parts, feedback);
      }
    }
    // "X before Y" (e.g., "Getting dressed: socks before shoes.")
    final before = RegExp(
      r'^([A-Za-z\u00C0-\u024F\s]{2,24})\s+before\s+([A-Za-z\u00C0-\u024F\s]{2,24})$',
      caseSensitive: false,
    ).firstMatch(tail);
    if (before != null) {
      final a = _cleanOrderToken(before.group(1)!);
      final b = _cleanOrderToken(before.group(2)!);
      if (a.isNotEmpty && b.isNotEmpty) return [a, b];
    }
  }

  // 5. "first, next, finally"
  if (RegExp(r'\bfirst,\s*next,\s*finally\b', caseSensitive: false)
      .hasMatch(n)) {
    return const ['First', 'Next', 'Finally'];
  }

  // 6. Fallback to a clean comma-list opening the feedback ("Lost, found, home.")
  final fbFirst = feedback.trim().split(RegExp(r'[.!?]')).first.trim();
  if (fbFirst.contains(',') && fbFirst.length <= 48) {
    final parts = fbFirst
        .split(',')
        .map(_cleanOrderToken)
        .where((s) => s.isNotEmpty && s.length <= 20)
        .toList();
    if (parts.length >= 2 && parts.length <= 4) {
      return parts;
    }
  }

  return const [];
}

/// Extracts concrete draggable item and target labels from an English drag
/// narration (e.g., `"The body paragraphs give... Drag them to the middle."` ->
/// `('Body paragraphs', 'Middle')`; `"Sort the apple into the fruits group."` ->
/// `('Apple', 'Fruits group')`).
(String?, String?) extractDragLabels(String narration) {
  final n = narration.trim();
  if (n.isEmpty) return (null, null);

  String? itemLabel;
  String? targetLabel;

  // Match "Drag/Sort/Put/Place <obj> to/into/in/on/onto <target>"
  final dragTo = RegExp(
    r"\b(?:drag|sort|put|place|move)\s+(?:the\s+|a\s+|an\s+)?([^.!?,'“”]{1,30}?)\s+(?:to|into|in|on|onto)\s+(?:the\s+)?(['‘][^'’]{1,28}['’]|[^.!?]{2,28})",
    caseSensitive: false,
  ).firstMatch(n);
  if (dragTo != null) {
    final rawItem = dragTo.group(1)!.trim();
    final rawTarget = dragTo.group(2)!.trim();
    if (!_pronoun.hasMatch(rawItem) &&
        !RegExp(r'^(one|each|each one|them all)$', caseSensitive: false)
            .hasMatch(rawItem)) {
      itemLabel = _titleCaseChip(rawItem);
    }
    if (!RegExp(r'^(there|here|home|where it belongs|its hole|the basket)$',
            caseSensitive: false)
        .hasMatch(rawTarget)) {
      targetLabel = _titleCaseChip(rawTarget);
    }
  } else {
    // Match "Drag <obj>." without explicit target ("Drag the warm coat.")
    final dragOnly = RegExp(
      r'\b(?:drag|sort|put|place)\s+(?:the\s+|a\s+|an\s+)?([^.!?,]{2,26})',
      caseSensitive: false,
    ).firstMatch(n);
    if (dragOnly != null) {
      final rawItem = dragOnly.group(1)!.trim();
      if (!_pronoun.hasMatch(rawItem) &&
          !RegExp(r'^(only those|it over|it across|them together)$',
                  caseSensitive: false)
              .hasMatch(rawItem)) {
        itemLabel = _titleCaseChip(rawItem);
      }
    }
  }

  // If the drag verb used a pronoun ("Drag it to the top", "Drag them to the
  // middle"), recover the subject from the opening sentence!
  if (itemLabel == null) {
    final leadSubject = RegExp(
      r'^(?:The|A|An)\s+([A-Za-z][A-Za-z\s-]{1,24}?)\s+(?:tells|give|gives|wraps|is|are|lives|uses|makes|carries|decides|goes|produces|consumes|help|helps)\b',
    ).firstMatch(n);
    if (leadSubject != null) {
      itemLabel = _titleCaseChip(leadSubject.group(1)!);
    } else {
      final bareSubject = RegExp(
        r'^([A-Z][a-z]+(?:\s+[a-z]+)?)\s+(?:is|are|goes|lives|uses|makes)\b',
      ).firstMatch(n);
      if (bareSubject != null &&
          !RegExp(r'^(It|This|That|Here|There|Now|One|We|You|They)$')
              .hasMatch(bareSubject.group(1)!)) {
        itemLabel = _titleCaseChip(bareSubject.group(1)!);
      }
    }
  }

  // Trim overly long phrases so chips stay tidy.
  if (itemLabel != null && itemLabel.length > 26) itemLabel = null;
  if (targetLabel != null && targetLabel.length > 26) targetLabel = null;
  return (itemLabel, targetLabel);
}

StepPlayPlan _buildDragPlan({
  required String itemId,
  required String action,
  required String interaction,
  required String narration,
  required String feedback,
  String? fallbackPrompt,
}) {
  final mode = resolveDragMode(
    action: action,
    interaction: interaction,
    narration: narration,
    feedback: feedback,
  );
  if (mode == 'write') {
    return StepPlayPlan(
      mechanic: StepMechanic.drag,
      dragMode: 'write',
      writeSeedText: extractWriteSeedText(narration),
      promptHint: 'Tap below to type your answer!',
    );
  }
  if (mode == 'baseTen') {
    final target = extractBaseTenTarget(narration, feedback) ?? 23;
    return StepPlayPlan(
      mechanic: StepMechanic.drag,
      dragMode: 'baseTen',
      answer: target,
      promptHint: 'Build $target with ten-rods and ones!',
    );
  }
  if (mode == 'trace') {
    return StepPlayPlan(
      mechanic: StepMechanic.drag,
      dragMode: 'trace',
      traceTarget: extractTraceTarget(narration),
      promptHint: fallbackPrompt ?? 'Trace it with your finger!',
    );
  }
  if (mode == 'place') {
    final targetIdx = extractPlaceTargetIndex(narration) ?? 1;
    final (itemLabel, _) = extractDragLabels(narration);
    final posHint = switch (targetIdx) {
      0 => 'Drag to the top!',
      1 => 'Drag to the middle!',
      _ => 'Drag to the end!',
    };
    return StepPlayPlan(
      mechanic: StepMechanic.drag,
      dragMode: 'place',
      placeTargetIndex: targetIdx,
      dragItemLabel: itemLabel,
      promptHint: posHint,
    );
  }
  if (mode == 'sort') {
    final sortPlan = resolveSortCategoryPlan(
      itemId: itemId,
      narration: narration,
    );
    if (sortPlan != null) {
      return StepPlayPlan(
        mechanic: StepMechanic.drag,
        dragMode: 'sort',
        sortPlan: sortPlan,
        promptHint: 'Sort each one into the right group!',
      );
    }
  }
  if (mode == 'order') {
    final items = extractOrderItems(narration, feedback);
    return StepPlayPlan(
      mechanic: StepMechanic.drag,
      dragMode: 'order',
      orderItems: items,
      promptHint: 'Put them in order!',
    );
  }
  final (itemLabel, targetLabel) = extractDragLabels(narration);
  final basketHint = fallbackPrompt ??
      (targetLabel != null ? 'Drag to $targetLabel!' : 'Drag it in!');
  return StepPlayPlan(
    mechanic: StepMechanic.drag,
    dragMode: 'basket',
    dragItemLabel: itemLabel,
    dragTargetLabel: targetLabel,
    promptHint: basketHint,
  );
}

/// Extracts the letter, digit, or shape glyph a tracing step asks the child to
/// trace, or null when the step's hero emoji should stand in.
String? extractTraceTarget(String narration) {
  final quoted = RegExp(r"""['"]([A-Za-z0-9]{1,2})['"]""").firstMatch(narration);
  if (quoted != null) return quoted.group(1);
  final letter = RegExp(
    r'\b(?:letter|herufi|lettre)\s+([A-Za-z])\b',
    caseSensitive: false,
  ).firstMatch(narration);
  if (letter != null) return letter.group(1)!.toUpperCase();
  final number = RegExp(
    r'\b(?:number|nambari|numéro|chiffre)\s+(\d{1,2})\b',
    caseSensitive: false,
  ).firstMatch(narration);
  if (number != null) return number.group(1);
  final lower = narration.toLowerCase();
  if (lower.contains('circle') || lower.contains('duara') || lower.contains('cercle')) {
    return '○';
  }
  if (lower.contains('triangle') || lower.contains('pembetatu')) {
    return '△';
  }
  if (lower.contains('square') || lower.contains('mraba') || lower.contains('carré')) {
    return '□';
  }
  if (lower.contains('zigzag')) {
    return '〰️';
  }
  return null;
}

/// Prefer author-supplied mechanic / answer / choices when present.
///
/// [interaction] is the item-level mechanic string. It is only ever used to
/// pick the *wording* of a prompt, never the mechanic itself: an explicitly
/// declared mechanic is authoritative. Prompts still read the English
/// narration, so a translated step falls back to the generic hint exactly as
/// it does today — but it now stages the right mechanic while doing so.
StepPlayPlan? _planFromExplicit(
  LessonStep step, {
  required String itemId,
  required String interaction,
  required int seed,
}) {
  final raw = step.mechanic?.trim().toLowerCase();
  if (raw == null || raw.isEmpty) {
    // Partial explicit: answer alone still beats EN heuristics for numbers.
    if (step.answer != null) {
      final answer = step.answer!;
      if (step.choices.isNotEmpty) {
        final idx = step.choiceIndex ?? step.choices.indexOf('$answer');
        return StepPlayPlan(
          mechanic: StepMechanic.numberAnswer,
          answer: answer,
          choices: step.choices,
          choiceIndex: idx < 0 ? 0 : idx,
          promptHint: 'Tap the number!',
        );
      }
      if (answer <= 12) {
        final choices = _digitChoices(answer, seed: seed);
        final idx = choices.indexOf('$answer');
        return StepPlayPlan(
          mechanic: StepMechanic.numberAnswer,
          answer: answer,
          choices: choices,
          choiceIndex: idx < 0 ? 0 : idx,
          promptHint: 'Tap the number!',
        );
      }
      return StepPlayPlan(
        mechanic: StepMechanic.numberAnswer,
        answer: answer,
        promptHint: 'Type your answer',
      );
    }
    return null;
  }

  StepMechanic? mech;
  for (final m in StepMechanic.values) {
    if (m.name.toLowerCase() == raw ||
        m.name.toLowerCase() == raw.replaceAll('-', '').replaceAll('_', '')) {
      mech = m;
      break;
    }
  }
  // Aliases
  mech ??= switch (raw) {
    'number' || 'input' || 'number_answer' || 'number-answer' =>
      StepMechanic.numberAnswer,
    'multi' || 'choice' || 'multi_choice' || 'multi-choice' =>
      StepMechanic.multiChoice,
    'array' || 'build_array' || 'build-array' => StepMechanic.buildArray,
    'code' || 'code_run' || 'code-run' => StepMechanic.codeRun,
    'real-world' || 'watch' => StepMechanic.celebrate,
    _ => null,
  };
  if (mech == null) return null;

  switch (mech) {
    case StepMechanic.numberAnswer:
      final answer = step.answer ?? extractNumericAnswer(step.feedback, step.narration);
      if (answer == null) {
        return const StepPlayPlan(
          mechanic: StepMechanic.numberAnswer,
          promptHint: 'Type your answer',
        );
      }
      // The workspace is the visual the child works the sum out on. The
      // heuristic path derives it from the narration; an explicit mechanic
      // must not cost them it.
      final workspace = _workspaceFrom(step.narration);
      if (step.choices.isNotEmpty) {
        final idx = step.choiceIndex ?? step.choices.indexOf('$answer');
        return StepPlayPlan(
          mechanic: StepMechanic.numberAnswer,
          answer: answer,
          choices: step.choices,
          choiceIndex: idx < 0 ? 0 : idx,
          promptHint: 'Tap the number!',
          workspace: workspace,
        );
      }
      if (answer <= 12) {
        final choices = _digitChoices(answer, seed: seed);
        final idx = choices.indexOf('$answer');
        return StepPlayPlan(
          mechanic: StepMechanic.numberAnswer,
          answer: answer,
          choices: choices,
          choiceIndex: idx < 0 ? 0 : idx,
          promptHint: 'Tap the number!',
          workspace: workspace,
        );
      }
      return StepPlayPlan(
        mechanic: StepMechanic.numberAnswer,
        answer: answer,
        promptHint: 'Type your answer',
        workspace: workspace,
      );
    case StepMechanic.multiChoice:
      return StepPlayPlan(
        mechanic: StepMechanic.multiChoice,
        choices: step.choices,
        figures: step.figures,
        choiceIndex: step.choiceIndex ?? 0,
        answer: step.answer,
        // The authored question, or nothing when the narration already asks it.
        promptHint: step.prompt,
      );
    case StepMechanic.count:
      final n = step.count ?? step.answer ?? 3;
      // Counting and keeping a beat are both "tap N times", but only one of
      // them is counting. The heuristic chain lets the count family answer
      // first and only reaches rhythm for what is left; mirror that, or a
      // clapping song starts telling the child to count.
      final a = step.action.toLowerCase();
      final counting = a.contains('count') ||
          interaction.contains('count') ||
          interaction.contains('number-line');
      final rhythmic = a.contains('rhythm') ||
          a.contains('along') ||
          interaction.contains('rhythm') ||
          interaction.contains('along');
      return StepPlayPlan(
        mechanic: StepMechanic.count,
        count: n.clamp(2, 8),
        promptHint: !counting && rhythmic
            ? 'Tap along with the beat!'
            : 'Tap each one to count!',
      );
    case StepMechanic.buildArray:
      final r = step.rows ?? 3;
      final c = step.cols ?? 4;
      return StepPlayPlan(
        mechanic: StepMechanic.buildArray,
        rows: r,
        cols: c,
        answer: step.answer ?? (r * c),
        promptHint: 'Tap to place every dot!',
      );
    case StepMechanic.buildCircuit:
      // The board prints its own instruction next to the sockets, so there is
      // no hint to add here without saying it twice.
      return StepPlayPlan(
        mechanic: StepMechanic.buildCircuit,
        circuitMode: _circuitModeFrom(step.narration),
      );
    case StepMechanic.drag:
      // "Swipe across the picture!" and "Trace it with your finger!" are very
      // different instructions to a child. Recover the specific one, in the
      // same order the heuristic chain would have: the drag family answers
      // first and never consults the gesture prompts, so a declared mechanic
      // must not either, or a tracing step starts saying "draw".
      final act = step.action.toLowerCase();
      final dragFamily = act.startsWith('drag') ||
          interaction.startsWith('drag') ||
          act.contains('order') ||
          act.contains('trace') ||
          interaction.contains('trace');
      return _buildDragPlan(
        itemId: itemId,
        action: act,
        interaction: interaction,
        narration: step.narration,
        feedback: step.feedback,
        fallbackPrompt: dragFamily
            ? null
            : _gesturePrompt(step.action, interaction, step.narration),
      );
    case StepMechanic.celebrate:
      // Distinguish genuine physical exercises, off-screen challenges,
      // interactive taps, and lesson takeaways so the UI never shows a
      // mismatched "Sing along" or mystery emoji circle.
      final physical =
          _physicalPrompt(step.action, interaction, step.narration);
      final kind = classifyCelebrateKind(
        action: step.action,
        narration: step.narration,
        physicalPrompt: physical,
      );
      final hint = switch (kind) {
        'physical' => physical,
        'offline' => step.action.toLowerCase().contains('real-world')
            ? physical
            : null,
        'action' => _tapPrompt(step.narration),
        _ => null,
      };
      return StepPlayPlan(
        mechanic: StepMechanic.celebrate,
        celebrateKind: kind,
        promptHint: hint,
      );
    case StepMechanic.explain:
      // Author-declared watch/explain: nothing to hunt for, so the child
      // gets the picture and a "Got it!" rather than a poke-the-emoji puzzle.
      return const StepPlayPlan(mechanic: StepMechanic.explain);
    case StepMechanic.codeRun:
      return _codePlan(step.narration, step.feedback, seed);
    case StepMechanic.tap:
      // The heuristic path checks `_hasDirective` before staging a tap, to
      // stop itself inventing a puzzle out of an expository line. A declared
      // tap has already had that decision made by an author (or by
      // tool/bake_mechanics.dart, which asked the same question of the
      // English text). Asking again here would re-run an English regex over
      // Swahili narration and quietly downgrade the step to "Got it!".
      return StepPlayPlan(
        mechanic: StepMechanic.tap,
        promptHint: _tapPrompt(step.narration),
      );
  }
}
