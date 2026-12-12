-- Review scope: unpushed uses merge-base with upstream and falls back safely.
local root = vim.fn.tempname(); vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
local remote = root .. '-remote.git'
local log = root .. '/pln.log'
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
assert(vim.system({ 'git', 'init', '--bare', '-q', remote }):wait().code == 0)
git('init', '-qb', 'main')
vim.fn.writefile({ 'BASE' }, root .. '/file.txt')
git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
git('remote', 'add', 'origin', remote)
git('push', '-qu', 'origin', 'main')
local base = git('rev-parse', 'HEAD')
vim.fn.writefile({ 'LOCAL COMMIT' }, root .. '/file.txt')
git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'agent local')
vim.fn.writefile({ 'DIRTY' }, root .. '/file.txt')
vim.fn.writefile({ 'UNTRACKED' }, root .. '/new.txt')
vim.fn.mkdir(root .. '/bin', 'p')
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,os,sys',
  'args=sys.argv[1:]',
  'if args==["--help"]: print("agent --clear"); sys.exit(0)',
  'if args==["agent","--json"]: print(json.dumps({"current":None,"agents":[]})); sys.exit(0)',
  'if args==["turn","current","--json"]: print(json.dumps({"current":None,"latest":None,"iterations":[]})); sys.exit(0)',
  'if args==["inbox","status","--json"]: print(json.dumps({"running":False})); sys.exit(0)',
  'with open(os.environ["PLN_LOG"],"a") as f: f.write(json.dumps(args)+"\\n")',
  'print("{}")' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'plannotator',
    PLN_LOG = log, PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(12000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local function last_review()
  local lines = vim.fn.filereadable(log) == 1 and vim.fn.readfile(log) or {}
  for i = #lines, 1, -1 do
    local ok, args = pcall(vim.json.decode, lines[i])
    if ok and type(args) == 'table' and args[1] == 'review' then return args end
  end
end
local function wait_review()
  assert(vim.wait(12000, function() return last_review() ~= nil end, 30), 'review was not started')
  return last_review()
end
local function clear_log()
  vim.fn.delete(log)
  lua('require("browser_review").running={}')
end
local function select_scope(prefix)
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Review scope'")
  local index = lua([[local prefix=...;for i,e in ipairs(AgentLayout.popup.entries) do
    if e.label:sub(1,#prefix)==prefix then return i end end]], prefix)
  assert(index, 'Missing scope: ' .. prefix)
  local card = lua('return AgentLayout.popup.card_height')
  lua('AgentLayout.select_menu(...)', (index - 1) * card + 1)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 120, 40, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  lua('AgentUI.browser_review()')
  select_scope('Unpushed')
  local args = wait_review()
  assert(vim.tbl_contains(args, '--diff-type') and vim.tbl_contains(args, 'since-base'), vim.inspect(args))
  local base_index
  for i, arg in ipairs(args) do if arg == '--base' then base_index = i + 1; break end end
  assert(base_index and args[base_index] == base, vim.inspect({ args = args, base = base }))
  wait('return next(require("browser_review").running)==nil')

  clear_log()
  lua('AgentUI.unpushed()')
  args = wait_review()
  assert(vim.tbl_contains(args, 'since-base'), vim.inspect(args))
  wait('return next(require("browser_review").running)==nil')

  -- No upstream: choose the explicit Uncommitted scope instead.
  git('branch', '--unset-upstream')
  git('remote', 'remove', 'origin')
  clear_log()
  lua('AgentUI.browser_review()')
  select_scope('Uncommitted')
  args = wait_review()
  assert(vim.tbl_contains(args, 'uncommitted'), vim.inspect(args))
  wait('return next(require("browser_review").running)==nil')

  -- An explicit choice explains that unpushed has no upstream.
  lua('AgentUI.unpushed()')
  wait([[local s=require('review_welcome').state
    return s and table.concat(vim.api.nvim_buf_get_lines(s.body_buf,0,-1,false),'\n'):find('no upstream',1,true)~=nil]])
  lua('require("review_welcome").close()')
  wait('return require("review_welcome").state==nil')

  -- Last Turn without a captured turn also explains why it cannot open.
  lua('TesseraLastTurn.open_latest()')
  wait([[local s=require('review_welcome').state
    return s and table.concat(vim.api.nvim_buf_get_lines(s.body_buf,0,-1,false),'\n'):find('No agent turn',1,true)~=nil]])
end)
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf'); vim.fn.delete(remote, 'rf'); assert(ok, err)
print('PASS: unpushed Review uses merge-base with upstream and falls back to uncommitted without one')