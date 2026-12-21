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
      if #cl >= 3 and cl:match("^[a-z]+$") and not seen[text] then
        seen[text] = true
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
end

function M.func(input, seg, env)
  if not env.buckets or #input < 3 or not input:match("^[A-Za-z]+$") then
    return
  end
  local low = input:lower()
  local arr = env.buckets[low:sub(1, 1)]
  if not arr then return end
  local count = 0
  for i = 1, #arr do
    local item = arr[i]
    if item.code:sub(1, #low) == low and item.code ~= low then
      local cand = Candidate("en_hint", seg.start, seg._end, item.text, "EN?")
      cand.quality = 0.2
      yield(cand)
      count = count + 1
      if count >= 3 then
        break
      end
    end
  end
end

return M
