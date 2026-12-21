#!/usr/bin/env python3
"""Build a clean, collision-free inline English dictionary for Rime bopomo_onion.

Features:
  1. Drops 2-3 letter garbage abbreviations that collide with Zhuyin (e.g. bj, xu).
  2. Automatically excludes ALL valid 1-syllable toneless Daqian Bopomofo key sequences.
  3. Includes curated modern tech words with canonical casing (GitHub, macOS, TypeScript, ...).
  4. Includes common English typo auto-corrections (lowercase & capitalized, e.g. buikd->build,
     gihub->GitHub, recieve->receive, comit->commit, reivew->review).
"""
from __future__ import annotations

import argparse
from pathlib import Path

# Canonical casing for common tech / brand terms (code -> display text)
TECH_CANONICAL: dict[str, str] = {
    "github": "GitHub",
    "gitlab": "GitLab",
    "chatgpt": "ChatGPT",
    "openai": "OpenAI",
    "claude": "Claude",
    "gemini": "Gemini",
    "antigravity": "Antigravity",
    "macos": "macOS",
    "ios": "iOS",
    "iphone": "iPhone",
    "ipad": "iPad",
    "macbook": "MacBook",
    "xcode": "Xcode",
    "cursor": "Cursor",
    "figma": "Figma",
    "vercel": "Vercel",
    "cloudflare": "Cloudflare",
    "supabase": "Supabase",
    "kotlin": "Kotlin",
    "golang": "Golang",
    "nextjs": "NextJS",
    "javascript": "JavaScript",
    "typescript": "TypeScript",
    "youtube": "YouTube",
    "linkedin": "LinkedIn",
    "wikipedia": "Wikipedia",
    "stackoverflow": "StackOverflow",
    "squirrel": "Squirrel",
    "stoat": "Stoat",
    "rime": "Rime",
    "projectkey": "ProjectKey",
    "chiakey": "ChiaKey",
    "bopomola": "BopoMola",
    "readme": "README",
    # Safe 3-letter tech words (checked against valid Bopomofo syllables below)
    "api": "api", "app": "app", "bug": "bug", "cli": "cli",
    "cpu": "cpu", "css": "css", "csv": "csv", "dmg": "dmg",
    "dns": "dns", "git": "git", "gpu": "gpu", "gui": "gui",
    "jpg": "jpg", "llm": "llm", "mac": "mac", "pdf": "pdf",
    "png": "png", "ram": "ram", "sdk": "sdk", "sql": "sql",
    "ssh": "ssh", "svg": "svg", "tsv": "tsv", "url": "url",
    "usb": "usb", "vim": "vim", "vue": "vue", "xml": "xml",
    "zip": "zip", "json": "json", "yaml": "yaml",
}

# Common English typo auto-corrections (typo_lower -> corrected_text)
# Both lowercase and first-letter-capitalized codes are registered.
TYPO_FIXES: dict[str, str] = {
    # Dev / everyday workflow typos
    "buikd": "build", "biuld": "build", "bulid": "build", "builk": "build",
    "gihub": "GitHub", "gtihub": "GitHub", "githb": "GitHub", "githbu": "GitHub", "gituhb": "GitHub",
    "githun": "GitHub", "githuv": "GitHub",
    "reivew": "review", "reveiw": "review", "revire": "review",
    "comit": "commit", "commmit": "commit", "commti": "commit",
    "brnach": "branch", "barcnh": "branch", "brach": "branch",
    "merg": "merge", "megre": "merge",
    "puhs": "push", "puah": "push", "psuh": "push",
    "pytohn": "python", "pyhton": "python",
    "swfit": "swift", "siwft": "swift",
    "doker": "docker", "dcoker": "docker",
    "claud": "Claude", "calude": "Claude",
    "gmini": "Gemini", "gemni": "Gemini",
    "squrrel": "Squirrel", "squirel": "Squirrel", "squirrell": "Squirrel",
    "excode": "Xcode", "xcdoe": "Xcode",
    "gihlab": "GitLab", "gtilab": "GitLab",
    "chagpt": "ChatGPT", "chatgtp": "ChatGPT",
    "macso": "macOS", "maocs": "macOS",
    "iphoen": "iPhone", "ihpone": "iPhone",
    # General high-frequency English spelling typos
    "teh": "the", "adn": "and", "wiht": "with", "taht": "that", "htis": "this",
    "waht": "what", "wich": "which", "thier": "their", "abotu": "about", "jsut": "just",
    "recieve": "receive", "seperate": "separate", "occured": "occurred",
    "untill": "until", "becuase": "because", "definately": "definitely",
    "accomodate": "accommodate", "enviroment": "environment", "occurence": "occurrence",
    "sucess": "success", "tpye": "type", "fomr": "form",
    "dont": "don't", "cant": "can't", "wont": "won't", "didnt": "didn't",
    "doesnt": "doesn't", "isnt": "isn't", "wasnt": "wasn't", "arent": "aren't",
    "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't",
    "gogle": "google", "yotuube": "YouTube", "youtuve": "YouTube",
    "javascrpt": "JavaScript", "typescrpt": "TypeScript",
}


