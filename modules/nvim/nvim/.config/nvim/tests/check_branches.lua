local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = vim.uv.fs_realpath(root)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
local function commit(message)
  git('add', '.')
  git('-c', 'user.name=Branch check', '-c', 'user.email=check@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '-qm', message)
end
git('init', '-qb', 'main')
local nested, directory = {}, 'src'
for level = 1, 5 do
  directory = directory .. '/level' .. level
  vim.fn.mkdir(root .. '/' .. directory, 'p')
  nested[#nested + 1] = directory .. '/sibling.txt'
end
local deepest = directory .. '/leaf.txt'
nested[#nested + 1] = deepest
for _, path in ipairs(nested) do vim.fn.writefile({ 'BASE_NESTED' }, root .. '/' .. path) end
vim.fn.writefile({ 'BASE' }, root .. '/sample.txt')
vim.fn.writefile({ 'BASE_SECOND' }, root .. '/second.txt'); commit('base')
local base = git('rev-parse', 'HEAD')
git('update-ref', 'refs/remotes/origin/main', base)
git('symbolic-ref', 'refs/remotes/origin/HEAD', 'refs/remotes/origin/main')
git('checkout', '-qb', 'feature')
for _, path in ipairs(nested) do vim.fn.writefile({ 'FEATURE_NESTED' }, root .. '/' .. path) end
vim.fn.writefile({ 'FEATURE' }, root .. '/sample.txt')
vim.fn.writefile({ 'FEATURE_SECOND' }, root .. '/second.txt'); commit('feature')
local head = git('rev-parse', 'HEAD')
git('branch', 'identical')
vim.fn.writefile({ 'DIRTY_IGNORE' }, root .. '/sample.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})",
}, { rpc = true, cwd = root, env = { NVIM_UI = 'auto' } })
local timer = vim.uv.new_timer()
local child_pid = vim.fn.jobpid(child)
timer:start(30000, 0, function() vim.uv.kill(child_pid, 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(5000, function()
    local value = lua(code, unpack(args)); return value ~= vim.NIL and value
  end, 20), code)
end
local function click(win, line, col)
  local point = lua([[local win,line,col=...; vim.cmd.redraw()
    local pos=vim.fn.screenpos(win,line,vim.fn.virtcol2col(win,line,col))
    assert(pos.row>0); return {pos.row-1,pos.col-1}]], win, line, col)
  rpc('nvim_input_mouse', 'left', 'press', '', 0, point[1], point[2])
  vim.wait(40, function() return false end)
  rpc('nvim_input_mouse', 'left', 'release', '', 0, point[1], point[2])
end
local function control(key)
  local point = lua([[local p=AgentLayout.popup
    for _,c in ipairs(p.controls) do if c.key==... then return {p.header_win,(c.row or 1)+1,c.first+1} end end
    error('No menu control: '..(...))]], key)
  click(unpack(point))
end
local function choose(label)
  wait('return AgentLayout.popup and AgentLayout.popup.picker.list:count()>0')
  for _ = 1, 20 do
    local point = lua([[local p=AgentLayout.popup; local wanted=...
      for i,e in ipairs(p.entries) do if e.label==wanted then
        local row=p.picker.list:idx2row((i-1)*p.card_height+math.ceil(p.card_height/2))
        if row>=1 and row<=p.picker.list:height() then return {p.picker.list.win.win,row,3} end
        return false
      end end; error('No menu item: '..wanted)]], label)
    if point then click(unpack(point)); return end
    control('menu_next')
    vim.wait(30, function() return false end)
  end
  error('Menu item never became visible: ' .. label)
end
local function toolbar(key)
  local point = lua([[local s=AgentLayout.state()
    for _,c in ipairs(s.tab_controls or {}) do if ...=='editor' and c.editor==s.kind then return {s.tabs,2,c.last} end end
    for _,c in ipairs(s.controls) do if c.key==... then return {s.toolbar,2,c.first+1} end end
    for _,c in ipairs(s.nav_controls or {}) do if c.key==... then return {s.navigation,(s.nav_padding or 0)+2,c.first+1} end end
    error('No toolbar control: '..(...))]], key)
  click(unpack(point))
end
local function tree_indent(path, step)
  wait([[vim.cmd.redraw(); local path,step=...; local p=require('diffview.lib').get_current_view().panel;local matches=false
    p.components.comp:deep_some(function(c) if c.name=='file' and c.context.path==path and c.lstart>=0 then
      local row=c.lstart+1;local line=vim.api.nvim_buf_get_lines(p.bufid,row-1,row,false)[1]
      local indent=assert(line:match('^..( +)'));local name=c.context.basename
      local namecol=assert(line:find(name,1,true));local screenrow=vim.fn.screenpos(p.winid,row,namecol).row
      local pos=vim.api.nvim_win_get_position(p.winid);local screen=''
      for x=1,vim.api.nvim_win_get_width(p.winid) do screen=screen..vim.fn.screenstring(screenrow,pos[2]+x) end
      local first=screen:find(name,1,true)
      matches=first and first-1==2+#indent/2*step;return true
    end end);return matches]],path,step)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/sample.txt')
  -- Open the native Git scope, then select the branch with a real mouse click.
  lua('AgentUI.change_mode()')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Compare changes'")
  choose('Branch · editor')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Compare feature with branch'")
  assert(lua([[local labels={}; for _,e in ipairs(AgentLayout.popup.entries) do labels[e.label]=true end
    return labels['main · local'] and labels['origin/main · remote'] and not labels['feature · local']
      and not labels['origin/HEAD · remote'] ]]), 'branch list includes aliases/current branch or misses remote branches')
  choose('main · local')
  wait([[local v=require('diffview.lib').get_current_view()
    return v and v.cur_layout and v.cur_layout.a.file and v.cur_layout.b.file
      and v.cur_layout.a.file.bufnr and v.cur_layout.b.file.bufnr
      and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='FEATURE']])
  wait([[local v=require('diffview.lib').get_current_view()
    return #vim.api.nvim_buf_get_extmarks(v.panel.bufid,vim.api.nvim_create_namespace('AgentChangesSeparators'),0,-1,{})>0]])
  tree_indent(deepest,1)
  lua("vim.api.nvim_win_set_width(require('diffview.lib').get_current_view().panel.winid,64)")
  tree_indent(deepest,2)
  lua("vim.api.nvim_win_set_width(require('diffview.lib').get_current_view().panel.winid,32)")
  tree_indent(deepest,1)
  local folder=lua([[local p=require('diffview.lib').get_current_view().panel;local result
    p.components.comp:deep_some(function(c) if c.name=='directory' then
      result={p.winid,c.components[1].lstart+1,4}; return true end end);return assert(result)]])
  click(unpack(folder))
  wait([[local p=require('diffview.lib').get_current_view().panel;local collapsed
    p.components.comp:deep_some(function(c) if c.name=='directory' then collapsed=c.context.collapsed;return true end end)
    return collapsed]])
  click(unpack(folder))
  assert(lua([[local p=require('diffview.lib').get_current_view().panel;local collapsed
    p.components.comp:deep_some(function(c) if c.name=='directory' then collapsed=c.context.collapsed;return true end end)
    return collapsed]]),'double click toggled the folder twice')
  tree_indent('sample.txt',2)
  -- A second deliberate single click expands the folder again.
  vim.wait(550,function() return false end)
  click(unpack(folder))
  wait([[local p=require('diffview.lib').get_current_view().panel;local expanded
    p.components.comp:deep_some(function(c) if c.name=='directory' then expanded=not c.context.collapsed;return true end end)
    return expanded]])
  tree_indent(deepest,1)
  local native_second=lua([[local v=require('diffview.lib').get_current_view();local row
    v.panel.components.comp:deep_some(function(comp)
      if comp.name=='file' and comp.context.path=='second.txt' then row=comp.lstart+1;return true end
    end);return {v.panel.winid,assert(row),3}]])
  click(unpack(native_second))
  wait("return require('diffview.lib').get_current_view().cur_entry.path=='second.txt'")
  lua([[local v=require('diffview.lib').get_current_view()
    for _,f in v.files:iter() do if f.path=='sample.txt' then v:set_file(f,false);return end end]])
  wait([[local v=require('diffview.lib').get_current_view();return v.cur_entry.path=='sample.txt'
    and v.cur_layout.b:is_file_open() and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='FEATURE']])
  lua([[local base,head=...; local v=require('diffview.lib').get_current_view()
    assert(v.left.commit==base and v.right.commit==head, 'wrong branch comparison endpoints')
    local function text(side) return table.concat(vim.api.nvim_buf_get_lines(v.cur_layout[side].file.bufnr,0,-1,false),'\n') end
    assert(text('a')=='BASE' and text('b')=='FEATURE', 'branch diff included uncommitted changes')]], base, head)
  local function diff_button(label)
    lua("vim.v.errmsg=''")
    local col = lua([[local text=vim.api.nvim_eval_statusline(AgentUI.tabline(),{use_tabline=true,maxwidth=vim.o.columns}).str
      local first=assert(text:find(...,1,true),text); return vim.fn.strdisplaywidth(text:sub(1,first-1))]], label)
    rpc('nvim_input_mouse', 'left', 'press', '', 0, 0, col+2)
    vim.wait(40, function() return false end)
    rpc('nvim_input_mouse', 'left', 'release', '', 0, 0, col+2)
    local mode=rpc('nvim_get_mode')
    if mode.mode:sub(1,1)=='r' then rpc('nvim_input', '<CR>') end
    lua("assert(vim.v.errmsg=='',vim.v.errmsg)")
  end
  wait("return require('diffview.lib').get_current_view().cur_layout.name=='diff2_horizontal'")
  diff_button('[ ≡ Inline ]')
  wait('return AgentUI.inline_picker and AgentUI.inline_picker.list:count()>0')
  wait([[local p=AgentUI.inline_picker
    return #vim.api.nvim_buf_get_extmarks(p.list.win.buf,vim.api.nvim_create_namespace('AgentChangesSeparators'),0,-1,{})>0]])
  wait([[local p=AgentUI.inline_picker; local text=table.concat(vim.api.nvim_buf_get_lines(p.preview.win.buf,0,-1,false),'\n')
    return text:find('-BASE',1,true) and text:find('+FEATURE',1,true)]])
  assert(lua([[local p=AgentUI.inline_picker
    local text=table.concat(vim.api.nvim_buf_get_lines(p.preview.win.buf,0,-1,false),'\n')
    return not text:find('DIRTY_IGNORE',1,true) and not vim.bo[p.preview.win.buf].modifiable]]), 'inline comparison includes local edits or is writable')
  local second=lua([[local p=AgentUI.inline_picker
    for index=1,p.list:count() do if p.list:get(index).file=='second.txt' then
      return {p.list.win.win,p.list:idx2row(index),3}
    end end; error('second file missing from inline list')]])
  click(unpack(second))
  wait([[local p=AgentUI.inline_picker; return table.concat(vim.api.nvim_buf_get_lines(p.preview.win.buf,0,-1,false),'\n'):find('+FEATURE_SECOND',1,true)~=nil]])
  local function inline_button(label)
    local point=lua([[local win=AgentUI.inline_picker.preview.win.win
      local text=vim.api.nvim_eval_statusline(vim.wo[win].winbar,{winid=win,use_winbar=true,maxwidth=vim.api.nvim_win_get_width(win)}).str
      local first=assert(text:find(...,1,true),text)
      local pos=vim.api.nvim_win_get_position(win)
      return {pos[1],pos[2]+vim.fn.strdisplaywidth(text:sub(1,first-1))+2}]],label)
    rpc('nvim_input_mouse','left','press','',0,point[1],point[2])
    vim.wait(40,function() return false end)
    rpc('nvim_input_mouse','left','release','',0,point[1],point[2])
    local mode=rpc('nvim_get_mode')
    if mode.mode:sub(1,1)=='r' then rpc('nvim_input','<CR>') end
    lua("assert(vim.v.errmsg=='',vim.v.errmsg)")
  end
  inline_button('[ ↕ Stack ]')
  wait("return not AgentUI.inline_picker and require('diffview.lib').get_current_view().cur_layout.name=='diff2_vertical'")
  assert(lua("return require('diffview.lib').get_current_view().cur_entry.path=='second.txt'"), 'mode switch lost the file selected in inline mode')
  diff_button('[ ≡ Inline ]')
  wait('return AgentUI.inline_picker and AgentUI.inline_picker.list:count()>0')
  wait("return AgentUI.inline_picker:current().file=='second.txt'")
  inline_button('[ ↔ Columns ]')
  wait("return not AgentUI.inline_picker and require('diffview.lib').get_current_view().cur_layout.name=='diff2_horizontal'")
  diff_button('[ ↕ Stack ]')
  wait("return require('diffview.lib').get_current_view().cur_layout.name=='diff2_vertical'")
  rpc('nvim_ui_try_resize', 180, 45)
  vim.wait(150, function() return false end)
  assert(lua("return require('diffview.lib').get_current_view().cur_layout.name=='diff2_vertical'"), 'resize reset the chosen diff layout')
  diff_button('[ ↔ Columns ]')
  wait("return require('diffview.lib').get_current_view().cur_layout.name=='diff2_horizontal'")
  rpc('nvim_ui_try_resize', 120, 40)
  vim.wait(150, function() return false end)
  assert(lua("return require('diffview.lib').get_current_view().cur_layout.name=='diff2_horizontal'"), 'narrow resize reset the chosen diff layout')
  assert(lua("return AgentUI.tabline():find('main ↔ feature',1,true)~=nil"), 'branch names missing from desktop header')
  diff_button('[ ⑂ Branch ]')
  wait('return AgentLayout.popup ~= nil')
  control('dismiss')
  wait('return AgentLayout.popup == nil')
  assert(lua("return require('diffview.lib').get_current_view()~=nil"), 'cancel closed the desktop comparison')
  diff_button('[ ⑂ Branch ]')
  wait('return AgentLayout.popup ~= nil')
  choose('identical · local')
  wait([[local v=require('diffview.lib').get_current_view(); return v and v.initialized and v.nulled and not v.cur_entry]])
  lua([[local v=require('diffview.lib').get_current_view()
    for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(win)].filetype=='agent-activity' then
      vim.api.nvim_win_call(win,function() vim.cmd('wincmd L') end);break
    end end
    v:update_files()]])
  wait([[for _,win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype=='agent-activity' then return vim.api.nvim_win_get_position(win)[2]==0 end
  end;return false]])
  lua([[local previous=AgentUI.diff_layout
    AgentUI.layout()
    assert(AgentUI.diff_layout==previous,'empty diff changed the layout preference')
    local bar=AgentUI.tabline()
    assert(not bar:find('Stack',1,true) and not bar:find('Columns',1,true),'empty diff offers an unsafe layout switch')
    AgentUI.diff_layout=nil; AgentUI.adapt(); AgentUI.inline_diff()
    assert(not AgentUI.inline_picker,'empty diff opened an inline viewer'); vim.v.errmsg='']])
  rpc('nvim_ui_try_resize', 220, 45)
  rpc('nvim_ui_try_resize', 120, 40)
  vim.wait(150, function() return false end)
  assert(lua("return vim.v.errmsg==''"), 'automatic layout crashed on an empty diff')
  lua([[AgentUI.staged(); AgentUI.layout(); AgentUI.adapt()]])
  wait([[local v=require('diffview.lib').get_current_view(); return v and v.initialized and v.nulled and not v.cur_entry]])
  lua('AgentUI.layout(); AgentUI.adapt()')
  lua('AgentUI.back()')
  rpc('nvim_ui_try_resize', 60, 24)
  wait("return AgentLayout.active() and AgentLayout.state().kind=='editor'")
  rpc('nvim_ui_try_resize', 40, 24)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().win)==40')
  toolbar('more'); control('section_general'); choose('Changes · editor')
  wait([[local s=AgentLayout.state(); return s.kind=='working'
    and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n'):find('+DIRTY_IGNORE',1,true)~=nil]])
  toolbar('change_mode')
  wait([[local p=AgentLayout.popup
    if not p or p.title~='Compare changes' or p.card_height~=4 then return false end
    local win=p.picker.list.win.win
    local text=table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win),0,-1,false),'\n')
    return text:find('Working · current',1,true) and text:find('Tracked edits not yet staged',1,true)
      and text:find('What the next commit includes',1,true) and text:find('Compare two committed versions',1,true)
      and text:find('Changes made by one commit',1,true)]])
  click(lua('return AgentLayout.popup.picker.list.win.win'),3,5)
  wait("return not AgentLayout.popup and AgentLayout.state().kind=='working'")
  toolbar('more'); control('section_general'); choose('Git scope'); choose('Branch · editor')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Compare feature with branch'")
  control('dismiss')
  wait("return not AgentLayout.popup and AgentLayout.state().kind=='working'")
  toolbar('editor')
  wait("return AgentLayout.state().kind=='editor'")
  rpc('nvim_ui_try_resize', 60, 24)
  wait('return vim.api.nvim_win_get_width(AgentLayout.state().win)==60')
  toolbar('more')
  wait('return AgentLayout.popup ~= nil')
  control('section_general')
  wait("return AgentLayout.popup and AgentLayout.popup.section=='general'")
  choose('Git scope'); choose('Branch · editor')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Compare feature with branch'")
  choose('main · local')
  wait([[local s=AgentLayout.state();return s.changes and not s.changes.index
    and vim.api.nvim_buf_get_lines(s.patch,0,1,false)[1]==' 8 files   +8  −8']])
  click(lua('return AgentLayout.state().win'), 2, 5)
  wait([[local s=AgentLayout.state(); return s.kind=='compare'
    and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n'):find('+FEATURE',1,true)~=nil]])
  lua([[local s=AgentLayout.state(); local text=table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n')
    assert(text:find('-BASE',1,true) and not text:find('DIRTY_IGNORE',1,true))
    assert(not text:find('FEATURE_SECOND',1,true) and not text:find('FEATURE_NESTED',1,true))
    assert(not vim.bo[s.patch].modifiable and s.compare_title=='main ↔ feature')
    assert(AgentUI.render():find('main ↔ feature',1,true), 'comparison context missing')]])
  toolbar('more'); control('section_general'); choose('Git scope'); choose('Branch · editor')
  wait('return AgentLayout.popup ~= nil')
  choose('origin/main · remote')
  wait([[local s=AgentLayout.state();return s.compare_title=='origin/main ↔ feature'
    and s.changes and #s.changes.files==8 and not s.changes.index]])
  toolbar('more'); control('section_general'); choose('Git scope'); choose('Branch · editor')
  wait('return AgentLayout.popup ~= nil')
  control('dismiss')
  wait('return AgentLayout.popup == nil')
  assert(lua("return AgentLayout.state().kind=='compare'"), 'cancel left the current comparison')
  toolbar('editor')
  wait("return AgentLayout.state().kind=='editor'")
  assert(lua("return vim.api.nvim_get_current_line()=='DIRTY_IGNORE'"), 'comparison changed the editor file')
  assert(git('rev-parse', 'HEAD') == head and git('branch', '--show-current') == 'feature', 'comparison switched branch')
  assert(vim.fn.readfile(root .. '/sample.txt')[1] == 'DIRTY_IGNORE', 'comparison changed the working tree')
  -- A single tracked file with many separated edits, including a pure deletion.
  local rows = {}
  for i = 1, 400 do rows[i] = 'Row ' .. i end
  vim.fn.writefile(rows, root .. '/large.txt')
  git('add', 'large.txt')
  for i = 20, 380, 20 do rows[i] = 'Updated ' .. i end
  rows[400] = nil
  vim.fn.writefile(rows, root .. '/large.txt')
  git('add', 'sample.txt')
  local before = git('diff')
  rpc('nvim_ui_try_resize',35,19)
  lua('AgentLayout.git("working")')
  wait('local s=AgentLayout.state();return s.change_rows and #s.change_rows==20 and s.tabs')
  click(unpack(lua([[local s=AgentLayout.state()
    for _,c in ipairs(s.tab_controls) do if c.map_tick then return {s.tabs,2,c.first+1} end end]])))
  choose('Edits 19–20')
  wait('return AgentLayout.popup and #AgentLayout.popup.entries==2')
  control('dismiss')
  wait([[local p=AgentLayout.popup;return p and #p.entries==7 and p.picker.list.top>1
    and p.picker.list.cursor>6*p.card_height]])
  choose('Edits 19–20')
  wait('return AgentLayout.popup and #AgentLayout.popup.entries==2')
  choose('20 · Old L400  +0 −1')
  wait('return vim.api.nvim_get_current_line()=="-Row 400"')
  lua([[local s=AgentLayout.state()
    local _,open=require('mobile_changes').map(s)
    AgentLayout.git('staged')
    open()
    assert(not AgentLayout.popup)]])
  assert(git('diff') == before)
end)
if not ok then pcall(function() print(lua("return vim.api.nvim_exec2('messages',{output=true}).output")) end) end
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child)
timer:stop(); timer:close()
vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS: adaptive Changes indentation, single-click files/folders, branch/inline mouse selection, Columns/Stack, empty/loading diffs, resize, mobile Changes and unchanged working tree')
