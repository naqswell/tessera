-- Read-only presentation of Rust-owned iteration metadata and saved patches.
local M = { generation = 0, state = {}, new_changes = false }
local api = vim.api
local runtime = require('tessera_review.runtime')
local function object(value) return type(value) == 'table' and value or nil end
local diagnostics_ns = api.nvim_create_namespace('tessera_review.last_turn.diagnostics')

function M.setup(enabled) M.enabled = enabled == true end
function M.available()
  return M.enabled and require('tessera_review.ui_core').available() and runtime.capabilities.turn == true
end
function M.is_current()
  return M.reader and M.reader:valid() and api.nvim_get_current_buf() == M.reader.buf or false
end
function M.worktree() return M.origin and M.origin.root end
function M.open_info() return M.open end
function M.patch_info()
  if not M.open then return end
  return { id = M.open.id, patch = M.open.patch, status = M.open.status,
    label = 'Last Turn · ' .. (M.open.status or 'unknown') }
end
function M.label()
  return 'Last Turn' .. (M.open and (M.open.status == 'running' or M.open.status == 'stopping') and ' ↻' or '')
end

local function stop()
  if M.timer then vim.fn.timer_stop(M.timer); M.timer = nil end
  M.generation = M.generation + 1
  M.polling = false
end
function M.close()
  stop()
  local reader = M.reader
  M.reader, M.open, M.new_changes = nil, nil, false
  if reader then reader:close() end
end

function M.diagnostic_lines()
  local state = M.state or {}
  if not M.origin or state.worktree ~= M.origin.root then return { 'Current assignment/capture diagnostics unavailable' } end
  local assigned, ignored = object(state.assigned), object(state.last_ignored)
  local lines = {
    assigned and ('Current assignment: ' .. tostring(assigned.host) .. ' · ' .. tostring(assigned.session))
      or 'Current assignment: none',
  }
  if ignored then
    lines[#lines + 1] = ('Capture warning: latest %s from %s ignored (%s)'):format(
      tostring(ignored.event), tostring(ignored.session), tostring(ignored.reason))
  end
  if M.open then
    lines[#lines + 1] = ('Shown iteration: %s · %s · %s %s'):format(
      tostring(M.open.id), tostring(M.open.status), tostring(M.open.harness or 'agent'),
      tostring(M.open.session or 'unknown session'))
  end
  return lines
end

