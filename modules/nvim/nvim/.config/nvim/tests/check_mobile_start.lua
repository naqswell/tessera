local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'test' }, root .. '/example.txt')
assert(vim.system({'git','init','-q',root}):wait().code==0)
assert(vim.system({'git','-C',root,'add','example.txt'}):wait().code==0)
vim.fn.writefile({'working change'},root..'/example.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'mobile' } })
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code .. lua('return vim.fn.execute("messages")'))
end
local function tap(key, drag)
  local at = lua([[
    local state=AgentLayout.state()
    assert(vim.api.nvim_get_current_win()==state.win)
    for _,c in ipairs(state.controls) do
      if c.key==... then return {c.top,c.first-1} end
    end
    error(vim.inspect(state.controls))
  ]], key)
  rpc('nvim_input_mouse', 'left', 'press', '', 0, at[1], at[2])
  if drag then rpc('nvim_input_mouse', 'left', 'drag', '', 0, at[1], at[2]+1) end
  rpc('nvim_input_mouse', 'left', 'release', '', 0, at[1], at[2])
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 35, 24, { rgb = true })
  wait('return AgentLayout and AgentLayout.state() and AgentLayout.state().start')
  wait([[local s=AgentLayout.state();return s.toolbar_lines[5]:find('Changes 1 file',1,true)
    and s.toolbar_lines[17]:find('Git 1 staged',1,true)~=nil]])
  lua([[
    vim.o.mousetime=0
    local s=AgentLayout.state()
    original=s.buf
    assert(not s.tabs and not AgentUI.render():find('Saved'))
    assert(#s.controls==8 and s.controls[8].key=='project_refresh' and not table.concat(s.toolbar_lines):find('Modules'))
    assert(not table.concat(s.toolbar_lines):find('More') and not table.concat(s.toolbar_lines):find('≡'))
    assert(s.start_limit==0 and not table.concat(s.toolbar_lines):find('Terminal'))
    for i,label in ipairs({'Files','Changes','Find file','Search text','+ New file','Git','Usage'}) do
      local c=s.controls[i]
      assert(c.label==label and c.top==3*i-2 and c.first==1 and (i==1 or c.last==vim.o.columns))
    end
    assert(not vim.bo[original].modified and vim.api.nvim_buf_get_lines(original,0,-1,false)[1]=='')
    calls=0
    function present()
      return {revision=1,actions={{id='open',label='Example',enabled=true,run=function(c)
        assert(c.buf==original and c.win==s.win);calls=calls+1
      end}},entries={{id='open',action='open',selected=false,surfaces={'activity'}}}}
    end
    handle=assert(AgentLayout.register_module({version=1,id='example',owner={},label='Example',refresh=present}))
    assert(handle:update(present()))
  ]])
  wait('return AgentLayout.state().controls[6].key=="example:open"')
  lua([[local s=AgentLayout.state()
    assert(not table.concat(s.toolbar_lines):find('Press '))
    assert(s.toolbar_lines[14]:find('+ New file',1,true))]])
  tap('example:open', true)
  lua('assert(calls==0)')
  tap('example:open')
  wait('return calls==1')
  tap('next')
  wait('local s=AgentLayout.state();return s.start_offset==2 and s.controls[6].label=="Usage"')
  rpc('nvim_input_mouse','wheel','up','',0,6,2)
  wait('return AgentLayout.state().start_offset==1')
  tap('prev')
  wait('return AgentLayout.state().start_offset==0')
  lua([[reads={}
    handle:project_status('open',function(root,explicit,publish)
      assert(root==vim.uv.fs_realpath(vim.fn.getcwd()) and explicit)
      reads[#reads+1]=publish
    end)]])
  tap('project_refresh',true)
  lua('assert(#reads==0)')
  tap('project_refresh')
  tap('project_refresh')
  lua([[assert(#reads==2);reads[2]('Ready');reads[1]('Stale')
    for _=1,5 do AgentLayout.toolbar(AgentLayout.state()) end
    assert(#reads==2)]])
  wait([[local s=AgentLayout.state();return s.controls[3].key=='example:open'
    and s.toolbar_lines[8]:find('Example · Ready',1,true)~=nil]])
  tap('example:open')
  wait('return calls==2')
  lua('handle:dispose()')
  wait('return AgentLayout.state().controls[6].label=="Git"')
  lua([[local s=AgentLayout.state()
    header=s.controls[1].last
    assert(vim.fn.strcharpart(s.toolbar_lines[2],0,header):find('▤ Files',1,true))
  ]])
  tap('files')
  wait('return AgentLayout.state().kind=="files" and vim.bo.filetype=="neo-tree"')
  wait([[local s=AgentLayout.state()
    local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    if not t or not t.tree then return false end
    local node,first,last=t.tree:get_node(vim.api.nvim_buf_line_count(t.bufnr))
    return node and node.type=='message' and last-first==2]])
  lua([[
    vim.api.nvim_win_set_cursor(0,{vim.api.nvim_buf_line_count(0)-1,0})
    AgentLayout.menu('file')
  ]])
  wait('return AgentLayout.popup and AgentLayout.popup.title=="Files"')
  lua([[
    for _,e in ipairs(AgentLayout.popup.entries) do
      assert(e.label~='Delete' and e.label~='Rename' and e.label~='Clipboard')
    end
    AgentLayout.dismiss()
  ]])
  wait('return not AgentLayout.popup and vim.bo.filetype=="neo-tree"')
  local edge=lua([[
    local s=AgentLayout.state()
    assert(not s.tabs_lines[2]:find('Untitled') and not s.tabs_lines[2]:find('×'))
    local c=s.tab_controls
    assert(c[1].first==1 and c[1].last+1==c[2].first and c[2].last==header)
    assert(vim.fn.strcharpart(s.tabs_lines[2],header-6,5)=='Files' and c[2].key=='files')
    assert(s.tabs_lines[2]:find('←') and c[#c].editor)
    return c[#c].last-1
  ]])
  rpc('nvim_input_mouse','left','press','',0,1,edge)
  rpc('nvim_input_mouse','left','drag','',0,1,edge-1)
  rpc('nvim_input_mouse','left','release','',0,1,edge)
  lua('assert(AgentLayout.state().kind=="files" and not AgentLayout.tab_press)')
  for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,1,edge) end
  wait('return AgentLayout.state().start and vim.api.nvim_get_current_buf()==original')
  for _,width in ipairs({35,20}) do
    rpc('nvim_ui_try_resize',width,12)
    wait(('local s=AgentLayout.state();return s.start and vim.api.nvim_win_get_width(s.toolbar)==%d and s.controls[3].key=="next"'):format(width))
    lua([[local s=AgentLayout.state()
      assert(s.controls[1].key=='files' and s.controls[2].key=='diff')
      assert(vim.api.nvim_get_current_buf()==original and not vim.bo.modified)]])
    tap('next')
    wait('return AgentLayout.state().start_offset==1')
    tap('prev')
    wait('return AgentLayout.state().start_offset==0')
  end
  for _,width in ipairs({49,80,120,35}) do
    rpc('nvim_ui_try_resize',width,24)
    wait(('local s=AgentLayout.state();return s.start and vim.api.nvim_win_get_width(s.toolbar)==%d'):format(width))
    local fixed=lua([[local s=AgentLayout.state()
      local edge=s.controls[1].last
      return {vim.api.nvim_win_get_position(s.toolbar)[1]+1,edge-7,edge,
        vim.fn.strcharpart(s.toolbar_lines[2],0,edge):match('▤ (Files)')}]])
    local function same_tap()
      for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,fixed[1],fixed[2]) end
    end
    same_tap()
    wait('return AgentLayout.state().kind=="files"')
    lua([[local s,p=AgentLayout.state(),...
      assert(vim.api.nvim_win_get_position(s.tabs)[1]+1==p[1])
      assert(s.tab_controls[1].first==1 and s.tab_controls[1].editor=='files')
      local files=s.tab_controls[3]
      assert(files.key=='files' and p[4]=='Files' and vim.fn.strcharpart(s.tabs_lines[2],files.last-6,5)==p[4])
      for _,c in ipairs(s.controls) do assert(c.key~='files') end
    ]],fixed)
    for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,fixed[1],0) end
    wait('return AgentLayout.state().start and vim.api.nvim_get_current_buf()==original')
  end
  tap('diff')
  wait([[local s=AgentLayout.state();return not AgentLayout.popup and s.kind=='working'
    and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)):find('+working change',1,true)~=nil]])
  for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,1,33) end
  wait('return AgentLayout.state().start and vim.api.nvim_get_current_buf()==original')
  wait('return AgentLayout.state().controls[7].label=="Usage"')
  tap('git')
  wait('return AgentLayout.popup and AgentLayout.popup.title=="Git"')
  local close=lua([[
    local p=AgentLayout.popup
    assert(not p.section and #p.controls==1 and p.controls[1].key=='dismiss')
    assert(p.controls[1].first==vim.api.nvim_win_get_width(p.header_win)-8)
    local labels={}
    for _,e in ipairs(p.entries) do labels[e.label]=true end
    assert(labels.Changes and labels.Commits and labels['Prepare commit'] and labels['Compare branches'] and not labels['File history'])
    for _,name in ipairs({'Save','Close file','Files','Find file','New file','Search project','Open files (1)'}) do
      assert(not labels[name],name)
    end
    local pos=vim.api.nvim_win_get_position(p.header_win)
    return {pos[1]+1,pos[2]+p.controls[1].last-2}
  ]])
  for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,close[1],close[2]) end
  wait('return not AgentLayout.popup and vim.api.nvim_get_current_buf()==original')
  wait('return AgentLayout.state().start_offset==0')
  tap('files')
  wait('return AgentLayout.state().kind=="files" and vim.bo.filetype=="neo-tree"')
  lua([[
    -- Reproduce the old × deleting the hidden tab while Files stayed open.
    vim.bo[original].buflisted=false
    original=vim.api.nvim_create_buf(true,false)
    vim.api.nvim_set_current_win(AgentLayout.state().tabs)
  ]])
  rpc('nvim_input','<CR>')
  wait('return AgentLayout.state().start and vim.api.nvim_get_current_buf()==original')
  lua([[
    local a=vim.api
    local origin={tab=a.nvim_get_current_tabpage(),win=a.nvim_get_current_win(),buf=original}
    local b=a.nvim_create_buf(false,true)
    vim.b[b].tessera_panel=true
    vim.cmd('tab sbuffer '..b)
    local spec={version=1,id='test',label='Example',tab=a.nvim_get_current_tabpage(),
      win=a.nvim_get_current_win(),buf=b,origin=origin,close=function() error('Back invoked Close') end}
    handle=assert(AgentLayout.attach_panel(spec))
    assert(handle:update({revision=1,actions={}}))
    retained=b
  ]])
  wait('local r=require("panel_chrome").current();return r and r.targets~=nil')
  local back=lua([[
    local r=require('panel_chrome').current()
    local p=vim.api.nvim_win_get_position(r.chrome)
    for _,c in ipairs(r.targets) do
      if c.id=='nav:files' then
        assert(c.label=='←' and c.first==1)
        return {p[1],p[2]+c.last-1}
      end
    end
    error('Missing return to project')
  ]])
  for _, phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,back[1],back[2]) end
  wait('return vim.api.nvim_get_current_buf()==original and AgentLayout.state().start')
  lua('assert(vim.api.nvim_buf_is_valid(retained));handle:detach();vim.api.nvim_buf_delete(retained,{force=true})')
  tap('find')
  wait('return AgentUI.active_picker~=nil and vim.fn.mode()=="i"')
  wait('return AgentUI.active_picker and AgentUI.active_picker.close_win~=nil')
  local pos=lua('return vim.api.nvim_win_get_position(AgentUI.active_picker.close_win)')
  for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,pos[1]+1,pos[2]+2) end
  wait('return AgentUI.active_picker==nil and AgentLayout.state().start and vim.api.nvim_get_current_buf()==original')
  tap('write')
  wait('return vim.fn.mode()=="i" and not AgentLayout.state().start')
  rpc('nvim_input', 'X')
  wait('return vim.api.nvim_get_current_buf()==original and vim.api.nvim_get_current_line()=="X" and vim.bo.modified')
  lua('assert(AgentLayout.state().tabs and not AgentUI.render():find("Saved") and vim.v.errmsg=="",vim.v.errmsg)')
  lua('AgentLayout.files()')
  wait('return AgentLayout.state().kind=="files"')
  rpc('nvim_ui_try_resize',35,10)
  wait('local s=AgentLayout.state();return s.navigation and not s.tabs and s.nav_controls[1].label=="← Back"')
  local row=lua('local s=AgentLayout.state();return vim.api.nvim_win_get_position(s.navigation)[1]+s.nav_padding+1')
  for _,phase in ipairs({'press','release'}) do rpc('nvim_input_mouse','left',phase,'',0,row,2) end
  wait('return vim.api.nvim_get_current_buf()==original and vim.bo.modified and vim.api.nvim_get_current_line()=="X"')
  lua('vim.api.nvim_set_current_win(AgentLayout.state().tabs);AgentLayout.refresh_focus();assert(vim.v.errmsg=="",vim.v.errmsg)')
end)
pcall(vim.rpcnotify, child, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 1000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS mobile project start, module gesture, picker return and first character')
