local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'original', 'workspace' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'auto' } })
local pid, timer = vim.fn.jobpid(child), vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(pid, 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(4000, function()
    local result = lua(code, unpack(args))
    return result ~= vim.NIL and result
  end, 20), code)
end
local function mouse(kind, p)
  rpc('nvim_input_mouse', 'left', kind, '', 0, p[1], p[2])
  vim.wait(30, function() return false end)
end
local function point_id(id)
  return lua([[local id=...; local r=require('panel_chrome').current()
    assert(r and vim.w[r.chrome].tessera_panel_role=='chrome')
    for _,t in ipairs(r.targets) do if t.id==id then
      vim.cmd.redraw()
      local row=math.floor((t.top+t.bottom)/2)
      local p=vim.fn.screenpos(r.chrome,row,vim.fn.virtcol2col(r.chrome,row,t.first+1))
      assert(p.row>0 and p.col>0 and p.col<=vim.o.columns and p.row<=vim.o.lines,
        'hidden target '..id)
      return {p.row-1,p.col-1}
    end end; error('not visible: '..id)]], id)
end
local function click_id(id)
  local p = point_id(id); mouse('press', p); mouse('release', p)
end
local function menu_click(label)
  lua('_G.test_phase=...', label)
  wait('return AgentLayout.popup~=nil')
  local index = lua([[local p=AgentLayout.popup; local label=...
    for i,e in ipairs(p.entries) do if e.label==label then
      local index=(i-1)*p.card_height+math.min(2,p.card_height)
      p.picker.list:view(index,index)
      return index
    end end; error('missing menu action '..label)]], label)
  wait([[local p=AgentLayout.popup;local row=p.picker.list:idx2row(...)
    return row>0 and row<=vim.api.nvim_win_get_height(p.picker.list.win.win)]], index)
  local p = lua([[local p=AgentLayout.popup;vim.cmd.redraw()
    local at=vim.fn.screenpos(p.picker.list.win.win,p.picker.list:idx2row(...),3)
    assert(at.row>0 and at.col>0, 'menu target outside viewport')
    return {at.row-1,at.col-1}]], index)
  mouse('press', p); mouse('release', p)
