# 鼠鬚管（Stoat 版）安裝說明

> 客製版 Squirrel（librime 1.19.0）：洋蔥注音＋Stoat 詞庫、按住右 ⌥ 語音輸入、英文單字提示／錯字自動修正、圖形化偏好設定。
> 需求：**Apple Silicon（arm64）、macOS 13 以上**。本套件含洋蔥詞庫，**僅供個人／內部使用**；
> 公開散佈請先取得 [Onion_Rime_Files](https://github.com/oniondelta/Onion_Rime_Files) 作者授權。

## DMG 內容

| 檔案 | 用途 |
|------|------|
| `Squirrel.app` | 輸入法本體 |
| `install.sh` | 一鍵安裝（建議）：停舊版 → 備份 → 複製 → 清隔離 → 註冊 → 啟用 → 切換 |
| `fix-input-source.sh` | 選單列沒有「鼠鬚管」、或沒切過去時的修復 |
| `reset-permissions.sh` | 重裝後「開關看似開著卻沒作用」時，重設隱私權授權 |
| `Applications` 捷徑 | 僅供手動拖曳（不建議，見方式 B） |

---

## 雙擊安裝（.pkg，建議）

1. 下載 `Squirrel-stoat-1.19.0-r18-arm64.pkg`，雙擊開啟。
2. 本安裝檔沒有 Apple 簽章與公證，第一次會被 macOS 擋下：到「系統設定 → 隱私權與安全性」最下方按「仍要打開」。
3. 依畫面按「繼續 → 安裝」。只裝到你的帳號，不需要管理員密碼。
4. 如果詢問是否允許「鼠鬚管」，按「允許」。選單列找不到時，到「系統設定 → 鍵盤 → 文字輸入 → 編輯 → ＋ → 繁體中文」加入；仍沒有請登出再登入。

## 方式 A：install.sh 一鍵安裝（DMG）

1. 雙擊開啟 `Squirrel-stoat-1.19.0-r18-arm64.dmg`。
2. 開「終端機」，把 DMG 視窗裡的 `install.sh` **拖進終端機視窗**，按 Enter。
   - 若之後常發生授權失效，改用 `install.sh --reset-permissions`（安裝完順便重設授權，見「隱私權授權」）。
3. 腳本**每次安裝完都會自動執行 `fix-input-source.sh`**（刪除全部鼠鬚管項目與舊註冊，再加回單一項目並切換），看到 `✅ 安裝完成` 與 `✅ 鼠鬚管已啟用並切換為目前輸入法`，選單列即出現單一「**鼠鬚管**」並已選用。
4. **首次切換會自動部署詞庫（一次性，約 1–2 分鐘）**，完成時有系統通知；之後皆為秒級。
5. 完成下方「首次設定」。

> 腳本不會動你的 `~/Library/Rime`，個人詞頻（`*.userdb`）與自訂設定都保留。舊版 app 會被搬到垃圾桶備份。

## 方式 B：手動安裝（進階）

```bash
killall Squirrel 2>/dev/null
mv ~/Library/Input\ Methods/Squirrel.app ~/.Trash/ 2>/dev/null    # 有舊版才需要
cp -R "/Volumes/Squirrel 鼠鬚管（r18・5304e30）/Squirrel.app" ~/Library/Input\ Methods/
xattr -dr com.apple.quarantine ~/Library/Input\ Methods/Squirrel.app   # 只清隔離；不要用 xattr -cr（會破壞簽章）
APP=~/Library/Input\ Methods/Squirrel.app/Contents/MacOS/Squirrel
"$APP" --register-input-source
"$APP" --enable-input-source im.rime.inputmethod.Squirrel.Hant
"$APP" --select-input-source im.rime.inputmethod.Squirrel.Hant
open ~/Library/Input\ Methods/Squirrel.app
```

之後若選單列沒出現鼠鬚管，執行 DMG 內的 `fix-input-source.sh`。

> 為什麼不建議只把 app 拖進「應用程式」：輸入法必須在 `~/Library/Input Methods`，並向系統註冊、啟用、選用，這些 `install.sh` 都會做。

---

## 首次設定（兩種方式共通）

### 1. 注音輸入（裝完即用）

預設方案為「洋蔥注音」（`bopomo_onion`）。**首次切換到鼠鬚管會自動部署詞庫（一次性，約 1–2 分鐘）**，完成時有系統通知；之後皆為秒級。編譯產物放在 `~/Library/Rime/build/`。
`Ctrl+\`` 開方案選單；右鍵輸入法圖示 → **Preferences…** 可調外觀、候選字／註解字級、換頁箭頭、預設中英模式、候選數、**English hints（英文單字提示：開關、幾個字母後開始、最多幾筆）** 等。
> 設定視窗只會列出這個版本實際內含的方案，按 Apply 不會動到你手寫的 `default.custom.yaml`（Shift 切換等設定會保留）。

### 2. 語音輸入權限（一次性）

| 權限 | 何時跳出 | 操作 |
|------|----------|------|
| 麥克風 | 啟動／首次按住右 ⌥ | 點「允許」 |
| 輔助使用（必要） | 啟動時通知提示 | 系統設定 → 隱私權與安全性 → 輔助使用 → 開啟 Squirrel |
| 輸入監控 | 僅當引擎切為 CGEventTap | 同上 → 輸入監控 → 開啟 Squirrel |

**「輔助使用」是單一開關，同時負責：① 監聽右 ⌥ 熱鍵 ② 在 VSCode 等 Electron app 自動貼上文字（送 ⌘V）。** 沒有子項目要勾。
權限狀態可在 Preferences… → Voice 頁最上方即時查看（✓／✗），缺的旁邊有 Grant 按鈕。

### 3. 語音後端（擇一）

> **金鑰／登入不再進 Keychain（1.1.6+）**：Groq key 與 ChatGPT/Gemini 登入 session 一律存本機檔案
> `~/Library/Application Support/Squirrel/`（權限 `0600`），**安裝／升級不會再跳「Squirrel 想使用鑰匙圈」提示**。
> ⚠️ **從舊版升級者**：舊的 ChatGPT/Gemini 登入存在系統 Keychain 加密區、新版讀不到，需在下方**重新登入一次**（Groq key 會自動沿用、無需重設）。

- **Groq（建議，最快）**：Preferences… → Voice → Backend 選 `Groq API (key)` → 貼上 API key → Save key（存 `~/Library/Application Support/Squirrel/groq-api-key`，`0600`）。
- **ChatGPT Web**：Backend 選 `ChatGPT Web (session)` → 「Sign in to ChatGPT…」登入 → 「Check status」顯示 Logged in ✓。登入成功會寫 `chatgpt-session.json`（`0600`）。
- **Gemini Web**：Backend 選 `Gemini Web (session)` → 「Sign in to Gemini…」登入 Google 帳號 → 關閉登入視窗 → 「Check status」顯示 Logged in ✓。登入成功會寫 `gemini-session.json`（`0600`）。吃 Gemini 訂閱、不需 API key（實驗性：走 gemini.google.com 的逆向 RPC，Google 改版可能失效）。
  > 註：Gemini **API key** 後端因免費層額度過小、易被限流（回 404），已移除；改用上面的 Gemini Web。

### 4. 使用

游標放任何文字框 → **按住右 ⌥ Option 講話 → 放開** → 等約 1 秒（雲端辨識）→ 辨識文字（台灣正體）自動上字。

上字方式依目標 app 自動選擇：
- 一般原生 app（備忘錄、Telegram、瀏覽器網址列…）→ 走輸入法原生通道，**不碰剪貼簿**。
- VSCode 等 **Chromium/Electron** app → 自動以「複製＋⌘V」貼上（需「輔助使用」權限；貼完不會更動你原本的剪貼簿用途，但辨識文字會留在剪貼簿）。

---

## 隱私權授權（重裝後失效時）

本版為 ad-hoc 簽章，**每次重裝簽章指紋都會變**，系統設定裡 Squirrel 的開關可能看似開著卻被拒絕。處理：

- 介面：右鍵輸入法 → **Voice Input Settings…** → Permissions 區 → **Reset & re-grant permissions**，依序按允許。
- 腳本：執行 DMG 內 `reset-permissions.sh`（或 `install.sh --reset-permissions`），再到「系統設定 → 隱私權與安全性」把 Squirrel 重新打開。
- 手動：系統設定該列表選取 Squirrel → **−** 移除 → **＋** 重新加入。

---

## 疑難排解


| 症狀 | 處理 |
|------|------|
| 選單列沒有鼠鬚管／沒切過去 | 執行 DMG 內 `fix-input-source.sh`（清殘留註冊 → 啟用 → 切換 → 驗證）；仍沒有就**登出再登入**一次 |
| 完全打不出字 | 看 `~/Library/Rime/default.custom.yaml` 的 `schema_list` 是否列了本版沒有的方案（只應有 `bopomo_onion` 等）；刪掉該檔（或還原）後右鍵輸入法 → 重新部署 |
| 輸入法選單／鍵盤設定出現多個重複「鼠鬚管」（可能數百個） | 執行 `fix-input-source.sh`：會刪掉偏好設定裡全部鼠鬚管項目再加回一個（舊版腳本寫入的殘留一併清除），並關閉「系統設定」（重新開啟才會刷新）；仍有再登出登入 |
| 按右 ⌥ 完全沒反應 | Preferences → Voice 看權限是否全綠；輔助使用未授權則開啟 |
| 權限開了又自動關閉 | 見上方「隱私權授權」：Reset & re-grant permissions |
| VSCode/Electron app 沒上字 | 需「輔助使用」權限才能自動貼上；於 Preferences → Voice 確認該權限為 ✓ |
| 辨識成功但文字進到別的視窗 | 已修正（鎖定按鍵當下的 app）；若仍偶發，講話時讓目標視窗保持在最前 |
| 有提示音但不出字 | 後端問題：檢查 Groq key／ChatGPT 或 Gemini 登入狀態（Preferences → Voice → Check status）|
| 選單列圖示變黑塊 | 終端機執行 `killall TextInputMenuAgent`；仍黑則登出登入 |
| 升級後行為仍像舊版／改動沒生效 | 舊版被搬到垃圾桶但同 bundle id 被 LaunchServices 搶先啟動：**清空垃圾桶** → 重跑 `install.sh`（已內建 `lsregister -f` 防此情況）|
| 升級後 ChatGPT/Gemini 顯示未登入 | 正常：舊登入無法從 Keychain 遷移，於 Preferences → Voice **重新登入一次**即可 |
| 辨識出簡體字 | 確認 Preferences → Voice → LLM cleanup pass 開啟 |
| 想看部署紀錄 | `ls -t $TMPDIR/rime.squirrel/` 開最新 INFO log |

---

## 解除安裝

```bash
killall Squirrel
rm -rf ~/Library/Input\ Methods/Squirrel.app
# 個人詞庫與設定（可選）：rm -rf ~/Library/Rime
# 隱私權授權（可選）：tccutil reset All im.rime.inputmethod.Squirrel
```
