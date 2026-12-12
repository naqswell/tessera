-- Real Snacks picker and native input; no mocked menu/formatter.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'original file', 'second line' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-n', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'desktop' } })
local timer = vim.uv.new_timer()
timer:start(40000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code)
end
local function input(keys)
  rpc('nvim_input', keys)
  vim.wait(60, function() return false end, 10)
end
local function click(win, row, col)
  local at = lua([[local win,row,col=...;vim.cmd.redraw()
    local p=vim.fn.screenpos(win,row,vim.fn.virtcol2col(win,row,col))
    assert(p.row>0 and p.col>0);return {p.row-1,p.col-1}]], win, row, col)
  rpc('nvim_input_mouse', 'left', 'press', '', 0, at[1], at[2])
  rpc('nvim_input_mouse', 'left', 'release', '', 0, at[1], at[2])
  vim.wait(60, function() return false end, 10)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 80, 24, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  wait('return AgentUI.edit_win~=nil')
  lua([[
    vim.o.mousetime=0
    _G.action_calls,_G.closed,_G.escapes=0,0,0
    _G.open_fixture=function(title,layout_menu,guarded,disabled)
      local api=vim.api
      _G.origin={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),
        view=vim.fn.winsaveview(),wins=api.nvim_tabpage_list_wins(0)}
      local entries=disabled and {{label='Unavailable action',enabled=false,
        action=function()action_calls=action_calls+1 end}} or {}
      local guard=guarded and {valid=function()return true end,escape=function()
        escapes=escapes+1
        if api.nvim_win_is_valid(origin.win)then api.nvim_set_current_win(origin.win)end
      end} or nil
      local p=AgentLayout.actions(entries,title,nil,layout_menu,nil,function(confirmed)
        assert(not confirmed);closed=closed+1
      end,guard)
      _G.menu=p
      _G.menu_windows={p.win,p.header_win}
      _G.menu_buffers={api.nvim_win_get_buf(p.win),api.nvim_win_get_buf(p.header_win)}
      _G.expected_empty=not disabled
      _G.expected_text=disabled and 'Unavailable action'
        or title:match('^Open files') and 'No open files' or 'No actions available'
    end
    _G.check_fixture=function()
      local p=AgentLayout.popup;assert(p==menu)
      assert(p.picker.list:count()==p.card_height,'placeholder ignored card height')
      local texts={}
      for row=1,p.card_height do
        local item=p.picker.list:get(row)
        assert((item.empty==true)==expected_empty)
        if expected_empty then assert(item.menu_index==nil) else assert(item.menu_index==1) end
        assert(item.text==expected_text)
        texts[#texts+1]=vim.api.nvim_buf_get_lines(p.picker.list.win.buf,row-1,row,false)[1] or ''
      end
      assert(table.concat(texts,'\n'):find(expected_text,1,true),'empty state was not rendered')
      assert(not vim.wo[p.win].cursorline)
      -- Inspect actual rendered highlight spans, not a direct formatter call.
      for _,mark in ipairs(vim.api.nvim_buf_get_extmarks(p.picker.list.win.buf,-1,0,-1,{details=true}))do
        local hl=mark[4].hl_group
        assert(hl~='Visual','empty/disabled row painted as selected')
        if type(hl)=='table'then for _,name in ipairs(hl)do assert(name~='Visual')end end
      end
      assert(action_calls==0 and not p.confirmed)
    end
    _G.check_closed=function(expected)
      assert(closed==expected and action_calls==0 and AgentLayout.popup==nil)
      for _,win in ipairs(menu_windows)do assert(not vim.api.nvim_win_is_valid(win))end
      for _,buf in ipairs(menu_buffers)do assert(not vim.api.nvim_buf_is_valid(buf))end
      assert(vim.api.nvim_get_current_win()==origin.win)
      assert(vim.api.nvim_win_get_buf(origin.win)==origin.buf)
      local view=vim.fn.winsaveview()
      for _,key in ipairs({'lnum','col','topline','leftcol'})do assert(view[key]==origin.view[key])end
      assert(vim.v.errmsg=='',vim.v.errmsg)
      assert(not vim.fn.execute('messages'):find('menu_index',1,true))
    end
  ]])
  local cases = {
    { width = 80, height = 24, mode = 'desktop', title = 'Actions', card = 3 },
    { width = 35, height = 24, mode = 'mobile', title = 'Open files (0)', card = 3 },
    { width = 35, height = 7, mode = 'mobile', title = 'Actions', card = 2 },
    { width = 35, height = 6, mode = 'mobile', title = 'Actions', card = 1 },
    { width = 35, height = 7, mode = 'mobile', title = 'Layout', layout = true, card = 1 },
    { width = 35, height = 24, mode = 'mobile', title = 'Actions', guarded = true, card = 3 },
    { width = 80, height = 24, mode = 'desktop', title = 'Actions', disabled = true, card = 3 },
  }
  for index, case in ipairs(cases) do
    rpc('nvim_ui_try_resize', case.width, case.height)
    lua('vim.cmd.UIMode(...)', case.mode)
    vim.wait(100, function() return false end, 10)
    lua('open_fixture(...)', case.title, case.layout or false, case.guarded or false, case.disabled or false)
    wait('return AgentLayout.popup~=nil and not AgentLayout.popup.picker.closed')
    lua('assert(menu.card_height==...);check_fixture()', case.card)
    input('<CR>')
    lua('check_fixture()')
    local win = lua('return menu.win')
    for row = 1, case.card do
      click(win, row, 1) -- actual border or content at collapsed height
      click(win, row, 5)
      lua('check_fixture()')
    end
    input('j<Down>k<Up><CR>')
    lua('check_fixture()')
    if index == 2 or case.layout then
      local close = lua([[for _,c in ipairs(menu.controls)do if c.key=='dismiss'then
        return {menu.header_win,menu.layout_menu and 1 or (c.row or 1)+1,c.first+1}
      end end;error('missing dismiss control')]])
      click(close[1], close[2], close[3])
    else input('<Esc>') end
    wait('return AgentLayout.popup==nil')
    lua('check_closed(...)', index)
  end
  lua('assert(escapes==1)')
end)
if not ok then
  pcall(function() print(lua([[return vim.inspect({messages=vim.fn.execute('messages'),
    closed=closed,mode=vim.fn.mode(),height=vim.o.lines,popup=AgentLayout.popup~=nil})]])) end)
end
vim.fn.jobstop(child);vim.fn.jobwait({ child }, 3000)
timer:stop();timer:close();vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS real empty menus: 1/2/3-row cards, no selection/action, native input, dismissal, focus/view and resource cleanup')
