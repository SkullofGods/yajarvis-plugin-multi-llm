-- Included only in private builds. Fixed recordings are never used as arbitrary TTS.
local clips = {
  ['пудж']='pudge', ['пуджа']='pudge', ['pudge']='pudge',
  ['инвокер']='invoker', ['инвокера']='invoker', ['invoker']='invoker',
  ['трент']='treant', ['треант']='treant', ['дерево']='treant', ['treant']='treant',
  ['акс']='axe', ['акса']='axe', ['axe']='axe',
  ['лирелей']='windrunner', ['виндраннер']='windrunner', ['windranger']='windrunner',
  ['джаггернаут']='juggernaut', ['джаггер']='juggernaut', ['juggernaut']='juggernaut',
  ['кристал мейден']='crystalmaiden', ['кристалка']='crystalmaiden', ['crystal maiden']='crystalmaiden',
  ['шадоу финд']='nevermore', ['невермор']='nevermore', ['shadow fiend']='nevermore',
  ['рубик']='rubick', ['рубика']='rubick', ['rubick']='rubick',
  ['лина']='lina', ['лины']='lina', ['lina']='lina',
  ['антимаг']='antimage', ['анти маг']='antimage', ['anti mage']='antimage',
  ['худвинк']='hoodwink', ['белка']='hoodwink', ['hoodwink']='hoodwink',
  ['венга']='vengefulspirit', ['вендж']='vengefulspirit', ['vengeful spirit']='vengefulspirit',
}
local function clip_command(text)
  local normalized=jarvis.norm(text)
  local hero=normalized:match('^реплика дота (.+)$') or normalized:match('^дота реплика (.+)$')
  if hero and clips[hero] then return 'Реплика Дота: '..hero end
end
local actors={['dota-pudge']='pudge',['dota-windranger']='windranger'}
local function private_voices()
  local list=voices()
  if trim(jarvis.settings.vault_token)~='' then
    table.insert(list,2,{id='dota-windranger',name='Windranger',note='Dota · OpenVoice на VPS · русский'})
    table.insert(list,2,{id='dota-pudge',name='Pudge',note='Dota · OpenVoice на VPS · русский'})
  end
  return list
end
local function clip_speak(req)
  local started=jarvis.now()
  local hero=trim(req.text):match('^Реплика Дота: (.+)$')
  if hero and clips[hero] then
    local ok,clip=pcall(vault,'/clip/'..clips[hero])
    if ok and type(clip)=='table' and clip.rate==24000 and type(clip.audio)=='string' and #clip.audio>0 then
      return {audio=clip.audio,rate=clip.rate}
    end
    req.text='Реплика недоступна. Проверьте личное хранилище.'
  end
  local actor=actors[trim(req.voice)]
  local token=trim(jarvis.settings.vault_token)
  if actor and token~='' then
    local length=utf8.len(req.text)
    if length and length<=240 then
      local ok,audio=pcall(post,vault_url..'/speak',{
        headers={Authorization='Bearer '..token,['Content-Type']='application/json'},
        body=jarvis.json.encode({hero=actor,text=req.text}),response_encoding='base64'},
        req.deadline and math.max(1000,math.min(15000,req.deadline-jarvis.now()-3000)) or 19500)
      if ok and type(audio)=='string' and #audio>=4 and #audio%4==0 then
        return {audio=audio,rate=24000}
      end
      jarvis.log('Голос VPS недоступен, переключаюсь на резервную озвучку.')
    else
      jarvis.log('Длинная реплика, использую резервную озвучку.')
    end
  end
  return speech('tts',req,false,started)
end
