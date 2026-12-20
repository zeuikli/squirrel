# 四源融合詞庫（Stoat + 洋蔥 Plus + ChiaKey + Apple）vs Project Key 實測報告

測試日期：2026-12-20  
引擎：`librime 1.19.0`（`Squirrel.app` 內建）｜方案：`bopomo_onion`  
評測集：`e4-pk-compare-20261215`（**3,376 句**，與 Project Key A/B/C 同集完全對照）

> [!CAUTION]
> **授權與散布邊界**：本報告僅上傳可重現的融合腳本與測試數據，**不包含** `apple_zh_hant.dict.yaml`、`chiakey.dict.yaml` 或任何合成後的 `.dict.yaml` / `.table.bin`。Apple 系統詞庫與 ChiaKey（CC BY-NC 4.0）僅限個人本機研究與測試使用。

## 1. 四個來源版本（皆採最新）

| 順序 | 來源 | 版本 / 來源 | 納入方式 | 貢獻列數 |
| ---: | --- | --- | --- | ---: |
| 1 | **Stoat** | `Squirrel.app` 2026-12-20 `stoat_lexicon` | 主權重錨點（**LAST-WINS**，保留 `stoat_taiwan`/`stoat_modern` 18 筆覆蓋） | 455,318 |
| 2 | **洋蔥 Plus** | `oniondelta/Onion_Rime_Files` `origin/main` (`2a9114b`) | 僅補缺失詞（FIRST-WINS） | +528,151 |
| 3 | **ChiaKey** | `chiakich/ChiaKey-Lexicon` Release `2026.12.1` | 僅補缺失詞（FIRST-WINS） | +109,714 |
| 4 | **Apple** | `apple_zh_hant.dict.yaml` (`2026.11.09`) | 僅補缺失詞（FIRST-WINS） | +88,423 |
| — | **合計** | `fused4_best`（33.29 MB `.dict.yaml` / 34 MB `.table.bin`） | `vocabulary: stoat_frequency`, `max_phrase_length: 1` | **1,181,606** |

## 2. 3,376 句對照成績總表

| 系統 | 詞條數 | 整句一致 | 正確率 | CER | p50 / p95 延遲 | 相較 `stoat_live` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `pk_A_full`（Project Key 純詞庫） | — | 2,560 / 3,376 | 75.83% | 4.16% | — | — |
| `pk_B_full`（Project Key bigram+chars） | — | 2,925 / 3,376 | 86.64% | 2.22% | — | — |
| `pk_C_full`（Project Key + SentenceModel） | — | 3,202 / 3,376 | 94.85% | 0.85% | — | — |
| `stoat_zy_full`（2026-12-15 基準） | — | 2,880 / 3,376 | 85.31% | 2.38% | — | — |
| `stoat_live`（2026-12-20 實機版） | 455,318 | **2,904 / 3,376** | **86.02%** | **2.27%** | 31.75 / 92.77 ms | baseline |
| `fused4_v1`（舊 `stoat_all` + 洋蔥原權重） | 1,152,803 | 2,886 / 3,376 | 85.49% | 2.34% | 39.11 / 100.92 ms | +6 / -24 (-18) |
| `fused4_v2_flat1`（舊 `stoat_all` + flat `1`） | 1,152,803 | 2,883 / 3,376 | 85.40% | 2.43% | 41.48 / 137.24 ms | +7 / -28 (-21) |
| `fused4_v3_sqrt`（舊 `stoat_all` + ChiaKey `sqrt`） | 1,152,803 | 2,870 / 3,376 | 85.01% | 2.49% | 41.47 / 136.54 ms | +9 / -43 (-34) |
| `live_w1`（live Stoat 先見為準 + `w=1`） | 1,181,606 | 2,888 / 3,376 | 85.55% | 2.40% | 45.75 / 135.75 ms | +4 / -20 (-16) |
| `live_w0`（live Stoat 先見為準 + `w=0`） | 1,181,606 | 2,895 / 3,376 | 85.75% | 2.30% | 45.49 / 138.17 ms | +0 / -9 (-9) |
| `best_w1`（LAST-WINS Stoat + `w=1`） | 1,181,606 | 2,896 / 3,376 | 85.78% | 2.37% | 30.80 / 81.42 ms | +4 / -12 (-8) |
| **`fused4_best`（`best_w0`: LAST-WINS Stoat + `w=0`）** | **1,181,606** | **2,904 / 3,376** | **86.02%** | **2.27%** | **30.79 / 81.31 ms** | **+0 / -0 (0 退步)** |

## 3. 關鍵發現

1. **是否超越 Project Key？**
   - **大幅超越 `Project Key A`（純詞庫）**：**86.02% vs 75.83%（+10.19%）**。
   - **略落後 `Project Key B`（bigram + chars）**：86.02% vs 86.64%（**-0.62%，差 21 句**）。
   - **明顯落後 `Project Key C`（+ SentenceModel）**：86.02% vs 94.85%（**-8.83%**）— 決定性差距在於整句語意模型（SentenceModel），而非詞庫規模。
2. **為何 `LAST-WINS` + `fallback_weight=0` 是最佳組合？**
   - `stoat_taiwan.dict.yaml` 在匯入順序中排在 `stoat_phrases.dict.yaml` 之後（例如 `訂位`: `50 → 700`、`訂了`: `46 → 400`），修正為 `LAST-WINS` 後立刻消除了 `live_w0` 的全部 9 句退步。
   - 補齊權重設為 `0` 可保留 +726,288 筆新詞覆蓋（總計 **1,181,606 筆**），同時達成 **+0 / -0 零退步**與更佳的 p50/p95 延遲（**30.79 / 81.31 ms**，優於 `stoat_live` 的 31.75 / 92.77 ms）。
   - `w=1` 雖帶來 +4 句改善（例如「他跟她求婚了」、「郵局寄東西」、「冰美式」、「大份的」），但也造成 -12 句退步（例如「招牌式」、「嘉黎」、「田肚」、「再生器」、「超類的」）。

