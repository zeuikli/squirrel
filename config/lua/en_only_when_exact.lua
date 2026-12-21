-- Clean prefix-free mixed zh-EN filter for bopomo_onion.
-- If an exact inline_en English word is matched (e.g. github, onion, push, review),
-- suppress garbage Chinese decodings like 塞喔塞 / 是喔儲存有人 so only English shows.
local function filter(input, env)
  local cands = {}
  local has_en = false
  for cand in input:iter() do
    if cand.type == "inline_en" or cand.comment == "EN" then
      has_en = true
    end
    cands[#cands + 1] = cand
  end
  if has_en then
    for _, cand in ipairs(cands) do
      if cand.type == "inline_en" or cand.comment == "EN" then
        cand.comment = ""
        yield(cand)
      end
    end
  else
    for _, cand in ipairs(cands) do
      yield(cand)
    end
  end
end

return filter
