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
local function run(key, action, expected)
  notice, confirm = nil, action
  start(key, function() return true end, { win = 999999 })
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
assert(git(root, 'branch', '--show-current') == 'other')
assert(git(root, 'status', '--short') == '?? dirty')
vim.fn.delete(base, 'rf')
