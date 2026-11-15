# v1 scope — which stages ship

**Decision: v1 ships all 10 stages (ages 0–10, 57 subjects, 684 items).**

> Originally scoped at 0–6 (and then 0–7 after `content/author_stage7.py`),
> stages 8, 9, and 10 have since been authored to full tier depth across all
> three item types (`lessons`, `quizzes`, `stories`) in English, Swahili (`sw`),
> and French (`fr`), raising `maxPublishedStage` to `10`.

Enforced by `maxPublishedStage` in
[`apps/mobile/lib/core/config/publish_config.dart`](../apps/mobile/lib/core/config/publish_config.dart),
guarded by [`apps/mobile/test/published_stages_test.dart`](../apps/mobile/test/published_stages_test.dart)
and [`apps/mobile/test/lesson_depth_test.dart`](../apps/mobile/test/lesson_depth_test.dart).

## Why

Depth is measured per design tier by `apps/mobile/test/lesson_depth_test.dart` —
lessons 4/6/8/8 steps, quizzes 2/3/4/4 questions, stories 4/5/6/6 pages, by tier.
All 10 stages (ages 0–10, 57 subjects, 684 items) now meet their tier depth
targets across all three item types in English, Swahili (`sw`), and French (`fr`).

## Narrowing a build

`curriculumStages` holds all ten stages as reference data, and `maxPublishedStage`
(default `10`) governs what a child is offered:

1. **Focused release (e.g. ages 0–6):** build with
   `--dart-define=WATOTO_MAX_STAGE=6` (or `=7` for 0–7) and update
   [STORE_LISTING.md](STORE_LISTING.md) age-range copy to match.
2. **Full curriculum release (default):** `maxPublishedStage = 10` ships all
   10 stages (ages 0–10).

The test suite passes at either setting — the guards in `published_stages_test.dart`
are written against `maxPublishedStage`, not against a literal stage count.

## Consequences to remember at submission

- Store listing, age rating and screenshots in [STORE_LISTING.md](STORE_LISTING.md)
  must match the `WATOTO_MAX_STAGE` value used for the release build (default: **0–10**).
- `effectiveFreeStageMax` follows `maxPublishedStage` when `PUBLISH_FREE_ONLY=true`.
- A device that ran an earlier build with a higher cap can hold a
  `preferredStage` above it. `stageForChild` and the curriculum screen both
  clamp, so that resolves to the top published stage rather than an empty one.
