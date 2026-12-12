-- Opt-in real native Git/static review check. No browser, provider, or agent starts.
local config = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
vim.opt.runtimepath:prepend(config)
assert(vim.fn.executable('pln') == 1, 'Install Tessera Review first')
local root = vim.fn.tempname() .. ' with spaces'
vim.fn.mkdir(root, 'p')
root = vim.uv.fs_realpath(root)
local function git(...)
  local args = { 'git', '-C', root }; vim.list_extend(args, { ... })
  local result = vim.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
local function commit(text)
  vim.fn.writefile({ text }, root .. '/file.txt'); git('add', 'file.txt')
  git('-c', 'user.name=Check', '-c', 'user.email=check@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', text)
end
git('init', '-qb', 'develop'); commit('ROOT'); commit('BASE'); local base = git('rev-parse', 'HEAD')
git('checkout', '-qb', 'task/review'); commit('COMMITTED'); local head = git('rev-parse', 'HEAD')
vim.fn.writefile({ 'STAGED' }, root .. '/file.txt'); git('add', 'file.txt')
vim.fn.writefile({ 'UNSTAGED' }, root .. '/file.txt')
local index = vim.fn.readfile(root .. '/.git/index', 'b')
vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
vim.env.PLANNOTATOR_BROWSER = 'none'
vim.env.PLANNOTATOR_DATA_DIR = root .. '/native-data'
vim.env.PLANNOTATOR_GIT_REMOTE_CHECK = '0'
vim.env.PLANNOTATOR_SHARE = 'disabled'
vim.env.PLANNOTATOR_AI = 'disabled'
vim.env.PLANNOTATOR_UPDATE_CHECK = '0'
local review = require('browser_review')
local notices = {}
local function feedback(message) notices[#notices + 1] = message end
local origin
local function http(path, exit)
  local args = { 'curl', '--silent', '--fail', '--max-time', '1' }
  if exit then vim.list_extend(args, { '-X', 'POST', '-H', 'Content-Type: application/json', '-d', '{}' }) end
  args[#args + 1] = origin .. path
  return vim.system(args, { text = true }):wait()
end
local ok, err = pcall(function()
  for _, case in ipairs({
    { { 'working' }, 'STAGED', 'UNSTAGED' },
    { { 'staged' }, 'COMMITTED', 'STAGED' },
    { { head, base }, 'BASE', 'COMMITTED' },
    { { head }, 'BASE', 'COMMITTED' },
    { { base }, 'ROOT', 'BASE', true },
  }) do
    local tcp = vim.uv.new_tcp(); assert(tcp:bind('127.0.0.1', 0))
    local port = tcp:getsockname().port; tcp:close(); vim.wait(10)
    vim.env.PLANNOTATOR_PORT = tostring(port); origin = 'http://127.0.0.1:' .. port
    review.open(root, case[1], feedback)
    review.open(root, case[1], feedback) -- Capture is already reserved.
    assert(notices[#notices]:find('already open', 1, true))
    local body
    assert(vim.wait(15000, function()
      local response = http('/api/diff')
      if response.code == 0 then body = response.stdout; return true end
      return false
    end, 80), table.concat(notices, '\n'))
    assert(body:find(case[2], 1, true) and body:find(case[3], 1, true), body)
    if not case[4] then assert(table.concat(notices, '\n'):find('agent delivery is not confirmed', 1, true), 'Missing local-only readiness warning') end
    if case[1][1] ~= 'working' then assert(not body:find('UNSTAGED', 1, true), body) end
    local state = http('/api/live/state')
    assert(state.code == 0, state.stderr)
    local live = vim.json.decode(state.stdout)
    assert((live.review ~= vim.NIL) == not case[4], 'Native context versus static history mismatch: ' .. state.stdout)
    assert(http('/api/exit', true).code == 0)
    assert(vim.wait(10000, function() return next(review.running) == nil end, 20))
    assert(vim.deep_equal(index, vim.fn.readfile(root .. '/.git/index', 'b')), 'Index changed')
    assert(git('rev-parse', 'HEAD') == head, 'HEAD changed')
    assert(vim.fn.readfile(root .. '/file.txt')[1] == 'UNSTAGED', 'Worktree changed')
  end
  git('reset', '--hard', head)
  vim.fn.writefile({ 'UNTRACKED' }, root .. '/new.txt')
  assert(vim.wait(10000, function() return review.available(root, { 'working' }, feedback) end, 50), 'Untracked-only review unavailable')
  local tcp = vim.uv.new_tcp(); assert(tcp:bind('127.0.0.1', 0))
  local port = tcp:getsockname().port; tcp:close(); vim.wait(10)
  vim.env.PLANNOTATOR_PORT = tostring(port); origin = 'http://127.0.0.1:' .. port
  review.open(root, { 'working' }, feedback)
  assert(vim.wait(15000, function() local r = http('/api/diff'); return r.code == 0 and r.stdout:find('UNTRACKED', 1, true) end, 80))
  assert(http('/api/exit', true).code == 0)
  assert(vim.wait(10000, function() return next(review.running) == nil end, 20))
  -- Linked worktrees have a .git file instead of a .git directory.
  local original = root
  local linked = root .. ' linked'
  git('worktree', 'add', '-qb', 'task/linked', linked, 'HEAD')
  root = linked
  local index_path = git('rev-parse', '--git-path', 'index')
  local linked_index = vim.fn.readfile(index_path, 'b')
  vim.fn.writefile({ 'LINKED' }, root .. '/file.txt')
  local listener = vim.uv.new_tcp(); assert(listener:bind('127.0.0.1', 0))
  local linked_port = listener:getsockname().port; listener:close(); vim.wait(10)
  vim.env.PLANNOTATOR_PORT = tostring(linked_port); origin = 'http://127.0.0.1:' .. linked_port
  review.open(root, { 'working' }, feedback)
  assert(vim.wait(15000, function() local r = http('/api/diff'); return r.code == 0 and r.stdout:find('LINKED', 1, true) end, 80))
  local linked_state = vim.json.decode(http('/api/live/state').stdout)
  assert(linked_state.review.key == 'branch:task/linked', 'Wrong linked-worktree context')
  assert(http('/api/exit', true).code == 0)
  assert(vim.wait(10000, function() return next(review.running) == nil end, 20))
  assert(vim.deep_equal(linked_index, vim.fn.readfile(index_path, 'b')), 'Linked index changed')
  assert(git('rev-parse', 'HEAD') == head and vim.fn.readfile(root .. '/file.txt')[1] == 'LINKED')
  root = original
  git('worktree', 'remove', '--force', linked)
  assert(review.result and vim.api.nvim_buf_is_valid(review.result))
  vim.env.TESSERA_NVIM_REVIEW = 'none'
  assert(not review.available(root, { 'working' }, feedback))
end)
if origin then pcall(http, '/api/exit', true) end
if not ok then error(err) end
vim.fn.delete(root, 'rf')
print('PASS: native Plannotator working/staged/HEAD comparisons, exact static history, untracked-only and linked-worktree review, repeated clicks, result and Git preservation')
