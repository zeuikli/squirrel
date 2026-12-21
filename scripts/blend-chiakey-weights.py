#!/usr/bin/env python3
"""Per-code mass-preserving log-linear weight blend between Stoat and ChiaKey.

Mutual-suspicion safeguard:
  - Updates ONLY weights of (text, code) entries ALREADY present in --stoat-dict.
  - Preserves the EXACT total weight mass of each shared pinyin code group.
  - Caps ChiaKey relative probability ratios to [1/cap, cap] vs Stoat to reject
    extreme upstream outliers (e.g. xiao2: 洨=8055 vs 學=12, she2: 蛇=19247 vs 什=8809).

Best validated setting (e4-pk-compare-20261215, 3,376 sentences, 8.8 MB .table.bin):
  --alpha 0.65 --cap 4.0  ->  2,956 / 3,376 = 87.56% (CER 1.97%, +31 vs Project Key B)

WARNING: ChiaKey data is CC BY-NC 4.0 (research / personal use only).
Do NOT commit or redistribute the generated blended .dict.yaml / .table.bin files.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
from pathlib import Path


def load_rows(path: Path) -> list[tuple[str, str, str]]:
    rows: list[tuple[str, str, str]] = []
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
            if len(parts) >= 2:
                rows.append((parts[0].strip(), parts[1].strip(), parts[2].strip() if len(parts) >= 3 else ""))
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description="Mass-preserving log-linear weight blend Stoat + ChiaKey")
    parser.add_argument("--stoat-dict", required=True)
    parser.add_argument("--chiakey-dict", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--alpha", type=float, default=0.65)
    parser.add_argument("--cap", type=float, default=4.0, help="Mutual-suspicion outlier ratio cap")
    args = parser.parse_args()

    stoat_rows = load_rows(Path(args.stoat_dict))
    chia_map: dict[str, dict[str, float]] = defaultdict(dict)
    for t, c, w in load_rows(Path(args.chiakey_dict)):
        try:
            fv = float(w)
            if fv > 0:
                chia_map[c][t] = fv
        except ValueError:
            pass

    by_code: dict[str, list[tuple[int, str, float]]] = defaultdict(list)
    for idx, (t, c, w) in enumerate(stoat_rows):
        try:
            fv = float(w)
            if fv > 0:
                by_code[c].append((idx, t, fv))
        except ValueError:
            pass

    new_rows = list(stoat_rows)
    changed = 0
    for code, items in by_code.items():
        if code not in chia_map:
            continue
        cmap = chia_map[code]
        common = [(idx, t, sw, cmap[t]) for idx, t, sw in items if t in cmap]
        if len(common) < 2:
            continue
        s_total = sum(sw for _, _, sw, _ in common)
        c_total = sum(cw for _, _, _, cw in common)
        if s_total <= 0 or c_total <= 0:
            continue
        blended = []
        for idx, t, sw, cw in common:
            ps = sw / s_total
            pc = cw / c_total
            pc_safe = max(ps / args.cap, min(pc, ps * args.cap))
            pb = (ps ** (1.0 - args.alpha)) * (pc_safe ** args.alpha)
            blended.append((idx, t, pb))
        b_total = sum(pb for _, _, pb in blended)
        for idx, t, pb in blended:
            nw = (pb / b_total) * s_total
            nw_str = str(max(1, round(nw))) if nw >= 10 else f"{max(0.1, round(nw, 1))}"
            if nw_str != new_rows[idx][2]:
                new_rows[idx] = (t, code, nw_str)
                changed += 1

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    name = out_path.name.removesuffix(".dict.yaml")
    with out_path.open("w", encoding="utf-8") as fh:
        fh.write(
            f"# Rime dictionary\n# encoding: utf-8\n"
            f"# Mutual-suspicion mass-preserving blend (alpha={args.alpha}, cap={args.cap}x)\n"
            f"# Personal research ONLY — ChiaKey weights are CC BY-NC 4.0.\n"
            f"---\nname: {name}\nversion: \"2026.12.21\"\nsort: by_weight\n"
            f"vocabulary: stoat_frequency\nmax_phrase_length: 1\n...\n"
        )
        for t, c, w in new_rows:
            fh.write(f"{t}\t{c}\t{w}\n" if w else f"{t}\t{c}\n")

    print(f"Wrote {out_path} ({len(new_rows):,} rows, changed={changed:,} weights, {out_path.stat().st_size/1024/1024:.2f} MB)")


if __name__ == "__main__":
    main()
