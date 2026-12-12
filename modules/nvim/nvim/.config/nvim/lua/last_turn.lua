-- Last Turn snapshots shown inside Changes, with explicit history and refresh.
local M = {
  state = { current = nil, latest = nil, count = 0 },
  open = nil,
  new_changes = false,
  timer = nil,
  polling = false,
  last_refresh = 0,
  generation = 0,
}

local api = vim.api
local function ui() return require('layout_ui') end
local function agent() return require('agent_ui') end
local function feedback(text) agent().feedback(text) end

local function json_decode(text)
  local ok, value = pcall(vim.json.decode, text or '')
  return ok and type(value) == 'table' and value or nil
end

local function nilable(value) return value ~= vim.NIL and value or nil end

local function normalize_turn(turn)
  if type(turn) ~= 'table' then return nil end
  for _, key in ipairs({ 'patch', 'stopped_at', 'ended_at', 'turn_id', 'error' }) do
    if turn[key] == vim.NIL then turn[key] = nil end
  end
  if turn.files == vim.NIL then turn.files = {} end
  return turn
end

local function normalize_state(value)
  value.assigned = nilable(value.assigned)
  value.last_ignored = nilable(value.last_ignored)
  if type(value.last_ignored) == 'table' then value.last_ignored.assigned = nilable(value.last_ignored.assigned) end
  value.current = normalize_turn(nilable(value.current))
  value.latest = normalize_turn(nilable(value.latest))
  if value.iterations == vim.NIL then value.iterations = {} end
  for index, turn in ipairs(value.iterations or {}) do value.iterations[index] = normalize_turn(turn) end
  return value
end

local function short_target(target)
  if type(target) ~= 'table' then return 'agent' end
  return (target.host or 'agent') .. ' ' .. ((target.session or ''):sub(1, 8))
end

local function unavailable_reason(state)
  local assigned, ignored = state.assigned, state.last_ignored
  if assigned and ignored then
    return ('Assigned %s, but the latest %s event from %s was ignored (%s).')
      :format(short_target(assigned), ignored.event or 'agent', (ignored.session or ''):sub(1, 8),
        ignored.reason or 'not captured')
  elseif assigned then
    return ('Assigned %s, but no turn has been captured yet. Last Turn starts with the next prompt after assignment; earlier work is not retroactive.')
      :format(short_target(assigned))
  elseif ignored then
    return ('No agent is assigned to this worktree. The latest %s event from %s was ignored (%s).')
      :format(ignored.event or 'agent', (ignored.session or ''):sub(1, 8),
        ignored.reason or 'not-assigned')
  end
  return 'No agent turn has been captured for this worktree yet. Assign a session with :ReviewAgent or pln agent --bind.'
end

local function run(args, root, callback)
  local ok, error = pcall(vim.system, args, {
    cwd = root, text = true, timeout = 30000,
  }, vim.schedule_wrap(function(result)
    callback(result.code, json_decode(result.stdout), result.stdout or '', result.stderr or '')
  end))
  if not ok then callback(1, nil, '', tostring(error)) end
end

function M.available()
  return vim.fn.executable('pln') == 1
end

function M.has_turn()
  return (M.state.current or M.state.latest) ~= nil
end

local function started(turn)
  return turn and turn.started_at or 0
end

local function open_status()
  if not M.open then return nil end
  if M.open.status == 'running' or M.open.status == 'stopping' then return 'Running' end
  return ({ completed = 'Completed', failed = 'Failed', interrupted = 'Interrupted',
    incomplete = 'Incomplete' })[M.open.status] or 'Last Turn'
end

function M.label()
  local turn = M.state.current or M.state.latest
  if not turn then return 'Last Turn' end
  if turn.status == 'running' or turn.status == 'stopping' then return 'Last Turn ↻' end
  return 'Last Turn'
end

function M.open_info() return M.open end
function M.worktree() return M.state and M.state.worktree or nil end
function M.patch_info()
  if not M.open or not M.open.turn then return nil end
  return { id = M.open.id, patch = M.open.turn.patch, status = M.open.status,
    label = 'Last Turn · ' .. (open_status() or '') }
end
function M.is_current()
  if not M.open then return false end
  if M.open.mobile then
    local state = ui().active() and ui().state()
    return state and state.kind == 'lastturn' and M.open.tab == api.nvim_get_current_tabpage() or false
  end
  return M.open.tab == api.nvim_get_current_tabpage()
end

function M.new_changes_pending()
  if not M.new_changes then return nil end
  return M.state.latest or M.state.current
end

