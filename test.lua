-- Exercise the real exports with a simulated clock and HTTP transport.
local clock, calls, results, logs = 0, {}, {}, {}
local function log(s) logs[#logs+1] = s end
jarvis = {
  settings={}, now=function() return clock end, status=log, log=log,
  json={encode=function(v) return v end, decode=function(v)
    if v=='{}' then return {} end
    assert(type(v)=='table'); return v
  end},
  fetch=function(url,opts)
    calls[#calls+1]={url=url, opts=opts}
    local v=table.remove(results,1)
    if v=='timeout' then clock=clock+opts.timeout_ms; error('SECRET') end
    if type(v)=='number' then return {ok=false,status=v,body='SECRET Limit 6000, Requested 7850'} end
    if v=='invalid' then return {ok=true,body='SECRET'} end
    return {ok=true,body={choices={{message=v}}}}
  end,
}
local p=dofile('main.lua')
local s=jarvis.settings
local req={messages={{role='user',content='test'}},tools={{['function']={name='light'}}}}
local good={content='OK'}
p.init()
assert(p.chat(req)~='OK' and #calls==0)
s.key_groq='SECRET'; s.key_gemini='second'; s.route2='Gemini | свой ID'; s.model2='test-2'
p.configure(s)
results={429,good,good,good}
assert(p.chat(req)=='OK' and #calls==2)
assert(calls[1].opts.headers.Authorization=='Bearer SECRET' and calls[2].opts.headers.Authorization=='Bearer second')
assert(calls[2].opts.body.model=='test-2' and calls[2].opts.body.messages==req.messages)
assert(p.chat(req)=='OK' and calls[3].url==calls[2].url)
clock=clock+46000
assert(p.chat(req)=='OK' and calls[4].url==calls[1].url)
local function tool(name) return {tool_calls={{id='a',['function']={name=name,arguments='{}'}}}} end
results={tool('unknown'),tool('light')}
assert(p.chat(req).tool_calls[1].name=='light')
s.route3='Cloudflare | @cf/test'; s.key_cloudflare='cf'; s.account=string.rep('a',32)
s.route4='OpenRouter | openrouter/free'; s.key_openrouter='or'
s.route5='OpenCode | iceman-free'; s.route6='Groq | second'; s.tools6=false
p.configure(s)
calls={}; results={401,503,'invalid',{content=' '},'timeout',good}
assert(p.chat(req)=='OK' and #calls==6)
assert(calls[3].url=='https://api.cloudflare.com/client/v4/accounts/'..s.account..'/ai/v1/chat/completions')
assert(not calls[5].opts.headers.Authorization and not calls[6].opts.body.tools)
assert(p.panel_action({action='reset'}).message)
clock=0; calls={}; results={'timeout','timeout','timeout','timeout','timeout','timeout'}
assert(p.chat(req)~='OK' and clock==18000 and #calls==6)
assert(calls[1].opts.timeout_ms==8100 and calls[6].opts.timeout_ms>=1000)
results={good}; assert(p.chat(req)=='OK')
s.account='../'; s.route6=s.route4
results={good,429,good,good}
local summary=p.panel_action({action='check'}).message
assert(summary:find('Account ID') and summary:find('дубликат') and summary:find('HTTP 429'))
assert(not (table.concat(logs)..summary):find('SECRET'))
print('PASS: failover, cooldown, recovery, credentials, tools, budget, diagnostics')

local history={{role='system',content='instructions'},{role='user',content='old'},
  {role='assistant',content='previous'},{role='user',content='new'}}
local full={messages=history,tools=req.tools}
calls={}; results={413,good}; p.configure(s)
assert(p.chat(full)=='OK' and #calls==2 and calls[1].url==calls[2].url)
assert(table.concat(logs):find('TPM 7850/6000') and not table.concat(logs):find('SECRET'))
local reduced=calls[2].opts.body
assert(not reduced.tools and #reduced.messages==2 and reduced.messages[2].content=='new')
assert(reduced.messages[1].content:find('instructions') and history[1].content=='instructions')
assert(#history==4 and calls[1].opts.body.tools==req.tools)
calls={}; results={413,good}; s.compact_retry=false
assert(p.chat(full)=='OK' and calls[1].url~=calls[2].url and calls[2].opts.body.tools)
s.compact_retry=true; p.configure(s)
history[5]={role='assistant',tool_calls=tool('light').tool_calls}
history[6]={role='tool',tool_call_id='a',content='done'}
calls={}; results={413,good}
assert(p.chat(full)=='OK' and calls[2].opts.body.messages[4].content=='done' and calls[2].opts.body.tools)
results={{tool_calls={{name='light',arguments='{}'}}}}
assert(p.chat(req).tool_calls[1].name=='light')
results={tool('test_echo'),good,429,good}
local diagnostics=p.panel_action({action='check-tools'}).message
assert(diagnostics:find('вызов OK') and diagnostics:find('только текст') and diagnostics:find('429'))
print('PASS: 413 retry, switch without retry, pending tool results, flat calls and tool probe')

local responses={}
jarvis.fetch=function(url,opts)
  calls[#calls+1]={url=url,opts=opts}
  return assert(table.remove(responses,1))
end
calls={}; s.account=string.rep('a',32); s.stt2='Cloudflare Whisper'; s.stt3='Groq Whisper V3'
local wav={audio_b64='wav',format='wav',rate=16000}
local fail={ok=false,status=429,body='SECRET'}
local cloud={ok=true,body={result={text=' привет '}}}
responses={fail,cloud,cloud}
assert(p.transcribe(wav).text=='привет')
assert(calls[1].opts.multipart[1].data_base64=='wav' and calls[1].opts.multipart[4].value=='ru')
assert(calls[2].opts.body_base64=='wav' and calls[2].opts.headers.Authorization=='Bearer cf')
assert(p.transcribe(wav).text=='привет' and calls[3].url==calls[2].url)
p.configure(s)
local silence={ok=true,body={text=''}}
responses={silence,cloud,silence}
assert(p.panel_action({action='check-stt'}).message:find('Cloudflare Whisper: OK'))
assert(#calls[4].opts.multipart[1].data_base64==42728)
assert(calls[6].opts.multipart[2].value=='whisper-large-v3')
responses={silence}; assert(p.transcribe(wav).text=='' and #calls==7)
local pcm={mimeType='audio/L16;codec=pcm;rate=24000',data='AAAAAA=='}
local gem={ok=true,body={candidates={{content={parts={{inlineData=pcm}}}}}}}
s.tts2='Azure Speech'; s.azure_region='westeurope'; s.key_azure='azure'
responses={gem,fail,{ok=true,body_base64='AAE='}}
local voice=p.speak({text='Привет'})
assert(voice.audio==pcm.data and voice.rate==24000)
assert(calls[8].opts.headers['x-goog-api-key']=='second')
assert(p.speak({text='A & <B>'}).audio=='AAE=')
assert(calls[10].opts.body:find('A &amp; &lt;B&gt;') and calls[10].opts.response_encoding=='base64')
assert(calls[10].url=='https://westeurope.tts.speech.microsoft.com/cognitiveservices/v1')
s.azure_region='bad/path'; responses={fail}
local check=p.panel_action({action='check-tts'}).message
assert(check:find('429') and check:find('регион') and #calls==11)
assert(not (table.concat(logs)..check):find('SECRET'))
print('PASS: STT, TTS, voice fallback, diagnostics, SSML and credential isolation')
p.configure(s)
responses={gem,gem,gem}
s.gemini_voice='Algenib'; s.voice_style='Голос из VHS'; s.voice_direction='сонный ведущий'
local function prompt()
  p.speak({text='Чайник включён.'})
  local body=calls[#calls].opts.body
  assert(body.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName=='Algenib')
  return body.contents[1].parts[1].text
end
assert(prompt():find('видеокассете'))
s.voice_style='Свой стиль'; assert(prompt():find('сонный ведущий'))
s.voice_style='Обычная'; assert(prompt()=='Прочитай вслух дословно:\nЧайник включён.')
print('PASS: Gemini voice, preset, custom and neutral delivery')

jarvis.settings={route1='RouterCheap | gpt-6.3-astra',key_routercheap='mock-router',key_openai='mock-direct'}
p.configure(jarvis.settings)
responses={{ok=true,body={data={{id='gpt-image-2'},{id='gpt-4o-mini-transcribe'},{id='gpt-6.3-astra'}}}},
  {ok=true,body={choices={{message=good}}}}}
local menu=p.panel_action({action='routercheap-models'}).prompt
assert(#menu.options==1 and menu.options[1].value=='gpt-6.3-astra')
assert(calls[#calls].url=='https://router.cheap/v1/models')
assert(p.chat(req)=='OK')
local c=calls[#calls]
assert(c.url=='https://router.cheap/v1/chat/completions' and c.opts.headers.Authorization=='Bearer mock-router')
assert(c.opts.body.model=='gpt-6.3-astra' and c.opts.body.tools==req.tools)
print('PASS: RouterCheap chat, model filtering, provider key isolation')
jarvis.settings.route1='RouterCheap | Единственная GPT'
p.configure(jarvis.settings)
local reply={ok=true,body={choices={{message=good}}}}
responses={{ok=true,body={data={{id='gpt-5.5'}}}},reply,reply}
assert(p.chat(req)=='OK' and calls[#calls].opts.body.model=='gpt-5.5')
assert(p.chat(req)=='OK' and #responses==0)
p.configure(jarvis.settings)
responses={{ok=true,body={data={{id='gpt-5.5'},{id='gpt-6-astra'}}}},reply}
assert(p.chat(req)~='OK' and #responses==1)
print('PASS: single GPT lookup, cache reset, no guessing on ambiguous catalog')
jarvis.settings=s
p.configure(s)
local n=#calls
assert(#p.voices()==40 and #calls==n)
s.tts3='Gemini 3.8 Flash TTS'
local remote={id='studio_7',display_name='Test'}
responses={{ok=true,body={voices={remote,remote}}},gem,gem,
  {ok=true,body={steps={{type='model_output',content={{type='audio',data='AAE='}}}}}},fail}
local catalog=p.voices()
assert(#catalog==41 and catalog[41].id=='lib-studio_7')
assert(calls[#calls].url:find('/v1beta/voices',1,true))
for _,id in ipairs({'rpg-orc','gem-Puck'}) do
  p.speak({text='Готово',voice=id})
  local body=calls[#calls].opts.body
  local prompt=body.contents[1].parts[1].text
  assert((prompt:find('орк')~=nil)==(id=='rpg-orc'))
  assert(body.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName==(id=='rpg-orc' and 'Algenib' or 'Puck'))
end
assert(p.speak({text='Готово',voice='lib-studio_7'}).audio=='AAE=')
assert(calls[#calls].opts.body.generation_config.speech_config[1].voice=='studio_7')
assert(#p.voices()==40 and #calls==n+5)
print('PASS: per-profile selection, remote listing, fallback and no catalog request during speech')
local own={tts1='СВОЙ',router_tts_key='voice-only',key_routercheap='chat-only',gemini_voice='Kore',
  whisper_mode=true,key_groq='stt-only'}
jarvis.settings=own;p.configure(own)
jarvis.norm=function(t)return t end
jarvis.plugins={call=function()return {ok=true,result={quiet=true,gain=20,ranger=true}} end}
assert(#p.voices()==37)
local binary={ok=true,body_base64='AID/f+gD'}
responses={binary,{ok=true,body={text='ответь шепотом'}},binary}
local normal=p.speak({text='Привет',voice='gem-Aoede'})
local call=calls[#calls]
assert(normal.rate==24000 and normal.audio==binary.body_base64)
assert(call.url=='https://router.cheap/v1/audio/speech' and call.opts.headers.Authorization=='Bearer voice-only')
assert(call.opts.body.model=='gemini-3.8-flash-lite-tts' and call.opts.body.voice=='Aoede' and call.opts.body.response_format=='pcm')
assert(call.opts.body.input=='Привет' and call.opts.body.instructions==nil and not call.opts.headers['x-goog-api-key'])
p.transcribe(wav)
local soft=p.speak({text='Четыре',voice='gem-Puck'})
assert(soft.audio=='ZuaZGcgA' and calls[#calls].opts.body.voice=='Kore' and calls[#calls].opts.body.instructions:find('шёпотом'))
local prior=#calls
own.router_tts_key=nil;own.key_gemini='other';p.configure(own)
assert(p.panel_action({action='check-tts'}).message:find('нет ключа') and #calls==prior)
own.router_tts_key='voice-only';own.tts2='Gemini 2.5 Flash TTS';p.configure(own)
responses={fail,gem};assert(p.speak({voice='gem-Puck',text='test'}).audio==pcm.data)
assert(calls[#calls-1].url==call.url and calls[#calls].opts.headers['x-goog-api-key']=='other')
print('PASS: custom RouterCheap TTS, isolated key, raw PCM, quiet instructions and fallback')
own.whisper_mode=false;own.router_stt_key='speech';own.stt_timeout=4
own.stt1='MAI 2.5';own.stt2='Voxtral 3.1';own.stt3='GPT-4o mini';p.configure(own)
calls={};responses={fail,fail,{ok=true,body={text='тест'}}}
assert(p.transcribe(wav).text=='тест')
for i,id in ipairs({'mai-transcribe-2.5','voxtral-mini-transcribe-3-1','gpt-4o-mini-transcribe'}) do
  local c=calls[i]
  assert(c.url=='https://router.cheap/v1/audio/transcriptions' and c.opts.headers.Authorization=='Bearer speech')
  assert(c.opts.multipart[2].value==id and c.opts.multipart[4].value=='ru')
  if i<3 then assert(c.opts.timeout_ms==4000) end
end
local msg=p.panel_action({action='stt-status'}).message
assert(msg:find('429') and msg:find('мс') and not msg:find('тест'))
own.router_stt_key=nil;own.stt2='Groq Whisper Turbo';own.language='auto';p.configure(own)
responses={silence};assert(p.transcribe(wav).text=='' and #calls==4)
assert(calls[4].opts.headers.Authorization=='Bearer stt-only' and #calls[4].opts.multipart==3)
print('PASS: RouterCheap STT models, timeout, diagnostics, key isolation and Groq fallback')
