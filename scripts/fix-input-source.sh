#!/bin/bash
# Make 鼠鬚管 reliably appear in the macOS input-source menu.
#
# Why it goes missing: every build/DMG/Trash copy of Squirrel.app that LaunchServices
# has ever seen stays registered under the same bundle id, and macOS TIS keeps an
# in-memory "enabled" flag that the persisted HIToolbox list (what the menu agent
# renders) may not have. This script
#   1. unregisters every Squirrel.app except the installed one,
#   2. disables + re-enables the single Traditional input mode and selects it,
#   3. makes sure the persisted AppleEnabledInputSources list really contains it,
#   4. restarts the menu/input-source daemons last, which also collapses duplicate rows.
# Usage: scripts/fix-input-source.sh
set -uo pipefail

DST="$HOME/Library/Input Methods/Squirrel.app"
EXE="$DST/Contents/MacOS/Squirrel"
MODE="im.rime.inputmethod.Squirrel.Hant"
BUNDLE="im.rime.inputmethod.Squirrel"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

[ -x "$EXE" ] || { echo "找不到 $EXE（請先安裝）" >&2; exit 1; }

persisted() {
  defaults read com.apple.HIToolbox AppleEnabledInputSources 2>/dev/null | grep -q "$MODE"
}

echo "→ 清除其他位置的鼠鬚管註冊…"
"$LSREGISTER" -dump 2>/dev/null \
  | sed -n 's/^[[:space:]]*path:[[:space:]]*//p' | sed 's/ (0x[0-9a-f]*)$//' \
  | grep -E '/Squirrel\.app$' | sort -u \
  | while IFS= read -r stale; do
      [ "$stale" = "$DST" ] && continue
      "$LSREGISTER" -u "$stale" 2>/dev/null || true
    done
"$LSREGISTER" -f "$DST" 2>/dev/null || true

echo "→ 重新註冊並啟用單一繁體項目…"
"$EXE" --register-input-source >/dev/null 2>&1 || true
"$EXE" --disable-input-source  >/dev/null 2>&1 || true
sleep 1
"$EXE" --enable-input-source "$MODE" >/dev/null 2>&1 || true
"$EXE" --select-input-source "$MODE" >/dev/null 2>&1 || true

killall cfprefsd 2>/dev/null || true
sleep 1

if ! persisted; then
  echo "→ 系統偏好沒有記錄鼠鬚管，直接補寫 AppleEnabledInputSources…"
  defaults write com.apple.HIToolbox AppleEnabledInputSources -array-add \
    "<dict><key>Bundle ID</key><string>$BUNDLE</string><key>Input Mode</key><string>$MODE</string><key>InputSourceKind</key><string>Input Mode</string></dict>"
  killall cfprefsd 2>/dev/null || true
  sleep 1
fi

# TextInputMenuAgent keeps its own input-source registry for the whole login session;
# every --register/--enable call made while it runs adds another "鼠鬚管" row (the
# dozens of duplicates in 系統設定 → 鍵盤 → 輸入方式). Restarting it AFTER all the
# register/enable calls collapses them back to one (launchd respawns them at once).
for agent in TextInputMenuAgent imklaunchagent TextInputSwitcher; do
  killall "$agent" 2>/dev/null || true
done
sleep 3

selected() {
  defaults read com.apple.HIToolbox AppleSelectedInputSources 2>/dev/null | grep -q "$MODE"
}

# Menu agents were just restarted; selecting too early is overwritten by their
# initial state, so retry until the system actually reports Squirrel as selected.
for _ in 1 2 3 4 5; do
  "$EXE" --select-input-source "$MODE" >/dev/null 2>&1 || true
  sleep 2
  selected && break
done

if persisted && selected; then
  echo "✅ 鼠鬚管已啟用並切換為目前輸入法。"
elif persisted; then
  echo "⚠️ 已啟用但未能自動切換，請從選單列手動選「鼠鬚管」。" >&2
else
  echo "❌ 仍未寫入偏好，請登出再登入後再執行一次。" >&2
  exit 1
fi
