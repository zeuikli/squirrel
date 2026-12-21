-- Ultra-fast first-letter-bucketed English prefix hint translator (uses 7.3KB inline_en_hot.txt).
-- Only allocates/scans the matching single-letter bucket for pure ASCII len >= 3 inputs.

local M = {}

local function load_hot()
  local buckets = {}
  local seen = {}
  local candidates = {}
  if rime_api and rime_api.get_user_data_dir then
    candidates[#candidates + 1] = rime_api.get_user_data_dir() .. "/inline_en_hot.txt"
  end
  local home = os.getenv("HOME")
  if home and home ~= "" then
    candidates[#candidates + 1] = home .. "/Library/Rime/inline_en_hot.txt"
  end
  candidates[#candidates + 1] = "/Users/zeuik/Library/Rime/inline_en_hot.txt"
  local f = nil
  for _, p in ipairs(candidates) do
    f = io.open(p, "r")
    if f then break end
  end
  if not f then return buckets end
  for line in f:lines() do
    line = line:gsub("\r$", "")
    local text, code = line:match("^([^\t]+)\t([^\t]+)")
    if text and code then
      local cl = code:lower()
      if #cl >= 2 and cl:match("^[a-z]+$") and not seen[text .. "\t" .. cl] then
        seen[text .. "\t" .. cl] = true
        local b = cl:sub(1, 1)
        local arr = buckets[b]
        if not arr then
          arr = {}
          buckets[b] = arr
        end
        arr[#arr + 1] = { text = text, code = cl }
      end
    end
  end
  f:close()
  -- Sort each bucket shortest-first once at init (zero runtime cost)
  -- so typing "git"/"gith" offers "GitHub" ahead of longer compound words.
  for _, arr in pairs(buckets) do
    table.sort(arr, function(a, b)
      if #a.code ~= #b.code then
        return #a.code < #b.code
      end
      return a.code < b.code
    end)
  end
  return buckets
end

function M.init(env)
  env.buckets = load_hot()
  -- User-tunable via Squirrel Preferences (en_hint/* in the schema custom patch).
  local cfg = env.engine and env.engine.schema and env.engine.schema.config
  local function opt(getter, key, default)
    if not cfg then return default end
    local v = cfg[getter](cfg, key)
    if v == nil then return default end
    return v
  end
  env.enabled = opt("get_bool", "en_hint/enabled", true)
  env.min_len = math.max(2, opt("get_int", "en_hint/min_length", 3))
  env.max_hints = math.max(1, opt("get_int", "en_hint/max_candidates", 3))
  -- Immediately reclaim temporary init tables (seen / sorting scratch)
  collectgarbage("collect")
end

function M.func(input, seg, env)
  -- Default min length 3 (en_hint/min_length): 2-letter inputs are almost always abbreviations the user means
  -- literally (PR, UI, OS, ID, ...); hinting a 5-letter word there (pr -> press) gets
  -- committed by accident. Longer prefixes still hint / auto-correct / complete.
  if not env.enabled or not env.buckets or #input < env.min_len or not input:match("^[A-Za-z]+$") then
    return
  end
  local low = input:lower()
  local arr = env.buckets[low:sub(1, 1)]
  if not arr then return end
  local matches = {}
  local shown = {}
  for i = 1, #arr do
    local item = arr[i]
    if item.code:sub(1, #low) == low and item.code ~= low and not shown[item.text] then
      shown[item.text] = true
      matches[#matches + 1] = item
      if #matches >= env.max_hints then
        break
      end
    end
  end
  local is_unique = (#low >= 4 and #matches == 1)
  for i = 1, #matches do
    local item = matches[i]
    local cand = Candidate("en_hint", seg.start, seg._end, item.text, is_unique and "EN✦" or "EN?")
    cand.quality = is_unique and 2.0 or 0.2
    yield(cand)
  end
end

return M
