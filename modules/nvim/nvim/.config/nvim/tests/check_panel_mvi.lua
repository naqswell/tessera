local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'origin', 'second' }, root .. '/source.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'mobile' } })
local timer = vim.uv.new_timer()
timer:start(40000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code)
end
local function point_id(id)
  return lua([[local id=...;local r=panel.current();vim.cmd.redraw()
    for _,t in ipairs(r.targets)do if t.id==id then
      local row=math.floor((t.top+t.bottom)/2)
      local p=vim.fn.screenpos(r.chrome,row,vim.fn.virtcol2col(r.chrome,row,t.first+1))
      assert(p.row>0 and p.col>0,'hidden target '..id);return {p.row-1,p.col-1}
    end end;error('missing target '..id)]], id)
end
local function mouse(kind, point)
  rpc('nvim_input_mouse', 'left', kind, '', 0, point[1], point[2])
end
local function click_id(id)
  local p = point_id(id);mouse('press', p);mouse('release', p)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 35, 24, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/source.txt')
  wait('return AgentLayout.state()~=nil')
  lua([[
    vim.o.mousetime=0
    _G.panel=require('panel_chrome');panel.trace_limit=32
    _G.origin={tab=vim.api.nvim_get_current_tabpage(),win=vim.api.nvim_get_current_win(),buf=vim.api.nvim_get_current_buf()}
    vim.cmd.tabnew()
    local b=vim.api.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    _G.content=vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(content,b)
    local lines={};for i=1,100 do lines[i]='row '..i end
    vim.api.nvim_buf_set_lines(b,0,-1,false,lines)
    _G.spec={version=1,id='mvi-fixture',label='MVI reader',win=content,buf=b,
      tab=vim.api.nvim_get_current_tabpage(),origin=origin,close=function()error('unexpected close')end}
    _G.handle=assert(AgentLayout.attach_panel(spec));_G.r=panel.current()
    _G.calls,_G.captures=0,0
    _G.present=function(rev,run)
      assert(handle:update({revision=rev,actions={{id='run',label='Run',enabled=true,
        run=run or function()calls=calls+1 end}}}))
    end
    present(1)
    -- This wrapper runs inside the real global expression mouse mapping.
    local capture=panel.capture_pointer
    panel.capture_pointer=function(kind)
      if captures==0 then assert(not r.executing_effect, 'capture fixture was not idle') end
      local before=#r.trace()
      local win=vim.api.nvim_get_current_win()
      local state=r.store:getState()
      local old=r.store.accept
      r.store.accept=function()error('Store admission under expression capture')end
      local command=capture(kind)
      r.store.accept=old
      assert(#r.trace()==before and vim.api.nvim_get_current_win()==win)
      assert(r.store:getState().presentation==state.presentation)
      captures=captures+1
      return command
    end
    vim.api.nvim_set_current_win(content)
  ]])
  -- OptionSet revokes the paint before set_lines. The replacement has exactly
  -- the same desired text, so a prematurely committed cache would skip it.
  lua([[
    local function changed(revision)
      return {revision=revision,actions={{id='run',label='Changed',enabled=true,
        run=function()calls=calls+1 end}}}
    end
    local fired, accepted = 0, false
    local hook=vim.api.nvim_create_autocmd('OptionSet',{pattern='modifiable',callback=function()
      if fired==0 then
        fired=fired+1
        accepted=handle:update(changed(102))
      end
    end})
    assert(handle:update(changed(101)))
    vim.api.nvim_del_autocmd(hook)
    assert(fired==1 and accepted)
    local lines=vim.api.nvim_buf_get_lines(r.chrome_buf,0,-1,false)
    assert(table.concat(lines,'\n'):find('Changed',1,true))
    assert(vim.deep_equal(lines,r.lines))
    local target
    for _,t in ipairs(r.targets)do if t.id=='action:run'then target=t end end
    assert(target and target.label=='Changed')
    assert(vim.deep_equal(vim.b[r.chrome_buf].tessera_panel_controls,r.targets))
    assert(not vim.bo[r.chrome_buf].modifiable)
    present(1)
  ]])
  click_id('action:run')
  wait('return calls==1 and captures>0')
  lua('assert(r.store:status().lifecycle=="active" and not r.executing_effect)')
  -- A focus-restoration hook accepts a new presentation while the release
  -- Executor is still running. Boundary revocation precedes its queued Intent.
  lua('vim.api.nvim_set_current_win(content)')
  local p = point_id('action:run');mouse('press', p)
  wait('return vim.api.nvim_get_current_win()==r.chrome')
  lua([[
    _G.hook=vim.api.nvim_create_autocmd('WinEnter',{callback=function()
      if vim.api.nvim_get_current_win()==content then
        vim.api.nvim_del_autocmd(hook)
        local before=r.store:getState().presentation
        present(2)
        assert(r.generation~=before and r.store:getState().presentation==before)
        _G.update_revoked=true
      end
    end})
  ]])
  mouse('release', p)
  wait('return update_revoked==true and r.store:getState().presentation==r.generation')
  lua('assert(calls==1 and not r.executing_effect and not r.drawing and r.store:status().lifecycle=="active")')
  click_id('action:run');wait('return calls==2')
  -- Native callback exceptions are consumed once, without a stuck guard/drain.
  lua([[present(3,function()calls=calls+1;error('RAW_TEST_PAYLOAD')end)]])
  click_id('action:run')
  wait('return calls==3 and r.store:getState().failure=="effect_failed"')
  lua([[
    assert(not r.executing_effect and not r.drawing and r.store:status().lifecycle=="active")
    for i=1,#r.trace()do
      local e=r.trace()[i]
      assert(e.payload==nil and e.state==nil and not e.code:find('RAW_TEST_PAYLOAD',1,true))
    end
    present(4)
  ]])
  -- Dispose during source restoration must abort the old callback and clean
  -- only its owned chrome once, after the current Executor unwinds.
  lua('vim.api.nvim_set_current_win(content)')
  p = point_id('action:run');mouse('press', p)
  wait('return vim.api.nvim_get_current_win()==r.chrome')
  lua([[
    _G.old=r
    _G.hook=vim.api.nvim_create_autocmd('WinEnter',{callback=function()
      if vim.api.nvim_get_current_win()==content then
        vim.api.nvim_del_autocmd(hook)
        handle:detach();handle:detach()
        assert(old.store:status().lifecycle=='disposed' and not old.cleaned)
      end
    end})
  ]])
  mouse('release', p)
  wait('return old.cleaned==true')
  lua([[
    assert(calls==3 and old.cleanup_attempts==1 and not old.executing_effect and not old.drawing)
    assert(not vim.api.nvim_win_is_valid(old.chrome) and #old.trace()==0)
    handle=assert(AgentLayout.attach_panel(spec));r=panel.current();present(5)
  ]])
  -- Capture a press and release before admitting either. Native mouse state
  -- changes afterwards cannot rewrite the immutable envelopes.
  lua([[
    local mouse=vim.fn.getmousepos
    local target
    for _,t in ipairs(r.targets)do if t.id=='action:run'then target=t end end
    vim.fn.getmousepos=function()return {winid=r.chrome,line=target.top,wincol=target.first,screenrow=2,screencol=4}end
    local a=panel.capture_pointer('press'):match('admit%((%d+)%)')
    local b=panel.capture_pointer('release'):match('admit%((%d+)%)')
    assert(r.store:getState().pressed==nil)
    vim.fn.getmousepos=mouse
    panel.admit(tonumber(a));panel.admit(tonumber(b))
    assert(calls==4)
    vim.fn.getmousepos=function()return {winid=r.chrome,line=target.top,wincol=target.first,screenrow=2,screencol=4}end
    _G.old_command=tonumber(panel.capture_pointer('press'):match('admit%((%d+)%)'))
    vim.fn.getmousepos=mouse
    old=r;handle:detach()
    handle=assert(AgentLayout.attach_panel(spec));r=panel.current();present(6)
    panel.admit(old_command)
    assert(calls==4 and r.store:getState().pressed==nil)
  ]])
  -- Only the executing Label coordinator navigates; the diagnostic observer
  -- records the emission and sees pending State, but performs no navigation.
  lua([[
    _G.labels=0
    r.store:labels(function(label)
      labels=labels+1;_G.last_label=label
      assert(r.store:getState().pending_navigation==label.request_id)
    end)
    vim.api.nvim_set_current_win(content)
    vim.api.nvim_win_call(content,function()vim.fn.winrestview({lnum=40,col=1,topline=36})end)
    _G.saved_view=vim.api.nvim_win_call(content,vim.fn.winsaveview)
  ]])
  click_id('nav:files')
  wait('return vim.api.nvim_get_current_win()==origin.win and r.store:getState().selected_view=="files"')
  lua([[
    assert(labels==1 and calls==4)
    assert(panel.open('mvi-fixture'))
    assert(r.store:getState().selected_view=='module' and labels==2)
    local now=vim.api.nvim_win_call(content,vim.fn.winsaveview)
    for _,key in ipairs({'lnum','col','topline','leftcol'})do assert(now[key]==saved_view[key])end
    _G.old_coordinator=r.coordinate_navigation
    _G.old_label=last_label
    old=r;handle:detach()
    handle=assert(AgentLayout.attach_panel(spec));r=panel.current();present(7)
    local focused=vim.api.nvim_get_current_win()
    old_coordinator(old_label)
    r.coordinate_navigation(old_label)
    assert(vim.api.nvim_get_current_win()==focused and calls==4)
    assert(r.store:getState().selected_view==nil)
    assert(vim.v.errmsg=='',vim.v.errmsg)
    assert(not vim.fn.execute('messages'):find('E565',1,true))
    -- Keep this owner for a native implicit-retirement regression below.
  ]])
  lua('vim.api.nvim_set_current_win(content)')
  p = point_id('action:run');mouse('press', p)
  wait('return vim.api.nvim_get_current_win()==r.chrome')
  lua([[
    old=r
    _G.replace_hook=vim.api.nvim_create_autocmd('WinEnter',{callback=function()
      if vim.api.nvim_get_current_win()==content then
        vim.api.nvim_del_autocmd(replace_hook)
        local buf=vim.api.nvim_create_buf(false,true)
        vim.api.nvim_win_set_buf(content,buf)
        _G.replacement_spec=vim.tbl_extend('force',spec,{buf=buf})
        _G.replacement_handle=AgentLayout.attach_panel(replacement_spec)
        assert(replacement_handle==nil,'attachment admitted during deferred retirement')
        assert(old.store:status().lifecycle=='disposed' and not old.cleaned)
        _G.replacement_refused=true
      end
    end})
  ]])
  mouse('release', p)
  wait('return replacement_refused==true and old.cleaned==true')
  lua([[
    assert(calls==4 and old.cleanup_attempts==1 and not old.executing_effect)
    handle=assert(AgentLayout.attach_panel(replacement_spec))
    r=panel.current()
    assert(r~=old and vim.w[content].tessera_panel_role=='content')
    present(8)
    old.handle:detach()
    assert(panel.current()==r and vim.w[content].tessera_panel_role=='content')
    assert(vim.b[replacement_spec.buf].tessera_panel_chrome==r.chrome_buf)
    -- API 1 latches an observer fault before dispatch returns; accepted input
    -- is not execution success. Native painting must not continue after it.
    local terminal=r.generation+1
    local skipped, completed=0,0
    r.store:states(function(s)
      if s.presentation==terminal then
        assert(not r.cleaned)
        error('PRIVATE_OBSERVER_PAYLOAD')
      end
    end,function()completed=completed+1 end)
    r.store:states(function(s)if s.presentation==terminal then skipped=skipped+1 end end)
    assert(not handle:update({revision=9,actions={}}))
    assert(r.store:status().lifecycle=='faulted' and r.cleaned and r.cleanup_attempts==1)
    assert(skipped==0 and completed==1 and not r.executing_effect and #r.trace()==0)
    assert(not vim.api.nvim_win_is_valid(r.chrome))
    handle:detach();r.store:dispose()
    assert(r.cleanup_attempts==1)
    handle=assert(AgentLayout.attach_panel(replacement_spec));r=panel.current()
    present(10);handle:detach()
  ]])
end)
if not ok then print(lua([[return vim.inspect({messages=vim.fn.execute('messages'),calls=calls,captures=captures,
  win=vim.api.nvim_get_current_win(),error=r and r.last_error_code,phase=r and r.executing_effect})]])) end
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child);timer:stop();timer:close();vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS runtime Store capture/admission, focus-autocmd revocation, failure cleanup and Label-coordinated navigation')
