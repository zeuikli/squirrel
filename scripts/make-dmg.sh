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
cat > "$STAGING/install.sh" <<'INSTALLER'
#!/bin/bash
# Squirrel（語音版）自動安裝：複製 → 清 quarantine → 註冊 → 全停用既有 → 重新啟用單一項目。
set -e
SRC="$(cd "$(dirname "$0")" && pwd)/Squirrel.app"
DST="$HOME/Library/Input Methods/Squirrel.app"
test -d "$SRC" || { echo "找不到 Squirrel.app（請整個 DMG 內容一起執行）"; exit 1; }

echo "→ 停止運行中的鼠鬚管…"
killall Squirrel 2>/dev/null || true
sleep 1

if [ -d "$DST" ]; then
  if mv "$DST" "$HOME/.Trash/Squirrel.app.$(date +%H%M%S)" 2>/dev/null; then
    echo "→ 已備份既有版本到垃圾桶"
  elif rm -rf "$DST" 2>/dev/null; then
    echo "→ 已移除既有版本"
  else
    echo "→ 既有版本權限受限（可能為 root 擁有），將使用 sudo 備份並移除…"
    sudo cp -R "$DST" "$DST.bak-$(date +%Y%m%d%H%M%S)" 2>/dev/null || true
    sudo rm -rf "$DST"
  fi
fi

echo "→ 安裝到 ~/Library/Input Methods …"
mkdir -p "$HOME/Library/Input Methods"
if ! cp -R "$SRC" "$DST" 2>/dev/null; then
  sudo cp -R "$SRC" "$DST"
  sudo chown -R "$(id -un):staff" "$DST"
fi

echo "→ 檢查舊版 Rime 編譯快取（Prism 版本升級防護）…"
if [ -d "$HOME/Library/Rime/build" ]; then
  if grep -qE '^rime_version:[[:space:]]*1\.(1[0-7]|[0-9])\.' "$HOME/Library/Rime/installation.yaml" 2>/dev/null \
     || head -c 32 "$HOME/Library/Rime/build/bopomo_onion.prism.bin" 2>/dev/null | grep -q "Rime::Prism/4.0"; then
    BAK="$HOME/Library/Rime/build.bak-$(date +%Y%m%d%H%M%S)"
    cp -R "$HOME/Library/Rime/build" "$BAK" 2>/dev/null || true
    rm -rf "$HOME/Library/Rime/build"
    echo "→ 已備份並清除舊版 Prism/4.0 快取（$BAK），重啟後將自動重建 Prism/5.0"
  fi
fi

echo "→ 清除下載隔離屬性（quarantine）…"
xattr -dr com.apple.quarantine "$DST" 2>/dev/null || true

# 舊版剛被搬到垃圾桶，與新版同 bundle id；強制讓 LaunchServices 以新版路徑為準，
# 否則 open/啟動可能誤抓垃圾桶裡的舊 binary（同 id 搶先），導致升級「沒生效」。
echo "→ 更新 LaunchServices 註冊（鎖定新版路徑）…"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/Current/Frameworks/LaunchServices.framework/Versions/Current/Support/lsregister"
"$LSREGISTER" -f "$DST" 2>/dev/null || true

# 殘留根因：反覆安裝會在 LaunchServices 留下多個已註冊的 Squirrel.app —
# 掛載中的 DMG 卷（/Volumes/…）、垃圾桶內的舊版備份、舊下載副本等。每個都各自
# 在輸入來源選單貢獻一組項目（本 bundle 宣告 Hant，升級前的舊版還含 Hans），
# 就是使用者看到「一堆、一部分簡一部分繁」的來源。-f 新路徑只註冊、不移除舊的，
# 故逐一 unregister 除了正式安裝路徑（$DST）以外的每一個 Squirrel.app。
echo "→ 清除其他位置殘留的鼠鬚管註冊（DMG／垃圾桶／舊版）…"
"$LSREGISTER" -dump 2>/dev/null \
  | sed -n 's/^[[:space:]]*path:[[:space:]]*//p' \
  | sed 's/ (0x[0-9a-f]*)$//' \
  | grep -E '/Squirrel\.app$' \
  | sort -u \
  | while IFS= read -r stale; do
      [ "$stale" = "$DST" ] && continue
      "$LSREGISTER" -u "$stale" 2>/dev/null && echo "   已移除殘留註冊：$stale" || true
    done

echo "→ 註冊輸入法…"
"$DST/Contents/MacOS/Squirrel" --register-input-source || true

# 反覆安裝/重簽會在 macOS TIS 累積重複的「鼠鬚管」項目（選單列出現幾十個）。
# 先把 Hans/Hant 全部停用，清掉既有（含重複殘留）的已啟用記錄，再加回單一乾淨項目。
echo "→ 清除既有（含重複殘留）的鼠鬚管輸入來源…"
"$DST/Contents/MacOS/Squirrel" --disable-input-source || true

echo "→ 重新啟用輸入法（單一繁體項目）…"
# 顯式指定 Hant：不帶參數時程式會因「偵測到已啟用」而跳過（緊接 disable 後的
# cfprefsd 非同步競態會殘留 0 啟用），帶 ID 可繞過該守衛，確保確實加回單一項目。
"$DST/Contents/MacOS/Squirrel" --enable-input-source im.rime.inputmethod.Squirrel.Hant || true

echo "→ 切回鼠鬚管並重整輸入來源快取…"
"$DST/Contents/MacOS/Squirrel" --select-input-source im.rime.inputmethod.Squirrel.Hant || true
killall cfprefsd 2>/dev/null || true
killall TextInputMenuAgent 2>/dev/null || true

echo "→ 啟動鼠鬚管並觸發重新部署…"
open -a "$DST" || true
sleep 2
"$DST/Contents/MacOS/Squirrel" --reload
sleep 1
if pgrep -f "$DST/Contents/MacOS/Squirrel" >/dev/null 2>&1; then
  echo "→ 鼠鬚管已成功啟動運行。"
else
  echo "❌ 警告：鼠鬚管未能啟動，請檢查上方錯誤訊息。"
  exit 1
fi

echo ""
echo "✅ 安裝完成。"
echo ""
echo "⚠️  重要：請務必【登出再登入】一次（或重開機）。"
echo "    macOS 只在登入時重建輸入來源清單，這一步才會真正清掉先前重複的「鼠鬚管」項目；"
echo "    未登出前選單列可能仍暫時顯示多個重複項，屬正常。"
echo ""
echo "   後續設定："
echo "   1. 登出登入後若選單列圖示仍未出現或清單沒有「鼠鬚管」→ 再執行一次本安裝"
echo "   2. 首次使用語音：按住右 ⌥ 講話 → 允許麥克風；系統設定開啟「輔助使用」的 Squirrel"
echo "   3. 右鍵輸入法選單 → Preferences… 設定 Groq API key 或登入 ChatGPT"
INSTALLER
chmod +x "$STAGING/install.sh"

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