end
local function file_general()
  local target = lua([[local s=AgentLayout.state()
    for _,c in ipairs(s.controls or {}) do if c.label=='More' then return {s.toolbar,2,c.first} end end
    for _,c in ipairs(s.tab_controls or {}) do if c.menu then return {s.tabs,2,c.first} end end
    if s.more_first then return {s.status,s.status_height,s.more_first} end
    error('file More is unavailable')]])
  local function click_target(value)
    local p=lua([[local w,row,col=...
      vim.cmd.redraw()
      local at=vim.fn.screenpos(w,row,vim.fn.virtcol2col(w,row,col))
      assert(at.row>0 and at.col>0,'hidden file navigation target')
      return {at.row-1,at.col-1}]],unpack(value))
    mouse('press',p);mouse('release',p)
  end
  click_target(target)
  wait('return AgentLayout.popup and AgentLayout.popup.section=="file"')
  target=lua([[local p=AgentLayout.popup
    for _,c in ipairs(p.controls) do if c.key=='section_general' then
      return {p.header_win,(c.row or 1)+1,c.first}
    end end;error('General is unavailable')]])
  click_target(target)
  wait('return AgentLayout.popup and AgentLayout.popup.section=="general"')
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 35, 24, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  wait('return AgentLayout.state()~=nil')
  lua([[
    vim.o.mousetime=0
    _G.origin={tab=vim.api.nvim_get_current_tabpage(),win=vim.api.nvim_get_current_win(),buf=vim.api.nvim_get_current_buf()}
    _G.calls={}
    vim.notify=function(text) _G.notice=text end
    -- Keep file-only controls available so suppression is not accidentally
    -- passing because a provider or executable is absent in the sandbox.
    AgentUI.review_notes_available=function() return true end
    AgentUI.review_notes_label=function() return 'Drafts 0' end
    AgentUI.last_turn_available=function() return true end
    AgentUI.last_turn_label=function() return 'Last Turn' end
    local b=vim.api.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    vim.api.nvim_buf_set_name(b,'Synthetic tasks')
    vim.bo[b].filetype='synthetic_tasks'
    local rows={};for i=1,200 do rows[i]='Task '..i..' readable content' end
    vim.api.nvim_buf_set_lines(b,0,-1,false,rows)
    vim.bo[b].modifiable=false
    vim.cmd.tabnew()
    local w=vim.api.nvim_get_current_win()
    -- Delayed attachment: let the real mobile editor initialize first.
    assert(vim.wait(3000,function() return AgentLayout.state()~=nil end,10))
    vim.api.nvim_win_set_buf(w,b)
    vim.api.nvim_set_current_win(w)
    _G.spec={version=1,id='tasks',label='Tasks',tab=vim.api.nvim_get_current_tabpage(),
      win=w,buf=b,origin=origin,close=function()
        _G.closed=(_G.closed or 0)+1
        handle:detach()
        vim.cmd.tabclose()
      end}
    assert(AgentLayout.attach_panel({version=2})==nil)
    _G.handle=assert(AgentLayout.attach_panel(spec))
    assert(AgentLayout.attach_panel(spec)==handle, 'non-idempotent attachment')
    local conflict=vim.tbl_extend('force',spec,{id='other'})
    assert(AgentLayout.attach_panel(conflict)==nil, 'conflicting attachment replaced owner')
    _G.present=function(revision)
      local actions={}
      for i,id in ipairs({'Prepare','Search','Disabled','Refresh','Extra','Last'}) do
        actions[#actions+1]={id=id,label=id,enabled=id~='Disabled',priority=100-i,
          run=function()
            calls[#calls+1]={id=id,cursor=vim.api.nvim_win_get_cursor(0),win=vim.api.nvim_get_current_win(),revision=revision}
          end}
      end
      assert(handle:update({revision=revision,actions=actions}))
    end
    present(1)
    _G.assert_panel_headers=function()
      local r=require('panel_chrome').current()
      vim.cmd.redraw()
      local chrome=vim.fn.getwininfo(r.chrome)[1]
      local content=vim.fn.getwininfo(r.win)[1]
      assert(chrome.winbar==0 and content.winbar==0, 'file/native header leaked into attached panel')
      assert(chrome.height==#r.lines, 'header consumed fixed navigation text rows')
      assert(vim.fn.screenpos(r.chrome,#r.lines,1).row>0, 'last action border is clipped')
      assert(not AgentUI.render():find('AgentUI.more',1,true), 'duplicate attached-panel status More')
      local previous=vim.g.statusline_winid
      for _,w in ipairs({r.chrome,r.win}) do
        vim.g.statusline_winid=w
        assert(AgentUI.winbar()=='', 'Scratch/notes/Last Turn header rendered on panel role')
      end
      vim.g.statusline_winid=previous
      return content.height
    end
  ]])
  wait([[local r=require('panel_chrome').current()
    return r and vim.api.nvim_win_get_height(r.win)>=10 and vim.api.nvim_win_get_height(r.chrome)==6]])
  lua([[
    local r=require('panel_chrome').current()
    assert(r.win==spec.win and vim.api.nvim_win_get_buf(r.win)==spec.buf)
    assert(vim.api.nvim_win_get_config(r.win).relative=='')
    assert(vim.api.nvim_win_get_config(r.chrome).relative=='')
    assert(vim.w[r.win].tessera_panel_role=='content')
    assert(not vim.b[r.chrome_buf].tessera_panel and vim.w[r.chrome].tessera_panel_content_win==r.win)
    assert(vim.b[spec.buf].tessera_panel_chrome==r.chrome_buf)
    assert(#vim.b[r.chrome_buf].tessera_panel_controls>=4)
    assert(AgentLayout.native_panel()==r.win)
    assert(#vim.api.nvim_tabpage_list_wins(0)==2, 'unexpected mobile chrome')
    assert(assert_panel_headers()>=10, 'insufficient actual reading rows')
    _G.capture_panel_grid=function(name)
      local directory=vim.env.TESSERA_TEST_EVIDENCE_DIR
      if not directory or directory=='' then return end
      vim.cmd.redraw()
      local screen={}
      for row=1,vim.o.lines do
        local cells={}
        for col=1,vim.o.columns do cells[#cells+1]=vim.fn.screenstring(row,col) end
        screen[#screen+1]=table.concat(cells)
      end
      vim.fn.mkdir(directory,'p')
      vim.fn.writefile(screen,directory..'/'..name..'.txt')
    end
    capture_panel_grid('panel-35x24')
    vim.api.nvim_win_call(r.win,function() vim.fn.winrestview({lnum=42,col=3,topline=38}) end)
  ]])
  -- A nested view replaces Files with the primary ← Back control. Both Back
  -- and Close stay out of the fixed action band and remain in the ≡ menu.
  lua([[assert(handle:update({revision='nested',actions={
    {id='back',label='Back',enabled=true,priority=100,primary=true,run=function()end},
    {id='other',label='Other',enabled=true,priority=10,run=function()end}}}))]])
  wait([[local r=require('panel_chrome').current();local back,files=false,false
    for _,t in ipairs(r.targets) do
      if t.id=='action:back' then back=t end
      if t.id=='nav:files' then files=true end
    end
    return back and back.label=='←' and back.first==1 and not files]])
  click_id('nav:more')
  wait('return AgentLayout.popup~=nil')
  lua([[local back,files,close=false,false,false
    for _,entry in ipairs(AgentLayout.popup.entries) do
      if entry.label=='← Back' then back=true end
      if entry.label=='Files' then files=true end
      if entry.label=='× Close' then close=true end
    end
    assert(back and files and close,'nested navigation menu labels missing')]])
  rpc('nvim_input','<Esc>')
  wait('return AgentLayout.popup==nil')
  lua('present(1)')
  wait([[for _,t in ipairs(require('panel_chrome').current().targets)do
    if t.id=='action:Prepare' then return true end end;return false]])
  local fixed = point_id('action:Prepare')
  rpc('nvim_input_mouse','wheel','down','',0,fixed[1],fixed[2])
  wait('return vim.api.nvim_win_call(spec.win,vim.fn.winsaveview).topline>38')
  assert(vim.deep_equal(fixed, point_id('action:Prepare')), 'chrome scrolled with content')
  lua('vim.api.nvim_win_set_cursor(spec.win,{42,3})')
  mouse('press', fixed)
  lua('vim.api.nvim_win_set_cursor(spec.win,{50,2})')
  mouse('release', fixed)
  wait('return #calls==1')
  lua([[assert(calls[1].id=='Prepare' and calls[1].win==spec.win)
    assert(vim.deep_equal(calls[1].cursor,{42,3}), 'selection-dependent callback lost saved cursor')]])
  mouse('press', fixed); mouse('drag', {fixed[1],fixed[2]+1}); mouse('release', fixed)
  lua('assert(#calls==1,"drag activated action")')
  mouse('press', fixed)
  lua('present(2)')
  mouse('release', fixed)
  lua('assert(#calls==1,"stale revision activated action")')
  click_id('nav:actions')
  lua([[local win=vim.api.nvim_get_current_win(); present(3)
    assert(vim.api.nvim_get_current_win()==win, 'update stole menu focus')]])
  menu_click('Search')
  lua('assert(#calls==1,"stale menu activated action")')
  lua('AgentLayout.dismiss(false)')
  click_id('nav:actions'); menu_click('Disabled')
  lua('assert(#calls==1 and AgentLayout.popup~=nil,"disabled action ran or dismissed menu")')
  rpc('nvim_input','<Esc>')
  wait('return AgentLayout.popup==nil')
  click_id('nav:actions'); menu_click('Last')
  wait('return #calls==2')
  lua('assert(calls[2].id=="Last")')
  click_id('nav:actions')
  rpc('nvim_input','<Esc>')
  wait('return AgentLayout.popup==nil and vim.api.nvim_get_current_win()==spec.win')
  -- Explicit keyboard traversal starts in content and returns there on Escape.
  -- The fixed row is ≡ / Files / module / ×, so the first action follows four tabs.
  lua('vim.api.nvim_set_current_win(spec.win)')
  rpc('nvim_input','<F6>')
  wait('return vim.w.tessera_panel_role=="chrome"')
  rpc('nvim_input','<Right><Right><Right><Right><CR>')
  wait('return #calls==3')
  lua('assert(calls[3].id=="Prepare")')
  rpc('nvim_input','<F6><Esc>')
  wait('return vim.api.nvim_get_current_win()==spec.win')
  -- Return to the exact captured file; updates in the hidden panel stay hidden.
  lua([[vim.api.nvim_set_current_win(spec.win);vim.v.errmsg=''
    _G.reader_view=vim.api.nvim_win_call(spec.win,vim.fn.winsaveview)
    assert(vim.api.nvim_get_current_win()==spec.win)]])
  click_id('nav:files')
  wait('return vim.api.nvim_get_current_tabpage()==origin.tab')
  lua([[assert(vim.api.nvim_get_current_win()==origin.win and vim.api.nvim_get_current_buf()==origin.buf)
    present(4)
    assert(vim.api.nvim_get_current_tabpage()==origin.tab and vim.api.nvim_get_current_win()==origin.win)]])
  file_general()
  menu_click('Tasks')
  wait('return vim.api.nvim_get_current_win()==spec.win')
  lua([[assert(vim.api.nvim_win_get_buf(spec.win)==spec.buf and #calls==3,'return refetched/replaced reader')
    local actual=vim.api.nvim_win_call(spec.win,vim.fn.winsaveview)
    for _,key in ipairs({'lnum','col','topline','leftcol'}) do assert(actual[key]==reader_view[key],'reader view changed') end
    assert(vim.v.errmsg=='',vim.v.errmsg)
    assert(not vim.fn.execute('messages'):find('E565',1,true),'textlock error while clicking from content')]])
  -- Tab changes invalidate stationary pending clicks even after returning.
  mouse('press', point_id('action:Prepare'))
  lua([[vim.api.nvim_set_current_tabpage(origin.tab); vim.api.nvim_set_current_win(origin.win)
    require('panel_chrome').open('tasks')]])
  mouse('release', point_id('action:Prepare'))
  lua('assert(#calls==3,"tab switch retained pressed target")')
  local old = point_id('action:Prepare')
  mouse('press', old)
  rpc('nvim_ui_try_resize',36,24)
  wait('return vim.api.nvim_win_get_width(spec.win)==36')
  mouse('release', old)
  lua('assert(#calls==3,"geometry change retained pressed target")')
  -- A 20-cell narrow Desktop chrome keeps the fixed × close affordance,
  -- excludes Back/Close from the action band and omits the redundant Actions
  -- control; ≡ still lists every action.
  lua('vim.cmd.UIMode("desktop")')
  rpc('nvim_ui_try_resize',35,24)
  wait('return vim.o.columns==35 and vim.api.nvim_win_get_width(spec.win)<=21')
  lua([[assert(handle:update({revision='narrow-primary',actions={
    {id="close",label="Close",enabled=true,priority=110,primary=true,run=function()end},
    {id="other",label="Other",enabled=true,priority=10,run=function()end}}}))]])
  wait([[local r=require("panel_chrome").current();local close,id
    local band_close,actions=false,false
    for _,t in ipairs(r.targets) do
      if t.label=="×" then close,id=t,t.id end
      if t.label=="Close" then band_close=true end
      if t.id=="nav:actions" then actions=true end
    end
    return close and (id=="nav:close" or id=="action:close") and not band_close and not actions]])
  -- No Files button in the 20-cell row: the ≡ menu still offers the origin.
  wait([[local r=require("panel_chrome").current()
    for _,t in ipairs(r.targets) do if t.id=="nav:files" then return false end end
    return true]])
  click_id('nav:more')
  wait('return AgentLayout.popup~=nil')
  lua([[local files,close,duplicate=false,0,false
    for _,entry in ipairs(AgentLayout.popup.entries) do
      if entry.label=='Files' then files=entry end
      if entry.label=='× Close' then close=close+1 end
      if entry.label=='Close panel' then duplicate=true end
    end
    assert(files and files.enabled,'Files missing from the narrow ≡ menu')
    assert(close==1 and not duplicate,'module Close duplicated or missing in ≡ menu')]])
  rpc('nvim_input','<Esc>')
  wait('return AgentLayout.popup==nil')
  -- A status action that is also primary must not duplicate the fixed target.
  lua([[assert(handle:update({revision='narrow-status',status={kind='info',label='Info',action_id='close'},
    actions={
      {id="close",label="Close",enabled=true,priority=110,primary=true,run=function()end},
      {id="other",label="Other",enabled=true,priority=10,run=function()end}}}))]])
  wait([[local close,band=0,0
    for _,t in ipairs(require("panel_chrome").current().targets) do
      if t.label=="×" then close=close+1 end
      if t.label=="Close" then band=band+1 end
    end
    return close==1 and band==0]])
  lua('present(5)')
  for _, mode in ipairs({'desktop','mobile','auto'}) do
    lua('vim.cmd.UIMode(...)',mode)
    rpc('nvim_ui_try_resize', mode=='auto' and 35 or 160, 24)
    wait('return require("panel_chrome").current()~=nil')
    lua([[assert(vim.api.nvim_win_get_buf(spec.win)==spec.buf)
      assert(vim.api.nvim_win_get_config(spec.win).relative=='')
      assert(assert_panel_headers()>=10)]])
  end
  lua('vim.cmd.UIMode("mobile")')
  rpc('nvim_ui_try_resize',80,24)
  wait('return vim.api.nvim_win_get_width(spec.win)==80')
  lua('assert(assert_panel_headers()>=10)')
  lua("capture_panel_grid('panel-80x24')")
  rpc('nvim_ui_try_resize',35,10)
  wait('return vim.api.nvim_win_get_height(require("panel_chrome").current().chrome)<=2')
  lua('assert(assert_panel_headers()>0)')
  click_id('nav:more'); menu_click('Last')
  wait('return #calls==4')
  rpc('nvim_ui_try_resize',35,24)
  wait('return vim.api.nvim_win_get_height(require("panel_chrome").current().chrome)==6')
  -- A deleted origin must never select some other tab or infer a workspace.
  lua([[vim.cmd.tabnew(); _G.other_tab=vim.api.nvim_get_current_tabpage()
    vim.api.nvim_set_current_tabpage(origin.tab); vim.cmd.tabclose()
    assert(vim.api.nvim_get_current_tabpage()==spec.tab)]])
  click_id('nav:files')
  lua('assert(vim.api.nvim_get_current_tabpage()==spec.tab and notice=="Original workspace is unavailable.")')
  -- Detach is scoped and repeatable, and does not close content.
  lua([[
    local w=spec.win; local before=vim.api.nvim_win_get_buf(w)
    local other_buf=vim.api.nvim_create_buf(false,true)
    local other=vim.api.nvim_open_win(other_buf,false,{split='right',win=w,width=10})
    handle:detach(); handle:detach()
    assert(vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_buf(w)==before)
    assert(vim.api.nvim_win_is_valid(other) and vim.api.nvim_win_get_buf(other)==other_buf)
    assert(vim.b[spec.buf].tessera_panel_chrome==nil)
    vim.api.nvim_win_close(other,true);vim.api.nvim_buf_delete(other_buf,{force=true})
    assert(require('panel_chrome').current()==nil)
    for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do assert(vim.w[win].tessera_panel_role~='chrome') end
    assert(handle:update({revision=5,actions={}})==false)
    handle=assert(AgentLayout.attach_panel(spec));present(6)
  ]])
  click_id('nav:more');menu_click('× Close')
  wait('return closed==1 and not vim.api.nvim_tabpage_is_valid(spec.tab)')
  lua([[assert(vim.api.nvim_get_current_tabpage()==other_tab)
    handle:detach();handle:detach()
    assert(not handle:update({revision=7,actions={}}))]])
  lua([[
    local b=vim.api.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    vim.cmd.tabnew();local w=vim.api.nvim_get_current_win();vim.api.nvim_win_set_buf(w,b)
    _G.auto_handle=assert(AgentLayout.attach_panel({version=1,id='automatic',label='Automatic',
      tab=vim.api.nvim_get_current_tabpage(),win=w,buf=b,origin={},close=function() error('unexpected operation') end}))
    _G.auto_chrome=require('panel_chrome').current().chrome
    _G.auto_buf=vim.b[b].tessera_panel_chrome
    vim.api.nvim_win_close(w,true)
  ]])
  wait('return not vim.api.nvim_win_is_valid(auto_chrome) and not vim.api.nvim_buf_is_valid(auto_buf)')
  lua([[assert(vim.api.nvim_tabpage_is_valid(other_tab))
    auto_handle:detach();auto_handle:detach()
    assert(not auto_handle:update({revision=1,actions={}}))]])
end)
if not ok then
  print(lua([[return vim.inspect({messages=vim.fn.execute('messages'),mode=vim.fn.mode(),
    win=vim.api.nvim_get_current_win(),calls=calls,notice=notice,phase=test_phase,mouse=vim.fn.getmousepos(),
    view=spec and vim.api.nvim_win_is_valid(spec.win) and vim.api.nvim_win_call(spec.win,vim.fn.winsaveview),
    chrome=require('panel_chrome').current() and require('panel_chrome').current().lines})]]))
end
pcall(rpc,'nvim_command','qa!')
vim.fn.jobstop(child)
timer:stop();timer:close()
vim.fn.delete(root,'rf')
if not ok then error(err) end
print('PASS generic fixed panel chrome, identity/capacity, input guards, exact origin and cleanup')
