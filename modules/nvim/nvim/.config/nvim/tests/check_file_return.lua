local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/folder', 'p'); root = vim.uv.fs_realpath(root)
assert(vim.system({ 'git', 'init', '-q', root }):wait().code==0)
vim.fn.writefile({ 'KEEP' }, root .. '/keep.txt')
for i = 1, 24 do vim.fn.writefile({ 'FILE ' .. i }, ('%s/folder/item-%02d.txt'):format(root, i)) end
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})",
}, { rpc = true, cwd = root, env = { NVIM_UI = 'mobile' } })
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(8000, function() local value=lua(code,unpack(args));return value~=vim.NIL and value end,20),code)
end
local function click(win, line, col)
  local point=lua([[vim.cmd.redraw();local w,l,c=...;local p=vim.fn.screenpos(w,l,vim.fn.virtcol2col(w,l,c));assert(p.row>0);return {p.row-1,p.col-1}]],win,line,col)
  -- Keep press/release atomic: a delayed tree_selection can shift cards between them.
  rpc('nvim_input_mouse','left','press','',0,point[1],point[2])
  rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
end
local function close(buf)
  if lua('local s=AgentLayout.state();return s.buf==... and s.file_returns[s.buf]~=nil',buf) then
    local more=lua([[local s=AgentLayout.state()
      for _,c in ipairs(s.controls) do if c.key=='more' then return {s.toolbar,2,c.first} end end
      error('Missing More')]])
    click(unpack(more))
    wait('return AgentLayout.popup and AgentLayout.popup.win~=nil')
    local point=lua([[local p=AgentLayout.popup
      for i,e in ipairs(p.entries) do if e.label=='Close file' then
        local idx=(i-1)*p.card_height+2
        p.picker.list:move(idx,true,true)
        p.picker.list:update()
        return {p.win,p.picker.list:idx2row(idx),3}
      end end; error('Missing Close file')]])
    click(unpack(point))
    return
  end
  local point=lua([[local s=AgentLayout.state();for _,c in ipairs(s.tab_controls or {}) do
    if c.buf==... and c.close then return {s.tabs,2,c.first} end end;error('No close button')]],buf)
  click(unpack(point))
end
local target = root .. '/folder/item-20.txt'
assert(vim.system({'git','-C',root,'add','keep.txt'}):wait().code==0)
vim.fn.writefile({'WORKTREE_ONLY'},root..'/keep.txt')
local function open_from_files()
  lua("if AgentLayout.state().kind~='files' then AgentUI.files() end")
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return s.kind=='files' and t and t.tree and t.tree:get_node(...)~=nil]],target)
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local _,first,last=t.tree:get_node(...);return last-first==2]],target)
  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    require('neo-tree.ui.renderer').focus_node(t,...,true)]],target)
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return t.tree:get_node():get_id()==...]],target)
  local point=lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    -- Let focus/scroll callbacks settle, then pin the target card to the top.
    vim.wait(80,function()return false end)
    vim.api.nvim_win_call(s.win,function()vim.cmd('normal! zt')end)
    vim.wait(80,function()return false end)
    local _,row=t.tree:get_node(...);return {s.win,row+1,4}]],target)
  click(unpack(point))
  wait("local s=AgentLayout.state();return s.kind=='editor' and vim.api.nvim_buf_get_name(s.buf)==...",target)
  return lua('return AgentLayout.state().buf')
end
local function returned()
  wait([[local s=AgentLayout.state();if s.kind~='files' or s.restore_files then return false end
    local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return t and t.tree and t.tree:get_node():get_id()==...]],target)
  lua([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    assert(t.path==...,'Files returned to another directory')
    assert(t.tree:get_node():get_id()==select(2,...),'Files lost selection')
    assert((t.tree:get_node(vim.fn.line('w0',s.win))):get_id()==s.files.top,'Files lost scroll position')]],root .. '/folder',target)
