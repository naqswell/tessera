local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, env = { NVIM_UI = 'desktop' } })
local timer = vim.uv.new_timer()
timer:start(40000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code .. '\n' .. lua([[
    local t=last_registry_token
    return vim.inspect({count=count,win=vim.api.nvim_get_current_win(),token=t and {
      used=t.used,geometry=t.geometry,epoch=t.epoch,valid=require('module_registry').valid(t),
      context_valid=AgentLayout.context_valid(t.context),cursor=t.context.cursor[1],
      source=t.context.win,height=vim.api.nvim_win_is_valid(t.context.win) and vim.api.nvim_win_get_height(t.context.win)
    },messages=vim.fn.execute('messages')})
  ]]))
end
local function click_menu(label)
  local pos = lua([[local label=...; local p=AgentLayout.popup
    for i,e in ipairs(p.entries) do if e.label==label then
      _G.last_registry_token=e.token
      p.picker.list:move((i-1)*p.card_height+2,true,true);vim.cmd.redraw()
      local row=p.picker.list:idx2row((i-1)*p.card_height+2)
      local at=vim.fn.screenpos(p.win,row,4);return {at.row-1,at.col-1}
    end end;error('entry missing: '..label)]], label)
  rpc('nvim_input_mouse', 'left', 'press', '', 0, pos[1], pos[2])
  rpc('nvim_input_mouse', 'left', 'release', '', 0, pos[1], pos[2])
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 100, 35, { rgb = true })
  wait('return AgentLayout~=nil and AgentLayout.register_module~=nil')
  lua([[
    vim.o.mousetime=0
    AgentUI.editor()
    vim.cmd.UIMode('desktop')
    AgentUI.show_activity()
    _G.source_win=vim.api.nvim_get_current_win()
    _G.source_buf=vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(source_buf,0,-1,false,{'first','second','third'})
    vim.api.nvim_win_set_cursor(source_win,{2,1})
    _G.count,_G.refresh_count=0,0
    _G.capability='enabled'
    _G.present=function()
      if capability=='absent' then return {revision=1,actions={},entries={}} end
      return {revision=1,actions={{id='open',label='Third reader',enabled=capability=='enabled',
        run=function(c)
          assert(AgentLayout.context_valid(c))
          assert(c.win==source_win and c.buf==source_buf)
          assert(vim.deep_equal(vim.api.nvim_win_get_cursor(c.win),{c.cursor[1],c.cursor[2]}))
          count=count+1
        end}},entries={{id='main',action='open',selected=true,surfaces={'activity','general','context'}}}}
    end
    _G.module_owner={}
    _G.module_spec={version=1,id='third',label='Third',owner=module_owner,refresh=function(c)
      assert(AgentLayout.context_valid(c));refresh_count=refresh_count+1;return present()
    end}
    _G.module_handle=assert(AgentLayout.register_module(module_spec))
    assert(module_handle:update(present()))
  ]])
  wait([[for _,item in ipairs(AgentUI.activity_items or {})do if item[2]=='module:third:main'then return true end end;return false]])
  local rail = lua([[
    vim.api.nvim_set_current_win(source_win)
    for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0))do
      if vim.api.nvim_win_get_buf(w)==AgentUI.activity_buf then
        for i,item in ipairs(AgentUI.activity_items)do if item[2]=='module:third:main'then
          vim.cmd.redraw();local p=vim.fn.screenpos(w,(i-1)*2+1,4);return {p.row-1,p.col-1}
        end end
      end
    end;error('module activity target missing')
  ]])
  rpc('nvim_input_mouse', 'left', 'press', '', 0, rail[1], rail[2])
  rpc('nvim_input_mouse', 'left', 'release', '', 0, rail[1], rail[2])
  wait('return count==1')
  lua('count=0')
  lua('AgentUI.more()')
  wait('return AgentLayout.popup~=nil')
  click_menu('Third reader')
  wait('return count==1')
  lua([[assert(vim.v.errmsg=='',vim.v.errmsg)
    vim.api.nvim_set_current_win(source_win)
    AgentUI.more('context')]])
  wait('return AgentLayout.popup~=nil')
  lua('module_handle:update(present())')
  click_menu('Third reader')
  wait('return AgentLayout.popup==nil')
  lua('assert(count==1)')
  lua([[capability='disabled';AgentUI.more()]])
  wait('return AgentLayout.popup~=nil')
  click_menu('Third reader')
  lua('assert(count==1);AgentLayout.dismiss(false)')
  lua([[capability='absent';AgentUI.more()
    for _,e in ipairs(AgentLayout.popup.entries)do assert(e.label~='Third reader')end
    AgentLayout.dismiss(false);capability='enabled'
    vim.api.nvim_set_current_win(source_win)
    vim.cmd.UIMode('mobile')
  ]])
  rpc('nvim_ui_try_resize', 35, 24)
  wait('return AgentLayout.mobile and AgentLayout.state()~=nil')
  lua('source_win=AgentLayout.state().win;source_buf=vim.api.nvim_win_get_buf(source_win);AgentLayout.menu("general")')
  wait('return AgentLayout.popup~=nil')
  click_menu('Third reader')
  wait('return count==2')
  lua([[module_handle:dispose()
    local old=module_handle
    module_handle=assert(AgentLayout.register_module(module_spec))
    old:dispose()
    assert(module_handle:update(present()))
    assert(not old:update(present()))
    assert(vim.v.errmsg=='',vim.v.errmsg)
  ]])
  lua([[
    _G.surface_presentation=function() return {revision=1,actions={
      {id='general',label='GENERALONLY',enabled=true,run=function()error('unexpected operation')end},
      {id='context',label='CONTEXTONLY',enabled=true,run=function()error('unexpected operation')end},
    },entries={
      {id='general',action='general',selected=false,surfaces={'general'}},
      {id='context',action='context',selected=false,surfaces={'context'}},
    }} end
    _G.surface_handle=assert(AgentLayout.register_module({version=1,id='surfaceprobe',
      label='Surface probe',owner={},refresh=surface_presentation}))
    assert(surface_handle:update(surface_presentation()))
    vim.cmd.tabnew()
    _G.native_win=vim.api.nvim_get_current_win()
    _G.native_buf=vim.api.nvim_get_current_buf()
    vim.b[native_buf].tessera_panel=true
    _G.assert_surface=function(surface)
      local found={}
      for _,e in ipairs(AgentLayout.popup.entries)do found[e.label]=true end
      assert(found[surface=='context' and 'CONTEXTONLY' or 'GENERALONLY'],'requested surface omitted')
      assert(not found[surface=='context' and 'GENERALONLY' or 'CONTEXTONLY'],'wrong surface leaked')
    end
  ]])
  for _, attached in ipairs({ false, true }) do
    if attached then
      lua([[
        vim.api.nvim_set_current_win(native_win)
        _G.surface_panel=assert(AgentLayout.attach_panel({version=1,id='surfaceprobe',label='Surface probe',
          tab=vim.api.nvim_get_current_tabpage(),win=native_win,buf=native_buf,origin={},
          close=function()error('unexpected close')end}))
      ]])
    end
    for _, surface in ipairs({ 'general', 'context' }) do
      lua('vim.api.nvim_set_current_win(native_win);AgentUI.more(...)', surface)
      wait('return AgentLayout.popup~=nil')
      lua('assert_surface(...);AgentLayout.dismiss(false)', surface)
      wait('return AgentLayout.popup==nil')
    end
  end
  lua('surface_panel:detach();surface_handle:dispose()')
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child)
timer:stop();timer:close()
if not ok then error(err) end
print('PASS third-module desktop/mobile/context menus, disabled/absent capabilities and stale dispatch')
