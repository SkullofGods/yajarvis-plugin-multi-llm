import {readFileSync, writeFileSync} from 'node:fs';
import assert from 'node:assert/strict';

const lua = readFileSync('main.lua','utf8');
const endpoints = Object.fromEntries([...lua.matchAll(/^  (\w+) = '([^']+)',$/gm)].map(m => [m[1],m[2]]));
const presets = {
  Groq: ['llama-3.3-70b-versatile','llama-3.1-8b-instant','openai/gpt-oss-120b','openai/gpt-oss-20b'],
  Gemini: ['gemini-2.5-flash','gemini-2.5-flash-lite','gemini-3-flash-preview','gemini-3.1-flash-lite'],
  OpenRouter: ['openrouter/free','openrouter/auto'],
  Cloudflare: ['@cf/meta/llama-3.3-70b-instruct-fp8-fast','@cf/meta/llama-3.1-8b-instruct-fast','@cf/openai/gpt-oss-20b'],
  OpenCode: ['mimo-v2.6-flash-free','deepseek-v4.1-flash-free','iceman-free','hy4-flash-free','flint-v1.1-free','nemotron-3.5-lightning-free','nemotron-3.5-super-vl-free'],
  RouterCheap: ['Единственная GPT','gpt-6.3-astra','gpt-6.2-astra','gpt-6.2-sol','gpt-6.1-sol','gpt-6.1-terra','gpt-6-astra','gpt-6-luna','gpt-6-sol','gpt-5.6-luna','gpt-5.6-sol','gpt-5.6-terra','gpt-5.5'],
  OpenAI: ['gpt-4.1-mini','gpt-4o-mini','gpt-5-mini'], DeepSeek: ['deepseek-chat','deepseek-v4-flash'],
  Mistral: ['mistral-small-latest','mistral-large-latest'], xAI: ['grok-4-fast-non-reasoning'],
  Cerebras: ['gpt-oss-120b'], Together: ['meta-llama/Llama-3.3-70B-Instruct-Turbo'],
  Fireworks: ['accounts/fireworks/models/llama-v3p3-70b-instruct'], NVIDIA: ['meta/llama-3.3-70b-instruct'],
  HuggingFace: ['Qwen/Qwen3-32B'], Perplexity: ['sonar','sonar-pro'], Anthropic: ['claude-haiku-4-5'],
  Moonshot: ['kimi-k2.5'], Alibaba: ['qwen-plus','qwen-flash'], GitHub: ['openai/gpt-4.1-mini'], Zai: ['glm-4.5-flash'],
};
assert.deepEqual(Object.keys(presets),Object.keys(endpoints));
const options = ['Выкл', ...Object.entries(presets).flatMap(([provider,ids]) => [...ids,'свой ID'].map(id=>`${provider} | ${id}`))];
const settings = [];
for(let i=1;i<=6;i++) {
  const section = i===1?'Основная модель':`Резерв ${i-1}`;
  settings.push(
    {section,key:`route${i}`,type:'select',label:'Сервис и модель',options,default:options[i===1?1:0]},
    {section,key:`model${i}`,type:'text',label:'Свой ID модели',hint:'При смене сервиса очистите поле.',default:''},
    {section,key:`tools${i}`,type:'bool',label:'Инструменты YaJarvis',default:true});
}
// PluginCollection renders a browser link for row.url. These are help links only,
// never HTTP destinations or credentials used by the Lua runtime.
const help = {
  Groq: ['https://console.groq.com/keys','Create API Key · один ключ для LLM и Whisper'],
  Gemini: ['https://aistudio.google.com/apikey','Google AI Studio → создать ключ для LLM и TTS'],
  OpenRouter: ['https://openrouter.ai/settings/keys','Create Key · ключ OpenRouter, не отдельной модели'],
  Cloudflare: ['https://dash.cloudflare.com/profile/api-tokens','Create Token → Workers AI с правом запуска моделей · LLM и STT'],
  'Cloudflare · Account ID': ['https://dash.cloudflare.com/','В обзоре аккаунта скопируйте Account ID, не Zone ID'],
  OpenCode: ['https://opencode.ai/console','Console → рабочее пространство → API Keys'],
  RouterCheap: ['https://router.cheap/keys','Ключ проекта sk-… с router.cheap. Сохраните и нажмите «GPT в RouterCheap»'],
  'Azure Speech': ['https://portal.azure.com/','Ресурс Speech → Ключи и конечная точка → ключ и регион'],
  OpenAI: ['https://platform.openai.com/api-keys','Create new secret key · нужен доступ к API'],
  DeepSeek: ['https://platform.deepseek.com/api_keys','API keys → Create new API key'],
  Mistral: ['https://console.mistral.ai/api-keys','API Keys → Create new key'],
  xAI: ['https://console.x.ai/','Выберите команду → API Keys'],
  Cerebras: ['https://cloud.cerebras.ai/','Cerebras Inference → API Keys'],
  Together: ['https://api.together.ai/settings/api-keys','Настройки проекта → API Keys'],
  Fireworks: ['https://app.fireworks.ai/settings/users/api-keys','Settings → API Keys'],
  NVIDIA: ['https://build.nvidia.com/','Откройте модель → Get API Key'],
  HuggingFace: ['https://huggingface.co/settings/tokens','Токен с правом Make calls to Inference Providers'],
  Perplexity: ['https://docs.perplexity.ai/getting-started/quickstart','По инструкции откройте консоль API → API Keys'],
  Anthropic: ['https://console.anthropic.com/settings/keys','Claude Console → API Keys'],
  Moonshot: ['https://platform.moonshot.ai/console/api-keys','Международная консоль Moonshot → API Keys'],
  Alibaba: ['https://www.alibabacloud.com/help/en/model-studio/get-api-key','Model Studio → API Key для региона Singapore'],
  GitHub: ['https://github.com/settings/personal-access-tokens/new','Fine-grained token → Models: Read'],
  Zai: ['https://docs.z.ai/guides/overview/quick-start','Z.AI → API Management → API Keys'],
};
const directory = Object.entries(help).map(([name,[url,guide]])=>{
  assert.equal(new URL(url).protocol,'https:');
  return {name,guide,url};
});
settings.push({section:'Где получить API-ключи',key:'key_directory',type:'table',label:'Где получить · откройте ↗ у нужного сервиса',
  hint:'Это справочник. Ключи вводите только в полях паролей в настройках плагина, без Bearer и кавычек.',
  columns:[{key:'name',label:'Сервис'},{key:'guide',label:'Где получить'}],
  fields:[{key:'name',label:'Сервис',type:'text'},{key:'guide',label:'Где получить',type:'text'},{key:'url',label:'Ссылка на сайт',type:'text'}],
  max_items:directory.length,default:directory});
for (const [i,name] of Object.keys(endpoints).entries()) {
  const section = i<6?'Ключи основных сервисов':'Ключи других сервисов';
  settings.push({section,key:`key_${name.toLowerCase()}`,type:'password',label:name+(name==='Cloudflare'?' · Workers AI Token':name==='OpenCode'?' · ключ Console (доступ зависит от тарифа)':' · API-ключ'),default:''});
  if(name==='Cloudflare') settings.push({section,key:'account',type:'password',label:'Cloudflare · Account ID (32 символа)',default:''});
}
settings.push(
  {section:'Переключение',key:'timeout',type:'range',min:2,max:18,step:1,default:9,unit:'с',label:'Максимум на попытку',hint:'На всю цепочку даётся 18 секунд. Первым моделям отводится больше времени.'},
  {section:'Переключение',key:'compact_retry',type:'bool',default:true,label:'Повтор при HTTP 413',hint:'Повторить последний вопрос без старой истории и инструментов. Если важнее выполнить действие через резервную модель, выключите.'},
  {section:'Переключение',key:'pause',type:'range',min:0,max:300,step:5,default:45,unit:'с',label:'Пропуск модели после сбоя'});
const stt='Распознавание (STT)', tts='Озвучка (TTS)';
for(const [section,kind,models] of [
  [stt,'stt',['Groq Whisper Turbo','Groq Whisper V3','Cloudflare Whisper','MAI 2.5','GPT-4o mini','Voxtral 3.1']],
  [tts,'tts',['Gemini 2.5 Flash TTS','СВОЙ','Gemini 3.1 Flash TTS','Gemini 3.8 Flash TTS','Azure Speech']]
]) {
  for(let i=1;i<=3;i++) settings.push({section,key:kind+i,label:i===1?'Основной сервис':`Резерв ${i-1}`,type:'select',options:[...models,'Выкл'],default:i===1?models[0]:'Выкл'});
}
settings.push(
  {section:stt,key:'whisper_mode',type:'bool',label:'Шёпот · анализ вопроса',hint:'Нужен плагин «Шёпот». Ему локально передаются первые 4 секунды записи. Используйте Multi LLM для STT и TTS.',default:false},
  {section:stt,key:'language',type:'text',label:'Язык Groq и RouterCheap (ru или auto)',default:'ru'},
  {section:stt,key:'stt_timeout',type:'range',min:2,max:12,step:1,unit:'с',label:'Таймаут STT до резерва',default:6},
  {section:tts,key:'gemini_voice',type:'select',label:'Голос Gemini',options:['Kore','Puck','Charon','Fenrir','Aoede','Leda','Orus','Zephyr','Sulafat','Schedar','Callirrhoe','Autonoe','Enceladus','Iapetus','Umbriel','Algieba','Despina','Erinome','Algenib','Rasalgethi','Laomedeia','Achernar','Alnilam','Gacrux','Pulcherrima','Achird','Zubenelgenubi','Vindemiatrix','Sadachbia','Sadaltager'],default:'Kore'},
  {section:tts,key:'voice_style',type:'select',label:'Манера речи Gemini',options:['Обычная',...[...lua.matchAll(/^  \['([^']+)'\]='.+',$/gm)].map(m=>m[1]),'Свой стиль'],default:'Обычная',hint:'Меняет подачу, а не текст ответа. На Azure не действует.'},
  {section:tts,key:'voice_direction',type:'text',label:'Свой стиль Gemini',default:'',hint:'Выберите «Свой стиль» и опишите подачу. Например: говори как сонный ведущий ночного радио.'},
  {section:tts,key:'key_azure',type:'password',label:'Ключ Azure Speech',default:''},
  {section:tts,key:'azure_region',type:'text',label:'Регион Azure Speech',hint:'Укажите регион ресурса, например westeurope.',default:''},
  {section:tts,key:'azure_voice',type:'select',label:'Голос Azure',options:['ru-RU-DmitryNeural','ru-RU-SvetlanaNeural','ru-RU-DariyaNeural'],default:'ru-RU-DmitryNeural'});
const passwords = settings.filter(f=>f.type==='password');
assert.equal(passwords.length,directory.length);
for(const field of passwords) {
  const name = field.key==='account'?'Cloudflare · Account ID':field.key==='key_azure'?'Azure Speech':Object.keys(endpoints).find(n=>'key_'+n.toLowerCase()===field.key);
  const [,guide]=help[name];
  field.hint=guide;
}
const manifest = {
  id:'multi-llm',name:'Multi LLM',version:'1.12.0',kind:'lua',main:'main.lua',api:1,min_core:'0.11.3',
  description:'Распознавание речи, текстовая модель и озвучка с независимыми резервами. Проверки расходуют квоту.',
  category:'assistant',icon:'icon.svg',provides:['llm','stt','tts','events','commands'],permissions:['network','plugins','events','commands'],
  network_allow:[...Object.values(endpoints).map(e=>e.split('/')[0]),'*.tts.speech.microsoft.com','192.168.0.0/16','10.0.0.0/8','172.16.0.0/12'],
  actions:[{id:'routercheap-models',label:'GPT в RouterCheap'},{id:'check',label:'Проверить LLM (короткий запрос)'},{id:'check-tools',label:'Проверить вызов функций LLM'},{id:'check-stt',label:'Проверить STT (тишина)'},{id:'check-tts',label:'Проверить TTS (без воспроизведения)'},{id:'reset',label:'Сбросить паузы'}],settings
};
manifest.actions.push({id:'quiet-status',label:'Шёпот: последний ответ'});
manifest.actions.push({id:'stt-status',label:'STT: последний запрос'});
settings.push({section:stt,key:'router_stt_key',type:'password',label:'Ключ RouterCheap STT',default:'',hint:'Ключ с router.cheap/keys для MAI, GPT-4o mini и Voxtral.'});
settings.push({section:tts,key:'router_tts_key',type:'password',label:'СВОЙ · ключ RouterCheap TTS',default:'',hint:'Отдельный sk-… с router.cheap/keys. Голос выберите в «Голос Gemini».'},
  {section:tts,key:'router_tts_model',type:'text',label:'СВОЙ · ID модели RouterCheap',default:'gemini-3.8-flash-lite-tts',hint:'Только PCM16 mono 24 кГц.'});
const section='Личное хранилище';
settings.push({section,key:'vault_ip',type:'text',label:'IPv4 сервера WireGuard',default:'',hint:'Только доверенная частная сеть. Порт 18765.'},
  {section,key:'vault_token',type:'password',label:'Токен каталога WireGuard',default:''},
  {section,key:'vault_actors',type:'bool',label:'Голоса OpenVoice и реплики',default:true,hint:'Нужны установленные на сервере модели или реплики.'});
manifest.actions.push({id:'check-vault',label:'Проверить личное хранилище'});
// Community catalog downloads at most 32 KiB from the release tag.
const packed=JSON.stringify(manifest)+'\n';
assert(Buffer.byteLength(packed)<32768,'Manifest exceeds catalog limit');
writeFileSync('plugin.json',packed);
writeFileSync('API-KEYS.md','# Где получить API-ключи\n\nВойдите в нужный сервис. Вставьте ключ без `Bearer` и кавычек в поле пароля Multi LLM, не в справочник. Для Azure Speech поле ключа находится в разделе «Озвучка (TTS)».\n\n| Сервис | Действие | Ссылка |\n|---|---|---|\n'+directory.map(({name,guide,url})=>`| ${name} | ${guide} | [Где получить ↗](${url}) |`).join('\n')+'\n');
console.log(`${Object.keys(endpoints).length} providers, ${options.length-1-Object.keys(endpoints).length} presets`);
