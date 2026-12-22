#!/bin/bash
# Make 鼠鬚管 reliably appear in the macOS input-source menu.
#
# Why it goes missing: every build/DMG/Trash copy of Squirrel.app that LaunchServices
# has ever seen stays registered under the same bundle id, and macOS TIS keeps an
# in-memory "enabled" flag that the persisted HIToolbox list (what the menu agent
# renders) may not have. This script
#   1. unregisters every Squirrel.app except the installed one,
#   2. deletes every Squirrel input source from the preferences, then adds the Traditional one back,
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

# 刪掉某個偏好網域裡所有「Bundle ID = 鼠鬚管」的項目。整份匯出、一次過濾、匯回，
# 幾百筆也只要一瞬間（逐筆用 PlistBuddy 要十幾分鐘）；只用系統內建工具。
purge_prefs() {
  local domain="$1" tmp out count
  tmp="$(mktemp)"; out="$(mktemp)"
  if defaults export "$domain" - >"$tmp" 2>/dev/null; then
    count="$(awk -v b="<string>$BUNDLE</string>" -v out="$out" '
      /^[ \t]*<dict>[ \t]*$/ { if (inb) printf "%s", buf > out; buf = $0 "\n"; inb = 1; next }
      inb { buf = buf $0 "\n"
            if (/<\/dict>/) { if (index(buf, b)) n++; else printf "%s", buf > out; inb = 0 }
            next }
      { print > out }
      END { print n + 0 }' "$tmp")"
    if [ "$count" -gt 0 ] && defaults import "$domain" "$out"; then
      echo "   移除 $domain 的鼠鬚管項目：$count 筆"
    fi
  fi
  rm -f "$tmp" "$out"
}

# 第一步就清偏好：殘留幾百筆時整台機器會被拖慢（每個程式都在重讀清單），後面的步驟也跟著卡住。
echo "→ 刪除全部鼠鬚管輸入來源…"
# 舊版腳本每跑一次就在 HIToolbox 多寫一筆（N 筆 = 選單 2N+1 個「鼠鬚管」），--disable 清不掉。
purge_prefs com.apple.HIToolbox
# 第三方啟用清單正常就是「父項＋模式」2 筆，保留它（刪掉的話系統可能要使用者重新按「允許」）；多出來才清。
if [ "$(defaults read com.apple.inputsources AppleEnabledThirdPartyInputSources 2>/dev/null | grep -c "\"$BUNDLE\"")" -gt 2 ]; then
  purge_prefs com.apple.inputsources
fi
killall cfprefsd 2>/dev/null || true
killall TextInputMenuAgent imklaunchagent TextInputSwitcher 2>/dev/null || true
sleep 2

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

# 「系統設定」會快取舊清單，先結束它。一定要在送出啟用要求之前：「允許」詢問就是由它跳出的。
killall "System Settings" 2>/dev/null && echo "→ 已關閉「系統設定」以重整清單" || true

echo "→ 重新加入單一繁體項目…"
"$EXE" --register-input-source >/dev/null 2>&1 || true
"$EXE" --enable-input-source "$MODE" >/dev/null 2>&1 || true
"$EXE" --select-input-source "$MODE" >/dev/null 2>&1 || true

killall cfprefsd 2>/dev/null || true
sleep 1

# 注意：不要手動補寫 AppleEnabledInputSources —— 實測會讓 TIS 多列出 2 個重複的「鼠鬚管」。
# 第三方輸入法的啟用狀態在 com.apple.inputsources，交給 --enable-input-source 寫入。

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

if selected; then
  echo "✅ 鼠鬚管已啟用並切換為目前輸入法。"
else
  echo "⚠️ 已啟用但未能自動切換，請從選單列手動選「鼠鬚管」；若選單沒有，請登出再登入。" >&2
fi