end
local ok,err=pcall(function()
  rpc('nvim_ui_attach',60,24,{rgb=true});lua('vim.o.mousetime=1')
  local keep=lua('return AgentUI.open_file(...,true)',root .. '/keep.txt')
  lua('AgentLayout.files(...)',root .. '/folder')
  wait("return AgentLayout.state().kind=='files'")
  lua('AgentUI.editor()')
  local buf=open_from_files()
  local back=lua([[local s=AgentLayout.state();for _,c in ipairs(s.tab_controls) do
    if c.buf==s.buf and c.back then
      assert(c.first==1 and not c.close and c.back==s.file_returns[s.buf])
      return {s.tabs,2,c.first}
    end end;error('No Back button')]])
  click(unpack(back));returned()
  assert(lua('return vim.bo[...].buflisted',buf),'Back closed the file')
  for _,width in ipairs({35,49,70,80,120,60}) do
    rpc('nvim_ui_try_resize',width,24)
    wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==...',width)
    local point=lua([[local s=AgentLayout.state();local c=s.controls[1]
      assert(c.key=='diff' and c.first==1 and c.last==11 and s.toolbar_lines[2]:find('Changes',1,true))
      local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
      before_top=t.tree:get_node(vim.fn.line('w0',s.win)):get_id()
      return {s.toolbar,2,4}]])
    click(unpack(point))
    wait([[local s=AgentLayout.state();return s.kind=='working' and not AgentLayout.popup
      and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)):find('+WORKTREE_ONLY',1,true)~=nil]])
    if width==70 then
      click(lua('return AgentLayout.state().toolbar'),2,4)
      wait([[local s=AgentLayout.state();return s.kind=='staged'
        and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)):find('+KEEP',1,true)~=nil]])
    end
    click(lua('return AgentLayout.state().tabs'),2,width)
    returned()
    lua([[assert(AgentLayout.state().files.top==before_top,'Changes lost Files scroll')]])
  end
  click(lua('return AgentLayout.state().tabs'),2,60)
  wait("return AgentLayout.state().kind=='editor' and vim.api.nvim_get_current_buf()==...",buf)
  close(buf);returned()
  buf=open_from_files()
  lua("AgentLayout.set_mode('desktop');AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.active() and AgentLayout.state().kind=='editor'")
  close(buf);returned()
  buf=open_from_files();close(keep)
  assert(lua("return AgentLayout.state().kind=='editor' and AgentLayout.state().buf==...",buf),'closing a background tab changed the view')
  lua("vim.api.nvim_buf_set_lines(...,0,1,false,{'UNSAVED'})",buf)
  close(buf)
  local function confirm()
    wait("return AgentLayout.popup and AgentLayout.popup.title=='Unsaved: item-20.txt'")
    return lua([[local p=AgentLayout.popup
      assert(p.entries[1].label=='Keep editing' and p.entries[2].label=='Discard changes and close')
      return p.win]])
  end
  click(confirm(),2,3)
  wait("return not AgentLayout.popup and AgentLayout.state().kind=='editor' and vim.bo[...].buflisted and vim.bo[...].modified",buf)
  close(buf)
  local dialog=confirm()
  lua("vim.api.nvim_buf_set_lines(...,0,1,false,{'NEWER'})",buf)
  click(dialog,5,3)
  wait("return not AgentLayout.popup and vim.bo[...].modified and vim.api.nvim_get_current_line()=='NEWER'",buf)
  close(buf);click(confirm(),5,3);returned()
  assert(vim.fn.readfile(target)[1]=='FILE 20')
  lua('AgentUI.editor();AgentUI.open_file(...,true)',root .. '/keep.txt')
  close(lua('return AgentLayout.state().buf'))
  assert(lua("return AgentLayout.state().kind=='editor'"),'closing a file opened outside Files changed the view')
end)
if not ok then pcall(function()print(vim.inspect(lua([[local s=AgentLayout.state();return {kind=s.kind,buf=s.buf,returns=s.file_returns,
  files=s.files,restore=s.restore_files,ft=vim.bo.filetype,messages=vim.api.nvim_exec2('messages',{output=true}).output}]])))end)end
pcall(rpc,'nvim_command','qa!');vim.fn.jobstop(child);vim.fn.delete(root,'rf')
if not ok then error(err)end
print('PASS: mobile file close returns to Files with directory/selection/scroll, background and cancelled closes keep the editor')
