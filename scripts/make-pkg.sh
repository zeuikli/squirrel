#!/bin/bash
# 把已備妥的安裝目錄（Squirrel.app ＋ install.sh 等）包成雙擊安裝的 .pkg。
# 做法參考靈犀注音 0c：pkg 不放檔案（nopayload），postinstall 以目前使用者身分執行安裝腳本，
# 只裝到 ~/Library/Input Methods，不需要管理員密碼。
# Usage: scripts/make-pkg.sh <staging-dir> <version> <output.pkg>
set -euo pipefail

STAGE="${1:?staging dir}"
VERSION="${2:?version}"
OUT="${3:?output pkg}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/scripts" "$TMP/resources"

# 用 tar 封裝：保留 xattr（rime-install 腳本的簽章存在 xattr 裡）。
tar -cf "$TMP/scripts/payload.tar" -C "$STAGE" Squirrel.app install.sh fix-input-source.sh reset-permissions.sh

cat >"$TMP/scripts/postinstall" <<'POST'
#!/bin/bash
set -e
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
tar -xf "$(cd "$(dirname "$0")" && pwd)/payload.tar" -C "$WORK"
bash "$WORK/install.sh" </dev/null
POST
chmod +x "$TMP/scripts/postinstall"

pkgbuild --nopayload --scripts "$TMP/scripts" \
  --identifier im.rime.inputmethod.Squirrel.userpkg --version "$VERSION" "$TMP/component.pkg"

page() { printf '<!doctype html><html><head><meta charset="utf-8"><style>body{font:13px -apple-system,"PingFang TC",sans-serif;line-height:1.6}</style></head><body>%s</body></html>' "$1"; }
page "<h2>鼠鬚管 $VERSION</h2><p>安裝到你的帳號（<code>~/Library/Input Methods</code>），不需要管理員密碼。</p><p>舊版會移到垃圾桶；舊版本殘留的重複「鼠鬚管」會一併清除。詞庫與設定保留。</p>" >"$TMP/resources/welcome.html"
page "<h2>安裝完成</h2><p>如果系統詢問是否允許「鼠鬚管」，請按「允許」。</p><p>選單列找不到時：「系統設定 → 鍵盤 → 文字輸入 → 編輯 → ＋ → 繁體中文」加入「鼠鬚管」；仍沒有請登出再登入。</p>" >"$TMP/resources/conclusion.html"

cat >"$TMP/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>鼠鬚管 $VERSION</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64"/>
  <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
  <volume-check><allowed-os-versions><os-version min="13.0"/></allowed-os-versions></volume-check>
  <welcome file="welcome.html" mime-type="text/html"/>
  <conclusion file="conclusion.html" mime-type="text/html"/>
  <choices-outline><line choice="squirrel"/></choices-outline>
  <choice id="squirrel" title="鼠鬚管"><pkg-ref id="im.rime.inputmethod.Squirrel.userpkg"/></choice>
  <pkg-ref id="im.rime.inputmethod.Squirrel.userpkg" version="$VERSION">component.pkg</pkg-ref>
</installer-gui-script>
XML

productbuild --distribution "$TMP/distribution.xml" --resources "$TMP/resources" --package-path "$TMP" "$OUT"
shasum -a 256 "$OUT"
