-- Bidirectional seamless mid-sentence zh <-> EN splitter + case-insensitive auto-correction:
--   1. zh -> EN (Shift+letter): commits Chinese immediately, starts uppercase English cleanly.
--   2. zh -> EN (lowercase): when trailing letters after last tone key match an exact cleaned
--      inline_en word (e.g. github, build, onion, push), commits Chinese & leaves English in buffer.
--   3. EN -> zh (ALL 5 tones + ALL Zhuyin keys, zero Space/Enter/Shift!):
--      - Auto-commits the English word (with case-insensitive typo auto-correction!) and
--        continues composing Chinese immediately.
--   4. Uppercase / mixed-case auto-correction (e.g. Gihub -> GitHub, Buikd -> build, GitHUb -> GitHub)
--      on Space / Enter / EN -> zh split!

local M = {}

local TONES = { ["3"] = true, ["4"] = true, ["6"] = true, ["7"] = true }
local ZHUYIN_NON_ALPHA = {
  ["1"] = true, ["2"] = true, ["5"] = true, ["8"] = true, ["9"] = true,
  ["0"] = true, [";"] = true, ["-"] = true, [","] = true, ["."] = true, ["/"] = true,
}
-- High-frequency toneless particle Zhuyin tails commonly typed WITHOUT pressing 7/Space:
-- 了(xk), 嗎/嘛(a8), 吧(18), 呢(nk), 的(2k), 個(ek), 著(5k), 啦(x8), 呀(u8), 他/她(w8), 啊(e8), 在(29)
local PARTICLE_TAILS = {
  ["xk"] = true, ["a8"] = true, ["18"] = true, ["nk"] = true,
  ["2k"] = true, ["ek"] = true, ["5k"] = true,
  ["x8"] = true, ["u8"] = true, ["w8"] = true, ["e8"] = true, ["29"] = true,
}

