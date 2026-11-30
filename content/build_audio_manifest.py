#!/usr/bin/env python3
"""Regenerates content/production/audio/audio_manifest.csv for all 684 items across EN/FR/SW."""
from __future__ import annotations

import csv
import json
from pathlib import Path

CONTENT_DIR = Path(__file__).resolve().parent
LIB_PATH = CONTENT_DIR / "watoto_content_library.json"
I18N_DIR = CONTENT_DIR / "i18n"
OUT_CSV = CONTENT_DIR / "production" / "audio" / "audio_manifest.csv"

LANGS = ("en", "fr", "sw")

DIRECTIONS = {
    "lesson.narration": "Warm friendly guide; clear and unhurried; invite the child to act.",
    "lesson.feedback": "Encouraging, upbeat confirmation; brief and positive.",
    "lesson.recap": "Friendly check-in question; clear and supportive.",
    "quiz.prompt": "Clear, curious question; steady pacing.",
    "quiz.option": "Crisp, distinct choice label.",
    "quiz.correct": "Warm celebration; affirm why the answer works.",
    "quiz.retry": "Gentle Socratic hint; never discouraging.",
    "story.narration": "Expressive storybook narrator; calm rhythm and warmth.",
}


def age_tone_for(stage: int) -> str:
    if stage <= 3:
        return "infant/toddler: soft, slow, sing-song; lots of warmth"
    if stage <= 5:
        return "preschool: playful, encouraging, clear articulation"
    if stage <= 7:
        return "early-primary: curious, friendly, steady pace"
    return "upper-primary: clear, respectful, engaging mentor tone"


def collect_item_keys(item: dict) -> list[tuple[str, str, str]]:
    """Returns list of (field, i18n_key, english_fallback)."""
    iid = item["id"]
    out: list[tuple[str, str, str]] = []
    for idx, step in enumerate(item.get("steps") or []):
        if step.get("feedback"):
            out.append(("lesson.feedback", f"{iid}.steps.{idx}.feedback", step["feedback"]))
        if step.get("narration"):
            out.append(("lesson.narration", f"{iid}.steps.{idx}.narration", step["narration"]))
    recap = item.get("recap")
    if isinstance(recap, dict):
        if recap.get("prompt"):
            out.append(("lesson.recap", f"{iid}.recap.prompt", recap["prompt"]))
        for oi, opt in enumerate(recap.get("options") or []):
            label = opt.get("label") if isinstance(opt, dict) else str(opt)
            if label:
                out.append(("quiz.option", f"{iid}.recap.options.{oi}.label", label))
        if recap.get("correctFeedback"):
            out.append(("quiz.correct", f"{iid}.recap.correctFeedback", recap["correctFeedback"]))
        if recap.get("retryFeedback"):
            out.append(("quiz.retry", f"{iid}.recap.retryFeedback", recap["retryFeedback"]))
    for qi, q in enumerate(item.get("questions") or []):
        if q.get("prompt"):
            out.append(("quiz.prompt", f"{iid}.questions.{qi}.prompt", q["prompt"]))
        for oi, opt in enumerate(q.get("options") or []):
            if opt.get("label"):
                out.append(("quiz.option", f"{iid}.questions.{qi}.options.{oi}.label", opt["label"]))
        if q.get("correctFeedback"):
            out.append(("quiz.correct", f"{iid}.questions.{qi}.correctFeedback", q["correctFeedback"]))
        if q.get("retryFeedback"):
            out.append(("quiz.retry", f"{iid}.questions.{qi}.retryFeedback", q["retryFeedback"]))
    for pi, p in enumerate(item.get("pages") or []):
        if p.get("narration"):
            out.append(("story.narration", f"{iid}.pages.{pi}.narration", p["narration"]))
    return out


def main() -> int:
    lib = json.loads(LIB_PATH.read_text(encoding="utf-8"))
    catalogs = {
        lang: json.loads((I18N_DIR / f"{lang}.json").read_text(encoding="utf-8"))
        for lang in LANGS
    }
    OUT_CSV.parent.mkdir(parents=True, exist_ok=True)
    fieldnames = [
        "audio_path",
        "language",
        "stage",
        "subject",
        "item_id",
        "item_type",
        "field",
        "i18n_key",
        "voice_direction",
        "age_tone",
        "words",
        "est_seconds",
        "review_for_locale",
        "text",
    ]
    row_count = 0
    with OUT_CSV.open("w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        for item in lib.get("content", []):
            stage = int(item["stage"])
            subject = item["subject"]
            iid = item["id"]
            itype = item["type"]
            tone = age_tone_for(stage)
            for field, key, en_text in collect_item_keys(item):
                direction = DIRECTIONS[field]
                for lang in LANGS:
                    text = (catalogs[lang].get(key) or en_text).strip()
                    if not text:
                        continue
                    words = len(text.split())
                    est_sec = round(max(1.2, words * 0.48 + 0.5), 1)
                    writer.writerow(
                        {
                            "audio_path": f"audio/{lang}/{key}.mp3",
                            "language": lang,
                            "stage": stage,
                            "subject": subject,
                            "item_id": iid,
                            "item_type": itype,
                            "field": field,
                            "i18n_key": key,
                            "voice_direction": direction,
                            "age_tone": tone,
                            "words": words,
                            "est_seconds": est_sec,
                            "review_for_locale": "",
                            "text": text,
                        }
                    )
                    row_count += 1
    print(f"Wrote {row_count} rows ({row_count // 3} keys/locale) to {OUT_CSV}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
