local plugin = assert(vim.env.TESSERA_TEST_REVIEW_PLUGIN)
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = assert(vim.uv.fs_realpath(root))
local function git(...)
  local argv = { 'git', '-C', root }; vim.list_extend(argv, { ... })
  local result = vim.system(argv, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
git('init', '-qb', 'main')
local function commit()
  git('add', '.')
  git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')
  return git('rev-parse', 'HEAD')
end
vim.fn.writefile({ 'old one', 'old two', 'tail' }, root .. '/file')
local a = commit()
vim.fn.writefile({ 'new one', 'new two', 'tail' }, root .. '/file')
local b = commit()
vim.fn.writefile({ 'staged one', 'new two', 'tail' }, root .. '/file')
git('add', 'file')
vim.fn.writefile({ 'working one', 'new two', 'tail' }, root .. '/file')
local index = vim.fn.readblob(root .. '/.git/index')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'mobile', TESSERA_NVIM_REVIEW = 'none' } })
local timer = vim.uv.new_timer()
timer:start(50000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(8000, function() return lua(code) == true end, 20), code)
end
local ok, error = pcall(function()
  rpc('nvim_ui_attach', 80, 30, { rgb = true })
  lua([[
    local plugin,root,a,b=...
    vim.opt.runtimepath:prepend(plugin)
    source=require('tessera_review.source')
    producer=require('comparison_source')
    source.setup(producer.adapter())
    AgentUI.open_file(root..'/file',true)
    AgentLayout.git('compare',a..'..'..b,root,'Exact fixture')
  ]], plugin, root, a, b)
  wait([[local s=AgentLayout.state();if not s or s.kind~='compare'then return false end
    local v=producer.adapter().snapshot();return v~=nil]])
  lua([[
    local a,b=...
    local s=AgentLayout.state()
    local rows=vim.api.nvim_buf_get_lines(s.patch,0,-1,false)
    for i,text in ipairs(rows)do if text=='-old one'then first=i end end
    assert(first)
    vim.api.nvim_win_set_cursor(s.win,{first+3,0})
    frozen=assert(source.snapshot(nil,{first,first+1}))
    assert(frozen.comparison.left.commit==a and frozen.comparison.right.commit==b)
    local anchor=assert(source.anchor(frozen,{first,first+1}))
    assert(anchor.side=='old' and anchor.line_start==1 and anchor.line_end==2 and anchor.excerpt=='old one\nold two')
    assert(not source.anchor(frozen,{first+2,first+3}))
    vim.api.nvim_win_set_cursor(s.win,{first,0})
    local context=assert(AgentLayout.capture_context(s.win))
    local system=vim.system
    vim.system=function()error('cached source queried a process')end
    local cached=assert(source.cached(context))
    assert(cached.validate()==true and cached.comparison.selection.first==first)
    vim.system=system
    AgentLayout.git('working')
    assert(frozen.validate()==false,'replacement failed to revoke before async work')
  ]], a, b)
  wait([[local v=producer.adapter().snapshot();return v and v.comparison.kind=='working' or false]])
  lua([[
    local a,b=...
    AgentLayout.git('compare',a..'..'..b,nil,'Exact fixture')
  ]], a, b)
  wait([[local v=producer.adapter().snapshot();return v and v.comparison.kind=='compare' or false]])
  lua([[
    assert(frozen.validate()==false)
    local now=assert(source.snapshot(nil,{first,first+1}))
    assert(now.comparison.generation~=frozen.comparison.generation)
    AgentLayout.git('staged')
  ]])
  wait([[local v=producer.adapter().snapshot();return v and v.comparison.kind=='staged' or false]])
  lua([[
    local s=AgentLayout.state()
    for i,text in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false))do
      if text=='+staged one'then
        local v=assert(source.snapshot(nil,{i,i}))
        assert(v.comparison.right.source=='index')
        assert(source.anchor(v,{i,i}).excerpt=='staged one')
      end
    end
    AgentLayout.set_mode('desktop')
  ]])
  wait([[local v=require('diffview.lib').get_current_view()
    return v and v.cur_layout and v.cur_layout.a:is_file_open() and v.cur_layout.b:is_file_open()]])
  -- Layout restore posts native view restoration after file_open_post.
  vim.wait(150, function() return false end)
  lua('AgentUI.inline_diff()')
  wait([[local p=AgentUI.inline_picker
    return p and p.preview.win:valid() and vim.api.nvim_buf_line_count(p.preview.win.buf)>4]])
  lua([[
    local p=AgentUI.inline_picker
    vim.api.nvim_set_current_win(p.preview.win.win)
    local lines=vim.api.nvim_buf_get_lines(p.preview.win.buf,0,-1,false)
    local found
    for row,text in ipairs(lines)do if text=='+staged one'then
      found=true
      local v,err=source.snapshot(nil,{row,row});assert(v,err)
      local anchor,why=source.anchor(v,{row,row});assert(anchor,why)
      assert(anchor.excerpt=='staged one' and anchor.side=='new')
      inline=v
    end end
    assert(found,'inline row unavailable')
    AgentUI.close_inline()
    assert(inline.validate()==false)
  ]])
  lua([[
    local root,a,b=...
    AgentLayout.set_mode('mobile')
    AgentLayout.git('history',nil,root,'Selected history',{commit=b,parent=a,path='file'})
  ]], root, a, b)
  wait([[local v=producer.adapter().snapshot();return v and v.comparison.kind=='history' or false]])
  local history_raw = vim.system({ 'git', '--no-replace-objects', '-C', root, 'diff',
    '--no-ext-diff', '--no-textconv', '--no-color', a, b, '--', 'file' }, { text = false }):wait().stdout
  lua([[
    local expected=...
    local s=AgentLayout.state();local row
    for i,text in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false))do if text=='-old one'then row=i end end
    local v,err=source.snapshot(nil,{row,row+1});assert(v,err)
    assert(v.revisions==nil and v.browser_error==nil and source.patch(v)==expected)
    local anchor=assert(source.anchor(v,{row,row+1}))
    assert(anchor.revision.kind=='history' and anchor.side=='old' and anchor.excerpt=='old one\nold two')
    AgentLayout.editor()
    AgentLayout.state().review=nil
    AgentUI.history()
  ]], history_raw)
  wait('return AgentLayout.popup~=nil and AgentLayout.popup.title=="File history: select entry"')
  lua([[
    local oid=...;local p=AgentLayout.popup;local found
    for i,e in ipairs(p.entries)do if e.label:sub(1,8)==oid:sub(1,8)then
      p.picker.list:move((i-1)*p.card_height+math.min(2,p.card_height),true,true);found=true
    end end;assert(found)
  ]], a)
  rpc('nvim_input', '<CR>')
  wait([[local v=producer.adapter().snapshot();return v and v.comparison.version==2 or false]])
  local root_raw = vim.system({ 'git', '--no-replace-objects', '-C', root, 'show', '--format=', '--root',
    '--no-ext-diff', '--no-textconv', '--no-color', a, '--', 'file' }, { text = false }):wait().stdout
  lua([[
    local expected=...
    local s=AgentLayout.state();local row
    for i,text in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false))do if text=='+old one'then row=i end end
    local v,err=source.snapshot(nil,{row,row+1});assert(v,err)
    assert(v.comparison.root_commit==true and v.comparison.left==nil)
    assert(source.patch(v)==expected and v.revisions==nil)
    local anchor=assert(source.anchor(v,{row,row+1}))
    assert(anchor.revision.left==nil and anchor.revision.root_commit==nil)
    assert(anchor.side=='new' and anchor.line_start==1 and anchor.excerpt=='old one\nold two')
  ]], root_raw)
  assert(git('rev-parse', 'HEAD') == b)
  assert(vim.deep_equal(index, vim.fn.readblob(root .. '/.git/index')))
  assert(vim.fn.readfile(root .. '/file')[1] == 'working one')
end)
if not ok then pcall(function() print(lua([[local p=AgentUI.inline_picker
  local v=require('diffview.lib').get_current_view()
  return vim.inspect({messages=vim.fn.execute('messages'),picker=p and {closed=p.closed,
    count=p.list:count(),lines=p.preview.win:valid() and vim.api.nvim_buf_get_lines(p.preview.win.buf,0,-1,false)},
    view=v and {nulled=v.nulled,entry=v.cur_entry and v.cur_entry.path},
    mode=AgentLayout.mode,review=AgentUI.review, mobile=AgentLayout.state() and {
      kind=AgentLayout.state().kind,review=AgentLayout.state().review},
    source_error=select(2,producer.adapter().snapshot()),
    popup=AgentLayout.popup and AgentLayout.popup.title})]])) end) end
vim.fn.jobstop(child); vim.fn.jobwait({ child }, 3000)
timer:stop(); timer:close(); vim.fn.delete(root, 'rf')
assert(ok, error)
print('PASS actual Review consumer with mobile/inline/history/root producer, exact transport and anchors, A-B-A and unchanged Git state')
