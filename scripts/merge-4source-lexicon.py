#!/usr/bin/env python3
"""Merge 4 Rime tone-numbered pinyin lexicons anchored on live Squirrel stoat_lexicon.

Sources (all local):
  1. Stoat       (Squirrel.app/Contents/SharedSupport/stoat_*.dict.yaml)
     — LAST-WINS across import order so stoat_taiwan / stoat_modern override stoat_phrases.
  2. Onion Plus  (https://github.com/oniondelta/Onion_Rime_Files, origin/main)
  3. ChiaKey     (https://github.com/chiakich/ChiaKey-Lexicon, converted via convert-chiakey-lexicon.py)
  4. Apple       (~/Library/Rime/apple_zh_hant.dict.yaml)

WARNING: Apple and ChiaKey data are for personal local use / research ONLY.
Do NOT commit or redistribute the generated .dict.yaml or .table.bin files.
"""
from __future__ import annotations

import argparse
from pathlib import Path


def iter_dict_rows(path: Path):
    with path.open("r", encoding="utf-8", errors="replace") as fh:
        in_body = False
        for raw in fh:
            line = raw.rstrip("\r\n")
            if not in_body:
                if line == "...":
                    in_body = True
                continue
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            text = parts[0].strip()
            code = parts[1].strip()
            weight = parts[2].strip() if len(parts) >= 3 else ""
            if not text or not code:
                continue
            if "(" in code or "＊" in code or "|" in code:
                continue
            yield text, code, weight


def main() -> None:
    parser = argparse.ArgumentParser(description="Build local 4-source fused Rime lexicon")
    parser.add_argument("--out", required=True, help="Output .dict.yaml path (keep local only)")
    parser.add_argument(
        "--stoat-dir",
        default=str(Path.home() / "Library/Input Methods/Squirrel.app/Contents/SharedSupport"),
    )
    parser.add_argument("--onion-terra", required=True)
    parser.add_argument("--onion-phrases", required=True)
    parser.add_argument("--chiakey", required=True)
    parser.add_argument("--apple", default=str(Path.home() / "Library/Rime/apple_zh_hant.dict.yaml"))
    parser.add_argument(
        "--fallback-weight",
        default="0",
        help="Weight for non-Stoat fallback entries (0 recommended: zero regression vs live Stoat)",
    )
    args = parser.parse_args()

    shared = Path(args.stoat_dir)
    stoat_files = [
        shared / "stoat_core.dict.yaml",
        shared / "stoat_colloquial.dict.yaml",
        shared / "stoat_zhuyin_inline.dict.yaml",
        shared / "stoat_phrases.dict.yaml",
        shared / "stoat_taiwan.dict.yaml",
        shared / "stoat_modern.dict.yaml",
        shared / "stoat_online.dict.yaml",
    ]

    entries: dict[tuple[str, str], str] = {}
    overridden = 0
    for sf in stoat_files:
        if not sf.exists():
            continue
        for text, code, weight in iter_dict_rows(sf):
            key = (text, code)
            if key in entries:
                overridden += 1
            entries[key] = weight
    counts = {"stoat": len(entries), "onion": 0, "chiakey": 0, "apple": 0}

    def add_fallback(source_name: str, path: Path):
        if not path.exists():
            raise FileNotFoundError(path)
        for text, code, _ in iter_dict_rows(path):
            key = (text, code)
            if key in entries:
                continue
            entries[key] = args.fallback_weight
            counts[source_name] += 1

    add_fallback("onion", Path(args.onion_terra))
    add_fallback("onion", Path(args.onion_phrases))
    add_fallback("chiakey", Path(args.chiakey))
    add_fallback("apple", Path(args.apple))

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    header = [
        "# Rime dictionary",
        "# encoding: utf-8",
        "# Local 4-source fused lexicon (LAST-WINS Stoat + FIRST-WINS Onion/ChiaKey/Apple)",
        "# Personal local use ONLY — do NOT commit or redistribute.",
        f"# fallback_weight={args.fallback_weight}, stoat_overrides={overridden}",
        "---",
        f"name: {out_path.name.removesuffix('.dict.yaml')}",
        'version: "2026.12.20"',
        "sort: by_weight",
        "vocabulary: stoat_frequency",
        "max_phrase_length: 1",
        "...",
    ]
    with out_path.open("w", encoding="utf-8") as fh:
        fh.write("\n".join(header) + "\n")
        for (text, code), weight in entries.items():
            if weight:
                fh.write(f"{text}\t{code}\t{weight}\n")
            else:
                fh.write(f"{text}\t{code}\n")

    print(
        f"Wrote {out_path} ({len(entries):,} rows, {out_path.stat().st_size/1024/1024:.2f} MB) | "
        + ", ".join(f"{k}={v:,}" for k, v in counts.items())
        + f" (stoat_overrides={overridden:,})"
    )


if __name__ == "__main__":
    main()
