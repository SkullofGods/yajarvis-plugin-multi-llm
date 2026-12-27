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
const manifest = {
  id:'multi-llm',name:'Multi LLM',version:'1.0.0',kind:'lua',main:'main.lua',api:1,min_core:'0.11.3',
  description:'Текстовая модель с пятью резервами. Проверка отправляет короткий запрос каждому выбранному сервису.',
  category:'assistant',icon:'icon.svg',provides:['llm'],permissions:['network'],
  network_allow:Object.values(endpoints).map(e=>e.split('/')[0]),
  actions:[{id:'check',label:'Проверить выбранные модели'},{id:'reset',label:'Сбросить паузы'}],settings
};
writeFileSync('plugin.json',JSON.stringify(manifest,null,2)+'\n');
console.log(`${Object.keys(endpoints).length} providers, ${options.length-1-Object.keys(endpoints).length} presets`);
