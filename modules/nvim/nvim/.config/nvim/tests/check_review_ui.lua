-- UI selects the same comparison for either provider; provider I/O is checked separately.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/bin', 'p')
vim.fn.writefile({ '#!/bin/sh', 'exit 0' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
git('init', '-qb', 'develop')
vim.fn.writefile({ 'BASE' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
local base = git('rev-parse', 'HEAD')
git('checkout', '-qb', 'task/compare')
vim.fn.writefile({ 'TASK' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'task')
local head = git('rev-parse', 'HEAD')
vim.fn.writefile({ 'PENDING' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'plannotator', PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args={...}
  assert(vim.wait(12000, function() local v = lua(code, unpack(args)); return v ~= vim.NIL and v end, 30), code)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua([[require('browser_review').open=function(root,revs) _G.review_call={root,revs} end]])
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  lua('AgentUI.browser_review()')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Review scope'")
  assert(lua([[local actions={};for _,e in ipairs(AgentLayout.popup.entries) do actions[#actions+1]=e.action end
    return actions[1]==AgentUI.last_turn and actions[2]==AgentUI.unpushed and actions[3]==AgentUI.uncommitted
      and review_call==nil]]), 'ordinary-file Review did not open the explicit scope list')
  lua('AgentLayout.dismiss(false)')
  lua('AgentUI.diff()')
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open()")
  wait('return AgentUI.browser_review_available()')
  assert(lua('return AgentUI.browser_review_label()') == 'Review · web')
  assert(lua([[return AgentUI.tabline():find('AgentUI.review_inbox',1,true)~=nil]]), 'Inbox missing from desktop review bar')
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == 'working')
  lua([[local root,base,head=...; AgentUI.restore_review({root=root,mode='compare',revision=base..'..'..head,files={}})]], root, base, head)
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open()")
  wait('return AgentUI.browser_review_available()')
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == head and lua('return review_call[2][2]') == base)
  lua("AgentLayout.set_mode('mobile')")
  rpc('nvim_ui_try_resize', 40, 24)
  wait("return AgentLayout.state().kind=='compare'")
  wait([[local found={};for _,c in ipairs(AgentLayout.state().controls) do found[c.key]=c.label end;return found.browser_review=='Review']])
  lua('AgentUI.browser_review()')
  assert(lua('return review_call[2][1]') == head and lua('return review_call[2][2]') == base)
  for _, width in ipairs({ 40, 32, 24 }) do
    rpc('nvim_ui_try_resize', width, 24)
    wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==...', width)
    assert(lua('return vim.api.nvim_win_get_height(AgentLayout.state().toolbar)') == 3, 'Touch target height shrank')
    local control = lua([[local s=AgentLayout.state();local last=0;local found;local keys={}
      for _,c in ipairs(s.controls) do
        keys[c.key]=c.label
        assert(c.first>last and c.last<=vim.o.columns, 'Overlapping or clipped button');last=c.last
        if c.key=='browser_review' then found=c;assert(c.label=='Review');assert(c.last-c.first+1>=8) end
      end
      assert(found, 'Review is inaccessible')
      assert(keys.review_notes and keys.review_notes:match('^Drafts'), 'Drafts is not on the first phone row')
      assert(keys.more=='More', 'More is not on the first phone row')
      assert(not keys.review_inbox, 'Inbox must stay in More')
      if vim.o.columns>=32 then assert(keys.files=='Files', 'Files missing above 32 columns')
      else assert(not keys.files, 'Files must stay in More at 24 columns') end
      local p=vim.api.nvim_win_get_position(s.toolbar)
      return {row=p[1]+2,col=p[2]+found.last-1} ]])
    lua('review_call=nil')
    rpc('nvim_input_mouse','left','press','',0,control.row,control.col)
    vim.wait(40, function() return false end)
    rpc('nvim_input_mouse','left','release','',0,control.row,control.col)
    wait('return review_call~=nil')
    assert(lua('return review_call[2][1]')==head and lua('return review_call[2][2]')==base, 'Border click lost comparison')
    lua("AgentLayout.menu('general')")
    wait('return AgentLayout.popup~=nil')
    assert(lua([[local found=false;local note=false;local notes=false;local mode=false
      for _,e in ipairs(AgentLayout.popup.entries) do
        if e.action==AgentUI.change_mode then mode=true end
        if e.action==AgentUI.review_inbox then assert(e.label:match('^Inbox'));found=true end
        if e.action==AgentUI.review_note then note=true end
        if e.action==AgentUI.review_notes then notes=true end
      end;return found and mode and note and notes]]), 'Missing compact review actions')
    lua('AgentLayout.dismiss(false)')
    lua('AgentUI.change_mode()')
    wait('return AgentLayout.popup~=nil')
    assert(lua([[local labels={};local actions={}
      for _,e in ipairs(AgentLayout.popup.entries) do labels[#labels+1]=e.label;actions[#actions+1]=e.action end
      return actions[1]==AgentUI.last_turn and actions[2]==AgentUI.unpushed and actions[3]==AgentUI.uncommitted
        and vim.tbl_contains(actions, AgentUI.compare_branches)]]),
      'Last Turn, Unpushed and Uncommitted are not adjacent scope variants')
    lua('AgentLayout.dismiss(false)')
  end
  rpc('nvim_ui_try_resize', 40, 24)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==40')
  lua('vim.api.nvim_set_current_win(AgentLayout.state().toolbar)')
  rpc('nvim_input', '<Right>')
  wait('return AgentLayout.state().chrome_focus.toolbar==2')
  rpc('nvim_input', '<Left>')
  rpc('nvim_input', '<Left>')
  wait('return AgentLayout.state().chrome_focus.toolbar==#AgentLayout.state().controls')
  rpc('nvim_input', '<CR>')
  wait('return AgentLayout.popup~=nil')
  rpc('nvim_input', '<Right>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')
  rpc('nvim_input', '<Down>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().tabs')
  rpc('nvim_input', '<Up>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.state().toolbar')
  rpc('nvim_input', '<Up>')
  wait('return vim.api.nvim_get_current_win()==AgentLayout.popup.picker.list.win.win')
  lua('AgentLayout.dismiss(false)')
  lua('vim.api.nvim_set_current_win(AgentLayout.state().win)')
  lua("vim.env.TESSERA_NVIM_REVIEW='none';AgentUI.refresh_browser_review()")
  assert(lua('return AgentUI.browser_review_available()') == false)
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: Web review desktop label; 24/32/40-column Review targets, border clicks, branch state and secondary Inbox action; disabled provider hides action')
