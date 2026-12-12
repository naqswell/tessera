-- A real, isolated Git repository and actual UI presses. No remote or provider.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p', 448)
root = assert(vim.uv.fs_realpath(root))
local layout = vim.env.TESSERA_COMMIT_LAYOUT or 'mobile'
local width = tonumber(vim.env.TESSERA_COMMIT_WIDTH) or 35
local env = { NVIM_UI = layout, TESSERA_NVIM_REVIEW = 'none',
  GIT_CONFIG_GLOBAL = '/dev/null', GIT_CONFIG_NOSYSTEM = '1' }
local function git(...)
  local argv = vim.list_extend({ 'git', '-C', root }, { ... })
  local result = vim.system(argv, { env = env }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
git('init', '-qb', 'topic')
git('config', 'user.name', 'Offline Test')
git('config', 'user.email', 'test@example.invalid')
local function write(name, body) vim.fn.writefile({ body }, root .. '/' .. name) end
write('base', 'original')
git('add', 'base')
git('commit', '-qm', 'fixture')
local initial = git('rev-parse', 'HEAD')
write('base', 'edited')
write(':(glob)*', 'literal path')
write('other file', 'excluded')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '-n',
  '--cmd', "lua dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = env })
local function rpc(name, ...) return vim.rpcrequest(child, name, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  if not vim.wait(5000, function() return lua(code, unpack(args)) == true end, 25) then
    error(code .. ' ' .. vim.inspect(args) .. lua([[return vim.fn.execute('messages') ..
      vim.inspect(vim.api.nvim_buf_get_lines(0,0,15,false))]]))
  end
end
local function contains(text)
  wait([[return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\n'):find(...,1,true)~=nil]], text)
end
local function tap(target)
  for _, phase in ipairs({ 'press', 'release' }) do
    rpc('nvim_input_mouse', 'left', phase, '', 0, target[1], target[2])
    vim.wait(45, function() return false end)
  end
end
local function button(id)
  tap(lua([[local r=require('panel_chrome').current()
    local p=vim.api.nvim_win_get_position(r.chrome)
    for _,c in ipairs(r.targets) do if c.id=='action:'..(...) then
      return {p[1]+math.floor((c.top+c.bottom)/2)-1,p[2]+c.first} end end
    error('Missing '..(...)..vim.inspect(r.targets))]], id))
end
local function file(name, staged)
  tap(lua([[local name,staged=...
    local lines=vim.api.nvim_buf_get_lines(0,0,-1,false)
    for i,line in ipairs(lines) do
      if line==' □ '..name and lines[i+1]:find(staged and 'Staged' or 'Unstaged',1,true) then
        vim.cmd.redraw()
        local p=vim.fn.screenpos(0,i,3)
        assert(p.row>0)
        return {p.row-1,p.col-1}
      end
    end
    error(vim.inspect(lines))]], name, staged))
end
local function dialog(accept)
  wait('return require("mobile_dialog").current~=nil')
  tap(lua([[local d=require('mobile_dialog').current
    local p=vim.api.nvim_win_get_position(d.buttons)
    return {p[1]+math.floor(vim.api.nvim_win_get_height(d.buttons)/2),p[2]+((...) and d.submit or 2)}]], accept))
  wait('return require("mobile_dialog").current==nil')
end
local ok, err = xpcall(function()
  rpc('nvim_ui_attach', width, 24, { rgb = true })
  if layout == 'mobile' then
    wait('return AgentLayout and AgentLayout.state() and AgentLayout.state().start==true')
  else wait('return AgentLayout~=nil and AgentLayout.mode=="desktop"') end
  lua('vim.o.mousetime=0; AgentLayout.prepare_commit(...)', root)
  contains('0 staged · 3 unstaged')
  file(':(glob)*')
  button('stage')
  contains('1 staged · 2 unstaged')
  assert(git('diff', '--cached', '--name-only') == ':(glob)*')
  file(':(glob)*', true)
  button('unstage')
  contains('0 staged · 3 unstaged')
  assert(git('diff', '--cached', '--name-only') == '' and vim.fn.readfile(root .. '/:(glob)*')[1]=='literal path')
  file('base')
  write('base', 'later')
  button('stage')
  contains('Git changed')
  assert(git('diff', '--cached', '--name-only') == '')
  file('base')
  file(':(glob)*')
  button('stage')
  contains('2 staged · 1 unstaged')
  write('base', 'keep this unstaged')
  button('preview')
  wait([[return vim.fn.mode()=='i']])
  rpc('nvim_input', 'Check staged files')
  wait([[return vim.api.nvim_get_current_line()=='Check staged files']])
  dialog(true)
  contains('Git changed')
  button('preview')
  contains('Included · 2 staged')
  contains('+later')
  button('commit')
  dialog(false)
  assert(git('rev-parse', 'HEAD') == initial)
  button('commit')
  git('add', 'other file')
  dialog(true)
  contains('Git changed')
  assert(git('rev-parse', 'HEAD') == initial)
  git('restore', '--staged', 'other file')
  button('refresh')
  contains('2 staged · 2 unstaged')
  button('preview')
  contains('Confirm local commit')
  local hook = root .. '/.git/hooks/pre-commit'
  vim.fn.mkdir(vim.fs.dirname(hook), 'p')
  vim.fn.writefile({'#!/bin/sh', 'echo denied-by-fixture >&2', 'exit 1'}, hook)
  assert(vim.uv.fs_chmod(hook, 448))
  button('commit')
  dialog(true)
  contains('denied-by-fixture')
  assert(git('rev-parse', 'HEAD') == initial)
  assert(git('diff', '--cached', '--name-only') == ':(glob)*\nbase')
  vim.fn.delete(hook)
  button('preview')
  contains('Confirm local commit')
  contains('Check staged files')
  rpc('nvim_ui_try_resize', 20, 12)
  wait('return vim.o.columns==20 and vim.o.lines==12')
  vim.wait(120, function() return false end)
  button('commit')
  dialog(true)
  contains('Committed locally')
  assert(git('rev-list', '--count', 'HEAD') == '2')
  assert(git('log', '-1', '--format=%s') == 'Check staged files')
  assert(git('show', 'HEAD:base') == 'later')
  assert(git('ls-tree', '--name-only', 'HEAD') == ':(glob)*\nbase')
  assert(git('diff', '--cached', '--name-only') == '')
  assert(vim.fn.readfile(root .. '/base')[1] == 'keep this unstaged')
  -- A short phone must not admit a confirmation with the destination clipped.
  lua([[destination='host · session · /'..string.rep('nested/',15)..'worktree'
    AgentLayout.touch_select({'Cancel','Send'}, {prompt=destination,confirm='Send',touch=true},
      function(choice) answer=choice or 'cancelled' end)]])
  wait([[local d=require('mobile_dialog').current;return d and d.pages>1 and d.page==1]])
  local function dialog_point(pager)
    return lua([[local d=require('mobile_dialog').current
      local p=vim.api.nvim_win_get_position(d.buttons)
      return {p[1]+((...) and vim.api.nvim_win_get_height(d.buttons)-1 or 1),p[2]+d.submit}]],pager)
  end
  tap(dialog_point(false))
  local pages = lua('assert(not answer);return require("mobile_dialog").current.pages')
  local seen = {}
  for i=1,pages do
    if i>1 then tap(dialog_point(true)) end
    seen[i] = lua([[local d=require('mobile_dialog').current;assert(not answer and d.page==...)
      return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false))]],i)
  end
  assert(table.concat(seen)==lua("return destination..' · Send'"))
  tap(dialog_point(true))
  assert(lua('return answer==nil'))
  tap(dialog_point(false))
  wait('return answer=="Send"')
  button('back')
  wait('return #vim.api.nvim_list_tabpages()==1')
  assert(lua('return vim.v.errmsg') == '')
end, debug.traceback)
vim.fn.jobstop(child)
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS touch commit panel: literal paths, stage, unstage, stale rejection, cancel and exact local commit')
