import 'dart:math' as math;

import 'library_models.dart';

/// Generates fresh numeric/counting variants of eligible [LibQuestion]s per
/// play session so children practice the underlying skill rather than
/// memorizing static answers.
///
/// Supports English (`en`), French (`fr`), and Swahili (`sw`) arithmetic,
/// bar-comparison, and integer-option counting prompts while keeping the
/// declared [Visual] strictly synchronized with the prompt text.
LibQuestion proceduralizeQuestion(
  LibQuestion q, {
  required int seed,
  required String lang,
}) {
  if (lang != 'en' && lang != 'fr' && lang != 'sw') return q;
  if (q.options.length < 2 || q.answer < 0 || q.answer >= q.options.length) {
    return q;
  }

  final rng = math.Random(seed);
  final prompt = q.prompt;

  // 1. Bar comparison: "The dog bar reaches 9 and the cat bar reaches 5. How many more dogs?"
  final barRe = RegExp(
    r'^(.*?reaches\s+)(\d+)(.*?reaches\s+)(\d+)(\.\s*How many more\b.*)$',
    caseSensitive: false,
  );
  final barMatch = barRe.firstMatch(prompt);
  if (barMatch != null) {
    final oldA = int.tryParse(barMatch.group(2)!);
    final oldB = int.tryParse(barMatch.group(4)!);
    if (oldA != null && oldB != null && oldA > oldB) {
      final hi = 5 + rng.nextInt(6); // 5..10
      final lo = 1 + rng.nextInt(hi - 1); // 1..(hi-1)
      final ans = hi - lo;
      final newPrompt =
          '${barMatch.group(1)}$hi${barMatch.group(3)}$lo${barMatch.group(5)}';
      return _withNumericOptions(
        q,
        prompt: newPrompt,
        answerValue: ans,
        rng: rng,
        lang: lang,
        minVal: 1,
        maxVal: 15,
        visual: q.visual?.withAlt(newPrompt),
      );
    }
  }

  // 2. Simple standalone arithmetic: "What is 6 + 3?", "What is 5 - 2?", "What is 7 × 6?"
  // Guard: never rewrite prompts that carry additional numbers elsewhere in the
  // sentence (e.g. "You know 6 × 4 = 24. What is 24 divided by 4?" or
  // "What is 41 × 3, worked out by splitting 41 into 40 and 1?").
  final allNumbers = RegExp(r'\d+').allMatches(prompt).toList();
  final mathRe = RegExp(r'\b(\d{1,2})\s*([+\-−×x*])\s*(\d{1,2})\b');
  final mathMatch = mathRe.firstMatch(prompt);
  if (mathMatch != null && allNumbers.length == 2) {
    final oldA = int.tryParse(mathMatch.group(1)!);
    final op = mathMatch.group(2)!;
    final oldB = int.tryParse(mathMatch.group(3)!);
    final isDoublePrompt = oldA != null &&
        oldA == oldB &&
        RegExp(r'\b(double|maradufu)\b', caseSensitive: false).hasMatch(prompt);
    if (oldA != null && oldB != null) {
      final (a, b, ans) = switch (op) {
        '+' when isDoublePrompt => () {
            final d = 2 + rng.nextInt(8);
            return (d, d, d + d);
          }(),
        '+' => () {
            final maxOp = math.max(9, math.max(oldA, oldB));
            final na = 1 + rng.nextInt(maxOp);
            final nb = 1 + rng.nextInt(maxOp);
            return (na, nb, na + nb);
          }(),
        '-' || '−' => () {
            final maxOp = math.max(9, oldA);
            final na = 3 + rng.nextInt(math.max(2, maxOp - 2));
            final nb = 1 + rng.nextInt(na - 1);
            return (na, nb, na - nb);
          }(),
        _ => () {
            final na = 2 + rng.nextInt(8);
            final nb = 2 + rng.nextInt(8);
            return (na, nb, na * nb);
          }(),
      };
      final newPrompt = prompt.replaceRange(
        mathMatch.start,
        mathMatch.end,
        '$a $op $b',
      );
      return _withNumericOptions(
        q,
        prompt: newPrompt,
        answerValue: ans,
        rng: rng,
        lang: lang,
        minVal: 1,
        maxVal: (op == '×' || op == 'x' || op == '*') ? 81 : 30,
        visual: q.visual?.withAlt(newPrompt),
      );
    }
  }

  // 3. Pure visual counting questions ("How many balls?", "Count the ducks. How many?")
  // Guard: ONLY randomize when the stage is a dynamic `counting.array` scene
  // that reads its count from the answer, the prompt itself states NO numbers
  // or world-fact nouns (planets, sides, repeats, words, empty squares), and
  // all options are bare integers.
  final visual = q.visual;
  final isDynamicCountingScene =
      visual == null || (visual is SceneVisual && visual.ref == 'counting.array');
  final hasFixedFactWords = RegExp(
    r'\b(planets?|sides?|corners?|legs?|wheels?|days?|months?|words?|syllables?|letters?|repeats?|times|empty|left|tens|ones|hundreds|planètes|côtés|mots|sayari|pande|maneno)\b',
    caseSensitive: false,
  ).hasMatch(prompt);
  final isCounting = isDynamicCountingScene &&
      allNumbers.isEmpty &&
      !hasFixedFactWords &&
      RegExp(
        r'\b(how many|combien|ngapi|wangapi|vingapi|mangapi)\b',
        caseSensitive: false,
      ).hasMatch(prompt) &&
      q.options.every((o) => int.tryParse(o.label.trim()) != null);
  if (isCounting) {
    final oldAns = int.tryParse(q.options[q.answer].label.trim());
    if (oldAns != null && oldAns >= 1 && oldAns <= 12) {
      var nextCount = 2 + rng.nextInt(8); // 2..9
      if (nextCount == oldAns) {
        nextCount = nextCount == 9 ? 2 : nextCount + 1;
      }
      return _withNumericOptions(
        q,
        prompt: prompt,
        answerValue: nextCount,
        rng: rng,
        lang: lang,
        minVal: 1,
        maxVal: 12,
        visual: q.visual,
      );
    }
  }

  return q;
}

LibQuestion _withNumericOptions(
  LibQuestion q, {
  required String prompt,
  required int answerValue,
  required math.Random rng,
  required String lang,
  required int minVal,
  required int maxVal,
  Visual? visual,
}) {
  // Only replace options when every existing option is a bare integer.
  if (!q.options.every((o) => int.tryParse(o.label.trim()) != null)) {
    return q;
  }

  final count = q.options.length;
  final values = <int>{answerValue};
  var attempts = 0;
  while (values.length < count && attempts < 40) {
    attempts++;
    final delta = rng.nextInt(7) - 3; // -3..+3
    final candidate = (answerValue + delta).clamp(minVal, maxVal);
    if (candidate != answerValue) {
      values.add(candidate);
    }
  }
  var fallback = minVal;
  while (values.length < count) {
    if (!values.contains(fallback)) values.add(fallback);
    fallback++;
  }

  final list = values.toList()..shuffle(rng);
  final newAnswer = list.indexOf(answerValue);
  final feedback = switch (lang) {
    'fr' => 'Bravo ! La réponse est $answerValue.',
    'sw' => 'Vizuri! Jibu ni $answerValue.',
    _ => 'Great job! The answer is $answerValue.',
  };
  return LibQuestion(
    prompt: prompt,
    options: [for (final v in list) LibOption(label: '$v')],
    answer: newAnswer,
    correctFeedback: feedback,
    retryFeedback: q.retryFeedback,
    visual: visual ?? q.visual,
  );
}
