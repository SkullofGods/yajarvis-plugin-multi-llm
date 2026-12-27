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
    {section,key:`model${i}`,type:'text',label:'Свой ID модели (необязательно)',hint:'Заменяет выбранный ID у того же сервиса. При смене сервиса очистите поле.',default:''},
    {section,key:`tools${i}`,type:'bool',label:'Инструменты YaJarvis',hint:'Выключите для моделей без поддержки вызова функций.',default:true});
}
for (const [i,name] of Object.keys(endpoints).entries()) {
  const section = i<5?'Ключи основных сервисов':'Ключи других сервисов';
  settings.push({section,key:`key_${name.toLowerCase()}`,type:'password',label:name+(name==='Cloudflare'?' · Workers AI Token':name==='OpenCode'?' · ключ Console (доступ зависит от тарифа)':' · API-ключ'),default:''});
  if(name==='Cloudflare') settings.push({section,key:'account',type:'password',label:'Cloudflare · Account ID (32 символа)',default:''});
}
settings.push(
  {section:'Переключение',key:'timeout',type:'range',min:2,max:18,step:1,default:9,unit:'с',label:'Максимум на попытку',hint:'На всю цепочку даётся 18 секунд. Время делится между оставшимися моделями.'},
  {section:'Переключение',key:'pause',type:'range',min:0,max:300,step:5,default:45,unit:'с',label:'Пропуск модели после сбоя'});
const stt='Распознавание (STT)', tts='Озвучка (TTS)';
for(const [section,kind,models] of [
  [stt,'stt',['Groq Whisper Turbo','Groq Whisper V3','Cloudflare Whisper']],
  [tts,'tts',['Gemini 2.5 Flash TTS','Gemini 3.1 Flash TTS','Azure Speech']]
]) {
  for(let i=1;i<=3;i++) settings.push({section,key:kind+i,label:i===1?'Основной сервис':`Резерв ${i-1}`,type:'select',options:[...models,'Выкл'],default:i===1?models[0]:'Выкл'});
}
settings.push(
  {section:stt,key:'language',type:'text',label:'Язык Groq (код ISO или auto)',default:'ru'},
  {section:tts,key:'gemini_voice',type:'select',label:'Голос Gemini',options:['Kore','Puck','Charon','Fenrir','Aoede','Leda','Orus','Zephyr','Sulafat','Schedar','Callirrhoe','Autonoe','Enceladus','Iapetus','Umbriel','Algieba','Despina','Erinome','Algenib','Rasalgethi','Laomedeia','Achernar','Alnilam','Gacrux','Pulcherrima','Achird','Zubenelgenubi','Vindemiatrix','Sadachbia','Sadaltager'],default:'Kore'},
  {section:tts,key:'voice_style',type:'select',label:'Манера речи Gemini',options:['Обычная',...[...lua.matchAll(/^  \['([^']+)'\]='.+',$/gm)].map(m=>m[1]),'Свой стиль'],default:'Обычная',hint:'Меняет подачу, а не текст ответа. На Azure не действует.'},
  {section:tts,key:'voice_direction',type:'text',label:'Свой стиль Gemini',default:'',hint:'Выберите «Свой стиль» и опишите подачу. Например: говори как сонный ведущий ночного радио.'},
  {section:tts,key:'key_azure',type:'password',label:'Ключ Azure Speech',default:''},
  {section:tts,key:'azure_region',type:'text',label:'Регион Azure Speech',hint:'Укажите регион ресурса, например westeurope.',default:''},
  {section:tts,key:'azure_voice',type:'select',label:'Голос Azure',options:['ru-RU-DmitryNeural','ru-RU-SvetlanaNeural','ru-RU-DariyaNeural'],default:'ru-RU-DmitryNeural'});
const manifest = {
  id:'multi-llm',name:'Multi LLM',version:'1.2.0',kind:'lua',main:'main.lua',api:1,min_core:'0.11.3',
  description:'Распознавание речи, текстовая модель и озвучка с независимыми резервами. Проверки расходуют квоту.',
  category:'assistant',icon:'icon.svg',provides:['llm','stt','tts'],permissions:['network'],
  network_allow:[...Object.values(endpoints).map(e=>e.split('/')[0]),'*.tts.speech.microsoft.com'],
  actions:[{id:'check',label:'Проверить LLM'},{id:'check-stt',label:'Проверить STT (тишина)'},{id:'check-tts',label:'Проверить TTS (без воспроизведения)'},{id:'reset',label:'Сбросить паузы'}],settings
};
writeFileSync('plugin.json',JSON.stringify(manifest,null,2)+'\n');
console.log(`${Object.keys(endpoints).length} providers, ${options.length-1-Object.keys(endpoints).length} presets`);