local function patch_text(turn)
  if not turn or not turn.patch then return nil, 'This iteration has no saved patch' end
  if not turn.patch_exists then return nil, 'The saved patch is unavailable' end
  local ok, lines = pcall(vim.fn.readfile, turn.patch)
  if not ok then return nil, 'Cannot read the saved patch' end
  return table.concat(lines, '\n')
end

local function prefix(turn)
  local harness = turn.harness or 'agent'
  local session = (turn.session or ''):sub(1, 8)
  local status = turn.status or 'unknown'
  local files = #(turn.files or {})
  local lines = {
    (' Last Turn · %s · %s %s · %d file(s) · boundary %s '):format(
      status, harness, session, files, turn.boundary or 'unverified'),
  }
  local ignored = M.state.last_ignored
  if ignored then
    local assigned = M.state.assigned
    lines[#lines + 1] = assigned
      and (' Warning: latest %s from %s was ignored (%s); assigned to %s.')
        :format(ignored.event or 'agent', (ignored.session or ''):sub(1, 8),
          ignored.reason or 'not captured', short_target(assigned))
      or (' Warning: no agent is assigned; latest %s from %s was ignored (%s).')
        :format(ignored.event or 'agent', (ignored.session or ''):sub(1, 8),
          ignored.reason or 'not-assigned')
  end
  lines[#lines + 1] = ''
  return lines
end

local function contents(turn)
  local patch, error = patch_text(turn)
  local lines = prefix(turn)
  if patch then
    for _, line in ipairs(vim.split(patch, '\n', { plain = true })) do lines[#lines + 1] = line end
    if patch == '' then lines[#lines + 1] = 'No worktree changes were observed in this iteration.' end
  else
    lines[#lines + 1] = error
  end
  return lines
end

local function set_buffer(buf, lines)
  if not (buf and api.nvim_buf_is_valid(buf)) then return end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local restore_selected

local function refresh_mobile(turn)
  local state = ui().state()
  if not state or state.kind ~= 'lastturn' or not M.is_current() then return false end
  if not state.patch or not api.nvim_buf_is_valid(state.patch) then return false end
  local win = state.win
  local saved
  if win and api.nvim_win_is_valid(win) then saved = api.nvim_win_call(win, vim.fn.winsaveview) end
  set_buffer(state.patch, contents(turn))
  state.review = state.review or {}
  state.review.mode, state.review.id, state.review.title = 'lastturn', turn.id,
    'Last Turn · ' .. open_status()
  state.kind, state.compare_title = 'lastturn', 'Last Turn · ' .. open_status()
  if saved and win and api.nvim_win_is_valid(win) then
    api.nvim_win_call(win, function() vim.fn.winrestview(saved) end)
  end
  restore_selected()
  return true
end

local function refresh_desktop(turn)
  local buf = M.open and M.open.buf
  if not (buf and api.nvim_buf_is_valid(buf)) then return false end
  if M.open.tab ~= api.nvim_get_current_tabpage() then return false end
  local win = M.open.win
  local saved
  if win and api.nvim_win_is_valid(win) then saved = api.nvim_win_call(win, vim.fn.winsaveview) end
  set_buffer(buf, contents(turn))
  if M.open.win and api.nvim_win_is_valid(M.open.win) then
    local running = M.open.status == 'running' or M.open.status == 'stopping'
    vim.wo[M.open.win].winbar = ' Last Turn ' .. ui().badge(open_status() or '',
      running and 'running' or (M.open.status == 'completed' and 'completed' or 'muted'))
    .. ' %#AgentWinBarButton#%@v:lua.AgentUI.change_mode@[ Scope ]%X%* '
  end
  if saved and win and api.nvim_win_is_valid(win) then
    api.nvim_win_call(win, function()
      local line = math.max(1, saved.lnum)
      local count = api.nvim_buf_line_count(buf)
      api.nvim_win_set_cursor(win, { math.min(line, count), 0 })
      vim.fn.winrestview({
        lnum = math.min(line, count), col = 0, topline = math.max(1, math.min(saved.topline, count)),
      })
    end)
  end
  restore_selected()
  return true
end

local function refresh_open()
  if not M.open then return end
  local turn = M.state.current
  if not turn or turn.id ~= M.open.id then
    for _, row in ipairs(M.state.iterations or {}) do
      if row.id == M.open.id then turn = row; break end
    end
  end
  if not turn then return end
  M.open.status = turn.status
  M.open.turn = turn
  if not M.open.mobile then refresh_desktop(turn) else refresh_mobile(turn) end
end

local function stop_timer()
  if M.timer then
    pcall(vim.fn.timer_stop, M.timer)
    M.timer = nil
  end
end

local function start_timer()
  if M.timer then return end
  local interval = tonumber(vim.env.TESSERA_LAST_TURN_POLL_MS) or 2000
  M.timer = vim.fn.timer_start(math.max(100, interval), function()
    if M.open then M.refresh(nil, true) end
  end, { ['repeat'] = -1 })
end

function M.refresh(done, force)
  if not M.available() then
    if done then done(M.state) end
    return
  end
  if M.polling then
    if done then M.waiting = done end
    return
  end
  if not force and vim.uv.now() - (M.last_refresh or 0) < 5000 then
    if done then done(M.state) end
    return
  end
  local root = agent().project_root()
  local generation = M.generation
  M.polling = true
  run({ 'pln', 'turn', 'current', '--json' }, root, function(code, value, _, stderr)
    M.polling = false
    if M.generation ~= generation then
      if done then done(M.state) end
      return
    end
    M.last_refresh = vim.uv.now()
    if code ~= 0 or not value then
      if done then done(M.state) end
      return
    end
    local previous = M.state.latest
    M.state = normalize_state(value)
    M.state.iterations = M.state.iterations or {}
    if M.open then
      local opened = M.state.current
      if not opened or opened.id ~= M.open.id then
        for _, row in ipairs(M.state.iterations) do
          if row.id == M.open.id then opened = row; break end
        end
      end
      if opened then
        M.open.status = opened.status
        M.open.turn = opened
        refresh_open()
        local latest = M.state.latest
        local was_new = M.new_changes
        if latest and latest.id ~= M.open.id and started(latest) > started(opened) then
          M.new_changes = true
        end
        if not was_new and M.new_changes then feedback('New Last Turn changes are available') end
      end
    end
    M.redraw()
    local waiting = M.waiting
    M.waiting = nil
    if done then done(M.state, previous) end
    if waiting then waiting(M.state) end
  end)
end

function M.redraw()
  pcall(vim.cmd, 'redrawtabline')
  pcall(vim.cmd, 'redrawstatus')
end

local function last_turn_tabline()
  local responsive = ui()
  local running = M.open.status == 'running' or M.open.status == 'stopping'
  local kind = running and 'running'
    or (M.open.status == 'completed' and 'completed' or 'muted')
  local status = responsive.badge(open_status() or '', kind)
  local buttons = '%@v:lua.AgentUI.last_turn_files@ ' .. responsive.button_label('Files') .. ' %X '
    .. '%@v:lua.AgentUI.last_turn_history@ ' .. responsive.button_label('History') .. ' %X '
  if require('review_notes').available() then
    buttons = buttons .. '%@v:lua.AgentUI.review_note@ ' .. responsive.button_label('Note') .. ' %X '
      .. '%@v:lua.AgentUI.review_notes@ ' .. require('review_notes').label() .. ' %X '
  end
  if M.new_changes then
    buttons = '%@v:lua.AgentUI.last_turn_new@ ' .. responsive.badge('New changes', 'new_changes') .. ' ' .. buttons
  end
  return '%#BufferLineFill#%@v:lua.AgentUI.back@ ' .. responsive.button_label('Back') .. ' %X'
    .. '%#BufferLineBufferSelected# %< Changes · Last Turn ' .. status
    .. '%#BufferLineFill#%=' .. buttons
end

function M.tabline() if M.open and not M.open.mobile and M.open.tab == api.nvim_get_current_tabpage() then return last_turn_tabline() end end

function M.desktop_open(turn)
  local lines = contents(turn)
  local tab = api.nvim_get_current_tabpage()
  if M.open and not M.open.mobile and M.open.tab and api.nvim_tabpage_is_valid(M.open.tab)
    and M.open.buf and api.nvim_buf_is_valid(M.open.buf) then
    api.nvim_set_current_tabpage(M.open.tab)
    tab = M.open.tab
    M.open.win = api.nvim_get_current_win()
  else
    M.open = nil
    vim.cmd('tabnew')
    tab = api.nvim_get_current_tabpage()
    local buf = api.nvim_create_buf(false, false)
    vim.bo[buf].buftype = 'nofile'
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'diff'
    vim.bo[buf].modifiable = false
    api.nvim_set_current_buf(buf)
    M.open = { id = turn.id, tab = tab, buf = buf, win = api.nvim_get_current_win(),
      mobile = false, status = turn.status, turn = turn }
  end
  refresh_desktop(turn)
  M.open.id, M.open.status, M.open.turn = turn.id, turn.status, turn
  vim.wo[M.open.win].number = false
  vim.wo[M.open.win].relativenumber = false
  vim.wo[M.open.win].wrap = false
  vim.wo[M.open.win].signcolumn = 'no'
  local running = M.open.status == 'running' or M.open.status == 'stopping'
    vim.wo[M.open.win].winbar = ' Last Turn ' .. ui().badge(open_status() or '',
      running and 'running' or (M.open.status == 'completed' and 'completed' or 'muted'))
    .. ' %#AgentWinBarButton#%@v:lua.AgentUI.change_mode@[ Scope ]%X%* '
  M.open.win = api.nvim_get_current_win()
  vim.keymap.set('n', 'q', M.close, { buffer = M.open.buf, desc = 'Close Last Turn' })
  vim.keymap.set('n', '<Esc>', M.close, { buffer = M.open.buf, desc = 'Close Last Turn' })
  return M.open
end

function M.mobile_open(turn)
  if M.open and not M.open.mobile then M.open = nil end
  ui().ensure()
  local state = ui().state()
  if not state then return end
  if not state.patch or not api.nvim_buf_is_valid(state.patch) then
    state.patch = api.nvim_create_buf(false, true)
    vim.bo[state.patch].filetype = 'diff'
  end
  if state.kind ~= 'lastturn' and state.review then
    state.last_turn_previous = vim.deepcopy(state.review)
  end
  if state.kind ~= 'lastturn' then
    ui().remember(state)
    state.kind = 'lastturn'
    state.token = nil
    api.nvim_win_set_buf(state.win, state.patch)
  end
  M.open = { id = turn.id, mobile = true, status = turn.status, turn = turn,
    tab = api.nvim_get_current_tabpage() }
  refresh_mobile(turn)
  ui().decorate(state)
  vim.keymap.set('n', 'q', M.close, { buffer = state.patch, desc = 'Close Last Turn' })
  vim.keymap.set('n', '<Esc>', M.close, { buffer = state.patch, desc = 'Close Last Turn' })
  return M.open
end

local function find_file_row(buf, path)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  for row, line in ipairs(lines) do
    if line:match('^diff %-%-git ') and line:find('b/' .. path, 1, true) then return row end
  end
end

local function jump_to_file(path)
  if not M.open or not path then return end
  local buf = M.open.mobile and ui().state() and ui().state().patch or M.open.buf
  if not (buf and api.nvim_buf_is_valid(buf)) then return end
  M.open.selected = path
  local row = find_file_row(buf, path)
  local win = M.open.mobile and ui().state().win or M.open.win
  if row and win and api.nvim_win_is_valid(win) then
    api.nvim_win_call(win, function()
      api.nvim_win_set_cursor(win, { row, 0 })
      vim.fn.winrestview({ lnum = row, col = 0, topline = row })
    end)
  end
end

restore_selected = function()
  if not M.open or not M.open.selected then return end
  local buf = M.open.mobile and ui().state() and ui().state().patch or M.open.buf
  local row = buf and find_file_row(buf, M.open.selected)
  local win = M.open.mobile and ui().state().win or M.open.win
  if row and win and api.nvim_win_is_valid(win) then
    api.nvim_win_call(win, function()
      local count = api.nvim_buf_line_count(buf)
      row = math.min(row, count)
      api.nvim_win_set_cursor(win, { row, 0 })
      vim.fn.winrestview({ lnum = row, col = 0, topline = row })
    end)
  end
end

function M.files()
  local turn = M.open and M.open.turn
  if not turn then return end
  local entries = {}
  for _, file in ipairs(turn.files or {}) do
    local status = file.status or ''
    local icon = status:find('A') and '＋' or status:find('D') and '×' or '●'
    entries[#entries + 1] = {
      label = ('%s %s  +%s −%s'):format(icon, file.path or '',
        tostring(file.additions or 0), tostring(file.deletions or 0)),
      icon = icon,
      action = function() jump_to_file(file.path) end,
    }
  end
  if #entries == 0 then entries[1] = { label = 'No changed files', action = function() end } end
  ui().actions(entries, 'Last Turn files', function() M.open_latest() end)
end

function M.open_iteration(turn)
  if not turn then return end
  if M.open and M.open.id ~= turn.id then M.open.selected = nil end
  M.generation = M.generation + 1
  M.new_changes = false
  if ui().active() then M.mobile_open(turn) else M.desktop_open(turn) end
  M.redraw()
  start_timer()
end

function M.open_id(id)
  if not id then return end
  for _, row in ipairs(M.state.iterations or {}) do
    if row.id == id then
      M.generation = M.generation + 1
      M.open_iteration(row)
      return
    end
  end
  M.refresh(function(state)
    for _, row in ipairs(state.iterations or {}) do
      if row.id == id then M.open_iteration(row); return end
    end
    feedback('That Last Turn iteration is no longer retained')
  end, true)
end

function M.open_latest()
  if not M.available() then feedback('Install Tessera Review to use Last Turn'); return end
  local root = agent().project_root()
  M.refresh(function(state)
    local turn = state.current or state.latest
    if not turn then
      require('review_welcome').explain(root, {
        comparison = 'Last Turn',
        reason = unavailable_reason(state),
        primary_label = 'Uncommitted',
        primary = function()
          require('browser_review').open(root, { 'uncommitted' }, feedback)
        end,
      })
      return
    end
    M.open_iteration(turn)
  end, true)
end

function M.sync_layout()
  if not M.open then return end
  local mobile = ui().active()
  if mobile == M.open.mobile then return end
  local id = M.open.id
  M.close()
  M.open_id(id)
end

function M.open_new()
  local turn = M.new_changes_pending()
  if not turn then return end
  M.open_iteration(turn)
end

function M.close()
  M.generation = M.generation + 1
  stop_timer()
  if M.timer then M.timer = nil end
  local info = M.open
  M.open = nil
  M.new_changes = false
  if not info then return end
  if info.mobile then
    local state = ui().state()
    if state and api.nvim_buf_is_valid(state.patch) then
      pcall(vim.keymap.del, 'n', 'q', { buffer = state.patch })
      pcall(vim.keymap.del, 'n', '<Esc>', { buffer = state.patch })
      vim.bo[state.patch].modifiable = true
      api.nvim_buf_set_lines(state.patch, 0, -1, false, {})
      vim.bo[state.patch].modifiable = false
    end
    local previous = state and state.last_turn_previous
    if state then
      state.last_turn_previous = nil
      if state.review and state.review.mode == 'lastturn' then state.review = previous end
    end
    ui().editor()
    if previous and previous.mode and previous.mode ~= 'lastturn' then
      ui().git(previous.mode, previous.revision, previous.root, previous.title)
    end
  elseif info.tab and api.nvim_tabpage_is_valid(info.tab) then
    api.nvim_set_current_tabpage(info.tab)
    vim.cmd('tabclose')
  end
  M.redraw()
end

function M.history()
  local root = agent().project_root()
  run({ 'pln', 'turn', 'list', '--json' }, root, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot list Last Turn iterations: ' .. vim.trim(stderr)); return end
    value = normalize_state(value)
    local entries = {}
    for _, turn in ipairs(value.iterations or {}) do
      local status = turn.status
      local icon = status == 'completed' and '✓' or status == 'running' and '●'
        or status == 'interrupted' and '■' or status == 'failed' and '×' or '?'
      local label = ('%s %s · %s · %s · %d file(s)'):format(
        icon, status, (turn.harness or ''):gsub('^%l', string.upper),
        (turn.id or ''):sub(1, 8), #(turn.files or {}))
      entries[#entries + 1] = { label = label, icon = icon, action = function() M.open_iteration(turn) end }
    end
    if #entries == 0 then entries[#entries + 1] = { label = 'No captured iterations', action = function() end } end
    ui().actions(entries, 'Last Turn history', function() M.open_latest() end)
  end)
end

function M.new_changes_action()
  local turn = M.new_changes_pending()
  if not turn then return end
  M.open_iteration(turn)
end

function M.setup()
  _G.TesseraLastTurn = M
  vim.api.nvim_create_user_command('LastTurn', M.open_latest, {})
  vim.api.nvim_create_user_command('LastTurnHistory', M.history, {})
  vim.keymap.set('n', '<leader>gl', M.open_latest, { desc = 'Open Last Turn' })
  vim.api.nvim_create_autocmd('VimResized', {
    callback = function()
      vim.schedule(function()
        if not M.open then return end
        M.sync_layout()
        M.redraw()
      end)
    end,
  })
  vim.api.nvim_create_autocmd('TabClosed', {
    callback = function()
      if M.open and not M.open.mobile then
        if not M.open.tab or not api.nvim_tabpage_is_valid(M.open.tab) then
          M.open = nil
          stop_timer()
          M.redraw()
        end
      end
    end,
  })
  vim.schedule(function() M.refresh() end)
end

return M
