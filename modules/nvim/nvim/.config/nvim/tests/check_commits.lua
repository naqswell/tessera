-- Real Git endpoints, initial/merge commits, pagination and phone Changes mode.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local r = vim.system(cmd, { text = true }):wait()
  assert(r.code == 0, r.stderr); return vim.trim(r.stdout)
end
local function commit(subject)
  git('add', '.')
  git('-c', 'user.name=Commit check', '-c', 'user.email=check@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '--allow-empty', '-qm', subject)
  return git('rev-parse', 'HEAD')
end
git('init', '-qb', 'main')
vim.fn.writefile({ 'INITIAL' }, root .. '/sample.txt')
local initial = commit('initial')
vim.fn.writefile({ 'SELECTED' }, root .. '/sample.txt')
local selected = commit('selected')
git('checkout', '-qb', 'side', initial)
vim.fn.writefile({ 'SIDE' }, root .. '/side.txt'); commit('side')
git('checkout', '-q', 'main')
git('-c', 'user.name=Commit check', '-c', 'user.email=check@example.invalid',
  '-c', 'commit.gpgsign=false', 'merge', '--no-ff', '-qm', 'merge side', 'side')
local merge = git('rev-parse', 'HEAD')
for i = 1, 51 do commit('padding ' .. i) end
local head = git('rev-parse', 'HEAD')
-- The readiness snapshot must distinguish the index, working tree and
-- untracked files without refreshing the real index or changing HEAD.
vim.opt.runtimepath:prepend(vim.fn.stdpath('config'))
local function summary()
  local before = vim.fn.readblob(root .. '/.git/index')
  local result
  require('mobile_changes').commit_summary(root, function(data) result = data or false end)
  assert(vim.wait(5000, function() return result ~= nil end))
  assert(vim.deep_equal(before, vim.fn.readblob(root .. '/.git/index')))
  assert(git('rev-parse', 'HEAD') == head)
  return assert(result)
end
vim.fn.writefile({'staged'}, root .. '/sample.txt')
git('add', 'sample.txt')
local staged = summary()
assert(staged.branch == 'main' and staged.staged == 1 and staged.working == 0)
local digest = staged.index.files[1].digest
vim.fn.writefile({'later'}, root .. '/sample.txt')
vim.fn.writefile({'other'}, root .. '/untracked file')
local partial = summary()
assert(partial.working == 1 and partial.untracked == 1 and partial.index.files[1].digest == digest)
git('add', 'sample.txt')
assert(summary().index.files[1].digest ~= digest)
vim.fn.delete(root .. '/untracked file')
git('restore', '--staged', 'sample.txt')
local index = vim.fn.readblob(root .. '/.git/index')
vim.fn.writefile({ 'DIRTY' }, root .. '/sample.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter',{once=true,callback=function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher=false end})" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'auto', TESSERA_NVIM_REVIEW = 'plannotator' } })
local timer = vim.uv.new_timer()
local child_pid = vim.fn.jobpid(child)
timer:start(45000, 0, function() vim.uv.kill(child_pid, 9) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(7000, function() local v = lua(code, unpack(args)); return v ~= vim.NIL and v end, 20), code)
end
local function choose(label)
  wait('return AgentLayout.popup and AgentLayout.popup.title==...', label == 'Commits' and 'Compare changes' or 'Commits')
  lua([[local label=...; local p=AgentLayout.popup
    for i,e in ipairs(p.entries) do if e.label==label or e.label:sub(1,#label)==label then
      AgentLayout.select_menu((i-1)*p.card_height+1);return end end
    error('Missing choice: '..label)]], label)
end
local function open_commit(hash)
  lua('AgentUI.change_mode()'); choose('Commits'); choose('Older commits'); choose(hash:sub(1,7))
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 180, 40, { rgb = true })
  lua('AgentUI.open_file(...,true);AgentUI.diff()', root .. '/sample.txt')
  wait("local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_layout.b:is_file_open() and v.cur_layout.a:is_file_open()")
  assert(lua("return AgentUI.tabline():find('AgentUI.change_mode',1,true)~=nil"), 'No Changes mode control')
  open_commit(selected)
  wait([[local v=require('diffview.lib').get_current_view();local parent,hash=...
    return v and v.left.commit==parent and v.right.commit==hash and v.cur_layout.b:is_file_open()
      and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='SELECTED']], initial, selected)
  -- Transfer exact browser-source provenance to the actual plugin adapter.
  lua([[local plugin,root,parent,hash=...
    assert(plugin,'Select TESSERA_TEST_REVIEW_PLUGIN')
    vim.opt.runtimepath:prepend(plugin)
    local v=require('diffview.lib').get_current_view()
    vim.api.nvim_set_current_win(v.cur_layout.b.id)
    local source=require('tessera_review.source')
    source.setup()
    local captured=assert(source.snapshot())
    assert(captured.root==root and captured.revisions[1]==hash and captured.revisions[2]==parent)
    assert(not package.loaded.browser_review)
  ]], vim.env.TESSERA_TEST_REVIEW_PLUGIN, root, initial, selected)
  -- A root commit compares against the empty tree, including all added files.
  open_commit(initial)
  wait([[local v=require('diffview.lib').get_current_view();return v and v.right.commit==...
    and v.cur_layout.b:is_file_open() and vim.api.nvim_buf_get_lines(v.cur_layout.b.file.bufnr,0,1,false)[1]=='INITIAL']], initial)
  local root_left = lua("return require('diffview.lib').get_current_view().left.commit")
  assert(root_left ~= initial and #root_left >= 40)
  -- Merge commits use the first parent, keeping inherited main changes out.
  open_commit(merge)
  wait([[local v=require('diffview.lib').get_current_view();local parent,hash=...
    return v and v.left.commit==parent and v.right.commit==hash and v.cur_entry
      and v.cur_entry.path=='side.txt' and v.cur_layout.b:is_file_open()]], selected, merge)
  -- An empty commit must still let the person switch to another mode.
  lua('AgentUI.commits()')
  choose(head:sub(1,7))
  wait("local v=require('diffview.lib').get_current_view();return v and v.nulled")
  lua('AgentUI.change_mode()')
  wait("return AgentLayout.popup and AgentLayout.popup.title=='Compare changes'")
  lua('AgentLayout.dismiss(false)')
  open_commit(merge)
  wait("local v=require('diffview.lib').get_current_view();return v and v.right.commit==... and v.cur_entry and v.cur_layout.b:is_file_open()", merge)
  lua("AgentLayout.set_mode('mobile')")
  rpc('nvim_ui_try_resize', 40, 24)
  wait("return AgentLayout.state().kind=='compare'")
  lua("AgentLayout.menu('general')")
  wait('return AgentLayout.popup~=nil')
  local mode_index = lua([[for i,e in ipairs(AgentLayout.popup.entries) do
    if e.label=='Git scope' then return i end end]])
  lua('AgentLayout.select_menu(...)', (mode_index - 1) * lua('return AgentLayout.popup.card_height') + 1)
  choose('Commits'); choose('Older commits'); choose(selected:sub(1,7))
  wait([[local s=AgentLayout.state();return s.kind=='compare' and s.review.title:match('^Commit ')
    and table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n'):find('+SELECTED',1,true)]])
  rpc('nvim_ui_try_resize', 24, 24)
  lua("AgentLayout.menu('general')")
  assert(lua([[local modes=false;for _,e in ipairs(AgentLayout.popup.entries) do
    modes=modes or e.action==AgentUI.change_mode end
    return modes and AgentLayout.popup.card_height==3]]), 'Narrow phone lacks Git scope or large targets')
  lua('AgentLayout.dismiss(false)')
  assert(git('rev-parse', 'HEAD') == head)
  assert(vim.deep_equal(index, vim.fn.readblob(root .. '/.git/index')), 'Real index changed')
  assert(vim.fn.readfile(root .. '/sample.txt')[1] == 'DIRTY', 'Working tree changed')
end)
if not ok then pcall(function() print(lua("return vim.api.nvim_exec2('messages',{output=true}).output")) end) end
timer:stop(); timer:close()
pcall(rpc, 'nvim_command', 'qa!'); vim.fn.jobstop(child); vim.fn.delete(root, 'rf')
assert(ok, vim.inspect(err))
print('PASS: Changes modes, paged commits, root and merge endpoints, exact Review context, phone controls and unchanged Git state')
