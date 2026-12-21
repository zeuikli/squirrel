-- Lightweight live English prefix & spelling hint translator (uses 7.3KB inline_en_hot.txt).
-- Shows instant candidates like "build" (for "bui"), "GitHub" (for "git"), "review" (for "rev")
-- while typing English so users get immediate feedback before finishing the word.
-- Zero collisions with short Zhuyin (only activates for len >= 3 pure ASCII letters).

local M = {}

local function load_hot()
  local list = {}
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
  if not f then return list end
  for line in f:lines() do
    line = line:gsub("\r$", "")
    local text, code = line:match("^([^\t]+)\t([^\t]+)")
    if text and code then
      local cl = code:lower()
      if #cl >= 3 and cl:match("^[a-z]+$") and not seen[text] then
        seen[text] = true
        list[#list + 1] = { text = text, code = cl }
      end
    end
  end
  f:close()
  return list
end

function M.init(env)
  env.hot = load_hot()
end

function M.func(input, seg, env)
  if not env.hot or #input < 3 or not input:match("^[A-Za-z]+$") then
    return
  end
  local low = input:lower()
  local count = 0
  for _, item in ipairs(env.hot) do
    if item.code:sub(1, #low) == low and item.code ~= low then
      local cand = Candidate("en_hint", seg.start, seg._end, item.text, "EN?")
      cand.quality = 0.2 -- Helpful hint below exact matches & valid Chinese
      yield(cand)
      count = count + 1
      if count >= 2 then
        break
      end
    end
  end
end

return M
