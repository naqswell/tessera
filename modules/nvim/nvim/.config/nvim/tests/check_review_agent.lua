-- First recipient choice, remembered assignment, cancellation and explicit local inspection.
local root = vim.fn.tempname(); vim.fn.mkdir(root .. '/bin', 'p')
local state = root .. '/state.json'
vim.fn.writefile({ vim.json.encode({ current = vim.NIL, agents = {
  { host = 'codex', session = '11111111-aaaa' }, { host = 'codex', session = '22222222-bbbb' },
} }) }, state)
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,os,sys', 'p=os.environ["AGENT_TEST_STATE"]',
 'v=json.load(open(p)); a=sys.argv[1:]', 'if a==["--help"]: print("agent --clear")',
 'elif a==["agent","--json"]: print(json.dumps(v))',
 'elif a[:1]==["agent"]:',
 ' v["current"]=None if a[1:]==["--clear"] else {"to":{"host":a[1],"session":a[2]}}',
 ' with open(p,"w") as f:json.dump(v,f)' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
 rpc = true, env = { NVIM_UI='mobile', TESSERA_NVIM_REVIEW='plannotator', AGENT_TEST_STATE=state, PATH=root..'/bin:'..vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua',code,{...}) end
local function wait(code) assert(vim.wait(10000,function() return lua(code)==true end,30),code) end
local function choose(force)
 lua([[agent_done=nil; require('browser_review').choose_agent(...,vim.notify,function(ok) agent_done=ok end,select(2,...))]],root,force)
end
local ok,err=pcall(function()
 rpc('nvim_ui_attach',32,24,{rgb=true})
 choose(false);wait('return AgentLayout.popup~=nil')
 assert(lua('return AgentLayout.popup.card_height')==3)
 assert(lua('return AgentLayout.popup.entries[1].label'):find('11111111',1,true))
 assert(lua('return AgentLayout.popup.entries[2].label'):find('22222222',1,true))
 lua('AgentLayout.select_menu(4)');wait('return agent_done==true')
 assert(vim.json.decode(table.concat(vim.fn.readfile(state))).current.to.session=='22222222-bbbb')
 choose(false);wait('return agent_done==true');assert(lua('return AgentLayout.popup==nil'))
 choose(true);wait('return AgentLayout.popup~=nil');lua('AgentLayout.dismiss(false)');wait('return agent_done==false')
 choose(true);wait('return AgentLayout.popup~=nil');lua('AgentLayout.select_menu(7)');wait('return agent_done==true')
 assert(vim.json.decode(table.concat(vim.fn.readfile(state))).current==vim.NIL)

 -- A remembered but disconnected session must not launch a failing review silently.
 vim.fn.writefile({ vim.json.encode({ current = { to = { host = 'codex', session = '99999999-stale' } },
   agents = { { host = 'codex', session = '11111111-aaaa' }, { host = 'codex', session = '22222222-bbbb' } } }) }, state)
 choose(false);wait('return AgentLayout.popup~=nil')
 assert(lua('return AgentLayout.popup.title')=='Assigned agent not connected')
 assert(lua('return AgentLayout.popup.entries[3].label')=='Inspect only')
 assert(lua('return AgentLayout.popup.entries[4].label')=='Cancel')
 lua('AgentLayout.select_menu(7)');wait('return agent_done==true')
 assert(vim.json.decode(table.concat(vim.fn.readfile(state))).current==vim.NIL)

 -- With no connected agents, stale assignment still offers local inspection and cancel.
 vim.fn.writefile({ vim.json.encode({ current = { to = { host = 'codex', session = '99999999-stale' } }, agents = {} }) }, state)
 choose(false);wait('return AgentLayout.popup~=nil')
 assert(lua('return AgentLayout.popup.entries[1].label')=='Inspect only')
 assert(lua('return AgentLayout.popup.entries[2].label')=='Cancel')
 lua('AgentLayout.select_menu(1)');wait('return agent_done==true')
 assert(vim.json.decode(table.concat(vim.fn.readfile(state))).current==vim.NIL)
end)
pcall(rpc,'nvim_command','qa!');vim.fn.jobwait({child},3000);vim.fn.delete(root,'rf');assert(ok,err)
print('PASS: explicit distinct recipients, large phone choices, retained binding, cancellation and inspect-only')
