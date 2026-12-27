local url='http://192.168.254.254:18765/v1/voices'
local count,actor=0,nil
jarvis={settings={vault_token='test',key_gemini='mock'},norm=function(t)return t end,now=function()return 0 end,status=function()end,
  json={encode=function(x)return x end,decode=function(x)return x end},log=print,
  fetch=function(u,opts)
    if u:find('generativelanguage',1,true) then
      assert(not opts.headers.Authorization and opts.headers['x-goog-api-key']=='mock')
      assert(opts.body.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName=='Puck')
      return {ok=true,body={candidates={{content={parts={{inlineData={mimeType='audio/pcm;rate=24000',data='AAE='}}}}}}}}
    end
    assert(opts.headers.Authorization=='Bearer test' and not opts.headers['x-goog-api-key'])
    count=count+1
    if u==url..'/speak' then
      assert(opts.method=='POST' and opts.response_encoding=='base64')
      actor=opts.body.hero
      if opts.body.text=='fail' then return {ok=false,status=503} end
      return {ok=true,body_base64='AQI='}
    end
    if u==url then return {ok=true,body={voices={{id='one',name='Test'}},clip_count=13}} end
    if u==url..'/clip/pudge' then return {ok=true,body={rate=24000,audio='AAE='}} end
    assert(u==url..'/one')
    return {ok=true,body={id='one',voice='Puck',style='Test'}}
  end}
local plugin=dofile('main.lua')
plugin.init()
assert(plugin.command('реплика дота пудж')==nil and count==0)
for _,bad in ipairs({'127.0.0.1','1.1.1.1','10.0.0.1@evil','10.0.0.999','10.0.0.1:8080'}) do
  jarvis.settings.vault_ip=bad;plugin.configure(jarvis.settings)
  assert(plugin.panel_action({action='check-vault'}).message:find('IPv4') and count==0)
end
jarvis.settings.vault_ip='192.168.254.254';plugin.configure(jarvis.settings)
local list=plugin.voices()
assert(list[2].id=='dota-pudge' and list[3].id=='dota-windranger' and list[4].id=='vault-one')
for i=1,2 do assert(plugin.speak({voice='vault-one',text='test'}).audio=='AAE=') end
assert(count==2)
assert(plugin.panel_action({action='check-vault'}).message:match('13$'))
assert(plugin.command('расскажи про пуджа')==nil)
assert(plugin.command('реплика дота пудж')=='Реплика Дота: пудж')
assert(plugin.speak({text=plugin.command('реплика дота пудж')}).audio=='AAE=')
for _,hero in ipairs({'pudge','windranger'}) do
  local answer=plugin.speak({voice='dota-'..hero,text='Привет'})
  assert(answer.audio=='AQI=' and answer.rate==24000 and actor==hero)
end
jarvis.settings.gemini_voice='Puck'
assert(plugin.speak({voice='dota-pudge',text='fail'}).audio=='AAE=')
assert(plugin.speak({voice='dota-pudge',text=string.rep('я',241)}).audio=='AAE=')
print('PASS: private catalog, selected voice cache, token separation')
