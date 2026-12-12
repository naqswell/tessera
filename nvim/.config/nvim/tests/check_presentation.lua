-- Native input and resolved fixture palettes; not physical phone evidence.
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, env = { NVIM_UI = 'mobile' } })
local timer = vim.uv.new_timer()
timer:start(45000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code)
end
local function input(keys)
  rpc('nvim_input', keys); vim.wait(50, function() return false end)
end
local function point(id, edge)
  return lua([[local id,edge=...;local r=require('panel_chrome').current()
    for _,t in ipairs(r.targets)do if t.id==id then
      local row=edge=='bottom' and t.bottom or edge=='middle' and math.floor((t.top+t.bottom)/2) or t.top
      local col=edge=='bottom' and t.last or t.first
      vim.cmd.redraw();local p=vim.fn.screenpos(r.chrome,row,vim.fn.virtcol2col(r.chrome,row,col))
      return {p.row-1,p.col-1}
    end end;error('missing target '..id)]], id, edge)
end
local function mouse(kind, at)
  rpc('nvim_input_mouse', 'left', kind, '', 0, at[1], at[2])
  vim.wait(50, function() return false end)
end
local function menu_click(label)
  wait('return AgentLayout.popup~=nil')
  local index = lua([[local p=AgentLayout.popup;local label=...
    for i,e in ipairs(p.entries)do if e.label==label then
      local index=(i-1)*p.card_height+math.min(2,p.card_height)
      p.picker.list:view(index,index)
      return index
    end end;error('missing menu action '..label)]], label)
  assert(lua([[local p=AgentLayout.popup;local index=...
    local row=p.picker.list:idx2row(index)
    return row>0 and row<=vim.api.nvim_win_get_height(p.picker.list.win.win)]], index),
    'menu target outside viewport')
  local p = lua([[local p=AgentLayout.popup;vim.cmd.redraw()
    local at=vim.fn.screenpos(p.picker.list.win.win,p.picker.list:idx2row(...),3)
    assert(at.row>0 and at.col>0,'menu target outside viewport')
    return {at.row-1,at.col-1}]], index)
  mouse('press', p); mouse('release', p)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 35, 24, { rgb = true })
  lua([[
    api=vim.api;ui=require('presentation');panels=require('panel_chrome')
    vim.o.mousetime=0
    -- Test the editor-origin Files/Close contract. Project-start return is
    -- covered separately by check_mobile_start.
    api.nvim_buf_set_name(0,vim.fn.tempname()..'.txt')
    AgentLayout.update()
    local origin={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),tab=api.nvim_get_current_tabpage()}
    local b=api.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    local lines={};for i=1,80 do lines[i]='Readable row '..i end
    api.nvim_buf_set_lines(b,0,-1,false,lines)
    vim.cmd.tabnew();api.nvim_win_set_buf(0,b)
    spec={version=1,id='pilot',label='模块é',tab=api.nvim_get_current_tabpage(),
      win=api.nvim_get_current_win(),buf=b,origin=origin,close=function()end}
    handle=assert(AgentLayout.attach_panel(spec));calls=0
    present=function(busy)
      assert(handle:update({revision=busy and 2 or 1,actions={
        {id='run',label='执行é',enabled=true,busy=busy,priority=10,run=function()calls=calls+1 end},
        {id='off',label='Disabled',enabled=false,unavailable_reason='Fixture capability missing'},
      }}))
    end
    present(false)
  ]])
  wait('return panels.current()~=nil and #panels.current().targets>3')
  for _, case in ipairs({ { 'desktop', 35, 2 }, { 'mobile', 35, 6 }, { 'desktop', 80, 2 }, { 'mobile', 160, 6 } }) do
    rpc('nvim_ui_try_resize', case[2], 24)
    lua('vim.cmd.UIMode(...)', case[1])
    wait('return vim.api.nvim_win_get_height(panels.current().chrome)==' .. case[3])
    if case[1] == 'desktop' and case[2] == 35 then
      lua([[local r=panels.current();local line=table.concat(r.lines,'\n')
        assert(line:find('≡',1,true) and line:find(spec.label,1,true) and line:find('×',1,true),line)
        assert(not line:find('Files',1,true),'Files must fall back to the ≡ menu in 20-cell chrome')
        assert(not line:find('More',1,true),'legacy More label remained')]])
      local at = point('nav:more', 'middle'); mouse('press', at); mouse('release', at)
      wait('return AgentLayout.popup~=nil')
      lua([[local files
        for _,entry in ipairs(AgentLayout.popup.entries)do if entry.label=='Files'then files=entry end end
        assert(files and files.enabled,'Files missing from the ≡ navigation menu')]])
      input('<Esc>')
      wait('return AgentLayout.popup==nil')
    end
    lua([[
      local r=panels.current()
      assert(api.nvim_win_get_height(r.win)>=10,'reading rows lost')
      -- The navigation row spans the full chrome; bounded action rows may end early.
      assert(vim.fn.strdisplaywidth(r.lines[1])==api.nvim_win_get_width(r.chrome),'navigation row is not full width')
      for _,line in ipairs(r.lines)do
        assert(vim.fn.strdisplaywidth(line)<=api.nvim_win_get_width(r.chrome),'chrome line wider than window')
      end
      for _,mark in ipairs(api.nvim_buf_get_extmarks(r.chrome_buf,api.nvim_get_namespaces().TesseraPanelChrome,0,-1,{details=true}))do
        local line=r.lines[mark[2]+1]
        assert(mark[3]>=0 and mark[4].end_col<=#line)
        assert(vim.str_utfindex(line:sub(1,mark[3]))~=nil)
      end
    ]])
  end
  rpc('nvim_ui_try_resize', 35, 24)
  wait('return vim.api.nvim_win_get_width(spec.win)==35')
  lua('api.nvim_set_current_win(spec.win)')
  input('<F6>')
  wait([[local r=panels.current();return r.targets[1].id=='nav:more' and r.targets[1].visual.focused==true]])
  lua([[local r=panels.current();local module
    for _,t in ipairs(r.targets)do if t.id=='nav:module'then module=t end end
    assert(module and module.visual.active and not module.visual.focused,'module target not active')]])
  input('<Tab>')
  wait([[local r=panels.current();for _,t in ipairs(r.targets)do
    if t.id=='nav:files'then return t.visual.focused==true end end;return false]])
  input('<Esc>')
  wait([[local r=panels.current();local files
    for _,t in ipairs(r.targets)do if t.id=='nav:files'then files=t end end
    return api.nvim_get_current_win()==spec.win and not files.visual.focused]])
  for _, edge in ipairs({ 'top', 'middle', 'bottom' }) do
    local at = point('action:run', edge)
    local before = lua('return calls')
    mouse('press', at)
    lua([[local r=panels.current();local found=false
      for _,t in ipairs(r.targets)do if t.id=='action:run'then assert(t.visual.pressed);found=true end end
      assert(found and table.concat(r.lines,'\n'):find('v',1,true))]])
    assert(lua('return calls') == before)
    mouse('release', at)
    wait('return calls==' .. (before + 1))
  end
  local at = point('action:run', 'middle')
  mouse('press', at); mouse('drag', { at[1], at[2] + 1 }); mouse('release', at)
  assert(lua('return calls') == 3, 'drag activated')
  mouse('press', at)
  local before_wheel = lua('local r=panels.current();return {win=api.nvim_get_current_win(),geometry=r.geometry}')
  rpc('nvim_input_mouse', 'wheel', 'down', '', 0, at[1], at[2])
  wait([[local r=panels.current();for _,t in ipairs(r.targets)do
    if t.id=='action:run'then return not t.visual.pressed end end]])
  lua([[local before=...;local r=panels.current()
    assert(api.nvim_get_current_win()==before.win and r.geometry==before.geometry)
    assert(not table.concat(r.lines,'\n'):find('v',1,true),'stale pressed marker')]], before_wheel)
  mouse('release', at)
  assert(lua('return calls') == 3, 'wheel-cancelled release invoked')
  lua('present(true)')
  at = point('action:run', 'middle'); mouse('press', at); mouse('release', at)
  lua([[assert(calls==3)
    local r=panels.current();for _,t in ipairs(r.targets)do if t.id=='action:run'then
      assert(t.visual.busy and not t.enabled)end end
    assert(table.concat(r.lines,'\n'):find('~',1,true))]])
  at = point('nav:actions', 'middle'); mouse('press', at); mouse('release', at)
  wait('return AgentLayout.popup~=nil')
  lua([[local p=AgentLayout.popup
    assert(p.entries[1].enabled==false and p.entries[1].busy)
    assert(p.entries[2].enabled==false and p.entries[2].unavailable_reason=='Fixture capability missing')
    p.picker.list:move((2-1)*p.card_height+2,true,true)]])
  input('<CR>')
  lua('assert(AgentLayout.popup~=nil and calls==3)')
  lua([[reason=string.rep('A complete unavailable explanation with Unicode 界 é. ',8)..'END OF REASON'
    AgentLayout.popup.entries[2].unavailable_reason=reason]])
  input('?')
  wait('return AgentLayout.popup.reason_open==true')
  lua([[local p=AgentLayout.popup;local text={}
    for i=1,p.picker.list:count()do text[#text+1]=p.picker.list:get(i).text end
    assert(table.concat(text)==reason,'reason was truncated')]])
  input('G')
  lua([[local p=AgentLayout.popup
    assert(table.concat(api.nvim_buf_get_lines(p.picker.list.win.buf,0,-1,false),'\n'):find('END OF REASON',1,true))]])
  input('<CR>')
  lua('assert(AgentLayout.popup.reason_open and calls==3)')
  input('?')
  wait('return AgentLayout.popup.reason_open==false')
  lua([[local p=AgentLayout.popup;p.picker.list:move(5,true,true)]])
  local reason_button = lua([[local p=AgentLayout.popup;vim.cmd.redraw()
    for _,c in ipairs(p.controls)do if c.key=='menu_reason'then
      local pos=vim.fn.screenpos(p.header_win,2,vim.fn.virtcol2col(p.header_win,2,c.first))
      return {pos.row-1,pos.col-1} end end;error('Reason button absent')]])
  mouse('press', reason_button); mouse('release', reason_button)
  wait('return AgentLayout.popup.reason_open==true')
  input('<Esc>')
  -- Measure actual resolved RGB links on explicit fixture palettes.
  for _, theme in ipairs({ 'dark', 'light' }) do
    local values = lua([[
      local theme=...
      vim.o.background=theme;vim.o.termguicolors=true
      local fg,bg=theme=='dark' and 0xe0e0e0 or 0x202020,theme=='dark' and 0x101010 or 0xf0f0f0
      api.nvim_set_hl(0,'Normal',{fg=fg,bg=bg})
      api.nvim_set_hl(0,'Normal',{fg=fg,bg=bg})
      api.nvim_set_hl(0,'AgentActivityActive',{fg=fg,bg=bg,reverse=true,bold=true})
      api.nvim_exec_autocmds('ColorScheme',{})
      local action=api.nvim_get_hl(0,{name='TesseraUIAction',link=false})
      local focus=api.nvim_get_hl(0,{name='TesseraUIFocus',link=false})
      assert(action.fg==fg and action.bg==bg and focus.underline)
      local function luminance(rgb)
        local total=0
        for i,weight in ipairs({0.2126,0.7152,0.0722})do
          local c=math.floor(rgb/256^(3-i))%256/255
          total=total+weight*(c<=0.04045 and c/12.92 or ((c+0.055)/1.055)^2.4)
        end
        return total
      end
      local a,b=luminance(action.fg),luminance(action.bg)
      return {theme=theme,fg=action.fg,bg=action.bg,contrast=(math.max(a,b)+0.05)/(math.min(a,b)+0.05)}
    ]], theme)
    print(vim.json.encode(values))
    assert(values.contrast >= 4.5)
  end
  lua([[
    api.nvim_set_hl(0,'TesseraUIAction',{fg=0xabcdef})
    api.nvim_exec_autocmds('ColorScheme',{})
    assert(api.nvim_get_hl(0,{name='TesseraUIAction',link=false}).fg==0xabcdef)
    for _,text in ipairs({'界é','👩‍💻X','🇬🇧X','👍🏽X','a\tb'})do
      for width=1,20 do for _,line in ipairs(ui.button(text,width))do
        assert(vim.fn.strdisplaywidth(line)==width)
      end end
    end
    assert(ui.fit('👩‍💻X',2)=='…' or ui.fit('👩‍💻X',2)=='👩‍💻')
    for _,on_top in ipairs({true,false})do
      local rows=ui.button('Readable',12,'★',on_top)
      assert(not rows[1]:find('★',1,true) and rows[2]:find('Readable',1,true))
    end
  ]])
  for _, mode in ipairs({ 'desktop', 'mobile' }) do
    lua([[
      vim.cmd.UIMode(...)
      api.nvim_set_current_win(spec.win)
      assert(handle:update({revision='notice',status={kind='warning',label='Warning: demo',action_id='details'},
        actions={{id='details',label='Details',enabled=true,priority=-100,run=function()details=(details or 0)+1 end},
          {id='other',label='Other',enabled=true,priority=100,run=function()end}}}),'status update rejected')
    ]], mode)
    wait([[local r=panels.current();return table.concat(r.lines,'\n'):find('Warning: demo',1,true)~=nil]])
    lua([[
      local r=panels.current();assert(api.nvim_win_get_height(r.win)>=10,'reading rows lost')
      local before=vim.deepcopy(r.lines)
      api.nvim_win_set_cursor(spec.win,{60,0});api.nvim_win_call(spec.win,function()vim.cmd('normal! zt')end)
      assert(vim.deep_equal(before,r.lines),'status scrolled with reader')
      assert(not handle:update({revision='invalid',status={kind='warning',label='Warning: demo',action_id='missing'}}))
      assert(vim.deep_equal(before,r.lines),'invalid status replaced live presentation')
    ]])
    if mode == 'desktop' then
      -- A 20-cell Desktop chrome moves labeled actions into the ≡ menu.
      local at = point('nav:more', 'middle')
      mouse('press', at); mouse('release', at)
      menu_click('Details')
    else
      local at = point('action:details', 'middle')
      mouse('press', at); mouse('release', at)
    end
  end
  lua('assert(details==2);handle:detach()')
end)
if not ok then pcall(function() print(lua([[return vim.inspect({messages=vim.fn.execute('messages'),
  lines=panels and panels.current() and panels.current().lines,
  error=...})]], tostring(err))) end) end
vim.fn.jobstop(child);vim.fn.jobwait({child},3000);timer:stop();timer:close()
assert(ok,err)
print('PASS presentation density, native focus/press/full bounds, disabled/busy menu, persistent status/details, Unicode spans and resolved fixture palettes')
