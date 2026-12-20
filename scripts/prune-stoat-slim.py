#!/usr/bin/env python3
"""Build a compressed, 100% pure-Stoat Rime lexicon by pruning low-weight long phrases.

Preserves LAST-WINS import order (stoat_taiwan / stoat_modern override stoat_phrases),
and keeps ALL 1..max_keep_len character words regardless of weight because 1-3 char
everyday phrases are critical for homophone disambiguation.

Recommended setting (Pareto winner, beats Project Key B at 8.8 MB / p50 24.71 ms):
  --max-keep-len 3 --min-long-weight 4
  with bopomo_onion.custom.yaml patch: stoat/char_model/weight: 0.55
"""
from __future__ import annotations

import argparse
from pathlib import Path


def iter_rows(path: Path):
    in_body = False
    with path.open("r", encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            line = raw.rstrip("\r\n")
            if not in_body:
                if line == "...":
                    in_body = True
                continue
            if not line or line.startswith("#") or "\t" not in line:
                continue
            parts = line.split("\t")
            if len(parts) >= 2 and parts[0].strip() and parts[1].strip():
                yield parts[0].strip(), parts[1].strip(), (parts[2].strip() if len(parts) >= 3 else "")


def main() -> None:
    parser = argparse.ArgumentParser(description="Prune Stoat lexicon cleanly for size and latency")
    parser.add_argument(
        "--stoat-dir",
        default=str(Path.home() / "Library/Input Methods/Squirrel.app/Contents/SharedSupport"),
    )
    parser.add_argument("--out", required=True)
    parser.add_argument("--max-keep-len", type=int, default=3, help="Keep all phrase entries with len <= N")
    parser.add_argument("--min-long-weight", type=float, default=4.0, help="Keep longer phrases with weight >= W")
    args = parser.parse_args()

    shared = Path(args.stoat_dir)
    core_first = [
        shared / "stoat_core.dict.yaml",
        shared / "stoat_colloquial.dict.yaml",
        shared / "stoat_zhuyin_inline.dict.yaml",
    ]
    core_last = [
        shared / "stoat_taiwan.dict.yaml",
        shared / "stoat_modern.dict.yaml",
        shared / "stoat_online.dict.yaml",
    ]
    phrases_file = shared / "stoat_phrases.dict.yaml"

    entries: dict[tuple[str, str], str] = {}
    for f in core_first:
        if f.exists():
            for t, c, w in iter_rows(f):
                entries[(t, c)] = w

    kept_phrases = 0
    dropped_phrases = 0
    for t, c, w in iter_rows(phrases_file):
        try:
            fw = float(w)
        except ValueError:
            fw = 999.0  # preserve percentage / special entries
        if len(t) <= args.max_keep_len or fw >= args.min_long_weight:
            entries[(t, c)] = w
            kept_phrases += 1
        else:
            dropped_phrases += 1

    for f in core_last:
        if f.exists():
            for t, c, w in iter_rows(f):
                entries[(t, c)] = w

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    name = out_path.name.removesuffix(".dict.yaml")
    with out_path.open("w", encoding="utf-8") as fh:
        fh.write(
            f"# Rime dictionary\n# encoding: utf-8\n"
            f"# Pruned pure-Stoat lexicon: keep len<={args.max_keep_len} or weight>={args.min_long_weight}\n"
            f"---\nname: {name}\nversion: \"2026.12.20\"\nsort: by_weight\n"
            f"vocabulary: stoat_frequency\nmax_phrase_length: 1\n...\n"
        )
        for (t, c), w in entries.items():
            fh.write(f"{t}\t{c}\t{w}\n" if w else f"{t}\t{c}\n")

    print(
        f"Wrote {out_path} ({len(entries):,} rows, {out_path.stat().st_size/1024/1024:.2f} MB) | "
        f"phrases kept={kept_phrases:,}, dropped={dropped_phrases:,}"
    )


if __name__ == "__main__":
    main()
