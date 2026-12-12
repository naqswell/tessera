local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'alpha text', 'second line' }, root .. '/alpha.txt')
vim.fn.writefile({ 'BETA_UNIQUE' }, root .. '/beta.txt')
vim.fn.mkdir(root .. '/folder', 'p')
vim.fn.writefile({ 'nested' }, root .. '/folder/длинное-имя-файла-文件-изображение.txt')
vim.fn.writefile({ '# Markdown', '', 'text' }, root .. '/preview.md')
vim.fn.writefile({ '%!PS', '/Helvetica findfont 24 scalefont setfont',
  '72 700 moveto (Page one) show showpage', '72 700 moveto (Page two) show showpage' }, root .. '/pages.ps')
assert(vim.system({ 'gs', '-q', '-dBATCH', '-dNOPAUSE', '-sDEVICE=pdfwrite', '-sOutputFile=' .. root .. '/pages.pdf', root .. '/pages.ps' }):wait().code == 0)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait(); assert(result.code == 0, result.stderr)
end
git('init', '-q'); git('add', '.')
git('-c', 'user.name=UI check', '-c', 'user.email=check@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher = false end })",
}, { rpc = true, cwd = root, env = { NVIM_UI = 'auto', REX_SERVER = 'test' } })
local timeout = vim.uv.new_timer()
timeout:start(45000, 0, vim.schedule_wrap(function()
  local pid = vim.fn.jobpid(child)
  if pid > 0 then vim.uv.kill(pid, 9) end
end))
local function request(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...)
  local ok, result = pcall(request, 'nvim_exec_lua', code, { ... })
  if not ok then error(code .. '\n' .. tostring(result)) end
  return result
end
local function wait(code, ...)
  local args, result = { ... }
  assert(vim.wait(8000, function() result = lua(code, unpack(args)); return result ~= vim.NIL and result end, 20), code)
  return result
end
local function click(win, line, col)
  local pos = request('nvim_win_get_position', win)
  local pad = lua([[local w=...; local b=vim.api.nvim_win_get_config(w).border
    return { top=type(b)=='table' and b[2]~='' and 1 or 0, left=type(b)=='table' and b[8]~='' and 1 or 0,
      header=vim.fn.getwininfo(w)[1].winbar }]], win)
  local row = pos[1] + pad.top + (line > 0 and line - 1 + pad.header or 0)
  local column = pos[2] + pad.left + col - 1
  if line > 0 then
    local point = lua('local w,l,c=...; return vim.fn.screenpos(w,l,vim.fn.virtcol2col(w,l,c))', win, line, col)
    assert(point.row > 0, 'clicked row is not visible: ' .. vim.inspect({win=win,line=line,point=point}))
    row, column = point.row - 1, point.col - 1
  end
  request('nvim_input_mouse', 'left', 'press', '', 0, row, column)
  vim.wait(40, function() return false end)
  request('nvim_input_mouse', 'left', 'release', '', 0, row, column)
end
local choose
local function header(label, row)
  if label=='Back' then label='Editor' end
  if label=='Files' and lua("return AgentLayout.state().kind=='files'") then return end
  local pos=lua([[local label=...; local s=AgentLayout.state()
    for _,c in ipairs(s.tab_controls or {}) do if label=='Files' and c.key=='files' then return {s.tabs,c.first} end end
    for _,c in ipairs(s.tab_controls or {}) do if label=='Editor' and c.editor==s.kind then return {s.tabs,c.last} end end
    for _,c in ipairs(s.controls or {}) do if c.label==label or c.label=='Search text' and label=='Search' or c.label=='Code' and label=='Editor' then return {s.toolbar,c.first} end end
    for _,c in ipairs(s.nav_controls or {}) do
      if c.label==label or c.key=='editor' and label=='Editor' then return {s.navigation,c.first,(s.nav_padding or 0)+2} end
    end
    if label=='More' then
      for _,c in ipairs(s.tab_controls or {}) do if c.menu then return {s.tabs,c.first} end end
      if s.more_first then return {s.status,s.more_first,s.status_height} end
    end
    return false]],label)
  if pos then click(pos[1],math.min(row or pos[3] or 2,lua('return vim.api.nvim_win_get_height(...)',pos[1])),pos[2]); return end
  assert(label~='More','no visible entry to More')
  header('More')
  choose(label=='Search' and 'Search project' or label=='Term' and 'Terminal' or label)
end
local function menu_header(label, row)
  local target=lua([[
    local win=AgentLayout.popup.picker.layout.root.win
    vim.cmd.redraw()
    local key=({Back='menu_back',Next='menu_next',Close='dismiss',File='section_file',General='section_general'})[...]
    for _,c in ipairs(AgentLayout.popup.controls) do if c.key==key then return {win,c.first,c.row or 1} end end
    error('Missing header button')
  ]],label)
  click(target[1],row or target[3]+1,target[2])
end
choose = function(query, part)
  wait("return AgentLayout.popup and vim.fn.mode() == 'n'")
  local index = lua([[
    local query,part=...; local p=AgentLayout.popup
    for index,entry in ipairs(p.entries) do
      local label=entry.label:gsub('^• ', ''):gsub(' ●$', ''):gsub(' %(%d+%)$','')
      if label==query then
        local action=entry.action; vim.g.mobile_test_action=nil
        entry.action=function() vim.g.mobile_test_action=label; action() end
        return (index-1)*3+part
      end
    end
    return false
  ]], query, part or 2)
  if not index and lua('return AgentLayout.popup.section=="file"') then
    menu_header('General')
    wait('return AgentLayout.popup and AgentLayout.popup.section=="general"')
    choose(query,part); return
  end
  assert(index,'Missing menu item: '..query)
  local target
  for _=1,20 do
    target=lua([[
      local p=AgentLayout.popup.picker
      local row=p.list:idx2row(...)
      if row<1 or row>p.list:height() then return false end
      return {p.list.win.win,row}
    ]],index)
    if target then break end
    menu_header('Next')
    vim.wait(30,function() return false end)
  end
  assert(target,'menu item is not visible: ' .. query)
  click(target[1], target[2], 3)
  wait('return vim.g.mobile_test_action == ...', query)
