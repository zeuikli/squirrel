#!/bin/bash
# Make 鼠鬚管 reliably appear in the macOS input-source menu.
#
# Why it goes missing: every build/DMG/Trash copy of Squirrel.app that LaunchServices
# has ever seen stays registered under the same bundle id, and macOS TIS keeps an
# in-memory "enabled" flag that the persisted HIToolbox list (what the menu agent
# renders) may not have. This script
#   1. unregisters every Squirrel.app except the installed one,
#   2. disables + re-enables the single Traditional input mode and selects it,
#   3. (不再手動改寫 AppleEnabledInputSources：實測會造成 3 個重複列)
#   4. restarts the menu/input-source daemons last, which also collapses duplicate rows.
# Usage: scripts/fix-input-source.sh
set -uo pipefail

# 從 DMG 掛載卷執行時：先把自己複製到暫存再接力執行，因為下面會退出（卸載）該卷。
# 掛載中的 DMG 內的 Squirrel.app 會被 LaunchServices 當成另一份輸入法，
# 於是「鍵盤 → 輸入方式」每掛載一次就多出一排「鼠鬚管」（lsregister -u 對掛載中的卷無效）。
case "$(cd "$(dirname "$0")" && pwd)" in
  /Volumes/*)
    TMPFIX="$(mktemp -d)/fix-input-source.sh"
    cp "$0" "$TMPFIX" && exec bash "$TMPFIX" "$@"
    ;;
esac

DST="$HOME/Library/Input Methods/Squirrel.app"
EXE="$DST/Contents/MacOS/Squirrel"
MODE="im.rime.inputmethod.Squirrel.Hant"
BUNDLE="im.rime.inputmethod.Squirrel"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"

[ -x "$EXE" ] || { echo "找不到 $EXE（請先安裝）" >&2; exit 1; }

for vol in /Volumes/*/; do
  vol="${vol%/}"
  if [ -d "$vol/Squirrel.app" ] && [ -f "$vol/install.sh" ]; then
    echo "→ 退出已掛載的安裝 DMG：$vol"
    hdiutil detach "$vol" -quiet 2>/dev/null || hdiutil detach "$vol" -force -quiet 2>/dev/null || true
  fi
done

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

# 注意：不要用 defaults 手動補寫 AppleEnabledInputSources —— 實測會讓 TIS 多列出 2 個重複的「鼠鬚管」。
# 啟用狀態交給 --enable-input-source 與下方的代理程式重啟處理。

# TextInputMenuAgent keeps its own input-source registry for the whole login session;
# every --register/--enable call made while it runs adds another "鼠鬚管" row (the
# dozens of duplicates in 系統設定 → 鍵盤 → 輸入方式). Restarting it AFTER all the
# register/enable calls collapses them back to one (launchd respawns them at once).
for agent in TextInputMenuAgent imklaunchagent TextInputSwitcher; do
  killall "$agent" 2>/dev/null || true
done
sleep 3

# 「系統設定」會在自己的行程裡快取輸入來源清單；若它在安裝前就開著，「鍵盤 → 輸入方式 → ＋」
# 仍會顯示舊的一排重複「鼠鬚管」。優雅結束它（下次開啟會重讀正確的清單）。
if pgrep -x "System Settings" >/dev/null 2>&1; then
  osascript -e 'tell application "System Settings" to quit' >/dev/null 2>&1 || true
  echo "→ 已關閉「系統設定」以重整輸入方式清單（重新開啟即可）"
fi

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

if selected; then
  echo "✅ 鼠鬚管已啟用並切換為目前輸入法。"
else
  echo "⚠️ 已啟用但未能自動切換，請從選單列手動選「鼠鬚管」；若選單沒有，請登出再登入。" >&2
fi
