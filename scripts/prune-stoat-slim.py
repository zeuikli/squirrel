#!/usr/bin/env python3
"""Build a compressed, 100% pure-Stoat Rime lexicon with tiered length/weight pruning.

Preserves LAST-WINS import order (stoat_taiwan / stoat_modern override stoat_phrases),
and keeps ALL 1..max_keep_len character words regardless of weight because 1-3 char
everyday phrases are critical for homophone disambiguation.

Optional tiered flags (--min-w4, --min-w5) allow preserving 4-char idioms (e.g. 三心二意 w=2,
變幻莫測 w=3) while aggressively trimming low-weight 5+ char phrases (which show 0.00% delta
on both e4 3,376 and unseen 969 up to w<10):

Validated Pareto points (char_model.weight=0.5, collocation_penalty=-12, max_sentences=8, max_homophones=12):
  Full pure Stoat (14.0 MB):  e4 2,928 (86.73%) | unseen969 762 (78.64%, CER 5.20%)
  --min-w4 2 --min-w5 10 (11.54 MB): e4 2,920 (86.49%) | unseen969 760 (78.43%, CER 5.33%)
  --min-w4 3 --min-w5 10 (10.07 MB): e4 2,909 (86.17%) | unseen969 757 (78.12%, CER 5.42%)
  --min-w4 4 --min-w5 10  (8.71 MB): e4 2,909 (86.17%) | unseen969 752 (77.61%, CER 5.59%)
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
    parser = argparse.ArgumentParser(description="Tiered pure-Stoat lexicon pruner for size and latency")
    parser.add_argument(
        "--stoat-dir",
        default=str(Path.home() / "Library/Input Methods/Squirrel.app/Contents/SharedSupport"),
    )
    parser.add_argument("--out", required=True)
    parser.add_argument("--max-keep-len", type=int, default=3, help="Keep all phrase entries with len <= N")
    parser.add_argument("--min-long-weight", type=float, default=4.0, help="Fallback threshold for len > max-keep-len")
    parser.add_argument("--min-w4", type=float, default=None, help="Override min weight for 4-char phrases/idioms")
    parser.add_argument("--min-w5", type=float, default=None, help="Override min weight for 5+-char phrases")
    args = parser.parse_args()

    w4_min = args.min_long_weight if args.min_w4 is None else args.min_w4
    w5_min = args.min_long_weight if args.min_w5 is None else args.min_w5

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
        L = len(t)
        keep = (
            L <= args.max_keep_len
            or (L == 4 and fw >= w4_min)
            or (L >= 5 and fw >= w5_min)
        )
        if keep:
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
            f"# Tiered pure-Stoat lexicon: keep len<={args.max_keep_len}, len==4 w>={w4_min}, len>=5 w>={w5_min}\n"
            f"---\nname: {name}\nversion: \"2026.12.21\"\nsort: by_weight\n"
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