end
local function close_menu()
  menu_header('Close')
  wait('return AgentLayout.popup == nil')
end
local function leave_files()
  local target=lua([[local s=AgentLayout.state();for _,c in ipairs(s.controls or {}) do
    if c.key=='files' then return {s.toolbar,c.first,2} end end
    for _,c in ipairs(s.nav_controls or {}) do if c.key=='files' then return {s.navigation,c.first,s.nav_padding+2} end end;return false]])
  if target then click(target[1],target[3],target[2])
  else header('More');menu_header('General');choose('Files') end
  wait("return AgentLayout.state().kind=='editor'")
end
local function navigation()
  assert(lua([[local s=AgentLayout.state();local nav=s.nav_controls
    for _,c in ipairs(s.controls or {}) do if c.key=='editor' or c.key=='parent' then return false end end
    return nav and #nav==(s.kind=='terminal' and 2 or 1) and vim.api.nvim_win_get_position(s.navigation)[1]+s.nav_padding==vim.o.lines-vim.o.cmdheight-4
      and ((s.kind=='files' and nav[1].key=='parent' and nav[1].first==10)
        or (s.kind=='terminal' and nav[1].key=='editor' and nav[1].first==1 and nav[1].last==8
          and nav[2].key=='diff' and nav[2].last==vim.o.columns))
  ]]),'navigation shifted or leaked into the action toolbar')
end
local function tab_button(buf, close, row)
  local target=lua([[local buf,close=...; local s=AgentLayout.state()
    for _,c in ipairs(s.tab_controls) do
      if c.buf==buf and not c.back and (c.close==true)==close then return {s.tabs,c.first} end
    end
    error('Tab is not visible')]],buf,close)
  click(target[1],row or 2,target[2])
end
local function open_layout()
  local target=lua([[vim.cmd.redraw()
    local text=vim.api.nvim_eval_statusline(AgentUI.render(),{maxwidth=vim.o.columns}).str
    local first=AgentLayout.active() and AgentLayout.state().layout_first
    if not first then first=assert(text:find('%[ .- %]'),text);first=vim.fn.strdisplaywidth(text:sub(1,first-1))+1 end
    return {vim.o.lines-vim.o.cmdheight-1,first+1}
  ]])
  request('nvim_input_mouse','left','press','',0,target[1],target[2])
  request('nvim_input_mouse','left','release','',0,target[1],target[2])
  wait('return AgentLayout.popup and AgentLayout.popup.layout_menu')
  local fits=vim.wait(8000,function() return lua('local p=AgentLayout.popup.picker; return p.list:height()>=p.list:count()') end,20)
  assert(fits,'Layout choices require scrolling: '..lua([[local p=AgentLayout.popup.picker; return vim.inspect({
    mode=AgentLayout.mode,mobile=AgentLayout.active(),lines=vim.o.lines,cmdheight=vim.o.cmdheight,
    tabline=vim.o.showtabline,height=p.list:height(),count=p.list:count(),root=vim.api.nvim_win_get_config(p.layout.root.win)})]]))
end
local function choose_layout(index)
  local target=lua([[local p=AgentLayout.popup.picker; local size=AgentLayout.popup.card_height
    return {p.list.win.win,p.list:idx2row((...-1)*size+1)}]],index)
  click(target[1],target[2],3)
  wait('return AgentLayout.popup==nil')
