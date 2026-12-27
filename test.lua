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
    if type(v)=='number' then return {ok=false,status=v,body='SECRET'} end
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
results={good}; assert(p.chat(req)=='OK')
s.account='../'; s.route6=s.route4
results={good,429,good,good}
local summary=p.panel_action({action='check'}).message
assert(summary:find('Account ID') and summary:find('дубликат') and summary:find('HTTP 429'))
assert(not (table.concat(logs)..summary):find('SECRET'))
print('PASS: failover, cooldown, recovery, credentials, tools, budget, diagnostics')