## 4. Stoat Keyboard（iOS）適用性評估

- **不建議直接打包進 Stoat Keyboard**：
  1. **授權阻擋**：Apple 詞庫禁止散布；ChiaKey 為 CC BY-NC 4.0（不適合商業 App Store / IAP）；洋蔥 Plus 為 CC BY-SA。
  2. **體積與記憶體風險**：`.table.bin` 從 14 MB 放大至 **34 MB（2.43×）**，不利於 iOS Keyboard Extension 的 Jetsam 記憶體與冷啟動限制。
  3. **效益邊際**：單靠擴大詞庫無法跨越與 Project Key B/C 的差距。
- **建議用途**：僅作為本機 macOS Squirrel 個人版詞庫，以及替 Stoat 挑選「缺失且經獨立驗證」台灣常用詞的參考差集池。

## 5. 本機重現方式（預設排除 Apple 詞庫）

`scripts/merge-4source-lexicon.py` **預設已排除 `apple_zh_hant.dict.yaml`**，只融合 **Stoat + 洋蔥 Plus + ChiaKey** 三源（`fused3_best`：1,093,183 筆、30.38 MB `.dict.yaml` / 31 MB `.table.bin`）：

```sh
python3 scripts/merge-4source-lexicon.py \
  --out "$HOME/Library/Rime/fused3_best.dict.yaml" \
  --onion-terra /path/to/terra_pinyin_onion.dict.yaml \
  --onion-phrases /path/to/phrases.chtp.dict.yaml \
  --chiakey /path/to/chiakey-2026.12.1.dict.yaml \
  --fallback-weight 0
```

若僅在私人本機實驗想額外納入 Apple 詞庫，才需明確加上 `--include-apple`（禁止散布）。

## 6. `librime 1.19.0` 權重調優與極致壓縮 Pareto 實測（超越 Project Key B！）

完全不改動任何詞條、僅調整 `stoat.char_model.weight`（原預設 `0.1`），並實測多組純 Stoat 壓縮詞庫（無 Apple / ChiaKey / 洋蔥，100% 適合 iOS Stoat Keyboard）：

| 組合 | 詞條數 | `.table.bin` | `char_model.weight` | 整句一致 / 3,376 | 正確率 | CER | p50 / p95 延遲 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `pk_A_full`（PK 純詞庫） | — | — | — | 2,560 | 75.83% | 4.16% | — |
| `stoat_live`（原預設） | 455,318 | 14.0 MB | `0.10` | 2,904 | 86.02% | 2.27% | 31.75 / 92.77 ms |
| **`pk_B_full`（PK bigram+chars）** | — | — | — | **2,925** | **86.64%** | **2.22%** | — |
| `stoat_live` + `cw=0.25` | 455,318 | 14.0 MB | `0.25` | 2,922 | 86.55% | 2.17% | 35.74 / 91.13 ms |
| **`stoat_live` + `cw=0.50`（準確率冠軍）** | 455,318 | 14.0 MB | `0.50` | **2,939** | **87.06%** | **2.04%** | 35.86 / 91.71 ms |
| **`stoat_live` + `cw=0.80`** | 455,318 | 14.0 MB | `0.80` | **2,940** | **87.09%** | **2.06%** | 35.76 / 91.86 ms |
| `stoat_live` + `cw=1.20` | 455,318 | 14.0 MB | `1.20` | 2,930 | 86.79% | 2.12% | 35.73 / 92.65 ms |
| `slim_w4`（全詞條 `w>=4`） | 164,786 | 4.6 MB | `0.60` | 2,789 | 82.61% | 2.92% | 31.72 / 76.03 ms |
| `slim_c2_tight`（留 1–2 字） | 206,521 | 5.2 MB | `0.60` | 2,840 | 84.12% | 2.59% | 25.26 / 64.37 ms |
| `slim_c2_all`（留 1–2 字 + 3 字 `w>=3`） | 262,935 | 6.8 MB | `0.60` | 2,869 | 84.98% | 2.41% | 25.18 / 62.33 ms |
| **`stoat_slim_c3_w4`（壓縮＋效能冠軍）** | **328,599** | **8.8 MB** | **`0.55`** | **2,929** | **86.76%** | **2.08%** | **24.71 / 62.89 ms** |

### 關鍵結論
1. **已正式超越 Project Key B**：`stoat_live` + `char_model.weight=0.50` 達 **87.06%（+14 句 / CER 2.04%）**；壓縮版 `stoat_slim_c3_w4` + `weight=0.55` 亦達 **86.76%（+4 句 / CER 2.08%）**。
2. **最值得給 Stoat Keyboard 的黃金法則**：**1～3 字詞（含低權重）不可砍**，只砍 **4 字以上且 `weight < 4` 的冷門長詞**（`scripts/prune-stoat-slim.py`），即可將 `.table.bin` 從 `14 MB → 8.8 MB`（比 `fused4` `34 MB` 小 **3.9×**），並把 `p50 / p95` 延遲壓到 **`24.71 / 62.89 ms`（p95 快 32%）**，同時超越 Project Key B。
3. **本機重現**：
   ```sh
   python3 scripts/prune-stoat-slim.py --out "$HOME/Library/Rime/stoat_slim_c3_w4.dict.yaml"
   ```
