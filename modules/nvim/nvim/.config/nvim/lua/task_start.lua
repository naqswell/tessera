-- Project policy is supplied by the user's bundle config, never by a checkout.
local M, api, uv = {}, vim.api, vim.uv
local busy = {}
local branch_pattern = '^[A-Za-z0-9_][A-Za-z0-9_./-]*$'

local function expand(template, key, kind, topic)
  assert(type(template) == 'string' and template:find('{key}', 1, true),
    'Task names must include {key}')
  return (template:gsub('{key}', key):gsub('{type}', kind or 'feature'):gsub('{topic}', topic or 'demo'))
end

local function slug(value)
  if type(value) ~= 'string' or #value > 2048 or value:find('[\128-\255]') then return end
  local words, length = {}, 0
  for word in value:lower():gmatch('[a-z0-9]+') do
    if length + #word > 60 or #words == 8 then break end
    words[#words+1], length = word, length + #word + 1
  end
  local result = table.concat(words, '-')
  if result:find('[a-z]') then return result end
end

local function create(host, root, rule, key, current, origin, issue)
  if not current() or busy[root] then return end
  if not key:match('^[A-Za-z][A-Za-z0-9_]*%-%d+$') then vim.notify('Invalid issue key'); return end
  local branch
  local target = rule.parent .. '/' .. expand(rule.folder, key)
  local env = vim.fn.environ()
  for name in pairs(env) do
    if name:match('^GIT_') then env[name] = nil end
  end
  env.GIT_TERMINAL_PROMPT, env.GIT_NO_LAZY_FETCH = '0', '1'
  local thread
  local function resume(value)
    local ok, err = coroutine.resume(thread, value)
    if coroutine.status(thread) == 'dead' then busy[root] = nil end
    if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
  end
  local function git(args, reason, missing)
    if not current() then error('Issue changed · reopen Start task', 0) end
    vim.system(vim.list_extend({ 'git' }, args), { cwd = root, clear_env = true, env = env,
      timeout = 60000 }, vim.schedule_wrap(resume))
    local result = coroutine.yield()
    if missing and result.code == 1 then return nil end
    if result.code ~= 0 then error(reason, 0) end
    return (result.stdout:gsub('\n$', ''))
  end
  local function inspect()
    if git({ 'rev-parse', '--show-toplevel' }, 'Not a Git checkout') ~= root then
      error('Task rule requires the exact Git root', 0)
    end
    local sha = git({ 'show-ref', '--verify', '--hash', 'refs/heads/' .. rule.base },
      'Missing local base · ' .. rule.base)
    if not sha:match('^%x+$') then error('Cannot identify base commit', 0) end
    git({ 'check-ref-format', '--branch', branch }, 'Invalid task branch')
    if git({ 'show-ref', '--quiet', '--verify', 'refs/heads/' .. branch }, 'Cannot check branch', true) then
      error('Branch already exists · ' .. branch, 0)
    end
    local _, _, code = uv.fs_lstat(target)
    if code ~= 'ENOENT' or uv.fs_realpath(rule.parent) ~= rule.parent then
      error('Worktree path occupied or unavailable · ' .. target, 0)
    end
    return sha
  end
  busy[root] = true
  thread = coroutine.create(function()
    local kind, topic
    if rule.branch:find('{type}', 1, true) then
      kind = rule.types[issue.type]
      if type(kind) ~= 'string' or not kind:match('^[a-z][a-z0-9_-]*$') then
        error('Configure branch type for ' .. vim.fn.strtrans(issue.type ~= '' and issue.type or 'missing Jira type'), 0)
      end
    end
    if rule.branch:find('{topic}', 1, true) then
      local suggestion = rule.topics[issue.summary]
      if not suggestion and rule.topic then
        suggestion = rule.topic({ key = key, type = issue.type, summary = issue.summary })
      end
      topic = slug(suggestion or issue.summary)
      if not topic or rule.edit_topic then
        local value, prompt = topic or '', key .. ' · English topic'
        repeat
          host.touch_input({ prompt = prompt, default = value,
            touch = true, submit = 'Preview' }, vim.schedule_wrap(resume))
          value = coroutine.yield()
          if not value or not current() then return end
          topic = slug(value)
          prompt = 'English only · use A-Z'
        until topic
      end
    end
    branch = expand(rule.branch, key, kind, topic)
    if not branch:match(branch_pattern) then error('Use an ASCII branch name with an English topic', 0) end
    local sha = inspect()
    if not current() or vim.o.columns < 16 then return end
    host.touch_select({ 'Back', 'Create' }, { touch = true, confirm = 'Create',
      prompt = table.concat({ key, root, 'Local ' .. rule.base .. ' @ ' .. sha,
        'New branch ' .. branch, 'New worktree ' .. target }, ' · ') }, vim.schedule_wrap(resume))
    if coroutine.yield() ~= 'Create' or not current() then return end
    if inspect() ~= sha then error('Base moved · preview again', 0) end
    if not current() then return end
    -- Reserve even an empty destination exclusively. Never clean up a checkout
    -- or branch on error: a hook may have failed after creating either one.
    if not uv.fs_mkdir(target, 448) then error('Cannot reserve ' .. target, 0) end
    git({ 'worktree', 'add', '-b', branch, '--no-track', '--', target, sha },
      'Creation not confirmed · inspect ' .. branch .. ' and ' .. target)
    vim.notify('Created ' .. branch .. ' · ' .. target)
    if not current() or not api.nvim_win_is_valid(origin.win)
      or api.nvim_win_get_tabpage(origin.win) ~= origin.tab
      or api.nvim_win_get_buf(origin.win) ~= origin.buf or uv.fs_realpath(target) ~= target then return end
    api.nvim_set_current_win(origin.win)
    if api.nvim_get_current_win() ~= origin.win or api.nvim_get_current_buf() ~= origin.buf then return end
    local preview = require('file_preview')
    local buf = preview.current()
    if buf then preview.pin(buf) end
    if host.active() then host.files(target, nil, true)
    else require('neo-tree.command').execute({ action = 'focus', source = 'filesystem',
      position = 'left', dir = target, reveal = false }) end
  end)
  resume()
end

function M.configure(host, rules)
  local projects = {}
  for path, rule in pairs(rules) do
    assert(path:sub(1, 1) == '/' and (not rule.parent or rule.parent:sub(1, 1) == '/'),
      'Use absolute task paths')
    local root = assert(uv.fs_realpath(path), 'Unknown task project: ' .. path)
    local parent = assert(uv.fs_realpath(rule.parent or vim.fs.dirname(root)), 'Unknown worktree parent')
    assert(not projects[root] and not root:find('%c') and not parent:find('%c')
      and parent ~= root and not vim.startswith(parent, root .. '/'), 'Invalid task project or parent')
    local branch, folder = rule.branch or '{key}', rule.folder or (vim.fs.basename(root) .. '-{key}')
    assert(type(rule.base) == 'string' and rule.base:match('^[%w_][%w_./-]*$')
      and not rule.base:find('%.%.') and expand(branch, 'A-1'):match(branch_pattern)
      and not folder:find('{type}', 1, true) and not folder:find('{topic}', 1, true)
      and expand(folder, 'A-1'):match('^[%w_][%w_.-]*$'), 'Invalid task rule for ' .. root)
    projects[root] = { parent = parent, base = rule.base, branch = branch, folder = folder,
      types = vim.tbl_extend('force', { Bug = 'bugfix', Task = 'feature', Story = 'feature',
        ['Баг'] = 'bugfix', ['Ошибка'] = 'bugfix', ['Задача'] = 'feature', ['История'] = 'feature' },
        rule.types or {}), topics = vim.deepcopy(rule.topics or {}), topic = rule.topic, edit_topic = rule.edit_topic }
  end
  return function(root)
    local rule = projects[root]
    if rule then
      return function(key, current, origin, issue)
        create(host, root, rule, key, current, origin, issue or { type = '', summary = '' })
      end
    end
  end
end

return M
