-- Zero-allocation fast-path filter for bopomo_onion.
-- On Chinese keystrokes (any tone/space/non-alpha in input), yields directly with zero buffering!
-- On pure ASCII English exact match, hides garbage Chinese candidates (塞喔塞 / 是喔儲存有人).
local function filter(input, env)
  local inp = env.engine.context.input
  if not inp or not inp:match("^[A-Za-z]+$") then
    for cand in input:iter() do
      yield(cand)
    end
    return
  end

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
