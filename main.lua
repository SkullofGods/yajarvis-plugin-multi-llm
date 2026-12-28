-- Each provider owns its credential and a fixed HTTPS destination.
local endpoints = {
  Groq = 'api.groq.com/openai/v1',
  Gemini = 'generativelanguage.googleapis.com/v1beta/openai',
  OpenRouter = 'openrouter.ai/api/v1',
  Cloudflare = 'api.cloudflare.com/client/v4/accounts/ACCOUNT/ai/v1',
  OpenCode = 'opencode.ai/inference/openai/v1',
  RouterCheap = 'router.cheap/v1',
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
local routercheap_models, single_gpt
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
      local auto=provider=='RouterCheap' and model=='Единственная GPT' and custom==''
      if not base or model == 'свой ID' or #model > 256 or (not auto and model:find('%s')) then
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
        list[#list+1] = {i=i, label=label, model=model, key=key, provider=provider, auto=auto,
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
      local fn = call['function'] or call
      local id = trim(call.id)
      if id == '' then id = 'call_'..i end
      local args = fn.arguments
      if type(args) == 'table' then args = jarvis.json.encode(args) end
      if not allowed[fn.name] then return nil, 'неизвестная функция' end
      if used[id] or #id > 128 then return nil, 'неверный ID вызова' end
      if type(args) ~= 'string' or #args > 32768 or not args:match('^%s*{') then return nil, 'аргументы не объект' end
      local valid, decoded = pcall(jarvis.json.decode,args)
      if not valid or type(decoded)~='table' then return nil, 'неверный JSON аргументов' end
      used[id] = true
      calls[i] = {id=id, name=fn.name, arguments=args}
    end
    return {text=text, tool_calls=calls}
  end
  if text == '' then return nil, 'пустой ответ' end
  return text
end

-- Keep complete exchanges together. Never discard a pending tool result.
local function recent(messages, turns)
  local start=1
  for i=#messages,1,-1 do
    if messages[i].role=='user' then
      turns=turns-1
      if turns==0 then start=i; break end
    end
  end
  local out={}
  for i,m in ipairs(messages) do
    if i>=start or m.role=='system' or m.role=='developer' then out[#out+1]=m end
  end
  return out
end

local function request(r, req, ms, test)
  local start=jarvis.now()
  if r.auto then
    if not single_gpt or test then
      if ms<2000 then return nil,'мало времени для каталога' end
      local result=routercheap_models({},math.min(3500,ms-1000))
      if not result.prompt then return nil,result.message end
      if #result.prompt.options~=1 then return nil,'несколько GPT, задайте ID' end
    end
    r.model=single_gpt
  end
  local headers = {['Content-Type']='application/json'}
  if r.key ~= '' then headers.Authorization = 'Bearer '..r.key end
  local body = {messages=req.messages, model=r.model, stream=false}
  if r.tools and req.tools and #req.tools > 0 then body.tools = req.tools end
  local function send(payload)
    local encoded=jarvis.json.encode(payload)
    local left=ms-(jarvis.now()-start)
    if left<1000 then return nil,'нет времени' end
    local bytes=#encoded
    local ok,res
    if bytes>1048576 then
      ok,res=true,{ok=false,status=413}
    else
      ok,res=pcall(jarvis.fetch,r.url,{method='POST',headers=headers,timeout_ms=left,body=encoded})
    end
    local elapsed=jarvis.now()-start
    local detail=string.format(' (%d Б, %d функц., %d мс)',bytes,#(payload.tools or {}),elapsed)
    if not ok then
      local reason=elapsed>=ms-100 and 'таймаут' or 'ошибка сети'
      return nil,reason..detail
    end
    if not res.ok then
      local status=tonumber(res.status) or 0
      if status==413 and r.provider=='Groq' and type(res.body)=='string' then
        local limit,requested=res.body:match('Limit%s+(%d+).-Requested%s+(%d+)')
        if limit and #limit<=10 and #requested<=10 then detail=detail..' TPM '..requested..'/'..limit end
      end
      return nil,'HTTP '..status..detail,status
    end
    local answer,reason=parse(jarvis.json.decode(res.body),payload.tools)
    if not answer then return nil,reason..detail end
    return answer
  end
  local answer,reason,status=send(body)
  if not test and status==413 and jarvis.settings.compact_retry~=false and ms-(jarvis.now()-start)>=1000 then
    local msgs=recent(req.messages,1)
    -- A text-only retry is safe only before any tool call in this turn.
    local plain=msgs[#msgs].role=='user' and body.tools~=nil
    if not plain and #msgs==#req.messages then return nil,reason end
    local reduced={model=r.model,messages=msgs,stream=false,tools=body.tools}
    if plain then
      reduced.tools=nil
      local note='Сейчас инструменты недоступны. Отвечай кратко. Не утверждай, что выполнил действие или получил свежие данные. Если нужно действие, сообщи, что оно недоступно.'
      if msgs[1].role=='system' then
        msgs[1]={role='system',content=msgs[1].content..'\n'..note}
      else table.insert(msgs,1,{role='system',content=note}) end
    end
    if r.provider=='Groq' then reduced.max_completion_tokens=384 end
    jarvis.log(r.label..': '..reason..(plain and ' → повтор без истории и функций' or ' → повтор без истории'))
    return send(reduced)
  end
  return answer,reason
end

local function run(req, test)
  if req.tools then
    local visible={}
    for _,t in ipairs(req.tools) do
      if t['function'].name~='whisper_mode_probe' then visible[#visible+1]=t end
    end
    if #visible~=#req.tools then req.tools=visible end
  end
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
    local slots=#queue-n+1
    -- Give real conversations time to generate, while keeping a one-second floor per backup.
    local share=math.floor(remaining/slots)
    if not test and slots>1 then
      share=math.max(share,math.min(remaining-(slots-1)*1000,math.floor(remaining*0.45)))
    end
    local ms = math.min((tonumber(s.timeout) or 9)*1000,share)
    local answer, reason
    if ms < 1000 then
      reason = 'нет времени'
    else
      local ok
      ok, answer, reason = pcall(request, r, req, ms, test)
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
    if test=='tools' and answer then
      reason=not r.tools and 'функции выкл.' or (type(answer)=='table' and 'вызов OK' or 'только текст')
      answer=nil
    end
    report[r.i] = r.label..': '..(answer and 'OK' or reason)
  end
  local lines = {}
  for i=1,6 do if report[i] then lines[#lines+1] = report[i] end end
  if test then return {message=#lines > 0 and table.concat(lines, '\n') or 'Выберите модель'} end
  jarvis.status(lines[1] or 'Нет доступных моделей')
  return 'Сейчас модели недоступны. Попробуйте чуть позже.'
end

local function post(url, opts, ms)
  opts.method, opts.timeout_ms = 'POST', ms
  local ok, res = pcall(jarvis.fetch, url, opts)
  if not ok then return nil, 'сеть/таймаут' end
  if not res.ok then return nil, 'HTTP '..tostring(tonumber(res.status) or 0) end
  if opts.response_encoding == 'base64' then return res.body_base64 end
  return jarvis.json.decode(res.body)
end

local router_stt={
  ['MAI 2.5']='mai-transcribe-2.5',
  ['GPT-4o mini']='gpt-4o-mini-transcribe',
  ['Voxtral 3.1']='voxtral-mini-transcribe-3-1',
}
local last_stt='Ещё не было голосовых запросов.'

local function recognize(name, req, s, ms)
  local data, err
  if name == 'Cloudflare Whisper' then
    local id = trim(s.account)
    if #id ~= 32 or not id:match('^%x+$') then return nil, 'проверьте Account ID' end
    local key = trim(s.key_cloudflare)
    if key == '' then return nil, 'нет ключа' end
    local url = 'https://api.cloudflare.com/client/v4/accounts/'..id..'/ai/run/@cf/openai/whisper'
    data, err = post(url, {headers={Authorization='Bearer '..key, ['Content-Type']='application/octet-stream'},
      body_base64=req.audio_b64}, ms)
    data = data and data.result
  else
    local model=router_stt[name]
    local key = model and trim(s.router_stt_key) or trim(s.key_groq)
    if key == '' then return nil, 'нет ключа' end
    if not model and name~='Groq Whisper Turbo' and name~='Groq Whisper V3' then return nil,'неизвестная модель' end
    local fields = {
      {name='file', filename='speech.wav', content_type='audio/wav', data_base64=req.audio_b64},
      {name='model', value=model or (name=='Groq Whisper Turbo' and 'whisper-large-v3-turbo' or 'whisper-large-v3')},
      {name='response_format', value='json'},
    }
    local lang = trim(s.language or 'ru')
    if lang ~= '' and lang ~= 'auto' then fields[#fields+1]={name='language',value=lang} end
    local endpoint=model and 'https://router.cheap/v1/audio/transcriptions' or 'https://api.groq.com/openai/v1/audio/transcriptions'
    data, err = post(endpoint,
      {headers={Authorization='Bearer '..key},multipart=fields}, ms)
  end
  -- An empty transcript means silence, not a reason to send the recording again.
  if type(data)~='table' or data.error or type(data.text) ~= 'string' then return nil, err or 'нет текста' end
  return {text=trim(data.text)}
end

local styles = {
  ['Голос из VHS']='Говори гнусаво и монотонно, как закадровый переводчик боевика на видеокассете.',
  ['Уставший сисадмин']='Говори вполголоса, медленно, с сухой иронией человека, который всю ночь чинил сервер.',
  ['Комментатор финала']='Начни напряжённо и закончи восторженно, будто комментируешь решающий гол в финале.',
  ['Диктор трейлера']='Говори низко, торжественно, с драматическими паузами перед важными словами.',
  ['Злой навигатор']='Говори отчётливо, отрывисто, с едва скрываемым раздражением навигатора после пятого пропущенного поворота.',
  ['Босс последнего уровня']='Говори медленно, глубоким рокочущим голосом, с театральной угрозой.',
  ['Робот из девяностых']='Говори механически, ровно, с короткими одинаковыми паузами между словами.',
  ['Тайный агент']='Говори разборчивым заговорщическим шёпотом, словно передаёшь секретное сообщение.',
}

local fantasy = {
  {'orc','Орк-воевода','Algenib','Говори низко, с хрипотцой и тяжёлым рычанием, как орк, отдающий короткий приказ своей дружине.'},
  {'smith','Дворф-кузнец','Gacrux','Говори густым басом с добродушной усмешкой, будто перекрикиваешь стук молотов в горной кузнице.'},
  {'seer','Лесная провидица','Aoede','Говори певуче и таинственно, словно предсказываешь судьбу у древнего дерева.'},
  {'lich','Ледяной маг','Charon','Говори холодно и властно, почти без эмоций, тихо растягивая последние слоги.'},
  {'goblin','Гоблин-торговец','Puck','Говори быстро, высоким скрипучим голосом с хитринкой, будто заключаешь невероятно выгодную сделку.'},
  {'arena','Глашатай арены','Orus','Говори мощным голосом диктора фэнтезийной арены. Начинай с торжественной паузы и выделяй главное слово.'},
}
local studio = 'Kore Puck Charon Fenrir Aoede Leda Orus Zephyr Sulafat Schedar Callirrhoe Autonoe Enceladus Iapetus Umbriel Algieba Despina Erinome Algenib Rasalgethi Laomedeia Achernar Alnilam Gacrux Pulcherrima Achird Zubenelgenubi Vindemiatrix Sadachbia Sadaltager'
local extended = 'Gemini 3.8 Flash TTS'
local custom_tts='СВОЙ'
local function gemini_voice(engine)
  return engine==custom_tts or engine:match('^Gemini ')
end
local function enabled(s, name)
  for i=1,3 do
    local engine=s['tts'..i] or (i==1 and 'Gemini 2.5 Flash TTS' or 'Выкл')
    if engine==name or (name=='Gemini' and gemini_voice(engine)) then return true end
  end
end

local vault_url = nil
local function server_url(settings)
  local ip=trim(settings.vault_ip)
  local a,b,c,d=ip:match('^(%d+)%.(%d+)%.(%d+)%.(%d+)$')
  if not a then return end
  for _,n in ipairs({a,b,c,d}) do
    if #n>3 or tostring(tonumber(n))~=n or tonumber(n)>255 then return end
  end
  if a=='10' or a=='192' and b=='168' or a=='172' and tonumber(b)>=16 and tonumber(b)<=31 then
    return 'http://'..ip..':18765/v1/voices'
  end
end
local active_voice
local function vault(path)
  local token=trim(jarvis.settings.vault_token)
  if not vault_url or token=='' then return end
  local res=jarvis.fetch(vault_url..path,{timeout_ms=2500,headers={Authorization='Bearer '..token}})
  if not res.ok then error('vault unavailable') end
  return jarvis.json.decode(res.body)
end

local function voices()
  local s=jarvis.settings
  local list={{id='default',name='По настройкам плагина',note='Голос и порядок сервисов из Multi LLM'}}
  if vault_url and trim(s.vault_token)~='' and s.vault_actors~=false then
    list[#list+1]={id='dota-pudge',name='Pudge',note='OpenVoice на своём сервере'}
    list[#list+1]={id='dota-windranger',name='Windranger',note='OpenVoice на своём сервере'}
  end
  if enabled(s,'Gemini') then
    if vault_url and trim(s.vault_token)~='' then
      local ok=pcall(function()
        for _,row in ipairs(vault('').voices) do
          if row.id:match('^[a-z0-9%-]+$') then
            list[#list+1]={id='vault-'..row.id,name=row.name,note='Личное хранилище · Gemini'}
          end
        end
      end)
      if not ok then jarvis.log('Личный каталог недоступен. Проверьте WireGuard и токен.') end
    end
    for _,v in ipairs(fantasy) do
      list[#list+1]={id='rpg-'..v[1],name=v[2],note='Фэнтези · Gemini · '..v[3]}
    end
    for v in studio:gmatch('%S+') do list[#list+1]={id='gem-'..v,name=v,note='Gemini'} end
  end
  if enabled(s,'Azure Speech') then
    for _,v in ipairs({'Dmitry','Svetlana','Dariya'}) do
      list[#list+1]={id='az-'..v,name=v,note='Azure Speech · ru-RU'}
    end
  end
  if enabled(s,extended) and trim(s.key_gemini)~='' then
    local ok=pcall(function()
      local res=jarvis.fetch('https://generativelanguage.googleapis.com/v1beta/voices?language_code=ru-RU&type=prebuilt&page_size=100',
        {headers={['x-goog-api-key']=trim(s.key_gemini)},timeout_ms=3500})
      if not res.ok then error('catalog') end
      local seen={}
      for _,v in ipairs(jarvis.json.decode(res.body).voices or {}) do
        local id=trim(v.id)
        if #id<=120 and id:match('^[%w_.%-]+$') and not seen[id] then
          seen[id]=true
          list[#list+1]={id='lib-'..id,name=v.display_name or v.displayName or id,note='Gemini 3.8 · ru-RU'}
        end
      end
    end)
    if not ok then jarvis.log('Каталог Gemini недоступен. Используется базовый список.') end
  end
  return list
end

local function synthesize(name, req, s, ms)
  local audio, err
  local selected=trim(req.voice)
  if name == 'Azure Speech' then
    local key, region = trim(s.key_azure), trim(s.azure_region)
    if key == '' then return nil, 'нет ключа' end
    if not region:match('^[a-z0-9]+$') then return nil, 'проверьте регион' end
    local az=selected:match('^az%-(%a+)$')
    local voice = az and ('ru-RU-'..az..'Neural') or s.azure_voice or 'ru-RU-DmitryNeural'
    if not voice:match('^ru%-RU%-%a+Neural$') then return nil, 'проверьте голос' end
    local text = req.text:gsub('&','&amp;'):gsub('<','&lt;'):gsub('>','&gt;')
    audio, err = post('https://'..region..'.tts.speech.microsoft.com/cognitiveservices/v1', {
      headers={['Ocp-Apim-Subscription-Key']=key, ['Content-Type']='application/ssml+xml',
        ['X-Microsoft-OutputFormat']='raw-24khz-16bit-mono-pcm',['User-Agent']='YaJarvis'},
      body='<speak version="1.0" xml:lang="ru-RU"><voice name="'..voice..'">'..text..'</voice></speak>',
      response_encoding='base64'}, ms)
  else
    local custom=name==custom_tts
    local key = trim(custom and (s.router_tts_key or '') or s.key_gemini)
    if key == '' then return nil, 'нет ключа' end
    local model = name=='Gemini 2.5 Flash TTS' and 'gemini-2.5-flash-preview-tts' or 'gemini-3.1-flash-tts-preview'
    local style = styles[s.voice_style] or ''
    if s.voice_style=='Свой стиль' then style=trim(s.voice_direction) end
    local voice=selected:match('^gem%-(%a+)$') or s.gemini_voice or 'Kore'
    if req.preset then voice,style=req.preset.voice,req.preset.style end
    for _,v in ipairs(fantasy) do
      if selected=='rpg-'..v[1] then voice,style=v[3],v[4]; break end
    end
    if req.ranger then
      voice='Kore'
      style='Читай разборчивым сценическим шёпотом, как следопытка в ночном лесу. Сохраняй ровный уровень записи и чёткие согласные.'
    end
    if custom then
      local id=trim(s.router_tts_model)
      if id=='' then id='gemini-3.8-flash-lite-tts' end
      if not id:match('^[%w_.%-]+$') or #id>128 then return nil,'проверьте ID модели' end
      if (utf8.len(req.text) or 4097)>4096 then return nil,'текст длиннее 4096 символов' end
      local payload={model=id,input=req.text,voice=voice,response_format='pcm'}
      if style~='' and id~='gemini-3.8-flash-tts' then payload.instructions=style end
      audio,err=post('https://router.cheap/v1/audio/speech',{
        headers={Authorization='Bearer '..key,['Content-Type']='application/json'},
        body=jarvis.json.encode(payload),response_encoding='base64'},ms)
      if audio and (audio:sub(1,4)=='SUQz' or audio:sub(1,4)=='T2dn' or audio:sub(1,3)=='eyJ') then
        return nil,'ожидался PCM16, проверьте модель'
      end
    elseif name==extended then
      local library=selected:match('^lib%-([%w_.%-]+)$')
      local part={type='text',text=req.text}
      if style~='' and not library then part.annotations={{type='speech_metadata',style=style}} end
      local payload={model='gemini-3.8-flash-tts',store=false,input={{type='user_input',content={part}}},
        response_format={type='audio',mime_type='audio/l16',sample_rate=24000},
        generation_config={speech_config={{voice=library or voice}}}}
      local data
      data,err=post('https://generativelanguage.googleapis.com/v1beta/interactions',
        {headers={['x-goog-api-key']=key,['Content-Type']='application/json'},body=jarvis.json.encode(payload)},ms)
      for _,step in ipairs(data and data.steps or {}) do
        if step.type=='model_output' then
          for _,item in ipairs(step.content or {}) do
            if item.type=='audio' then audio=item.data end
          end
        end
      end
    else
    local prompt = 'Прочитай вслух дословно:\n'
    if style~='' then prompt=style..' Не озвучивай инструкции. Прочитай только текст после двоеточия без добавлений:\n' end
    local body = {contents={{parts={{text=prompt..req.text}}}},
      generationConfig={responseModalities={'AUDIO'},speechConfig={voiceConfig={
         prebuiltVoiceConfig={voiceName=voice}}}}}
    local data
    data, err = post('https://generativelanguage.googleapis.com/v1beta/models/'..model..':generateContent',
      {headers={['x-goog-api-key']=key,['Content-Type']='application/json'},body=jarvis.json.encode(body)},ms)
    if data then
      for _, part in ipairs(data.candidates[1].content.parts) do
        local blob = part.inlineData
        local mime = blob and trim(blob.mimeType):lower() or ''
        if (mime:match('^audio/pcm') or mime:match('^audio/l16')) and mime:match('rate%s*=%s*24000') then
          audio = blob.data
          break
        end
      end
    end
    end
  end
  if type(audio) ~= 'string' or #audio < 4 or #audio%4 ~= 0 or audio:sub(1,5)=='UklGR' then
    return nil, err or 'нет PCM 24 кГц'
  end
  local pad = audio:sub(-2)=='==' and 2 or (audio:sub(-1)=='=' and 1 or 0)
  if (#audio/4*3-pad)%2 ~= 0 then return nil, 'повреждён PCM' end
  return {audio=audio,rate=24000}
end

local function speech(kind, req, test, started)
  local s, seen, all, queue, report = jarvis.settings, {}, {}, {}, {}
  local now = jarvis.now()
  local deadline = req.deadline or ((started or now) + (test and 18000 or 27500))
  local first = kind=='stt' and 'Groq Whisper Turbo' or 'Gemini 2.5 Flash TTS'
  for i=1,3 do
    local name = s[kind..i] or (i==1 and first or 'Выкл')
    if name ~= 'Выкл' and not seen[name] then
      seen[name] = true
      all[#all+1] = name
      if test or (cooldown[name] or 0)<=now then queue[#queue+1] = name end
    end
  end
  if #queue==0 then queue=all end
  if kind=='tts' and not test then
    local prefix=trim(req.voice):match('^(%a+)%-')
    local id=trim(req.voice):match('^vault%-([a-z0-9%-]+)$')
    if not id then active_voice=nil end
    if id and vault_url and enabled(s,'Gemini') then
      if not active_voice or active_voice.id~=id or active_voice.until_ms<=now then
        active_voice=nil
        local ok,row=pcall(vault,'/'..id)
        if ok and type(row)=='table' and row.id==id and type(row.style)=='string'
          and type(row.voice)=='string' and row.voice:match('^%a+$') then
          active_voice={id=id,voice=row.voice,style=row.style,until_ms=now+300000}
        else jarvis.log('Профиль голоса недоступен. Используется голос по умолчанию.') end
      end
      req.preset=active_voice
    end
    for i,name in ipairs(queue) do
      if (prefix=='lib' and name==extended) or (prefix=='az' and name=='Azure Speech')
        or ((prefix=='gem' or prefix=='rpg' or prefix=='vault') and gemini_voice(name)) then
        table.remove(queue,i); table.insert(queue,1,name); break
      end
    end
  end
  for i,name in ipairs(queue) do
    local ms = math.min(20000,math.floor((deadline-jarvis.now())/(#queue-i+1)))
    if kind=='stt' and i<#queue and not test then
      ms=math.min(ms,(tonumber(s.stt_timeout) or 6)*1000)
    end
    if ms<1000 then break end
    local began=jarvis.now()
    local ok, result, reason = pcall(kind=='stt' and recognize or synthesize, name, req, s, ms)
    if not ok then result, reason=nil, 'формат ответа' end
    report[#report+1]=name..': '..(result and 'OK' or reason)
    if kind=='stt' then
      local note=not test and result and result.text=='' and ' · пустая фраза' or ''
      report[#report]=report[#report]..' · '..(jarvis.now()-began)..' мс'..note
      if not test then last_stt=table.concat(report,'; ') end
    end
    if result then
      cooldown[name]=nil
      if not test then return result end
    elseif not test then
      cooldown[name]=jarvis.now()+(tonumber(s.pause) or 45)*1000
      jarvis.log(report[#report])
    end
  end
  local info = #report>0 and table.concat(report,'; ') or 'Выберите сервис'
  if test then return {message=info} end
  if kind=='stt' then last_stt=info end
  error(kind..': '..info)
end

routercheap_models=function(req,timeout)
  if req.step=='model-id' then
    local id=trim(req.value)
    if #id>120 or not id:match('^[%w_.:/%-]+$') then return {message='Некорректный ID'} end
    return {message='Выберите «RouterCheap | свой ID» и вставьте в поле «Свой ID модели»: '..id}
  end
  local key=trim(jarvis.settings.key_routercheap)
  if key=='' then return {message='Сначала сохраните API-ключ RouterCheap.'} end
  local ok,res=pcall(jarvis.fetch,'https://'..endpoints.RouterCheap..'/models',{
    method='GET',headers={Authorization='Bearer '..key},timeout_ms=timeout or 8000})
  if not ok then return {message='Не удалось получить каталог RouterCheap. Проверьте подключение.'} end
  if not res.ok then return {message='RouterCheap: HTTP '..tostring(tonumber(res.status) or 0)} end
  local decoded,data=pcall(jarvis.json.decode,res.body)
  if not decoded or type(data)~='table' or type(data.data)~='table' then return {message='Неверный формат каталога'} end
  local options,seen={},{}
  for _,item in ipairs(data.data) do
    local id=type(item)=='table' and trim(item.id) or ''
    local lower=id:lower()
    if #id<=120 and id:match('^[%w_.:/%-]+$') and lower:find('gpt%-%d') and not seen[id]
      and not lower:find('transcribe') and not lower:find('audio') and not lower:find('tts') and not lower:find('realtime') then
      options[#options+1]={value=id,label=id}
      seen[id]=true
      if #options==100 then break end
    end
  end
  single_gpt=#options==1 and options[1].value or nil
  if #options==0 then return {message='В каталоге этого ключа нет моделей GPT.'} end
  table.sort(options,function(a,b) return a.value<b.value end)
  return {prompt={step='model-id',type='select',label='GPT в RouterCheap · выберите, чтобы узнать ID',options=options}}
end

-- Only the next spoken reply can consume a decision. Expire it on cancellation.
local pending
local quiet_status='Ещё не было тихого вопроса.'
local function diagnostic(message)
  quiet_status=message
  jarvis.log('Шёпот: '..message)
end
local function transcribe_turn(req)
  pending=nil
  local reply=speech('stt',req,false)
  if not jarvis.settings.whisper_mode or reply.text=='' or not jarvis.plugins then return reply end
  local text=jarvis.norm(reply.text)
  local force=text:find('ответь шепотом',1,true) or text:find('скажи шепотом',1,true)
  local ok,r=pcall(jarvis.plugins.call,'whisper-mode','whisper_mode_probe',
    {wav=req.audio_b64:sub(1,171000),force=not not force},{timeout_ms=1500})
  if ok and r and r.ok and type(r.result)=='table' then
    if r.result.quiet==true then
      pending={expires=jarvis.now()+55000, gain=math.max(5,math.min(50,tonumber(r.result.gain) or 20)),ranger=r.result.ranger==true}
      quiet_status='Шёпот распознан. Ожидаю вызов озвучки Multi LLM.'
    else
      quiet_status='Распознана обычная речь.'
    end
  else diagnostic('Нет ответа от whisper-mode. Проверьте, что плагин включён.') end
  return reply
end

-- Eight base64 characters contain three little-endian signed PCM16 samples.
-- Re-encode small blocks directly so the 12 MiB Lua VM never holds a PCM table.
local function attenuate(audio,percent)
  local alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  local decode,encode={[61]=0},{}
  for i=1,64 do decode[alphabet:byte(i)]=i-1;encode[i-1]=alphabet:byte(i) end
  -- Estimate level from sparse samples. Do not attenuate already-soft speech twice.
  local peak=0
  if #audio>=8000 then
    for i=1,#audio-3,40 do
      local a,b,c=audio:byte(i,i+2)
      local v=(decode[a]<<10)|(decode[b]<<4)|(decode[c]>>2)
      local n=(v>>8)|((v&255)<<8)
      peak=math.max(peak,math.abs((n+32768)%65536-32768))
    end
    if peak<12 then return nil,peak end
  end
  local gain=percent/100
  if peak>0 then gain=math.min(5,gain*27000/math.min(27000,peak)) end
  local ceiling=math.ceil(32768*percent/100)
  local function scale(n)
    local v=math.floor((((n+32768)%65536)-32768)*gain+0.5)
    if v>ceiling then return ceiling end
    if v< -ceiling then return (-ceiling)&65535 end
    return v&65535
  end
  local blocks,part={},{}
  local source=audio..'===='
  local pad=audio:sub(-2)=='==' and 2 or (audio:sub(-1)=='=' and 1 or 0)
  for i=1,#audio,8 do
    local a,b,c,d,e,f,g,h=source:byte(i,i+7)
    local x=decode[a]<<18 | decode[b]<<12 | decode[c]<<6 | decode[d]
    local y=decode[e]<<18 | decode[f]<<12 | decode[g]<<6 | decode[h]
    local p=scale((x>>16) | (x&65280))
    local q=scale((x&255) | ((y>>8)&65280))
    local r=scale((y>>8&255) | (y&255)<<8)
    x=(p&255)<<16 | p&65280 | q&255
    y=(q>>8)<<16 | (r&255)<<8 | r>>8
    part[#part+1]=string.char(encode[x>>18],encode[x>>12&63],encode[x>>6&63],encode[x&63],
      encode[y>>18],encode[y>>12&63],encode[y>>6&63],encode[y&63])
    if #part==384 then blocks[#blocks+1]=table.concat(part);part={} end
  end
  blocks[#blocks+1]=table.concat(part)
  return table.concat(blocks):sub(1,#audio-pad)..string.rep('=',pad),peak
end

local function speak_turn(req,render)
  local mode=pending
  pending=nil
  if not mode or jarvis.now()>mode.expires then return render(req) end
  local start=jarvis.now()
  local function process(result,label)
    if type(result)~='table' or type(result.audio)~='string' then return nil end
    local ok,pcm,peak=pcall(attenuate,result.audio,mode.gain)
    if not ok or not pcm then
      diagnostic(ok and 'Получена почти бесшумная запись' or 'Не удалось обработать PCM')
      return nil
    end
    diagnostic(string.format('%s · %d%% · %.1f с звука · пик %d · %d мс',label,mode.gain,#pcm*3/8/result.rate,peak,jarvis.now()-start))
    return {audio=pcm,rate=result.rate}
  end
  local deadline=start+27000
  local s=jarvis.settings
  if mode.ranger and enabled(s,'Gemini') then
    for i=1,3 do
      local name=s['tts'..i] or (i==1 and 'Gemini 2.5 Flash TTS' or '')
      local key=name==custom_tts and (s.router_tts_key or '') or s.key_gemini
      if gemini_voice(name) and trim(key)~='' and (cooldown[name] or 0)<=start then
        local ok,r,reason=pcall(synthesize,name,{text=req.text,voice='gem-Kore',ranger=true},s,8500)
        local converted=ok and r and process(r,'Следопытка')
        if converted then return converted end
        if reason=='HTTP 429' or reason=='HTTP 401' or reason=='HTTP 403' then
          cooldown[name]=jarvis.now()+(tonumber(s.pause) or 45)*1000
        end
        diagnostic('Следопытка: '..(ok and reason or 'нет пригодного звука')..'. Пробую голос профиля.')
        break
      end
    end
  end
  req.deadline=deadline
  local ok,result=pcall(render,req)
  local converted=ok and process(result,'Голос профиля')
  if converted then return converted end
  diagnostic('Нет звука от голоса профиля. Проверьте TTS и журнал провайдеров.')
  error('Нет тихой озвучки')
end

local clips={
  ['пудж']='pudge',['пуджа']='pudge',pudge='pudge',['инвокер']='invoker',['инвокера']='invoker',invoker='invoker',
  ['трент']='treant',['треант']='treant',['дерево']='treant',treant='treant',['акс']='axe',['акса']='axe',axe='axe',
  ['лирелей']='windrunner',['виндраннер']='windrunner',['виндрейнджер']='windrunner',windranger='windrunner',
  ['джаггернаут']='juggernaut',['джаггер']='juggernaut',juggernaut='juggernaut',
  ['кристал мейден']='crystalmaiden',['кристалка']='crystalmaiden',['crystal maiden']='crystalmaiden',
  ['шадоу финд']='nevermore',['невермор']='nevermore',['shadow fiend']='nevermore',
  ['рубик']='rubick',['рубика']='rubick',rubick='rubick',['лина']='lina',['лины']='lina',lina='lina',
  ['антимаг']='antimage',['анти маг']='antimage',['anti mage']='antimage',
  ['худвинк']='hoodwink',['белка']='hoodwink',hoodwink='hoodwink',
  ['венга']='vengefulspirit',['вендж']='vengefulspirit',['vengeful spirit']='vengefulspirit',
}
local function clip_command(text)
  if not vault_url or trim(jarvis.settings.vault_token)=='' or jarvis.settings.vault_actors==false then return end
  local normalized=jarvis.norm(text)
  local hero=normalized:match('^реплика дота (.+)$') or normalized:match('^дота реплика (.+)$')
  if hero and clips[hero] then return 'Реплика Дота: '..hero end
end
local actors={['dota-pudge']='pudge',['dota-windranger']='windranger'}
local function render_voice(req)
  local started=jarvis.now()
  local token=trim(jarvis.settings.vault_token)
  if vault_url and token~='' and jarvis.settings.vault_actors~=false then
    local hero=trim(req.text):match('^Реплика Дота: (.+)$')
    if hero and clips[hero] then
      local ok,clip=pcall(vault,'/clip/'..clips[hero])
      if ok and type(clip)=='table' and clip.rate==24000 and type(clip.audio)=='string' and #clip.audio>0 then
        return {audio=clip.audio,rate=clip.rate}
      end
      req.text='Реплика недоступна. Проверьте личное хранилище.'
    end
    local actor=actors[trim(req.voice)]
    if actor and (utf8.len(req.text) or 241)<=240 then
      local ok,audio=pcall(post,vault_url..'/speak',{
        headers={Authorization='Bearer '..token,['Content-Type']='application/json'},
        body=jarvis.json.encode({hero=actor,text=req.text}),response_encoding='base64'},
        req.deadline and math.max(1000,math.min(15000,req.deadline-jarvis.now()-3000)) or 19500)
      if ok and type(audio)=='string' and #audio>=4 and #audio%4==0 then return {audio=audio,rate=24000} end
      jarvis.log('Голос VPS недоступен, переключаюсь на резервную озвучку.')
    end
  end
  return speech('tts',req,false,started)
end

local function configure(settings)
  last_stt='После изменения настроек ещё не было голосовых запросов.'
  vault_url=server_url(settings)
  pending=nil
  cooldown = {}
  single_gpt=nil
  active_voice=nil
  local list = routes(settings, {})
  jarvis.status('Настроено LLM: '..#list..' · STT и TTS проверяются отдельно')
end

return {
  command = clip_command,
  init = function() configure(jarvis.settings) end,
  configure = configure,
  chat = function(req) return run(req, false) end,
  transcribe = transcribe_turn,
  on_event = function(ev)
    if ev.type=='dialog.ended' and pending then
      diagnostic('Диалог завершён без вызова TTS. Проверьте озвучку профиля и подтверждения команд.')
      pending=nil
    end
  end,
  speak = function(req) return speak_turn(req,render_voice) end,
  voices = voices,
  panel_action = function(req)
    if req.action=='stt-status' then return {message=last_stt} end
    if req.action=='quiet-status' then return {message=quiet_status} end
    if req.action=='routercheap-models' then return routercheap_models(req) end
    if req.action=='check-vault' then
      if not vault_url then return {message='Введите частный IPv4 сервера без порта и сохраните настройки.'} end
      if trim(jarvis.settings.vault_token)=='' then return {message='Введите токен хранилища и сохраните настройки.'} end
      local ok,data=pcall(vault,'')
      if ok and type(data)=='table' and type(data.voices)=='table' then
        return {message='Хранилище доступно. Пресетов: '..#data.voices..'. Реплик Dota: '..(data.clip_count or 0)}
      end
      return {message='Нет доступа к каталогу. Проверьте токен и маршрут WireGuard.'}
    end
    if req.action=='check-stt' then
      -- One second of silent WAV, 16 kHz mono PCM16, generated only for diagnostics.
      local wav='UklGRiR9AABXQVZFZm10IBAAAAABAAEAgD4AAAB9AAACABAAZGF0YQB9AAAA'..string.rep('A',42666)..'=='
      return speech('stt',{audio_b64=wav},true)
    end
    if req.action=='check-tts' then return speech('tts',{text='Проверка голоса.'},true) end
    if req.action=='check-tools' then
      return run({messages={{role='system',content='Use the provided function. Do not reply with text.'},
        {role='user',content='Call test_echo with value OK.'}},tools={{type='function',['function']={
          name='test_echo',description='Echo a test value.',parameters={type='object',properties={value={type='string'}},required={'value'}}}}}},'tools')
    end
    if req.action == 'reset' then configure(jarvis.settings); return {message='Паузы сброшены'} end
    if req.action == 'check' then
      return run({messages={{role='user', content='Reply only OK.'}}}, true)
    end
  end,
}
