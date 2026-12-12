local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/source', 'p')
vim.fn.mkdir(root .. '/sidebar', 'p')
root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'original file' }, root .. '/source/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'desktop' } })
local timer = vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(4000, function()
    local result = lua(code, unpack(args))
    return result ~= vim.NIL and result
  end, 20), code)
end
local function click(win, row, col)
  local pos = lua([[local w,r,c=...; vim.cmd.redraw()
    assert(r>=1 and r<=vim.api.nvim_win_get_height(w), 'row outside control')
    assert(c>=1 and c<=vim.api.nvim_win_get_width(w), 'column outside control')
    local p=vim.fn.screenpos(w,r,vim.fn.virtcol2col(w,r,c))
    assert(p.row>0 and p.col>0 and p.col<=vim.o.columns and p.row<=vim.o.lines, 'hidden target')
    return {p.row-1,p.col-1}]], win, row, col)
  rpc('nvim_input_mouse', 'left', 'press', '', 0, pos[1], pos[2])
  vim.wait(40, function() return false end)
  rpc('nvim_input_mouse', 'left', 'release', '', 0, pos[1], pos[2])
end
local function general()
  local target = lua([[local s=AgentLayout.state()
    for _,c in ipairs(s.controls or {}) do if c.label=='More' then return {s.toolbar,2,c.first} end end
    for _,c in ipairs(s.tab_controls or {}) do if c.menu then return {s.tabs,2,c.first} end end
    if s.more_first then return {s.status,s.status_height,s.more_first} end
    error('More is not reachable')]])
  click(unpack(target))
  wait('return AgentLayout.popup and AgentLayout.popup.section == "file"')
  target = lua([[local p=AgentLayout.popup
    for _,c in ipairs(p.controls) do
      if c.key=='section_general' then return {p.header_win,(c.row or 1)+1,c.first} end
    end; error('General is not reachable')]])
  click(unpack(target))
  wait('return AgentLayout.popup and AgentLayout.popup.section == "general"')
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 140, 40, { rgb = true })
  lua([[assert(vim.g.tessera_test_parser_bootstrap_skipped)
    pcall(vim.api.nvim_del_user_command, 'Jira')
    AgentUI.open_file(..., true)
    AgentUI.show_activity()]], root .. '/source/file.txt')
  wait('return AgentUI.activity_items ~= nil')
  lua([[assert(not AgentUI.jira_available())
    for _,item in ipairs(AgentUI.activity_items) do assert(item[3] ~= 'Jira') end
    AgentUI.build_menu()
    assert(vim.tbl_isempty(vim.fn.menu_info('AgentMenu.Jira')))
    assert(not package.loaded.tessera_jira, 'host loaded optional Jira module')]])
  -- Register after host setup: menu/sidebar capabilities must be evaluated late.
  lua([[vim.api.nvim_create_user_command('Jira', function()
    _G.jira_call = {win=vim.api.nvim_get_current_win(), buf=vim.api.nvim_get_current_buf(),
      name=vim.api.nvim_buf_get_name(0), cwd=vim.fn.getcwd()}
  end, {})
    _G.source_win=vim.api.nvim_get_current_win()
    _G.source_buf=vim.api.nvim_get_current_buf()
    vim.cmd.lcd(vim.fn.fnameescape(...))
    AgentUI.show_activity()]], root .. '/source')
  local target = lua([[local sidebar=...; for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='agent-activity' then
      vim.api.nvim_win_call(w, function() vim.cmd.lcd(vim.fn.fnameescape(sidebar)) end)
      vim.api.nvim_set_current_win(w)
      for i,item in ipairs(AgentUI.activity_items) do
        if item[3]=='Jira' then return {w,(i-1)*2+1,5} end
      end
    end
  end; error('Jira sidebar entry missing')]], root .. '/sidebar')
  click(unpack(target))
  wait('return jira_call ~= nil')
  lua([[assert(jira_call.win==source_win and jira_call.buf==source_buf)
    assert(jira_call.name==... and jira_call.cwd==vim.fs.dirname(...))
    assert(not package.loaded.tessera_jira)]], root .. '/source/file.txt')
  for _, width in ipairs({ 40, 35 }) do
    rpc('nvim_ui_try_resize', width, 30)
    lua('vim.cmd.UIMode("auto")')
    wait('return AgentLayout.active() and AgentLayout.state() ~= nil')
    lua([[local dir=...; jira_call=nil; source_win=AgentLayout.state().win; source_buf=AgentLayout.state().buf
      vim.api.nvim_win_call(source_win, function() vim.cmd.lcd(vim.fn.fnameescape(dir)) end)]], root .. '/source')
    if width == 35 then
      lua('AgentUI.files()')
      wait('return AgentLayout.state().kind == "files"')
    end
    general()
    target = lua([[local p=AgentLayout.popup
      for i,e in ipairs(p.entries) do if e.label=='Jira' then
        return {p.picker.list.win.win,p.picker.list:idx2row((i-1)*p.card_height+2),3}
      end end; error('Jira General entry missing')]])
    click(unpack(target))
    wait('return jira_call ~= nil and AgentLayout.popup == nil')
    lua([[assert(jira_call.win==source_win and jira_call.buf==source_buf)
      assert(jira_call.name==... and jira_call.cwd==vim.fs.dirname(...))]], root .. '/source/file.txt')
  end
  lua([[
    assert(not AgentUI.jira_current() and AgentUI.jira_label()=='Jira')
    local b=vim.api.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    vim.api.nvim_buf_set_name(b,'Jira')
    vim.bo[b].filetype='tessera_jira'
    vim.cmd.tabnew(); vim.api.nvim_win_set_buf(0,b)
    _G.panel_win=vim.api.nvim_get_current_win(); _G.panel_buf=b
  ]])
  wait('return AgentUI.jira_current()')
  lua([[
    assert(AgentUI.jira_label()=='Jira ✓')
    AgentUI.build_menu()
    assert(not vim.tbl_isempty(vim.fn.menu_info('AgentMenu.Jira ✓')))
    local last=jira_call; AgentUI.jira(); assert(jira_call==last, 'current view dispatched twice')
    vim.cmd.UIMode('desktop')
  ]])
  rpc('nvim_ui_try_resize', 100, 30)
  wait('return #vim.api.nvim_tabpage_list_wins(0) == 2')
  target = lua([[
    assert(vim.api.nvim_get_current_win()==panel_win and vim.api.nvim_win_get_buf(panel_win)==panel_buf)
    local rail, row
    for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='agent-activity' then rail=w end
    end
    for i,item in ipairs(AgentUI.activity_items) do if item[2]=='jira' then row=(i-1)*2 end end
    assert(rail and row, 'desktop Jira rail not visible')
    local highlighted=false
    local ns=vim.api.nvim_get_namespaces().AgentActivity
    for _,mark in ipairs(vim.api.nvim_buf_get_extmarks(AgentUI.activity_buf,ns,0,-1,{details=true})) do
      if mark[2]==row and mark[4].line_hl_group=='AgentActivityActive' then highlighted=true end
    end
    assert(highlighted, 'visible Jira item is not selected')
    return {rail,row+1,5}
  ]])
  click(unpack(target))
  wait('return vim.api.nvim_get_current_win()==panel_win')
  lua('vim.cmd.UIMode("auto")')
  rpc('nvim_ui_try_resize', 35, 30)
  wait('return #vim.api.nvim_tabpage_list_wins(0)==1')
  local point = lua([[assert(vim.api.nvim_win_get_width(panel_win)==35)
    vim.cmd.redraw()
    local text=vim.api.nvim_eval_statusline(AgentUI.render(),{maxwidth=vim.o.columns}).str
    local first=assert(text:find('%[ More %]'),text)
    return {vim.o.lines-vim.o.cmdheight-1,vim.fn.strdisplaywidth(text:sub(1,first-1))+2}]])
  rpc('nvim_input_mouse','left','press','',0,point[1],point[2])
  vim.wait(40,function() return false end)
  rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
  wait('return AgentLayout.popup and AgentLayout.popup.title=="General actions"')
  target = lua([[local p=AgentLayout.popup
    assert(p.entries[1].label=='Jira ✓', 'current Jira view not selected in mobile menu')
    return {p.picker.list.win.win,2,3}]])
  click(unpack(target))
  wait('return AgentLayout.popup==nil and vim.api.nvim_get_current_win()==panel_win')
  lua([[
    assert(vim.api.nvim_win_get_buf(panel_win)==panel_buf)
    vim.bo.filetype='unrelated_panel'
    assert(not AgentUI.jira_current(), 'panel name was mistaken for capability')
    vim.bo.filetype='tessera_jira'
    vim.cmd.UIMode('desktop')
  ]])
  wait('return #vim.api.nvim_tabpage_list_wins(0)==2')
  lua([[
    AgentUI.close_window(panel_win)
    assert(not vim.api.nvim_win_is_valid(panel_win), 'panel close left its rail tab behind')
    vim.cmd.UIMode('auto')
  ]])
  wait('return AgentLayout.active() and AgentLayout.state() ~= nil')
  lua([[vim.cmd.UIMode('desktop'); AgentUI.show_activity()
    local row
    for i,item in ipairs(AgentUI.activity_items) do if item[2]=='jira' then row=(i-1)*2 end end
    assert(row, 'installed Jira entry disappeared')
    local ns=vim.api.nvim_get_namespaces().AgentActivity
    for _,mark in ipairs(vim.api.nvim_buf_get_extmarks(AgentUI.activity_buf,ns,0,-1,{})) do
      assert(mark[2]~=row, 'Jira selection remained after leaving panel')
    end
    vim.cmd.UIMode('auto')]])
  wait('return AgentLayout.active() and AgentLayout.state() ~= nil')
  lua("vim.api.nvim_del_user_command('Jira')")
  general()
  lua([[for _,e in ipairs(AgentLayout.popup.entries) do assert(e.label~='Jira') end
    assert(not package.loaded.tessera_jira, 'host loaded missing module')
    AgentLayout.dismiss(false)]])
  lua('vim.cmd.UIMode("desktop"); AgentUI.show_activity()')
  wait('return not AgentLayout.active()')
  lua([[for _,item in ipairs(AgentUI.activity_items) do assert(item[3] ~= 'Jira') end
    assert(not AgentUI.jira_current() and AgentUI.jira_label()=='Jira')]])
end)
if not ok then
  print(lua([[return vim.inspect({messages=vim.fn.execute('messages'), win=vim.api.nvim_get_current_win(),
    editor=AgentUI.edit_win, source=source_win, call=jira_call, mouse=vim.fn.getmousepos()})]]))
end
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child)
timer:stop(); timer:close()
vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS optional Jira desktop/mobile mouse entries, bounds and original file/window scope')
