local root=vim.fn.tempname(); vim.fn.mkdir(root..'/very/deep/nested/project/source/module','p')
root=vim.uv.fs_realpath(root)
local relative='very/deep/nested/project/source/module/long-file-name.txt'
local function git(...)
  local args={'git','-C',root}; vim.list_extend(args,{...})
  local r=vim.system(args,{text=true}):wait(); assert(r.code==0,r.stderr)
  return vim.trim(r.stdout)
end
local lines={}; for i=1,240 do lines[i]=('line %03d original content'):format(i) end
vim.fn.writefile(lines,root..'/'..relative)
git('init','-qb','main');git('add','.')
git('-c','user.name=Layout check','-c','user.email=check@example.invalid','-c','commit.gpgsign=false','commit','-qm','base')
local base=git('rev-parse','HEAD')
git('checkout','-qb','feature'); lines[120]='line 120 committed feature'
for i=40,220,5 do lines[i]=('line %03d committed feature'):format(i) end
vim.fn.writefile(lines,root..'/'..relative);git('add','.')
git('-c','user.name=Layout check','-c','user.email=check@example.invalid','-c','commit.gpgsign=false','commit','-qm','feature')
lines[160]='line 160 uncommitted change'; vim.fn.writefile(lines,root..'/'..relative)
local child=vim.fn.jobstart({vim.v.progpath,'--embed','--headless','-i','NONE','--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})"},
  {rpc=true,cwd=root,env={NVIM_UI='desktop'}})
local pid=vim.fn.jobpid(child);local timer=vim.uv.new_timer()
timer:start(30000,0,function() vim.uv.kill(pid,15) end)
local function rpc(method,...) return vim.rpcrequest(child,method,...) end
local function lua(code,...) return rpc('nvim_exec_lua',code,{...}) end
local function wait(code,...)
  local args={...}; assert(vim.wait(5000,function()
    local v=lua(code,unpack(args));return v~=vim.NIL and v
  end,20),code)
end
local function ready()
  wait([[local v=require('diffview.lib').get_current_view()
    return v and v.cur_entry and not v.nulled and v.cur_layout.a:is_file_open() and v.cur_layout.b:is_file_open()]])
end
local function set_mode(mode)
  local point=lua([[vim.cmd.redraw();local text=vim.api.nvim_eval_statusline(AgentUI.render(),{maxwidth=vim.o.columns}).str
    local first=assert(text:find('%[ .- %]'),text)
    return {vim.o.lines-vim.o.cmdheight-1,vim.fn.strdisplaywidth(text:sub(1,first-1))+2}]])
  rpc('nvim_input_mouse','left','press','',0,point[1],point[2]);vim.wait(30,function()return false end)
  rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Layout'")
  point=lua([[local p=AgentLayout.popup;local wanted=...
    for index,e in ipairs(p.entries) do if e.label:gsub(' ✓$',''):lower()==wanted then
      local row=p.picker.list:idx2row((index-1)*p.card_height+2)
      local pos=vim.fn.screenpos(p.picker.list.win.win,row,3);return {pos.row-1,pos.col-1}
    end end;error('layout mode missing')]],mode)
  rpc('nvim_input_mouse','left','press','',0,point[1],point[2]);vim.wait(30,function()return false end)
  rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
  wait('return AgentLayout.popup==nil')
end
local function position()
  lua([[local v=require('diffview.lib').get_current_view()
    for _,key in ipairs({'a','b'}) do vim.api.nvim_win_call(v.cur_layout[key].id,function()
      vim.wo.foldenable=false
      vim.fn.winrestview({lnum=120,col=5,topline=100})
    end) end
    vim.api.nvim_set_current_win(v.cur_layout.b.id)]])
end
local function views()
  return lua([[local v=require('diffview.lib').get_current_view();local result={}
    for _,key in ipairs({'a','b'}) do result[key]=vim.api.nvim_win_call(v.cur_layout[key].id,vim.fn.winsaveview) end
    return result]])
end
local function same_views(expected)
  local ok=pcall(wait,[[local expected=...; local v=require('diffview.lib').get_current_view()
    if not v or not v.cur_layout then return false end
    for _,key in ipairs({'a','b'}) do
      if not v.cur_layout[key] or not v.cur_layout[key]:is_file_open() then return false end
      local actual=vim.api.nvim_win_call(v.cur_layout[key].id,vim.fn.winsaveview)
      -- scrollbind can align one extra source line when stacked windows change height.
      if actual.lnum~=expected[key].lnum or actual.col~=expected[key].col or math.abs(actual.topline-expected[key].topline)>1 then return false end
    end;return true]],expected)
  assert(ok,'view state changed: '..vim.inspect({expected=expected,actual=views()}))
end
local ok,err=pcall(function()
  rpc('nvim_ui_attach',240,60,{rgb=true})
  lua('AgentUI.open_file(...,true);AgentUI.compare_branches()',root..'/'..relative)
  wait('return AgentLayout.popup and AgentLayout.popup.picker.list:count()>0')
  lua([[local p=AgentLayout.popup
    for i,e in ipairs(p.entries) do if e.label=='main · local' then AgentLayout.select_menu((i-1)*p.card_height+2);return end end
    error('main branch missing')]])
  ready()
  lua([[AgentUI.show_activity()
    for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype=='agent-activity' then
        vim.api.nvim_win_call(win,function() vim.cmd('wincmd L') end);break
      end
    end
    AgentUI.layout()]])
  ready()
  wait([[for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype=='agent-activity' then return vim.api.nvim_win_get_position(win)[2]==0 end
  end;return false]])
  local border=lua([[local v=require('diffview.lib').get_current_view();local win=v.panel.winid
    local pos=vim.api.nvim_win_get_position(win);return {row=pos[1]+8,col=pos[2]+vim.api.nvim_win_get_width(win),width=vim.api.nvim_win_get_width(win)}]])
  rpc('nvim_input_mouse','left','press','',0,border.row,border.col)
  vim.wait(30,function() return false end)
  rpc('nvim_input_mouse','left','drag','',0,border.row,border.col+35)
  rpc('nvim_input_mouse','left','release','',0,border.row,border.col+35)
  wait('return vim.api.nvim_win_get_width(require("diffview.lib").get_current_view().panel.winid)>=...',border.width+30)
  local width=lua('return vim.api.nvim_win_get_width(require("diffview.lib").get_current_view().panel.winid)')
  lua('AgentUI.diff_columns()');ready();position()
  local expected=views()
  lua('AgentUI.layout()')
  ready();same_views(expected)
  assert(lua('return vim.api.nvim_win_get_width(require("diffview.lib").get_current_view().panel.winid)')==width,'mode switch reset panel width')
  set_mode('mobile')
  wait("return AgentLayout.state() and AgentLayout.state().kind=='compare'")
  wait([[local text=table.concat(vim.api.nvim_buf_get_lines(AgentLayout.state().patch,0,-1,false),'\n')
    return text:find('+line 120 committed feature',1,true) and not text:find('line 160 uncommitted',1,true)]])
  set_mode('desktop')
  ready();same_views(expected)
  assert(lua('return require("diffview.lib").get_current_view().cur_entry.path')==relative,'layout switch lost selected file')
  wait([[local v=require('diffview.lib').get_current_view();local rail
    for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.bo[vim.api.nvim_win_get_buf(win)].filetype=='agent-activity' then rail=win end
    end
    return rail and vim.api.nvim_win_get_position(rail)[2]==0
      and vim.api.nvim_win_get_position(v.panel.winid)[2]>0]])
  assert(lua('return vim.api.nvim_win_get_width(require("diffview.lib").get_current_view().panel.winid)')==width,'mobile roundtrip reset panel width')
  lua('AgentUI.inline_diff()')
  wait('return AgentUI.inline_picker and vim.api.nvim_buf_line_count(AgentUI.inline_picker.preview.win.buf)>100')
  lua([[local win=AgentUI.inline_picker.preview.win.win
    vim.api.nvim_win_call(win,function() vim.fn.winrestview({lnum=80,col=2,topline=60}) end)]])
  lua('AgentUI.diff_columns()');ready()
  lua('AgentUI.inline_diff()')
  wait([[local p=AgentUI.inline_picker;if not p then return false end
    local v=vim.api.nvim_win_call(p.preview.win.win,vim.fn.winsaveview);return v.lnum==80 and v.topline==60]])
  set_mode('mobile')
  wait([[local s=AgentLayout.state();return s and s.kind=='compare' and vim.api.nvim_buf_line_count(s.patch)>100]])
  wait([[local s=AgentLayout.state();local v=vim.api.nvim_win_call(s.win,vim.fn.winsaveview);return v.lnum==80 and v.topline==60]])
  set_mode('desktop')
  wait([[local p=AgentUI.inline_picker;if not p then return false end
    local v=vim.api.nvim_win_call(p.preview.win.win,vim.fn.winsaveview);return v.lnum==80 and v.topline==60]])
  lua('AgentUI.back()')
  lua([[require('neo-tree.command').execute({action='focus',source='filesystem',position='left',dir=...,reveal_file=select(2,...)})]],root,root..'/'..relative)
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(vim.api.nvim_get_current_win())
    return s and s.tree and s.tree:get_node() and s.tree:get_node():get_id()==...]],root..'/'..relative)
  set_mode('mobile')
  wait([[local m=AgentLayout.state();if not m or m.kind~='files' then return false end
    local s=require('neo-tree.sources.manager').get_state_for_window(m.win)
    return s and s.tree and s.path==... and s.tree:get_node() and s.tree:get_node():get_id()==select(2,...)]],root,root..'/'..relative)
  set_mode('desktop')
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(vim.api.nvim_get_current_win())
    return s and s.tree and s.path==... and s.tree:get_node() and s.tree:get_node():get_id()==select(2,...)]],root,root..'/'..relative)
  lua('AgentUI.editor();AgentUI.history()');ready()
  lua([[local v=require('diffview.lib').get_current_view()
    for _,f in ipairs(v.panel:list_files()) do if f.layout.b.file.rev.commit==... then v:set_file(f,false);return end end
    error('base commit missing in history')]],base)
  wait([[local v=require('diffview.lib').get_current_view();return v.cur_entry.layout.b.file.rev.commit==...]],base)
  set_mode('mobile')
  wait([[local s=AgentLayout.state();local v=require('comparison_source').adapter().snapshot()
    return s and s.kind=='history' and v and v.comparison.kind=='history'
      and v.comparison.right.commit==...]],base)
  set_mode('desktop');ready()
  wait([[return require('diffview.lib').get_current_view().cur_entry.layout.b.file.rev.commit==...]],base)
end)
if not ok then pcall(function()print(lua([[return vim.inspect({mode=vim.fn.mode(),columns=vim.o.columns,lines=vim.o.lines,cmdheight=vim.o.cmdheight,
  wins=vim.fn.getwininfo(),messages=vim.api.nvim_exec2('messages',{output=true}).output})]]))end)end
pcall(rpc,'nvim_command','qa!');vim.fn.jobstop(child);timer:stop();timer:close();vim.fn.delete(root,'rf')
if not ok then error(err) end
print('PASS: mouse-resizable Changes panel, diff views, selected branch/file and Desktop/Mobile roundtrip')