def valid_bopomofo_syllables() -> set[str]:
    inits = set("1qaz2wsxedcrfv5tgbyhn") | {""}
    meds = set("ujm") | {""}
    fins = set("8ik,9ol.0p;/-") | {""}
    out = set()
    for a in inits:
        for b in meds:
            for c in fins:
                s = a + b + c
                if s:
                    out.add(s)
    return out


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=str(Path.home() / "Library/Rime/inline_en.dict.yaml"))
    parser.add_argument("--onion-dir", default="/Users/zeuik/squirrel/data/onion")
    args = parser.parse_args()

    zh_syllables = valid_bopomofo_syllables()
    seen: set[tuple[str, str]] = set()
    rows: list[tuple[str, str]] = []

    def add(text: str, code: str) -> None:
        if code.lower() in zh_syllables:
            return
        key = (text, code)
        if key in seen:
            return
        seen.add(key)
        rows.append(key)

    # 1. Canonical tech words (lowercase + canonical + capitalized code)
    for code, display in TECH_CANONICAL.items():
        add(display, code)
        if display != code:
            add(display, display)
            cap = code[:1].upper() + code[1:]
            add(display, cap)

    # 2. English typo auto-corrections (lowercase + capitalized code)
    for typo, fix in TYPO_FIXES.items():
        add(fix, typo)
        cap = typo[:1].upper() + typo[1:]
        add(fix, cap)

    # 3. Clean ECDICT words (len >= 4, pure ASCII alpha/-/_/')
    onion_dir = Path(args.onion_dir)
    for src_name in ("easy_en_lower.dict.yaml", "easy_en_upper.dict.yaml"):
        src = onion_dir / src_name
        if not src.exists():
            continue
        in_body = False
        for raw in src.read_text(encoding="utf-8-sig", errors="replace").splitlines():
            if not in_body:
                if raw.strip() == "...":
                    in_body = True
                continue
            if not raw or raw.startswith("#") or "\t" not in raw:
                continue
            text, code = raw.split("\t", 1)[:2]
            text, code = text.strip(), code.strip()
            if not text or not code or not text.isascii():
                continue
            if len(text) < 4 or not all(ch.isalpha() or ch in "-_'" for ch in text):
                continue
            # If this word has a canonical tech casing, skip the raw lowercase duplicate
            if code.lower() in TECH_CANONICAL and text.lower() == code.lower():
                continue
            add(text, code)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as fh:
        fh.write(
            "# Rime dictionary\n# encoding: utf-8\n"
            "# Clean inline English (len>=4, zero Bopomofo collisions, tech casing & typo auto-fix)\n"
            "---\nname: inline_en\nversion: \"2026.12.21\"\nsort: original\n"
            "use_preset_vocabulary: false\ncolumns:\n  - text\n  - code\n...\n"
        )
        for text, code in rows:
            fh.write(f"{text}\t{code}\n")
    print(f"Wrote {out_path} ({len(rows):,} entries, {out_path.stat().st_size/1024/1024:.2f} MB)")


if __name__ == "__main__":
    main()
