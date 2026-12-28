-- 小鹤双拼辅码提示：输入中包含 `（辅码引导符）时，
-- 在每个候选后显示其首字的小鹤形码（例如：你 rx）。
-- 只是显示滤镜：不改变候选筛选、排序与选词逻辑；不输入 ` 时不添加任何注释。
local function first_utf8_char(text)
  if not text or #text == 0 then
    return ""
  end
  local offset = utf8.offset(text, 2)
  if not offset then
    return text
  end
  return text:sub(1, offset - 1)
end

local f = {}

function f.init(env)
  local config = env.engine.schema.config
  env.search_key = config:get_string("key_binder/search") or "`"
  env.reverse = ReverseLookup("flypy_shape")
end

function f.func(input, env)
  local context = env.engine.context
  local composing = context:is_composing()
  local in_aux_mode = composing and context.input:find(env.search_key, 1, true) ~= nil
  for cand in input:iter() do
    if in_aux_mode and env.reverse then
      local code = env.reverse:lookup(first_utf8_char(cand.text))
      if code and #code > 0 then
        code = code:gsub("%s+$", "")
        if #code > 0 then
          local comment = cand.comment or ""
          if comment == "" then
            cand.comment = code
          elseif not comment:find(code, 1, true) then
            cand.comment = comment .. " " .. code
          end
        end
      end
    end
    yield(cand)
  end
end

function f.fini(env)
  env.reverse = nil
end

return f
