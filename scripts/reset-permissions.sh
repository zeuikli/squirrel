#!/bin/bash
# Remove Squirrel's stale privacy grants (the "−" in System Settings), then let the
# freshly launched input method ask again (the "+"). Needed after reinstalling an
# ad-hoc signed build: its CDHash changes, so the old toggle looks on but is refused.
#
# Usage: scripts/reset-permissions.sh [--no-open]
set -euo pipefail

BUNDLE_ID="im.rime.inputmethod.Squirrel"
APP="$HOME/Library/Input Methods/Squirrel.app"
EXE="$APP/Contents/MacOS/Squirrel"

[ -x "$EXE" ] || { echo "找不到 $EXE" >&2; exit 1; }

echo "→ 停止 Squirrel…"
killall Squirrel 2>/dev/null || true
sleep 1

for service in Accessibility ListenEvent Microphone; do
  if /usr/bin/tccutil reset "$service" "$BUNDLE_ID" >/dev/null 2>&1; then
    echo "→ 已移除 $service 授權"
  else
    echo "! 無法重設 $service（可能本來就沒有）" >&2
  fi
done

echo "→ 重新註冊並啟動輸入法…"
"$EXE" --register-input-source >/dev/null 2>&1 || true
"$EXE" --enable-input-source  >/dev/null 2>&1 || true
"$EXE" --select-input-source  >/dev/null 2>&1 || true

if [ "${1:-}" != "--no-open" ]; then
  # Re-add: open the panes so the new entries can be switched on. Squirrel's
  # Voice settings ("Reset & re-grant permissions") fires the system prompts too.
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
fi
echo "完成。請到「系統設定 → 隱私權與安全性」把 Squirrel 重新打開。"
