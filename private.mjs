import {readFileSync,writeFileSync,mkdirSync} from 'node:fs';
import {isIPv4} from 'node:net';
const ip=process.argv[2];
if (!isIPv4(ip) || !/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/.test(ip)) throw Error('Expected private IPv4');
const origin=`http://${ip}:18765`;
const manifest=JSON.parse(readFileSync('plugin.json','utf8'));
manifest.network_allow.push(origin);
manifest.permissions.push('commands');
manifest.provides.push('commands');
manifest.actions.unshift({id:'check-vault',label:'Проверить личное хранилище'});
manifest.settings.unshift({section:'Личное хранилище',key:'vault_token',type:'password',label:'Токен каталога WireGuard',hint:'Только токен хранилища. Не вводите пароль SSH или ключ VPN.',default:''});
const code=readFileSync('main.lua','utf8').replace('local vault_url = nil',`local vault_url = '${origin}/v1/voices'`)
  .replace('local function configure(settings)',()=>readFileSync('dota.lua','utf8')+'\nlocal function configure(settings)')
  .replace('speak = function(req) return speak_turn(req,render_voice) end,','speak = function(req) return speak_turn(req,clip_speak) end, command = clip_command,')
  .replace('voices = voices,','voices = private_voices,');
if(!code.includes(origin)) throw Error('Missing vault support');
mkdirSync('dist/private',{recursive:true});
writeFileSync('dist/private/plugin.json',JSON.stringify(manifest,null,2));
writeFileSync('dist/private/main.lua',code);
