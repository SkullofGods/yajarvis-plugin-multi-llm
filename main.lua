-- Each provider owns its credential and a fixed HTTPS destination.
local endpoints = {
  Groq = 'api.groq.com/openai/v1',
  Gemini = 'generativelanguage.googleapis.com/v1beta/openai',
  OpenRouter = 'openrouter.ai/api/v1',
  Cloudflare = 'api.cloudflare.com/client/v4/accounts/ACCOUNT/ai/v1',
  OpenCode = 'opencode.ai/inference/openai/v1',
  OpenAI = 'api.openai.com/v1',
  DeepSeek = 'api.deepseek.com/v1',
  Mistral = 'api.mistral.ai/v1',
  xAI = 'api.x.ai/v1',
  Cerebras = 'api.cerebras.ai/v1',
  Together = 'api.together.xyz/v1',
  Fireworks = 'api.fireworks.ai/inference/v1',
  NVIDIA = 'integrate.api.nvidia.com/v1',
  HuggingFace = 'router.huggingface.co/v1',
  Perplexity = 'api.perplexity.ai',
  Anthropic = 'api.anthropic.com/v1',
  Moonshot = 'api.moonshot.ai/v1',
  Alibaba = 'dashscope-intl.aliyuncs.com/compatible-mode/v1',
  GitHub = 'models.github.ai/inference',
  Zai = 'api.z.ai/api/paas/v4',
}

local cooldown = {}
local function trim(s)
  if type(s) ~= 'string' then return '' end
  return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end

local function routes(s, report)
  local list, seen = {}, {}
  for i = 1, 6 do
    local preset = s['route'..i] or (i == 1 and 'Groq | llama-3.3-70b-versatile' or 'Выкл')
    if preset ~= 'Выкл' then
      local provider, model = preset:match('^(%w+) | (.+)$')
      local custom = trim(s['model'..i])
      if custom ~= '' then model = custom end
      local base = endpoints[provider]
      local key = trim(s['key_'..(provider or ''):lower()])
      local account = trim(s.account)
      local issue
      if not base or model == 'свой ID' or #model > 256 or model:find('%s') then
        issue = 'нужен ID модели'
      elseif provider == 'Cloudflare' and (#account ~= 32 or not account:match('^%x+$')) then
        issue = 'проверьте Account ID'
      elseif key == '' and provider ~= 'OpenCode' then
        issue = 'нет ключа'
      elseif seen[provider..'/'..model] then
        issue = 'дубликат'
      end
      local label = i..'. '..(provider or '?')
      if issue then
        report[i] = label..': '..issue
      else
        seen[provider..'/'..model] = true
        if provider == 'Cloudflare' then base = base:gsub('ACCOUNT', account) end
        list[#list+1] = {i=i, label=label, model=model, key=key,
          url='https://'..base..'/chat/completions', tools=s['tools'..i] ~= false}
      end
    end
  end
  return list
end

local function parse(data, tools)
  if data.error then return nil, 'ошибка API' end
  local choice = data.choices and data.choices[1]
  local msg = choice and choice.message
  if not msg then return nil, 'нет ответа' end
  local text = trim(msg.content):gsub('<think>.-</think>', '')
  text = trim(text:gsub('<think>.*$', ''))
  if #text > 32768 then return nil, 'длинный ответ' end
  if type(msg.tool_calls) == 'table' and #msg.tool_calls > 0 then
    if #msg.tool_calls > 16 or not tools then return nil, 'лишние вызовы' end
    local allowed, used, calls = {}, {}, {}
    for _, t in ipairs(tools) do allowed[t['function'].name] = true end
    for i, call in ipairs(msg.tool_calls) do
      local fn = call['function'] or {}
      local id = trim(call.id)
      if id == '' then id = 'call_'..i end
      local args = fn.arguments
      if type(args) == 'table' then args = jarvis.json.encode(args) end
      if not allowed[fn.name] or used[id] or #id > 128 or type(args) ~= 'string'
        or #args > 32768 or not args:match('^%s*{') or type(jarvis.json.decode(args)) ~= 'table' then
        return nil, 'неверный вызов'
      end
      used[id] = true
      calls[i] = {id=id, name=fn.name, arguments=args}
    end
    return {text=text, tool_calls=calls}
  end
  if text == '' then return nil, 'пустой ответ' end
  return text
end

local function request(r, req, ms)
  local headers = {['Content-Type']='application/json'}
  if r.key ~= '' then headers.Authorization = 'Bearer '..r.key end
  local body = {messages=req.messages, model=r.model, stream=false}
  if r.tools and req.tools and #req.tools > 0 then body.tools = req.tools end
  local ok, res = pcall(jarvis.fetch, r.url, {method='POST', headers=headers,
    timeout_ms=ms, body=jarvis.json.encode(body)})
  if not ok then return nil, 'сеть/таймаут' end
  if not res.ok then return nil, 'HTTP '..tostring(tonumber(res.status) or 0) end
  return parse(jarvis.json.decode(res.body), body.tools)
end

local function run(req, test)
  local s, report = jarvis.settings, {}
  local now = jarvis.now()
  local deadline = now + 18000
  local queue = {}
  local configured = routes(s, report)
  for _, r in ipairs(configured) do
    if test or (cooldown[r.i] or 0) <= now then queue[#queue+1] = r end
  end
  -- A short Internet outage must not lock the whole chain on the next turn.
  if #queue == 0 then queue = configured end
  for n, r in ipairs(queue) do
    local remaining = deadline - jarvis.now()
    local ms = math.min((tonumber(s.timeout) or 9)*1000, math.floor(remaining / (#queue-n+1)))
    local answer, reason
    if ms < 1000 then
      reason = 'нет времени'
    else
      local ok
      ok, answer, reason = pcall(request, r, req, ms)
      if not ok then answer, reason = nil, 'формат ответа' end
      if answer then
        cooldown[r.i] = nil
        if not test then
          jarvis.status('Ответ: '..r.label)
          return answer
        end
      elseif not test then
        cooldown[r.i] = jarvis.now() + (tonumber(s.pause) or 45)*1000
        jarvis.log(r.label..': '..reason)
      end
    end
    report[r.i] = r.label..': '..(answer and 'OK' or reason)
  end
  local lines = {}
  for i=1,6 do if report[i] then lines[#lines+1] = report[i] end end
  if test then return {message=#lines > 0 and table.concat(lines, '\n') or 'Выберите модель'} end
  jarvis.status(lines[1] or 'Нет доступных моделей')
  return 'Сейчас модели недоступны. Попробуйте чуть позже.'
end

local function configure(settings)
  cooldown = {}
  local list = routes(settings, {})
  jarvis.status(#list > 0 and ('Настроено моделей: '..#list) or 'Проверьте модели и ключи')
end

return {
  init = function() configure(jarvis.settings) end,
  configure = configure,
  chat = function(req) return run(req, false) end,
  panel_action = function(req)
    if req.action == 'reset' then configure(jarvis.settings); return {message='Паузы сброшены'} end
    if req.action == 'check' then
      return run({messages={{role='user', content='Reply only OK.'}}}, true)
    end
  end,
}
