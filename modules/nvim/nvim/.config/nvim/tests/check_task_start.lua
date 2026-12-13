-- A dirty checkout on a different branch must survive every outcome.
local base = assert(vim.uv.fs_mkdtemp(vim.fn.tempname() .. '-XXXXXX'))
local root = assert(vim.uv.fs_realpath(base)) .. '/project'
vim.fn.mkdir(root)
vim.env.GIT_CONFIG_GLOBAL, vim.env.GIT_CONFIG_NOSYSTEM = '/dev/null', '1'
local function git(dir, ...)
  local r = vim.system({ 'git', '-c', 'user.name=Demo', '-c', 'user.email=demo@example.invalid', ... },
    { cwd = dir }):wait()
  assert(r.code == 0, r.stderr)
  return vim.trim(r.stdout)
end
git(root, 'init', '-b', 'develop')
git(root, 'commit', '--allow-empty', '-m', 'base')
local sha = git(root, 'rev-parse', 'HEAD')
git(root, 'switch', '-c', 'other')
git(root, 'commit', '--allow-empty', '-m', 'other')
vim.fn.writefile({ 'keep' }, root .. '/dirty')
local notice, confirm
vim.notify = function(msg) notice = msg end
local host = { touch_select = function(_, opts, cb)
  assert(opts.prompt:find(sha, 1, true))
  confirm(cb)
end }
local resolve = dofile('lua/task_start.lua').configure(host, {
  [root] = { base = 'develop', branch = 'feature/{key}' },
})
assert(not resolve(root .. '/other'))
local start = assert(resolve(root))
local function run(key, action, expected, issue)
  notice, confirm = nil, action
  start(key, function() return true end, { win = 999999 }, issue)
  assert(vim.wait(10000, function() return notice ~= nil end), 'timeout')
  assert(notice:find(expected, 1, true), notice)
end
local function accept(cb) cb('Create') end
run('DEMO-1', accept, 'Created')
local target = root .. '-DEMO-1'
assert(git(target, 'rev-parse', 'HEAD') == sha)
assert(git(target, 'branch', '--show-current') == 'feature/DEMO-1')
run('DEMO-1', accept, 'already exists')
vim.fn.mkdir(root .. '-DEMO-2')
run('DEMO-2', accept, 'occupied')
run('DEMO-3', function(cb)
  git(root, 'branch', '-f', 'develop', 'HEAD')
  cb('Create')
end, 'Base moved')
assert(not vim.uv.fs_stat(root .. '-DEMO-3'))
sha = git(root, 'rev-parse', 'develop')
start = dofile('lua/task_start.lua').configure(host, {
  [root] = { base = 'develop', branch = '{type}/{key}-{topic}',
    types = { Defect = 'bugfix' }, topics = { ['Нулевое количество'] = 'Fix zero quantity' } },
})(root)
run('DEMO-4', accept, 'Created', { type = 'Defect', summary = 'Нулевое количество' })
assert(git(root .. '-DEMO-4', 'branch', '--show-current') == 'bugfix/DEMO-4-fix-zero-quantity')
run('DEMO-5', accept, 'Created', { type = 'Story', summary = 'Add: payment / API!' })
assert(git(root .. '-DEMO-5', 'branch', '--show-current') == 'feature/DEMO-5-add-payment-api')
run('DEMO-6', accept, 'Configure branch type', { type = 'Unknown', summary = 'New task' })
local prompts = 0
host.touch_input = function(opts, cb)
  prompts = prompts + 1
  if prompts == 1 then
    assert(opts.default == '')
    return cb('Fix корзина')
  end
  assert(prompts == 2 and opts.default == 'Fix корзина')
  assert(not vim.uv.fs_stat(root .. '-DEMO-7'))
  cb('Handle empty cart')
end
run('DEMO-7', accept, 'Created', { type = 'Bug', summary = 'Пустая корзина в SDK' })
assert(prompts == 2)
assert(git(root .. '-DEMO-7', 'branch', '--show-current') == 'bugfix/DEMO-7-handle-empty-cart')
assert(not pcall(dofile('lua/task_start.lua').configure, host, {
  [root] = { base = 'develop', branch = 'ошибка/{key}' },
}))
assert(git(root, 'branch', '--show-current') == 'other')
assert(git(root, 'status', '--short') == '?? dirty')
vim.fn.delete(base, 'rf')