local function render()
  if not M.reader or not M.reader:valid() or not M.open then return end
  local turn = M.open
  local lines = { 'Saved patch unavailable' }
  if type(turn.patch) == 'string' and turn.patch_exists == true then
    local ok, data = pcall(vim.fn.readfile, turn.patch)
    if ok then lines = data end
  end
  -- Patch bytes start on line one: anchors use saved patch line numbers,
  -- never line numbers shifted by a display header.
  vim.wo[M.reader.win].winbar = ((' Last Turn · %s · boundary %s%s%s'):format(
    turn.status or 'unknown', turn.boundary or 'unverified', M.new_changes and ' · New changes' or '',
    object(M.state.last_ignored) and ' · Capture warning (g? Diagnostics)' or '')):gsub('%%', '%%%%')
  local actions = {
    { id = 'refresh', label = 'Refresh status', run = function() M.refresh() end },
    { id = 'history', label = 'History', run = function() M.history(M.origin) end },
    { id = 'files', label = 'Changed files', run = M.files },
    { id = 'new', label = 'New changes', enabled = M.new_changes, run = M.open_new },
    { id = 'diagnostics', label = 'Assignment / capture diagnostics', run = function()
      require('tessera_review.panel').open({ id = 'review-last-turn-diagnostics', label = 'Last Turn diagnostics',
        origin = M.origin, source = M.origin, lines = M.diagnostic_lines() })
    end },
  }
  if require('tessera_review.review_notes').enabled then
    actions[#actions + 1] = { id = 'note', label = 'Add note', run = function()
      require('tessera_review.review_notes').compose()
    end }
    actions[#actions + 1] = { id = 'notes', label = 'Drafts', run = function()
      require('tessera_review.review_notes').list(M.origin)
    end }
  end
  if M.origin.from_hub then
    actions[#actions + 1] = { id = 'back', label = 'Back', primary = true, run = M.close }
  end
  M.reader:set(lines, actions)
  if not M.reader or not M.reader:valid() then return end
  -- Virtual display rows preserve exact saved-patch buffer line numbers.
  local virtual = {}
  for _, line in ipairs(M.diagnostic_lines()) do virtual[#virtual + 1] = { { line, 'DiagnosticWarn' } } end
  api.nvim_buf_clear_namespace(M.reader.buf, diagnostics_ns, 0, -1)
  api.nvim_buf_set_extmark(M.reader.buf, diagnostics_ns, 0, 0, {
    virt_lines = virtual, virt_lines_above = true, virt_lines_overflow = 'scroll',
  })
end

function M.open_iteration(turn, origin)
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled or not turn then return end
  origin = vim.deepcopy(origin or M.origin)
  if not origin or not origin.root then return end
  if not M.reader or not M.reader:valid() or M.origin.root ~= origin.root then
    M.close()
    M.origin = origin
    M.reader = require('tessera_review.panel').open({
      id = 'review-last-turn', label = 'Last Turn', origin = origin, source = origin, filetype = 'diff',
      on_close = function() stop(); M.reader, M.open = nil, nil end,
    })
  end
  if not M.reader or not M.reader:valid() then return end
  M.origin, M.open, M.new_changes = origin, vim.deepcopy(turn), false
  render()
  if not M.reader or not M.reader:valid() then return end
  if not M.timer then
    M.timer = vim.fn.timer_start(2000, function() M.refresh() end, { ['repeat'] = -1 })
  end
end

function M.refresh(done)
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled or not M.origin or M.polling then return end
  local generation, root = M.generation, M.origin.root
  M.polling = true
  runtime.call('turn', { 'turn', 'current', '--json' }, root, nil, function(code, data, _, stderr)
    if generation ~= M.generation then return end
    M.polling = false
    if code ~= 0 or not data then
      if M.reader and M.reader:valid() then
        vim.wo[M.reader.win].winbar = ' Last Turn · status unavailable · showing saved patch'
      end
      if done then vim.notify('Cannot read Last Turn: ' .. stderr) end
      return
    end
    if data.version ~= 1 or type(data.iterations) ~= 'table' then
      vim.notify('Unsupported Last Turn response version or shape'); return
    end
    if data.worktree ~= root then
      vim.notify('Last Turn returned a different worktree'); return
    end
    M.state = data
    if M.open then
      local current = object(data.current)
      local matching = current and current.id == M.open.id and current or nil
      for _, turn in ipairs(data.iterations or {}) do if turn.id == M.open.id then matching = turn end end
      if matching then M.open = vim.deepcopy(matching) end
      local latest = object(data.current) or object(data.latest)
      M.next = latest
      M.new_changes = latest ~= nil and latest.id ~= M.open.id
        and (latest.started_at or 0) > (M.open.started_at or 0)
      render() -- Updating an existing buffer never selects its tab.
    end
    if done then done(data) end
  end)
end

function M.open_latest(origin, guard)
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled then vim.notify('Last Turn capability is disabled'); return end
  origin = origin or require('tessera_review.source').snapshot()
  if not origin then return end
  if M.origin and M.origin.root ~= origin.root then M.close() end
  M.origin = vim.deepcopy(origin)
  local invoking_tab = api.nvim_get_current_tabpage()
  M.refresh(function(data)
    if guard and not require('tessera_review.source').matches(guard) then return end
    if api.nvim_get_current_tabpage() ~= invoking_tab then return end
    local turn = object(data.current) or object(data.latest)
    if turn then M.open_iteration(turn, origin); return end
    local assigned, ignored = object(data.assigned), object(data.last_ignored)
    local reason = assigned and ('Assigned ' .. assigned.host .. ' ' .. assigned.session .. '; no captured iteration yet.')
      or 'No agent is assigned to this worktree.'
    if ignored then reason = reason .. ' Latest ' .. tostring(ignored.event) .. ' from '
      .. tostring(ignored.session) .. ' ignored: ' .. tostring(ignored.reason) end
    require('tessera_review.review_welcome').explain(origin.root, {
      comparison = 'Last Turn', reason = reason, origin = origin,
    })
  end)
end

function M.open_new()
  if M.new_changes and M.next then M.open_iteration(M.next, M.origin) end
end
function M.history(origin)
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled then vim.notify('Last Turn capability is disabled'); return end
  origin = vim.deepcopy(origin or require('tessera_review.source').snapshot())
  if not origin then return end
  local generation = M.generation
  local invoking_tab = api.nvim_get_current_tabpage()
  local valid = require('tessera_review.panel').guard_for(api.nvim_get_current_win())
  runtime.call('turn', { 'turn', 'list', '--json' }, origin.root, nil, function(code, data, _, stderr)
    if generation ~= M.generation or api.nvim_get_current_tabpage() ~= invoking_tab then return end
    if valid and not valid() then return end
    if code ~= 0 or not data then vim.notify('Cannot list Last Turn: ' .. stderr); return end
    if data.version ~= 1 or type(data.iterations) ~= 'table' then
      vim.notify('Unsupported Last Turn response version or shape'); return
    end
    if data.worktree ~= origin.root then vim.notify('Last Turn returned a different worktree'); return end
    if runtime.capabilities.turn_compare then
      if M.is_current() then
        origin = { root = origin.root, win = M.reader.win, buf = M.reader.buf, tab = M.reader.tab }
      end
      require('tessera_review.history').open(origin, data)
      return
    end
    require('tessera_review.host').select(data.iterations or {}, { prompt = 'Last Turn history',
      format_item = function(turn)
        return tostring(turn.status) .. ' · ' .. tostring(turn.id) .. ' · ' .. tostring(turn.boundary or 'unverified')
      end }, runtime.guard(function(turn)
        if turn and generation == M.generation and api.nvim_get_current_tabpage() == invoking_tab
          and (not valid or valid()) then
          M.state = data
          M.open_iteration(turn, origin)
        end
      end))
  end)
end
function M.files()
  if not M.open or not M.reader then return end
  local reader, id = M.reader, M.open.id
  local valid = reader:guard()
  require('tessera_review.host').select(M.open.files or {}, { prompt = 'Last Turn files',
    format_item = function(file) return file.path end }, runtime.guard(function(file)
      if not file or not valid() or M.reader ~= reader or not M.open or M.open.id ~= id then return end
      for row, line in ipairs(api.nvim_buf_get_lines(reader.buf, 0, -1, false)) do
        if line:match('^diff %-%-git ') and line:find('b/' .. file.path, 1, true) then
          api.nvim_win_set_cursor(reader.win, { row, 0 }); return
        end
      end
    end))
end

function M.anchor(snapshot, range)
  local turn, root
  if M.reader and snapshot.buf == M.reader.buf then
    turn, root = M.open, M.origin.root
  else
    for reader in pairs(require('tessera_review.panel').readers) do
      if reader.buf == snapshot.buf and reader:valid() and reader.saved_turn
        and reader.patch_tick == api.nvim_buf_get_changedtick(snapshot.buf) then
        turn, root = reader.saved_turn, reader.source.root
      end
    end
    if not turn then return end
  end
  if not turn or type(turn.patch) ~= 'string' then return nil, 'No saved patch for this iteration' end
  local first, last = snapshot.cursor[1], snapshot.cursor[1]
  if range then first, last = math.min(unpack(range)), math.max(unpack(range)) end
  local lines = api.nvim_buf_get_lines(snapshot.buf, 0, -1, false)
  local old, new, hunk, section
  for row = 1, first do
    local line = lines[row] or ''
    if line:match('^diff ') then old, new, hunk = nil, nil, false; section = row end
    if not hunk then
      old = line:match('^%-%-%- a/([^\t]+)\t?$') or old
      new = line:match('^%+%+%+ b/([^\t]+)\t?$') or new
    end
    if line:match('^@@ ') then hunk = true end
  end
  if not hunk or not section then return nil, 'Select code inside a saved patch hunk' end
  local old_side, new_side = false, false
  for row = first, last do
    local line = lines[row] or ''
    if line:match('^@@') or line:match('^diff ') or line:match('^%-%-%-') or line:match('^%+%+%+')
      or not line:match('^[ +%-]') then return nil, 'Select one side inside one patch hunk' end
    old_side = old_side or line:sub(1, 1) == '-'
    new_side = new_side or line:sub(1, 1) == '+'
  end
  if old_side and new_side then return nil, 'Select one side of the saved patch' end
  local path = old_side and old or new
  if not path then return nil, 'Patch side has no file path' end
  local side = { source = 'patch', patch = turn.patch }
  return { root = root, path = path, side = old_side and 'old' or 'new',
    line_start = first, line_end = last, excerpt = table.concat(vim.list_slice(lines, first, last), '\n'),
    revision = { kind = 'last-turn', label = 'Last Turn · ' .. tostring(turn.status),
      iteration = turn.id, left = side, right = vim.deepcopy(side) } }
end
function M.teardown() M.close(); M.state, M.origin, M.next = {}, nil, nil; M.enabled = false end
return M