local function load_en_words()
  local words = {}
  local candidates = {}
  if rime_api and rime_api.get_user_data_dir then
    local ud = rime_api.get_user_data_dir()
    candidates[#candidates + 1] = ud .. "/inline_en_hot.txt"
    candidates[#candidates + 1] = ud .. "/inline_en.dict.yaml"
  end
  local home = os.getenv("HOME")
  if home and home ~= "" then
    candidates[#candidates + 1] = home .. "/Library/Rime/inline_en_hot.txt"
    candidates[#candidates + 1] = home .. "/Library/Rime/inline_en.dict.yaml"
  end
  candidates[#candidates + 1] = "/Users/zeuik/Library/Rime/inline_en_hot.txt"
  candidates[#candidates + 1] = "/Users/zeuik/Library/Rime/inline_en.dict.yaml"

  local f = nil
  local is_hot = false
  for _, path in ipairs(candidates) do
    f = io.open(path, "r")
    if f then
      is_hot = path:sub(-8) == "_hot.txt"
      break
    end
  end
  if not f then
    return words
  end
  local in_body = is_hot
  for line in f:lines() do
    line = line:gsub("\r$", "")
    if not in_body then
      if line == "..." then
        in_body = true
      end
    elseif line ~= "" and line:sub(1, 1) ~= "#" then
      local text, code = line:match("^([^\t]+)\t([^\t]+)")
      if text and code then
        code = code:lower()
        if code:match("^[a-z]+$") and not words[code] then
          -- First entry wins (canonical tech casing & typo fixes appear first)
          words[code] = text
        end
      end
    end
  end
  f:close()
  return words
end

function M.init(env)
  env.en_words = load_en_words()
  -- Build shortest-first first-letter buckets from the same table (zero extra I/O)
  -- so Tab can instantly complete the top EN? prefix hint (like 0c).
  local buckets = {}
  local seen = {}
  for code, text in pairs(env.en_words) do
    if #code >= 3 and not seen[text] then
      seen[text] = true
      local b = code:sub(1, 1)
      local arr = buckets[b]
      if not arr then
        arr = {}
        buckets[b] = arr
      end
      arr[#arr + 1] = { code = code, text = text }
    end
  end
  for _, arr in pairs(buckets) do
    table.sort(arr, function(a, b)
      if #a.code ~= #b.code then
        return #a.code < #b.code
      end
      return a.code < b.code
    end)
  end
  env.en_buckets = buckets
  env.last_shift_ts = 0
  env.last_shift_inp = ""
  env.sel_len = 0
  -- Immediately reclaim temporary init tables (seen / sorting scratch)
  collectgarbage("collect")
end

-- Append a user-added phrase (text + raw Zhuyin code) to bopomo_onion_phrase.txt (Zhiyin/vChewing-style)
local function append_custom_phrase(text, code)
  if not text or text == "" or not code or code == "" then return false end
  local ud = (rime_api and rime_api.get_user_data_dir) and rime_api.get_user_data_dir() or "/Users/zeuik/Library/Rime"
  local path = ud .. "/bopomo_onion_phrase.txt"
  local f = io.open(path, "r")
  if f then
    for line in f:lines() do
      if line:sub(1, #text + 1) == (text .. "\t") then
        f:close()
        return false -- already exists
      end
    end
    f:close()
  end
  local out = io.open(path, "a")
  if not out then return false end
  out:write(text .. "\t" .. code .. "\t100\n")
  out:close()
  return true
end

-- True when s looks like a URL, email, file path, code identifier, version, or time.
-- CRITICAL: On Daqian Zhuyin, "." is the ㄡ vowel key (e.g. b0c.j = 然後+輸)!
-- NEVER match generic "%a%.%a" — only match unambiguous non-Zhuyin chars (_ : @ ://)
-- or real domain/file extensions (.com, .io, .py, .yaml, ...).
local KNOWN_EXT = {
  com = true, org = true, net = true, io = true, dev = true, ai = true,
  tw = true, gov = true, edu = true, app = true, me = true, co = true,
  cn = true, jp = true, uk = true, xyz = true, info = true, biz = true,
  py = true, js = true, ts = true, jsx = true, tsx = true, md = true,
  sh = true, go = true, rs = true, swift = true, kt = true, java = true,
  yaml = true, yml = true, json = true, toml = true, xml = true, sql = true,
  html = true, css = true, txt = true, pdf = true, png = true, jpg = true,
  jpeg = true, gif = true, svg = true, zip = true, dmg = true, log = true,
  lua = true, csv = true, tsv = true, bin = true,
}
local function is_passthrough_ascii(s)
  if not s or #s < 3 then return false end
  if not s:match("^[A-Za-z0-9%._:/@%-]+$") then return false end
  -- Unambiguous non-Zhuyin separators: _, :, @, ://
  if s:find("[_:@]") ~= nil or s:find("://") ~= nil then
    return true
  end
  -- Real domain or file extension (must have >= 2 alnum chars before the dot)
  local base, ext = s:match("^([A-Za-z0-9%-][A-Za-z0-9%.%-]+)%.([A-Za-z][A-Za-z0-9]*)$")
  if base and ext and KNOWN_EXT[ext:lower()] then
    return true
  end
  return false
end

function M.func(key, env)
  if key:release() or key:ctrl() or key:alt() or key:super() then
    return 2 -- kNoop
  end
  local ctx = env.engine.context
  if ctx:get_option("ascii_mode") then
    return 2
  end
  local inp = ctx.input
  if not inp or #inp == 0 or ctx.caret_pos ~= #inp then
    return 2
  end

  local kc = key.keycode

  -- Feature C (Zhiyin/vChewing-style Shift+Left/Right + Return inline add-phrase):
  -- Select 2..8 chars from the current candidate with Shift+Left/Right, then press Return
  -- (or press Shift+Return directly on the whole candidate) to save it into bopomo_onion_phrase.txt!
  if key:shift() and (kc == 0xff51 or kc == 0xff53) then
    local cand = ctx:get_selected_candidate()
    if cand and cand.text then
      local clen = utf8.len(cand.text) or 0
      if kc == 0xff51 then
        env.sel_len = math.min(clen, math.min(8, (env.sel_len or 0) + 1))
      else
        env.sel_len = math.max(0, (env.sel_len or 0) - 1)
      end
      return 1 -- kAccepted
    end
  end
  if kc == 0xff0d and (key:shift() or (env.sel_len and env.sel_len >= 2)) then
    local cand = ctx:get_selected_candidate()
    if cand and cand.text and not inp:match("^[A-Za-z0-9%._:/@%-]+$") then
      local txt = cand.text
      local total_len = utf8.len(txt) or 0
      if env.sel_len and env.sel_len >= 2 and env.sel_len < total_len then
        local start_pos = utf8.offset(txt, total_len - env.sel_len + 1)
        if start_pos then txt = txt:sub(start_pos) end
      end
      if total_len >= 2 and (utf8.len(txt) or 0) >= 2 then
        append_custom_phrase(txt, inp)
        env.sel_len = 0
        ctx:clear()
        env.engine:commit_text(cand.text)
        return 1 -- kAccepted
      end
    end
    env.sel_len = 0
  elseif kc ~= 0xffe1 and kc ~= 0xffe2 then
    env.sel_len = 0
  end

  -- Feature A (Zhiyin-style double-Shift rescue):
  -- ONLY fires on two CONSECUTIVE Shift taps (no keys typed in between, same buffer, <= 1s).
  if kc == 0xffe1 or kc == 0xffe2 then
    local now = os.time()
    if env.last_shift_ts > 0 and env.last_shift_inp == inp and (now - env.last_shift_ts) <= 1 then
      env.last_shift_ts = 0
      env.last_shift_inp = ""
      ctx:clear()
      env.engine:commit_text(inp)
      return 1 -- kAccepted
    end
    env.last_shift_ts = now
    env.last_shift_inp = inp
    return 2
  end
  -- Reset double-Shift state on ANY non-Shift key so normal typing never triggers rescue!
  env.last_shift_ts = 0
  env.last_shift_inp = ""

  -- Feature B (Zhiyin/TronIn-style URL / email / identifier / time passthrough):
  -- Keep typing google.com, foo_bar, user@gmail.com, 12:30, v1.2.3 without Zhuyin splitting!
  if kc >= 0x21 and kc <= 0x7e then
    local c = string.char(kc)
    if (is_passthrough_ascii(inp) or is_passthrough_ascii(inp .. c)) and c:match("[A-Za-z0-9%._:/@%-]") then
      ctx:push_input(c)
      return 1 -- kAccepted
    end
  end
  if (kc == 0x20 or kc == 0xff0d) and is_passthrough_ascii(inp) then
    ctx:clear()
    env.engine:commit_text(inp)
    return 1 -- kAccepted
  end

  -- Track recent English input state so backspacing "pro" -> "p" and re-typing
  -- stays smoothly connected to prefix hints, Tab completion, and auto-correction.
  if kc == 0xff08 then -- BackSpace
    env.last_shift_ts = 0
    env.sel_len = 0
    return 2 -- let Rime delete one char and immediately re-run en_prefix_hint on the shorter prefix!
  end

  -- Case 0 (0c-style Tab completion): on pure ASCII input, pressing Tab completes:
  --   1. The top typo / canonical-casing fix if inp is an exact typo (e.g. "gihub" -> "GitHub")
  --   2. Otherwise the shortest EN? prefix hint from en_buckets (e.g. "gith" -> "GitHub", "git" -> "GitHub")
  if kc == 0xff09 and env.en_words and inp:match("^[A-Za-z]+$") then
    local low = inp:lower()
    local exact = env.en_words[low]
    if exact and exact ~= inp and exact:lower() ~= low then
      -- Typo auto-correction takes priority on Tab (e.g. gihub -> GitHub, buikd -> build)
      ctx:clear()
      env.engine:commit_text(exact)
      return 1 -- kAccepted
    end
    local best = nil
    if #low >= 2 and env.en_buckets then
      local arr = env.en_buckets[low:sub(1, 1)]
      if arr then
        for i = 1, #arr do
          local item = arr[i]
          if item.code:sub(1, #low) == low and item.code ~= low then
            best = item.text
            break
          end
        end
      end
    end
    if best then
      ctx:clear()
      env.engine:commit_text(best)
      return 1 -- kAccepted
    elseif exact and exact ~= inp then
      -- Canonical casing fix (e.g. github -> GitHub)
      ctx:clear()
      env.engine:commit_text(exact)
      return 1 -- kAccepted
    end
  end

  -- Helper: find unique prefix completion in hot buckets (len >= 4, no exact word clash)
  -- Used for ZERO-Tab auto-completion on Space / Enter / EN -> zh split (avoids "GitHubub" mid-word bugs).
  local function unique_prefix_completion(raw)
    if not env.en_buckets or not env.en_words then return nil end
    local low = raw:lower()
    if #low < 4 or env.en_words[low] then return nil end
    local arr = env.en_buckets[low:sub(1, 1)]
    if not arr then return nil end
    local match = nil
    for i = 1, #arr do
      local item = arr[i]
      if item.code:sub(1, #low) == low then
        if match then return nil end -- ambiguous (>1 match): do not guess
        match = item.text
      end
    end
    return match
  end

  -- Case 4: Commit corrected OR uniquely auto-completed English (any casing!) on Space or Return
  -- e.g. "Gihub" -> "GitHub", "Buikd" -> "build", "gith" / "githu" -> "GitHub" (zero Tab!)
  if env.en_words and (kc == 0x20 or kc == 0xff0d) and inp:match("^[A-Za-z]+$") then
    local fix = env.en_words[inp:lower()] or unique_prefix_completion(inp)
    if fix and fix ~= inp then
      ctx:clear()
      env.engine:commit_text(fix)
      return 1 -- kAccepted
    end
  end

  local ch = (kc >= 0x20 and kc <= 0x7e) and string.char(kc) or nil
  if not ch then
    return 2
  end

  -- Case 3: EN -> zh auto-split on tone key (3/4/6/7 or space with trailing syllable)
  -- or non-alpha Zhuyin key (1,2,5,8,9,0,;,-,.,/,), applying case-insensitive auto-correction!
  if env.en_words and (TONES[ch] or ch == " " or ZHUYIN_NON_ALPHA[ch]) then
    -- CRITICAL: if the ENTIRE buffer is already a complete English word (e.g. "build"),
    -- commit it directly on Space instead of splitting ("buil" + "d ") or falling into Zhuyin!
    if ch == " " and inp:match("^[A-Za-z]+$") and env.en_words[inp:lower()] then
      ctx:clear()
      env.engine:commit_text(env.en_words[inp:lower()])
      return 1 -- kAccepted
    end
    if inp:match("^[A-Za-z0-9;,./%-]+$") then
      local min_zh = (ch == " ") and 1 or 0
      local max_zh = math.min(3, #inp - 2)
      for zh_len = min_zh, max_zh do
        local en_prefix = inp:sub(1, #inp - zh_len)
        local zh_tail = inp:sub(#inp - zh_len + 1)
        local fix = en_prefix:match("^[A-Za-z]+$") and env.en_words[en_prefix:lower()] or nil
        if fix and (zh_len > 0 or ZHUYIN_NON_ALPHA[ch]) then
          ctx:clear()
          env.engine:commit_text(fix)
          ctx.input = zh_tail .. ch
          return 1 -- kAccepted
        end
      end
    end
    if TONES[ch] or ch == " " or ZHUYIN_NON_ALPHA[ch] then
      return 2
    end
  end

  local is_upper = (kc >= 0x41 and kc <= 0x5a)
  local is_letter = (kc >= 0x61 and kc <= 0x7a) or is_upper
  if not is_letter then
    return 2
  end

  -- Case 1: Shift+letter (uppercase) mid-sentence: commit current Chinese FIRST so it is NEVER wiped!
  if is_upper and not inp:match("^[A-Za-z]+$") then
    ctx:commit()
    ctx:push_input(ch)
    return 1 -- kAccepted
  end

  -- Case 2b: EN -> zh auto-split for toneless particle typed WITHOUT 7/Space (e.g. buildxk -> build + 了)
  local full = inp .. ch
  if env.en_words and #full >= 5 then
    local zh_tail = full:sub(-2)
    local en_prefix = full:sub(1, -3)
    if PARTICLE_TAILS[zh_tail] and en_prefix:match("^[A-Za-z]+$") then
      local fix = env.en_words[en_prefix:lower()]
      if fix and not env.en_words[full:lower()] then
        ctx:clear()
        env.engine:commit_text(fix)
        ctx.input = zh_tail
        return 1 -- kAccepted
      end
    end
  end

  -- Case 2: zh -> EN (lowercase) when trailing letters after last tone match an exact inline_en word
  local last_tone = nil
  for i = #full, 1, -1 do
    local c = full:sub(i, i)
    if TONES[c] or c == " " then
      last_tone = i
      break
    end
  end
  if not last_tone or last_tone >= #full then
    return 2
  end
  local zh_part = full:sub(1, last_tone)
  local en_tail = full:sub(last_tone + 1)
  if not en_tail:match("^[A-Za-z]+$") then
    return 2
  end
  if env.en_words and env.en_words[en_tail:lower()] then
    ctx.input = zh_part
    ctx:commit()
    ctx.input = en_tail
    return 1 -- kAccepted
  end
  return 2
end

return M