end
local function screen(name)
  if not vim.env.NVIM_MOBILE_SCREEN_DIR then return end
  local lines = lua([[
    vim.cmd.redraw()
    local lines={}
    for row=1,vim.o.lines do
      local text={}
      for col=1,vim.o.columns do text[#text+1]=vim.fn.screenstring(row,col) end
      lines[#lines+1]=table.concat(text)
    end
    return lines
  ]])
  vim.fn.mkdir(vim.env.NVIM_MOBILE_SCREEN_DIR, 'p')
  vim.fn.writefile(lines, vim.env.NVIM_MOBILE_SCREEN_DIR .. '/' .. name .. '.txt')
end
local ok, err = pcall(function()
  request('nvim_ui_attach', 120, 40, { rgb = true })
  lua([[
    _G.test_clipboard={''}
    local function copy(lines) _G.test_clipboard=lines end
    local function paste() return {_G.test_clipboard,'v'} end
    vim.g.clipboard={name='UI test',copy={['+']=copy,['*']=copy},paste={['+']=paste,['*']=paste},cache_enabled=0}
    vim.g.loaded_clipboard_provider=nil; vim.cmd('runtime autoload/provider/clipboard.vim')
    require('vim.ui.clipboard.osc52').copy=function() return function(lines) vim.g.test_osc52=table.concat(lines,'\n') end end
  ]])
  lua('AgentUI.show_tree()')
  local alpha = lua('return AgentUI.open_file(..., true)', root .. '/alpha.txt')
  lua("vim.api.nvim_buf_set_lines(0, 0, 1, false, {'unsaved alpha'}); vim.api.nvim_win_set_cursor(0, {2,3})")
  assert(lua('return AgentUI.copy_full_path()')==root..'/alpha.txt','desktop full path is wrong')
  assert(lua("return vim.fn.getreg('+')")==root..'/alpha.txt','desktop copy did not reach the clipboard')
  local tree = lua("return require('neo-tree.sources.manager').get_state('filesystem').winid")
  request('nvim_ui_try_resize', 60, 24)
  wait('return AgentLayout.active() and AgentLayout.state() and vim.api.nvim_win_get_width(AgentLayout.state().win) == 60')
  assert(lua('return vim.api.nvim_win_is_valid(...)', tree), 'desktop Explorer was destroyed')
  assert(lua('return vim.api.nvim_win_get_buf(AgentLayout.state().win)', alpha) == alpha)
  lua("vim.cmd('lcd /')")
  assert(lua('return AgentUI.file_directory()')==root,'Files ignored the current file directory')
  local blank=lua('local b=vim.api.nvim_create_buf(true,false); AgentUI.buffer(b); return b')
  assert(lua('return AgentUI.file_directory()==vim.uv.os_homedir()'),'Files defaults to filesystem root without a file')
  lua('local a,b=...; AgentUI.buffer(a); vim.api.nvim_buf_delete(b,{force=true})',alpha,blank)
  lua('vim.cmd.lcd(...)',root)
  assert(lua('return vim.o.showtabline==0 and vim.api.nvim_win_get_height(AgentLayout.state().tabs)==3'),'mobile tabs are not enlarged')
  local temporary=lua('return AgentUI.open_file(...,true)',root .. '/beta.txt')
  assert(lua([[for _,c in ipairs(AgentLayout.state().tab_controls) do
    if c.buf==... and c.close then return c.last-c.first+1>=6 end end; return false]],temporary),'tab close button is too small')
  tab_button(alpha,false,3)
  wait('return vim.api.nvim_get_current_buf()==...',alpha)
  tab_button(temporary,true,1)
  wait('return not vim.bo[...].buflisted',temporary)
  assert(lua('return vim.bo[...].modified',alpha),'closing another tab lost unsaved changes')
  local command_height=lua('return vim.o.cmdheight')
  tab_button(alpha,true,3)
  wait('return AgentLayout.popup and AgentLayout.popup.title=="Unsaved: alpha.txt"')
  request('nvim_input','<Esc>')
  wait('return not AgentLayout.popup and vim.bo[...].buflisted and vim.bo[...].modified',alpha)
  assert(lua('return vim.o.cmdheight')==command_height,'closing a dirty tab changed the command area height')
  assert(command_height==1,'command area expanded before the dirty-tab check')
  assert(lua('return #AgentUI.closed_files')==1,'cancelled close was added to closed history')
  header('More')
  assert(lua("local p=AgentLayout.popup; return p.section=='file' and p.entries[1].label=='Save' and p.entries[2].label=='Copy full path' and p.entries[3].label=='Copy relative path'"),'File actions are not separated or ordered')
  choose('Copy relative path')
  assert(lua("return vim.fn.getreg('+')")=='alpha.txt','relative path does not use the project root')
  assert(lua('return vim.g.test_osc52')=='alpha.txt','path was not sent to the viewing terminal clipboard')
  header('More'); menu_header('General')
  assert(lua("for _,e in ipairs(AgentLayout.popup.entries) do if e.label=='Save' or e.label:find('Copy .*path') then return false end end; return true"),'General mixes in file actions')
  close_menu()
  header('More'); choose('Reopen closed file')
  wait("return vim.api.nvim_buf_get_name(0):match('beta.txt$') ~= nil")
  tab_button(lua('return vim.api.nvim_get_current_buf()'),true,3)
  lua('AgentUI.buffer(...)',alpha)
  screen('editor-60x24')
  assert(lua('return vim.api.nvim_win_get_height(AgentLayout.state().toolbar)') == 3, 'toolbar buttons are not three rows tall')
  for _,width in ipairs({40,60,67,80}) do
    request('nvim_ui_try_resize',width,24)
    wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==...',width)
    assert(lua([[local s=AgentLayout.state(); local lines=vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(s.toolbar),0,-1,false)
    for _,line in ipairs(lines) do assert(vim.fn.strdisplaywidth(line)==vim.o.columns, 'icons changed toolbar width') end
    for _,c in ipairs(s.controls) do
      local card=''
      for _,line in ipairs(lines) do card=card..vim.fn.strcharpart(line,c.first-1,c.last-c.first+1) end
      local icon=AgentLayout.icon(c.label)
      if icon then assert(card:find(icon,1,true), 'button has no visible icon: '..c.label) end
      assert(card:find(c.label,1,true), 'icon replaced button text: '..c.label)
    end; return true]]), 'button icons or labels are missing at '..width..' columns')
  end
  request('nvim_ui_try_resize',60,24)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==60')
  local toolbar_pos = lua('return vim.api.nvim_win_get_position(AgentLayout.state().toolbar)')
  local save_col = lua([[local s=AgentLayout.state()
    assert(s.controls[1].label=='Changes' and s.controls[2].label=='Edit' and s.controls[3].label=='Save' and s.controls[#s.controls].first==51)
    return s.controls[3].first]])
  for _,phase in ipairs({'press','drag','release'}) do
    request('nvim_input_mouse','left',phase,'',0,toolbar_pos[1]+1,save_col+(phase=='drag' and 1 or 0))
  end
  assert(lua('return vim.bo[...].modified and not AgentLayout.toolbar_press', alpha),'drag saved the file')
  header('Changes')
  wait("return AgentLayout.state().kind=='working' and not AgentLayout.popup")
  header('Back')
  wait([[return AgentLayout.state().kind=='editor' and vim.api.nvim_get_current_buf()==...
    and vim.bo.modified and vim.api.nvim_buf_get_lines(0,0,1,false)[1]=='unsaved alpha']],alpha)
  for _, direction in ipairs({ 'up', 'down', 'left', 'right' }) do
    request('nvim_input_mouse','wheel',direction,'',0,toolbar_pos[1]+1,toolbar_pos[2]+3)
  end
  assert(lua('local view=vim.api.nvim_win_call(AgentLayout.state().toolbar,vim.fn.winsaveview); return view.topline==1 and view.leftcol==0'), 'scroll moved toolbar buttons')
  lua('AgentUI.files()')
  wait("return vim.bo[vim.api.nvim_win_get_buf(AgentLayout.state().win)].filetype == 'neo-tree'")
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.tree and s.tree:get_node(...) ~= nil", root .. '/beta.txt')
  assert(lua([[local s=AgentLayout.state();local c=s.controls;local nav=s.nav_controls
    return s.tab_controls[1].editor=='files' and s.tab_controls[1].first==1
      and s.tab_controls[2].label=='≡' and s.tab_controls[3].key=='files' and #nav==1 and nav[1].key=='parent'
      and not vim.tbl_contains(vim.tbl_map(function(v)return v.key end,c),'files')
      and not vim.tbl_contains(vim.tbl_map(function(v)return v.key end,c),'parent')]]), 'navigation is mixed into file actions')
  navigation()
  lua([[local m=AgentLayout.state(); local s=require('neo-tree.sources.manager').get_state_for_window(m.win)
    require('neo-tree.ui.renderer').focus_node(s,...,true)
    vim.api.nvim_win_call(m.win,function() vim.cmd('normal! zt') end)]],root)
  local files_pos=lua('return vim.api.nvim_win_get_position(AgentLayout.state().win)')
  local files_top=lua("return vim.fn.line('w0',AgentLayout.state().win)")
  request('nvim_input_mouse','wheel','down','',0,files_pos[1]+4,files_pos[2]+5)
  wait("return vim.fn.line('w0',AgentLayout.state().win)==...",files_top+3)
  request('nvim_input_mouse','wheel','up','',0,files_pos[1]+4,files_pos[2]+5)
  wait("return vim.fn.line('w0',AgentLayout.state().win)==...",files_top)
  for _, width in ipairs({12,14,16,17,18,20,21,22,24,30,32,39,40,60}) do
    request('nvim_ui_try_resize',width,24)
    wait('return vim.api.nvim_win_get_width(AgentLayout.state().toolbar)==...',width)
    assert(lua([[local s=AgentLayout.state(); local c=s.nav_controls[1]
      local row=(s.nav_padding or 0)+1
      local line=vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(s.navigation),row,row+1,false)[1]
      return #s.nav_controls==1 and c.key=='parent' and c.last-c.first+1>=4 and line:find('Up',1,true)~=nil
        and not line:find('Editor',1,true) and not line:find('Code',1,true)
        and vim.fn.strdisplaywidth(line)<=vim.o.columns and c.first==math.min(8,math.floor(vim.o.columns/2))+2
        and vim.api.nvim_win_get_position(s.navigation)[1]+row==vim.o.lines-vim.o.cmdheight-3
    ]]),'Up is squeezed, moved or duplicated by Editor at '..width..' columns')
    if width==17 then
      screen('files-back-17x24')
      header('More'); wait('return AgentLayout.popup ~= nil')
      assert(lua([[local s=AgentLayout.state()
        for _,e in ipairs(AgentLayout.popup.entries) do if e.label=='Parent folder' then return false end end
        return #s.nav_controls==1 and s.nav_controls[1].key=='parent']]),'Up is mixed into the action menu or missing from navigation')
      close_menu()
      local nav=lua('local s=AgentLayout.state();return {s.navigation,(s.nav_padding or 0)+2}')
      click(nav[1],nav[2],1)
      assert(lua("return AgentLayout.state().kind=='files'"),'removed Editor still has a click target')
      leave_files()
      lua('AgentUI.files()')
      wait("return AgentLayout.state().kind=='files' and vim.bo.filetype=='neo-tree'")
    end
  end
  assert(lua([[
    local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    local _,first,last=s.tree:get_node(...)
    if last-first~=2 then return false end
    for row=first,last do
      local node=s.tree:get_node(row)
      if node:get_id()~=(...) then return false end
    end
    return true
  ]], root .. '/beta.txt'), 'file card rows do not all resolve to the same file')
  local folder_row=lua("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); local _,line=s.tree:get_node(...); return line",root .. '/folder')
  click(lua('return AgentLayout.state().win'),folder_row+2,3)
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); local _,line=s.tree:get_node(...); return line ~= nil",root .. '/folder/длинное-имя-файла-文件-изображение.txt')
  lua([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    require('neo-tree.ui.renderer').focus_node(s,...,true)
    require('neo-tree.sources.filesystem.commands').set_root(s)]],root .. '/folder')
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.path==...",root .. '/folder')
  request('nvim_ui_try_resize',40,12)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().win)==40')
  assert(lua([[local s=AgentLayout.state();return not s.toolbar and #s.nav_controls==3 and s.nav_controls[3].key=='diff'
    and s.nav_controls[1].key=='files' and s.nav_controls[2].key=='parent']]),'compact Files lost its toggle or brought back Editor')
  assert(lua([[for _,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do
    if vim.fn.strdisplaywidth(line)>40 then return false end end; return true]]),'file cards overflow a narrow screen')
  screen('files-40x12')
  header('Changes')
  wait("return AgentLayout.state().kind=='working' and not AgentLayout.popup")
  header('Back')
  wait([[local s=AgentLayout.state();local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    return s.kind=='files' and t and t.path==... and not s.restore_files]],root..'/folder')
  assert(lua([[local s=AgentLayout.state(); local t=require('neo-tree.sources.manager').get_state_for_window(s.win)
    local top=vim.fn.line('w0',s.win); local _,first=t.tree:get_node(top)
    return s.tabs==nil and vim.api.nvim_win_get_height(s.win)%3==0 and top==first]]),'Files shows a partial card or wastes space on tabs')
  lua([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    require('neo-tree.ui.renderer').focus_node(s,...,true)]],root .. '/folder/длинное-имя-файла-文件-изображение.txt')
  header('More'); choose('Copy full path')
  assert(lua("return vim.fn.getreg('+')")==root..'/folder/длинное-имя-файла-文件-изображение.txt','Files copied the editor path instead of the selected file')
  header('More'); choose('Copy relative path')
  assert(lua("return vim.fn.getreg('+')")=='folder/длинное-имя-файла-文件-изображение.txt','Unicode relative path was changed')
  leave_files()
  lua('AgentUI.files()')
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.path==...",root..'/folder')
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    local ok,node=pcall(function() return s and s.tree and s.tree:get_node() end); return ok and node and node:get_id()==...]],root .. '/folder/длинное-имя-файла-文件-изображение.txt')
  header('More'); choose('Project root')
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.path==...",root)
  lua('AgentLayout.files(...)',root..'/folder')
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.path==...",root..'/folder')
  header('Up',3)
  wait("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); return s and s.path==...",root)
  assert(lua([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    local node,first=s.tree:get_node(); return node:get_id()==... and vim.fn.line('w0',s.winid)==first]],root),
    'Up did not show and select the parent folder at the top')
  assert(lua("return AgentLayout.state().kind=='files'"),'Up left the file browser')
  request('nvim_ui_try_resize',60,24)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().win)==60')
  -- Window resize precedes Neo-tree's scheduled card render and cursor restore.
  wait([[local m=AgentLayout.state(); local s=require('neo-tree.sources.manager').get_state_for_window(m.win)
    return s and s.tree and s.tree.agent_mobile_width==60 and not m.parent_target and not m.restore_files
      and s.tree:get_node(...)~=nil]],root .. '/alpha.txt')
  lua([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    assert(require('neo-tree.ui.renderer').focus_node(s,...,true),'alpha is not ready for keyboard navigation')]],root .. '/alpha.txt')
  request('nvim_input','j')
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    local ok,node=pcall(function() return s and s.tree and s.tree:get_node() end); return ok and node and node:get_id()==...]],root .. '/beta.txt')
  assert(lua([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    return #vim.api.nvim_buf_get_extmarks(s.bufnr,vim.api.nvim_create_namespace('AgentMobileTree'),0,-1,{})==3]]),'selected card is not highlighted on all three rows')
  screen('files-60x24')
  local row = lua("local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win); local _,line=s.tree:get_node(...); return line", root .. '/beta.txt')
  click(lua('return AgentLayout.state().win'), row+2, 60)
  wait("return vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(AgentLayout.state().win)):match('beta.txt$') ~= nil")
  assert(lua('return vim.bo[...].modified', alpha), 'unsaved editor buffer lost')
  header('Search')
  wait('return AgentUI.active_picker ~= nil')
  wait("return vim.fn.mode() == 'i'")
  request('nvim_input', 'BETA_UNIQUE')
  wait("return vim.api.nvim_buf_get_lines(AgentUI.active_picker.prompt,0,1,false)[1]:match('BETA_UNIQUE$') ~= nil")
  request('nvim_ui_try_resize', 40, 12)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().win) == 40')
  wait("return AgentUI.active_picker and AgentUI.active_picker.picker:get_selection() ~= nil")
  assert(lua("return vim.api.nvim_buf_get_lines(AgentUI.active_picker.prompt,0,1,false)[1]:match('BETA_UNIQUE$') ~= nil"), 'resize discarded query')
  screen('search-40x12')
  assert(lua([[local p=AgentUI.active_picker
    return vim.api.nvim_win_get_width(p.title_win)+vim.api.nvim_win_get_width(p.close_win)==vim.o.columns
      and vim.api.nvim_win_get_position(p.title_win)[2]==0]]),'picker exposed part of the underlying tabs')
  request('nvim_input', '<CR>')
  wait('return AgentUI.active_picker == nil')
  lua("vim.api.nvim_buf_set_lines(0,0,1,false,{'BETA_UNIQUE saved'})")
  header('Save')
  wait("return vim.fn.readfile(...)[1] == 'BETA_UNIQUE saved'", root .. '/beta.txt')
  header('More')
  wait("return AgentLayout.popup and vim.fn.mode() == 'n'")
  assert(lua('return not AgentLayout.popup.picker.input.win:valid() and not AgentLayout.popup.picker.preview.win:valid()'), 'menu shows input or preview')
  request('nvim_input_mouse','left','press','',0,9,2)
  vim.wait(40,function() return false end)
  request('nvim_input_mouse','left','release','',0,9,2)
  wait('return AgentLayout.popup == nil')
  assert(lua("return vim.fn.mode()=='n'"),'outside tap activated the file behind the popup')
  wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.w[w].agent_mobile_menu then return false end end; return true")
  request('nvim_input','<Esc>')
  wait("return vim.fn.mode() == 'n'")
  header('More'); screen('more-40x12'); choose('Usage')
  assert(lua('return AgentLayout.popup.picker.list:height() % 3 == 0'), 'menu cuts a button in half')
  menu_header('Back',3)
  wait('return AgentLayout.popup and AgentLayout.popup.back == nil')
  request('nvim_ui_try_resize',60,16)
  wait('return vim.api.nvim_win_get_width(AgentLayout.popup.win) == 60')
  request('nvim_ui_try_resize',40,12)
  wait('return vim.api.nvim_win_get_width(AgentLayout.popup.win) == 40')
  request('nvim_ui_try_resize',120,40)
  wait('return AgentLayout.active() and AgentLayout.popup and vim.api.nvim_win_get_width(AgentLayout.popup.win) == 64')
  close_menu()
  wait('return not AgentLayout.active()')
  request('nvim_ui_try_resize',40,12)
  wait('return AgentLayout.active()')
  local chrome_before=lua([[local s=AgentLayout.state(); return {tabs=s.tabs,tab=vim.api.nvim_win_get_config(s.tabs),
    main=vim.api.nvim_win_get_config(s.win),cmd=vim.o.cmdheight}]])
  header('More'); choose('Copy full path')
  wait('return AgentLayout.popup==nil')
  vim.wait(80,function() return false end)
  assert(lua([[local before=...; local s=AgentLayout.state()
    return s.tabs==before.tabs and vim.api.nvim_win_is_valid(s.tabs) and vim.o.cmdheight==before.cmd
      and vim.api.nvim_win_get_config(s.tabs).height==before.tab.height and vim.api.nvim_win_get_config(s.tabs).row==before.tab.row
      and vim.api.nvim_win_get_config(s.win).height==before.main.height]],chrome_before),'copying the full path hid or resized the tab bar')
  header('More')
  choose('Open files',1)
  choose('alpha.txt',3)
  wait('return vim.api.nvim_win_get_buf(AgentLayout.state().win) == ...', alpha)
  header('Term')
  wait("return vim.bo.buftype == 'terminal' and vim.fn.mode() == 't'")
  navigation()
  local job = lua('return vim.b.terminal_job_id')
  request('nvim_input', "printf 'MOBILE_TERM_OK\\n'<CR>")
  wait("return vim.tbl_contains(vim.api.nvim_buf_get_lines(AgentUI.terminal_buf,0,-1,false),'MOBILE_TERM_OK')")
  screen('terminal-40x12')
  header('Changes')
  wait("return AgentLayout.state().kind=='working' and not AgentLayout.popup")
  header('Back')
  wait("return AgentLayout.state().kind=='terminal' and vim.fn.mode()=='t' and vim.b.terminal_job_id==...",job)
  lua("vim.fn.setreg('+', 'printf TOUCH_PASTE_OK')")
  header('More'); choose('Paste')
  wait("return vim.fn.mode()=='t'")
  assert(lua("return not vim.tbl_contains(vim.api.nvim_buf_get_lines(AgentUI.terminal_buf,0,-1,false),'TOUCH_PASTE_OK')"),'Paste executed text without Enter')
  request('nvim_input','<CR>')
  wait([[return table.concat(vim.api.nvim_buf_get_lines(AgentUI.terminal_buf,0,-1,false),'\n'):find('TOUCH_PASTE_OK',1,true)~=nil]])
  request('nvim_input','sleep 60<CR>')
  header('More'); choose('Stop command')
  wait("return vim.fn.mode()=='t'")
  request('nvim_input',"printf 'TOUCH_INTERRUPT_OK\\n'<CR>")
  wait("return vim.tbl_contains(vim.api.nvim_buf_get_lines(AgentUI.terminal_buf,0,-1,false),'TOUCH_INTERRUPT_OK')")
  header('More'); choose('Find file')
  wait("return AgentUI.active_picker and vim.fn.mode() == 'i'")
  wait('return AgentUI.active_picker and AgentUI.active_picker.close_win~=nil')
  assert(lua([[local w=AgentUI.active_picker.close_win;local p=vim.api.nvim_win_get_position(w)
    local text=table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w),0,-1,false),'\n')
    return p[1]==0 and p[2]==vim.o.columns-9 and vim.api.nvim_win_get_width(w)==9
      and vim.api.nvim_win_get_height(w)==3 and text:find('Close',1,true) and text:find('×',1,true)
      and not text:find('Find files',1,true)]]),'Find close button differs from the standard compact framed control')
  click(lua('return AgentUI.active_picker.close_win'),1,3)
  wait("return AgentUI.active_picker == nil and AgentLayout.state().kind == 'terminal' and vim.fn.mode() == 't'")
  header('More'); close_menu()
  wait("return vim.fn.mode() == 't'")
  open_layout(); choose_layout(1)
  wait("return AgentLayout.state().kind=='terminal' and vim.fn.mode()=='t'")
  header('Back',3)
  wait("return AgentLayout.state().kind == 'editor'")
  lua('AgentUI.terminal()')
  wait("return vim.fn.mode() == 't'")
  assert(lua('return vim.b.terminal_job_id') == job, 'terminal process restarted')
  request('nvim_ui_try_resize', 120, 40)
  wait('return not AgentLayout.active()')
  assert(lua('return vim.api.nvim_win_get_width(...)', tree) == 32, 'desktop Explorer size not restored')
  assert(lua('return vim.bo[...].modified', alpha), 'unsaved changes lost on desktop return')
  lua('AgentUI.editor()')
  lua('AgentUI.files()')
  wait('return not vim.api.nvim_win_is_valid(...)', tree)
  lua("vim.cmd('UIMode mobile')")
  wait('return AgentLayout.active()')
  lua("vim.cmd('UIMode desktop')")
  wait('return not AgentLayout.active()')
  assert(lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='neo-tree' then return false end end; return true"), 'hidden desktop Explorer reopened')
  lua("vim.cmd('UIMode auto')")
  for _, size in ipairs({ {30,10}, {32,12}, {40,12}, {60,16}, {80,24}, {100,20}, {120,40} }) do
    request('nvim_ui_try_resize', size[1], size[2])
    wait('return vim.o.columns == ...', size[1])
    vim.wait(80, function() return false end)
    if lua('return AgentLayout.active()') then
      assert(lua('return vim.api.nvim_win_get_width(AgentLayout.state().win)') == size[1])
      assert(lua('local s=AgentLayout.state(); return AgentLayout.chrome(s).toolbar==0 and s.toolbar==nil or s.toolbar and vim.api.nvim_win_get_height(s.toolbar)==3'))
      assert(lua('return vim.api.nvim_win_get_height(AgentLayout.state().tabs)') == (size[2]<11 and 2 or 3))
      if size[1]==40 and size[2]==12 then assert(lua('local s=AgentLayout.state(); local c=AgentLayout.chrome(s); return s.toolbar==nil and vim.api.nvim_win_get_height(s.win)==vim.o.lines-vim.o.cmdheight-1-c.tabs'),'compact editor wastes content height') end
      assert(lua('local s=AgentLayout.state(); if not s.toolbar then return true end; for _,line in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(s.toolbar),0,-1,false)) do if vim.fn.strdisplaywidth(line) > vim.o.columns then return false end end; return true'), 'toolbar buttons overflow')
      screen('matrix-' .. size[1] .. 'x' .. size[2])
    end
  end
  request('nvim_ui_try_resize',40,12)
  wait('return AgentLayout.active()')
  open_layout(); screen('layout-40x12'); choose_layout(3)
  wait('return AgentLayout.mode=="desktop" and not AgentLayout.active()')
  assert(lua('return vim.o.showtabline==2'),'desktop tabline was not restored')
  open_layout(); choose_layout(2)
  wait('return AgentLayout.mode=="mobile" and AgentLayout.active()')
  request('nvim_ui_try_resize',30,10)
  wait('return vim.o.lines==10')
  open_layout(); screen('layout-30x10'); choose_layout(1)
  wait('return AgentLayout.mode=="auto" and AgentLayout.active()')
  lua([[local ids={}
    for index=1,8 do
      local b=vim.api.nvim_create_buf(true,false)
      vim.api.nvim_buf_set_name(b,'phone-tab-'..index..'.txt'); ids[#ids+1]=b
    end
    vim.g.mobile_tab_ids=ids; AgentUI.buffer(ids[#ids])]])
  wait('return AgentLayout.state().tabs_first>1')
  local last=lua('return vim.g.mobile_tab_ids[8]')
  assert(lua('return AgentLayout.state().tab_controls[1].switcher==true'),'compact header does not open the file switcher')
  local previous=lua('local s=AgentLayout.state(); return {s.tabs,s.tab_controls[1].first}')
  click(previous[1],1,previous[2])
  wait('return AgentLayout.popup~=nil')
  close_menu()
  assert(lua('return vim.api.nvim_get_current_buf()==...',last),'opening the file switcher changed the current file')
  screen('tabs-paged-30x10')
  lua('for _,b in ipairs(vim.g.mobile_tab_ids) do vim.api.nvim_buf_delete(b,{force=true}) end; AgentUI.buffer(...)',alpha)
  request('nvim_ui_try_resize',80,24)
  wait('return vim.o.columns==80 and AgentLayout.active()')
  lua([[local root=...; local ids={}
    for _,dir in ipairs({'left','right'}) do local b=vim.api.nvim_create_buf(true,false)
      vim.api.nvim_buf_set_name(b,root..'/'..dir..'/index.ts'); ids[#ids+1]=b end
    vim.g.same_name_ids=ids; AgentUI.buffer(ids[2])]],root)
  assert(lua([[local s=AgentLayout.state(); local line=vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(s.tabs),1,2,false)[1]
    return line:find('left',1,true) and line:find('right',1,true)]]),'duplicate tab names do not show their folders')
  assert(lua([[local text=AgentLayout.short_name('phone-file-7.txt',10); return vim.fn.strdisplaywidth(text)<=10 and text:match('%.txt$')~=nil]]),'tab shortening loses the extension')
  lua('for _,b in ipairs(vim.g.same_name_ids) do vim.api.nvim_buf_delete(b,{force=true}) end; AgentUI.buffer(...)',alpha)
  lua([[local previous=vim.o.cmdheight; vim.o.cmdheight=18; local s=AgentLayout.state(); s.show_tools=true
    local c=AgentLayout.chrome(s); assert(c.top+c.height<=vim.o.lines-vim.o.cmdheight-1)
    s.show_tools=false; vim.o.cmdheight=previous]])
  lua('AgentUI.editor()')
  request('nvim_input', 'i')
  wait("return vim.fn.mode() == 'i'")
  request('nvim_ui_try_resize', 60, 24)
  wait("return AgentLayout.active() and vim.fn.mode() == 'i'")
  request('nvim_ui_try_resize', 120, 40)
  wait("return not AgentLayout.active() and vim.fn.mode() == 'i'")
  request('nvim_input', '<Esc>')
  wait("return vim.fn.mode() == 'n'")
  lua("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].buftype=='terminal' then vim.api.nvim_win_hide(w) end end; AgentUI.terminal()")
  wait("return vim.bo.buftype == 'terminal' and vim.fn.mode() == 't'")
  request('nvim_ui_try_resize', 60, 24)
  wait("return AgentLayout.active() and AgentLayout.state().kind == 'terminal' and vim.fn.mode() == 't'")
  assert(lua('return vim.b.terminal_job_id') == job)
  assert(lua([[local s=AgentLayout.state()
    return s.tabs_lines[2]:find('Terminal')~=nil and s.tabs_lines[2]:find('←')~=nil
      and not s.tabs_lines[2]:find('×') and not s.navigation]]),'terminal exposes hidden file tabs')
  header('Back')
  wait("return AgentLayout.state().kind=='editor' and vim.api.nvim_get_current_buf()==...",alpha)
  header('Search')
  wait("return AgentUI.active_picker and vim.fn.mode() == 'i'")
  request('nvim_input', 'BETA_UNIQUE')
  wait("return vim.api.nvim_buf_get_lines(AgentUI.active_picker.prompt,0,1,false)[1]:match('BETA_UNIQUE$') ~= nil")
  request('nvim_ui_try_resize', 120, 40)
  vim.wait(150, function() return false end)
  assert(lua("return AgentUI.active_picker and vim.fn.mode() == 'i' and vim.api.nvim_buf_get_lines(AgentUI.active_picker.prompt,0,1,false)[1]:match('BETA_UNIQUE$') ~= nil"), 'desktop return closed active search')
  local close = lua('return AgentUI.active_picker.close_win')
  click(close, 1, 3)
  wait('return not AgentLayout.active() and AgentUI.active_picker == nil')
  request('nvim_ui_try_resize', 60, 24)
  wait('return AgentLayout.active()')
  header('Files'); wait("return AgentLayout.state().kind == 'files'")
  wait([[local s=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
    if not (s and s.tree) then return false end
    local _,first,last=s.tree:get_node(...); return first and last and last-first==2]],root .. '/beta.txt')
  local selected = lua('return vim.api.nvim_win_get_cursor(AgentLayout.state().win)')
  header('Search'); wait('return AgentUI.active_picker ~= nil')
  click(lua('return AgentUI.active_picker.close_win'),1,3)
  wait("return AgentUI.active_picker == nil and AgentLayout.state().kind == 'files' and vim.bo.filetype == 'neo-tree'")
  assert(vim.deep_equal(lua('return vim.api.nvim_win_get_cursor(AgentLayout.state().win)'),selected),'cancel moved Files selection')
  header('More'); wait('return AgentLayout.popup ~= nil')
  local labels = lua('local t={}; for _,e in ipairs(AgentLayout.popup.entries) do t[#t+1]=e.label end; return t')
  assert(vim.tbl_contains(labels, 'New folder') and vim.tbl_contains(labels, 'Rename') and not vim.tbl_contains(labels, 'Save'), 'Files actions missing or misleading')
  choose('New folder')
  wait("return vim.bo.filetype == 'neo-tree-popup' and vim.fn.mode() == 'i'")
  request('nvim_input', 'touch-folder')
  local function dialog_button(submit)
    local d=wait([[local d=require('mobile_dialog').current
      if d and vim.api.nvim_get_current_win()==d.win then return {d.buttons,d.submit,d.split} end]])
    click(d[1],2,submit=='clear' and d[3]+2 or submit and d[2]+1 or 2)
    if submit~='clear' then wait("return not require('mobile_dialog').current") end
  end
  dialog_button(true)
  wait('return vim.fn.isdirectory(...) == 1', root .. '/touch-folder')
  local function select_path(path)
    wait([[local t=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
      return t and t.tree and t.tree:get_node(...)~=nil]],path)
    lua([[local t=require('neo-tree.sources.manager').get_state_for_window(AgentLayout.state().win)
      assert(require('neo-tree.ui.renderer').focus_node(t,...,true))]],path)
  end
  select_path(root..'/beta.txt')
  header('More'); choose('New file in folder')
  wait("return vim.bo.filetype=='neo-tree-popup' and vim.fn.mode()=='i'")
  request('nvim_input','touch-file.txt')
  dialog_button(true)
  wait('return vim.fn.filereadable(...)==1',root..'/touch-file.txt')
  select_path(root..'/touch-file.txt')
  header('More'); choose('Rename')
  wait("return vim.fn.mode()=='i' and vim.api.nvim_get_current_line()=='touch-file.txt'")
  dialog_button('clear')
  wait("return vim.api.nvim_get_current_line()==''")
  request('nvim_input','новый.txt')
  dialog_button(true)
  wait('return vim.fn.filereadable(...)==1',root..'/новый.txt')
  assert(vim.fn.filereadable(root..'/touch-file.txt')==0)
  select_path(root..'/новый.txt')
  header('More'); choose('Delete')
  dialog_button(false)
  assert(vim.fn.filereadable(root..'/новый.txt')==1)
  lua([[dirty=vim.fn.bufadd(...);vim.fn.bufload(dirty)
    vim.api.nvim_buf_set_lines(dirty,0,-1,false,{'keep this'})]],root..'/новый.txt')
  header('More'); choose('Delete')
  dialog_button(true)
  wait("return AgentLayout.state().notice=='Save or close edited files first'")
  assert(vim.fn.filereadable(root..'/новый.txt')==1 and lua("return vim.bo[dirty].modified and vim.api.nvim_buf_get_lines(dirty,0,1,false)[1]=='keep this'"))
  lua("vim.api.nvim_buf_delete(dirty,{force=true})")
  header('More'); choose('Delete')
  dialog_button(true)
  wait('return vim.fn.filereadable(...)==0',root..'/новый.txt')
  assert(not request('nvim_get_mode').blocking, 'Delete left a hit-enter prompt')
  lua('AgentUI.editor(); AgentUI.diff()')
  wait([[return AgentLayout.state().kind == 'working' and table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\n'):find('BETA_UNIQUE saved',1,true) ~= nil]])
  assert(lua('return not vim.bo.modifiable'), 'mobile diff is writable')
  header('More'); wait('return AgentLayout.popup ~= nil')
  assert(lua([[local s=AgentLayout.state()
    for _,e in ipairs(AgentLayout.popup.entries) do
      if e.label=='Save' or e.label=='Close file' or e.label:match('^Copy .*path') then return false end
    end
    return s.tabs_lines[2]:find('Working changes')~=nil and s.tabs_lines[2]:find('←')~=nil
      and not s.tabs_lines[2]:find('×')]]), 'diff exposes hidden file actions')
  choose('← Back')
  wait("return AgentLayout.state().kind=='editor'")
  lua('AgentUI.open_file(...,true)', root .. '/pages.pdf')
  wait('return vim.b.media_pdf and vim.b.media_pdf.pages == 2')
  header('More')
  choose('PDF: Next page (1/2)')
  wait('return vim.b.media_pdf.page == 2')
  wait('return not vim.bo.modified')
  assert(lua("for _,c in ipairs(AgentLayout.state().controls or {}) do if c.key=='save' then return false end end; return true"),'media has misleading editor controls')
  header('More'); choose('Close file')
  wait("return AgentLayout.state().kind == 'editor' and not vim.api.nvim_buf_get_name(0):match('pages.pdf$')")
  lua('AgentUI.open_file(...,true)', root .. '/preview.md')
  wait("return require('render-markdown').get(vim.api.nvim_get_current_buf())")
  header('More'); choose('Markdown: Preview / Source')
  wait("return not require('render-markdown').get(vim.api.nvim_get_current_buf())")
  assert(lua('return vim.v.errmsg') == '', lua('return vim.v.errmsg'))
  pcall(request, 'nvim_command', 'qa!'); vim.fn.jobstop(child)
  child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '--cmd',
    "lua vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher = false end })", '.' },
    { rpc = true, cwd = root, env = { NVIM_UI = 'mobile', REX_SERVER = 'test' } })
  request('nvim_ui_attach', 40, 12, { rgb = true })
  wait('return AgentLayout.active() and AgentLayout.state() ~= nil')
  -- Directory startup leaves E31 even in desktop; check new errors from transitions.
  lua("vim.v.errmsg = ''")
  assert(lua('return vim.api.nvim_win_get_width(AgentLayout.state().win)') == 40)
  header('Files')
  wait("return AgentLayout.state().kind == 'files' and vim.bo.filetype == 'neo-tree'")
  request('nvim_ui_try_resize', 120, 40)
  lua("vim.cmd('UIMode auto')")
  wait('return not AgentLayout.active()')
  wait("for _,w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype=='neo-tree' then return true end end; return false")
  assert(lua('return vim.v.errmsg') == '', lua('return vim.v.errmsg'))
end)
if not ok then pcall(function()
  screen('failure')
  print(lua([[return vim.inspect({mode=vim.fn.mode(),win=vim.api.nvim_get_current_win(),ft=vim.bo.filetype,
    job=vim.b.terminal_job_id and vim.fn.jobwait({vim.b.terminal_job_id},0),
    kind=AgentLayout.state() and AgentLayout.state().kind,action=vim.g.mobile_test_action,name=vim.api.nvim_buf_get_name(0),saved=AgentLayout.state() and vim.api.nvim_buf_get_name(AgentLayout.state().buf),
    files=AgentLayout.state() and AgentLayout.state().files,restore=AgentLayout.state() and AgentLayout.state().restore_files,
    prompt=AgentUI.active_picker and vim.api.nvim_buf_get_lines(AgentUI.active_picker.prompt,0,-1,false),
    messages=vim.api.nvim_exec2('messages',{output=true}).output})]]))
end) end
pcall(request, 'nvim_command', 'qa!'); vim.fn.jobstop(child)
timeout:stop(); timeout:close(); vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS: large tabs and close buttons, paging, quick Layout, visible Up, responsive menus, save, media, persistent terminal and desktop restore')
