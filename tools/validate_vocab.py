#!/usr/bin/env python3
"""Validate Vocab Quest 2,000-word vocabulary dataset integrity."""
import json
import re
import sys
from pathlib import Path

DATA_PATH = Path(__file__).resolve().parent.parent / "data" / "vocab.json"
VALID_POS = {"n.", "v.", "adj.", "adv."}


def main() -> int:
    if not DATA_PATH.exists():
        print(f"ERROR: Missing {DATA_PATH}", file=sys.stderr)
        return 1

    data = json.loads(DATA_PATH.read_text(encoding="utf-8"))
    words = data.get("words", [])
    if len(words) != 2000:
        print(f"ERROR: Expected 2000 words, found {len(words)}", file=sys.stderr)
        return 1

    seen = set()
    per_level = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0}
    errors = []

    for idx, item in enumerate(words, start=1):
        word = str(item.get("word", "")).strip().lower()
        pos = str(item.get("pos", "")).strip()
        zh = str(item.get("zh", "")).strip()
        example = str(item.get("example", "")).strip()
        level = int(item.get("level", 0))

        if not re.fullmatch(r"[a-z]{3,18}", word):
            errors.append(f"Row {idx}: invalid word '{word}'")
        if word in seen:
            errors.append(f"Row {idx}: duplicate word '{word}'")
        seen.add(word)
        if level not in per_level:
            errors.append(f"Row {idx}: invalid level {level}")
        else:
            per_level[level] += 1
        if pos not in VALID_POS:
            errors.append(f"Row {idx}: invalid pos '{pos}' for '{word}'")
        if len(zh) < 2:
            errors.append(f"Row {idx}: empty/short zh for '{word}'")
        if not re.search(r"\b" + re.escape(word) + r"\b", example, re.IGNORECASE):
            errors.append(f"Row {idx}: example does not contain exact word '{word}': {example}")

    for lv, count in per_level.items():
        if count != 400:
            errors.append(f"Level {lv} has {count} words (expected 400)")

    if errors:
        for e in errors[:20]:
            print("ERROR:", e, file=sys.stderr)
        print(f"FAILED with {len(errors)} error(s).", file=sys.stderr)
        return 1

    print(f"PASS: {len(words)} unique English words validated across 5 tiers ({per_level}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
