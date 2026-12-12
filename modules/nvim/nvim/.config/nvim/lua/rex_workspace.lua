-- The editor's existing Rex block anchors the workspace. Never discover an
-- agent by process name, inspect terminal output, or type into a running shell.
local M = {}
local editor, binary, logs
local busy = {}
local function id(value, kind)
  local uuid = type(value) == 'string' and value:match('^' .. kind .. ':([%x%-]+)$')
  return uuid and #uuid == 36 and uuid:match('^%x+%-%x+%-%x+%-%x+%-%x+$') ~= nil
end

function M.setup(options)
  local block = vim.env.REX_BLOCK
  if not id(block, 'block') or vim.fn.executable('rex') ~= 1 then return end
  editor, binary = block, vim.fn.exepath('rex')
  logs = type(options) == 'table' and options or {}
end

function M.available() return editor ~= nil end
function M.log_detail(root)
  return logs and logs[root] and 'Follow configured file' or 'Open or resume log shell'
end

local function read(path)
  if not vim.uv.fs_lstat(path) then return {} end
  local ok, data = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
  if not ok or type(data) ~= 'table' or data.editor ~= editor then
    error('Cannot verify saved Rex workspace', 0)
  end
  return data
end

local function save(path, data)
  local temp = path .. '.' .. vim.fn.getpid()
  if vim.fn.writefile({ vim.json.encode(data) }, temp, 's') ~= 0 or vim.fn.rename(temp, path) ~= 0 then
    error('Cannot save Rex workspace · check the tab list', 0)
  end
end

local function locate(view, block)
  for _, window in ipairs(view.windows) do
    for _, layer in ipairs(window.layers) do
      for _, item in ipairs(type(layer.blocks) == 'table' and layer.blocks or {}) do
        if item.block_id == block then return window.window_id, window.focused_block_id end
      end
    end
  end
end

function M.open(host, root, role, valid)
  if not editor or not valid() then return end
  if busy[editor] then vim.notify('Rex workspace is busy'); return end
  busy[editor] = true
  local resume
  local function request(args, body, failure)
    if not valid() then error('Task changed · Rex navigation cancelled', 0) end
    local argv = vim.list_extend({ binary, '--autostart=false', '--timeout', '5s' }, args)
    local ok = pcall(vim.system, argv, { text = true, timeout = 8000, cwd = root,
      stdin = body and vim.json.encode(body) }, vim.schedule_wrap(function(result) resume(result) end))
    if not ok then error('Cannot start Rex CLI', 0) end
    local result = coroutine.yield()
    local parsed, data = pcall(vim.json.decode, result.stdout or '')
    if result.code ~= 0 or not parsed or type(data) ~= 'table' then
      error(failure or 'Cannot verify Rex session', 0)
    end
    return data
  end
  local function workflow()
    local function snapshot()
      local view = request({ 'window', 'ls', '-s', editor, '--json' })
      local window, focused = locate(view, editor)
      if not id(view.session_id, 'session') or not window or view.active_window_id ~= window or focused ~= editor then
        error('Return to the original editor tab first', 0)
      end
      return view
    end
    local view = snapshot()
    local session = view.session_id
    local dir = vim.fn.stdpath('state') .. '/rex-workspaces'
    vim.fn.mkdir(dir, 'p', 448)
    local hash = vim.fn.sha256(editor .. '\n' .. root)
    local path = dir .. '/' .. hash .. '.json'
    local data = read(path)
    data.editor = editor
    local function check()
      view = snapshot()
      if view.session_id ~= session then error('Rex session changed · reopen Task', 0) end
    end
    local function ensure(name)
      local saved = data[name]
      if saved and saved.block then
        if not id(saved.block, 'block') then error('Invalid saved Rex block', 0) end
        if locate(view, saved.block) then return saved.block end
        local all = request({ 'block', 'ls', '--all', '--json' })
        for _, block in ipairs(all.blocks) do
          if block.block_id == saved.block then error('Rex tab moved · restore it to this session first', 0) end
        end
        saved = nil
        check()
      end
      local title = name == 'agent' and 'Agent' or 'Logs'
      local label = title .. ' · ' .. vim.fn.strcharpart(vim.fn.strtrans(vim.fs.basename(root)), 0, 48)
        .. ' · ' .. hash:sub(1, 6)
      local options = { cwd = root, env = { TESSERA_REX_EDITOR = editor } }
      if vim.env.TESSERA_BUNDLE then options.path_prepend = { vim.env.TESSERA_BUNDLE .. '/bin' } end
      if name == 'logs' and logs[root] then
        local file = logs[root]
        if type(file) ~= 'string' or file:sub(1, 1) ~= '/' or vim.fn.getftype(file) ~= 'file' then
          error('Configure an existing absolute log file for this worktree', 0)
        end
        options.shell, options.command = 'none', { '/usr/bin/tail', '-n', '100', '-F', file }
      end
      if saved then
        if not saved.pending then error('Invalid Rex workspace link', 0) end
        if not valid() then error('Task changed', 0) end
        host.touch_select({ 'Cancel', 'Reset link' }, {
          prompt = title .. ' creation unconfirmed. Inspect Rex tabs first. Resetting may leave an unlinked tab.',
          touch = true, confirm = 'Reset' }, function(choice)
          vim.schedule(function() resume(choice == 'Reset link') end)
        end)
        if coroutine.yield() then
          check()
          local latest = read(path)
          if latest[name] and latest[name].pending == saved.pending then
            latest[name] = nil
            save(path, latest)
            vim.notify('Link reset · tap again to create a tab')
          end
        end
        return nil
      end
      if not valid() then error('Task changed · Rex navigation cancelled', 0) end
      saved = { pending = vim.fn.sha256(hash .. name .. vim.uv.hrtime()) }
      data[name] = saved
      save(path, data)
      local result = request({ 'api', 'call', '-s', session, 'session.new_window', '-' },
        { idempotency_key = saved.pending, focus = false, window_label = label,
          layout = { block = { flavor = 'com.superlogical.terminal.shell', label = title, options = options } } },
        'Rex tab creation unconfirmed · inspect tabs before retrying')
      local block = result.block_ids and result.block_ids[1]
      if not id(block, 'block') then error('Rex did not return a terminal ID', 0) end
      data[name] = { block = block }
      save(path, data)
      check()
      if locate(view, block) ~= result.window_id then error('Rex tab changed before activation', 0) end
      return block
    end
    if role == 'prepare' then
      if not ensure('agent') or not ensure('logs') then return end
      if valid() then vim.notify('Rex · Agent and Logs tabs ready') end
      return
    end
    local target = ensure(role)
    if not target then return end
    request({ 'api', 'call', '-s', session, 'session.focus_block', '-' }, { block_id = target },
      'Rex tab unavailable · check the session')
  end
  local thread = coroutine.create(workflow)
  resume = function(result)
    local ok, err = coroutine.resume(thread, result)
    if coroutine.status(thread) == 'dead' then busy[editor] = nil end
    if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
  end
  resume()
end

return M
