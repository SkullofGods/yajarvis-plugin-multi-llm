local url='http://192.168.254.254:18765/v1/voices'
local count=0
jarvis={settings={vault_token='test',key_gemini='mock'},now=function()return 0 end,
  json={encode=function(x)return x end,decode=function(x)return x end},log=print,
  fetch=function(u,opts)
    if u:find('generativelanguage',1,true) then
      assert(not opts.headers.Authorization and opts.headers['x-goog-api-key']=='mock')
      assert(opts.body.generationConfig.speechConfig.voiceConfig.prebuiltVoiceConfig.voiceName=='Puck')
      return {ok=true,body={candidates={{content={parts={{inlineData={mimeType='audio/pcm;rate=24000',data='AAE='}}}}}}}}
    end
    assert(opts.headers.Authorization=='Bearer test' and not opts.headers['x-goog-api-key'])
    count=count+1
    if u==url then return {ok=true,body={voices={{id='one',name='Test'}}}} end
    assert(u==url..'/one')
    return {ok=true,body={id='one',voice='Puck',style='Test'}}
  end}
local plugin=dofile('dist/private/main.lua')
assert(plugin.voices()[2].id=='vault-one')
for i=1,2 do assert(plugin.speak({voice='vault-one',text='test'}).audio=='AAE=') end
assert(count==2)
assert(plugin.panel_action({action='check-vault'}).message:match('1$'))
print('PASS: private catalog, selected voice cache, token separation')
