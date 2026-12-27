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
local function clip_speak(req)
  local hero=trim(req.text):match('^Реплика Дота: (.+)$')
  if hero and clips[hero] then
    local ok,clip=pcall(vault,'/clip/'..clips[hero])
    if ok and type(clip)=='table' and clip.rate==24000 and type(clip.audio)=='string' and #clip.audio>0 then
      return {audio=clip.audio,rate=clip.rate}
    end
    req.text='Реплика недоступна. Проверьте личное хранилище.'
  end
  return speech('tts',req,false)
end
