#!/bin/bash
# Assemble a distributable DMG of the customized Squirrel (SPEC §17).
#
# Pipeline: copy the Release build → verify the seal → stage app +
# INSTALL.md + install.sh → hdiutil. No prebuild inside the bundle
# (SPEC §17.3): schemas compile into ~/Library/Rime/build on the user's
# first deploy (one-time, 1–2 min), keeping the bundle read-only and the
# signature seal intact forever.
#
# Usage: scripts/make-dmg.sh [output.dmg]
#   SIGN_IDENTITY env var overrides the signing identity
#   (default: "Squirrel Dev Signing").
#
# ⚠️ The DMG bundles the Onion (洋蔥) lexicon (~180MB) — personal/internal
# use only; public distribution requires the upstream author's permission
# (SPEC §13.9).

set -euo pipefail

cd "$(dirname "$0")/.."
APP_SRC="build/Build/Products/Release/Squirrel.app"
OUT="${1:-package/Squirrel-custom.dmg}"
IDENTITY="${SIGN_IDENTITY:-Squirrel Dev Signing}"
VOLNAME="Squirrel 鼠鬚管（語音版）"
# Stage inside the repo: hdiutil sporadically reports "No space left on
# device" when the source folder lives under /var/folders tmp.
mkdir -p package
STAGING="$(mktemp -d "$PWD/package/staging.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

test -d "$APP_SRC" || { echo "error: $APP_SRC not found — run: make release SIGN_IDENTITY=\"$IDENTITY\"" >&2; exit 1; }
test -f INSTALL-zh.md || { echo "error: INSTALL-zh.md not found at repo root" >&2; exit 1; }

echo "[1/5] staging app…"
cp -R "$APP_SRC" "$STAGING/Squirrel.app"

echo "[2/5] ensuring no prebuild artifacts in the bundle (SPEC §17.3)…"
rm -rf "$STAGING/Squirrel.app/Contents/SharedSupport/build"

echo "[3/5] applying stable code signature…"
# An ad-hoc signature can pass `codesign --verify` while still changing its
# CDHash on every rebuild. macOS ties TCC and Input Method state to that
# identity, so merely verifying an ad-hoc app is not sufficient. When a real
# identity is requested, always re-sign the staged bundle; use SIGN_IDENTITY=-
# explicitly only for an intentionally ad-hoc development artifact.
if [[ "$IDENTITY" != "-" ]]; then
  codesign --force --deep --sign "$IDENTITY" "$STAGING/Squirrel.app" || {
    echo "error: unable to sign with identity '$IDENTITY'" >&2
    exit 1
  }
else
  echo "  SIGN_IDENTITY=- — preserving ad-hoc signature"
fi
codesign --verify --deep --strict "$STAGING/Squirrel.app" || {
  echo "error: seal verification failed" >&2
  exit 1
}

echo "[4/5] staging docs + installer…"
cp INSTALL-zh.md "$STAGING/安裝說明 INSTALL.md"
cp scripts/install.sh "$STAGING/install.sh"
cp scripts/reset-permissions.sh "$STAGING/reset-permissions.sh"
cp scripts/fix-input-source.sh "$STAGING/fix-input-source.sh"
chmod +x "$STAGING/install.sh" "$STAGING/reset-permissions.sh" "$STAGING/fix-input-source.sh"

echo "[5/5] creating DMG…"
mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
# Explicit -size: hdiutil's auto size estimation fails with "No space left
# on device" on multi-hundred-MB source folders.
staging_mb=$(du -sm "$STAGING" | cut -f1)
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGING" -ov -format UDZO \
  -size "$((staging_mb + 200))m" "$OUT" > /dev/null

du -sh "$OUT"
echo "done → $OUT"
