-- Sent comments are immutable. Only the runtime can compare or record a verdict.
local api = vim.api
local runtime = require('tessera_review.runtime')
local host = require('tessera_review.host')
local M = {}
local states = { unchecked = 'To check', open = 'Still open', fixed = 'Fixed', recheck = 'File changed · check again' }
local locations = {
  same = 'Original text still present',
  moved = 'Original text found at a new line',
  changed = 'Text differs at the old position',
  ambiguous = 'Several matches · no line selected',
  missing = 'Original line no longer exists',
  unavailable = 'Cannot locate this source',
}

local function valid(item)
  return type(item) == 'table' and type(item.id) == 'string' and type(item.token) == 'string'
    and type(item.path) == 'string' and not item.path:find('[\r\n%z]')
    and type(item.text) == 'string' and type(item.before) == 'string'
    and states[item.decision] and locations[item.location]
    and (item.line == nil or type(item.line) == 'number' and item.line >= 1 and item.line % 1 == 0)
end

M.valid = valid

local function append(lines, text)
  vim.list_extend(lines, vim.split(text, '\n', { plain = true }))
end

function M.open(origin, source)
  local root = source.root
  local reader, items, index, request, detail_view, code_view, resize, watchers
  local refresh, show, decide, code
  local function back() reader:close() end
  local function call(operation, input, done)
    local guard = reader:guard()
    local ticket = {}
    request = ticket
    runtime.call('note_checks', { 'note', operation }, root, input and vim.json.encode(input), function(rc, data)
      if request ~= ticket or not guard() then return end
      if rc ~= 0 or not data or data.version ~= 1 or data.worktree ~= root
        or (input and data.id ~= input.id) or not done(data) then
        reader:set(nil, nil, { kind = 'warning', label = 'Could not verify · Refresh', action_id = 'refresh' })
      end
    end)
  end
  local function position(view)
    local ticket = request
    vim.schedule(function()
      if request == ticket and reader:valid() and api.nvim_get_current_tabpage() == reader.tab then
        api.nvim_win_call(reader.win, function() vim.fn.winrestview(view) end)
      end
    end)
  end
  local function common(go_back)
    return {
      { id = 'back', label = 'Back', primary = true, run = go_back },
      { id = 'refresh', label = 'Refresh', run = function() refresh() end },
    }
  end
  local function decisions(actions, item, primary)
    for _, value in ipairs({ 'fixed', 'open' }) do
      if value ~= item.decision and (value ~= 'fixed' or item.location ~= 'unavailable') then
        actions[#actions + 1] = { id = value, label = value == 'open' and item.decision == 'fixed' and 'Reopen' or states[value],
          priority = primary and 30 or 20, primary = primary,
          run = function() decide(item, value) end }
      end
    end
  end
  local function choose(remaining)
    local guard = reader:guard()
    local choices = remaining and vim.tbl_filter(function(item) return item.decision ~= 'fixed' end, items) or items
    host.select(choices, { prompt = remaining and 'Remaining comments' or 'Sent comments', format_item = function(item)
      return states[item.decision] .. ' · ' .. item.path .. (item.line and ':' .. item.line or '')
    end, describe_item = function(item) return item.text end }, runtime.guard(function(item)
      if not item or not guard() then return end
      for n, current in ipairs(items) do if current.id == item.id then show(n); return end end
    end))
  end
  show = function(n, view)
    index, request, code_view, resize = n, {}, nil, nil
    local item, actions = items[n], common(back)
    if not item then
      reader:set({ 'No sent comments yet.', '', 'Saved drafts appear here only after delivery is confirmed.' },
        actions, false)
      return
    end
    local fixed = 0
    for _, row in ipairs(items) do if row.decision == 'fixed' then fixed = fixed + 1 end end
    local lines = { ('%d/%d · %s'):format(index, #items, states[item.decision]),
      item.path .. (item.line and ':' .. item.line or ''), '', 'Comment' }
    append(lines, item.text)
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'Before' .. (item.original_line and ' · L' .. item.original_line or '')
    append(lines, item.before)
    lines[#lines + 1] = ''
    lines[#lines + 1] = 'Now · saved file'
    lines[#lines + 1] = locations[item.location]
    if type(item.current) == 'string' then append(lines, item.current) end
    lines[#lines + 1] = ''
    lines[#lines + 1] = ('%d fixed · %d remaining'):format(fixed, #items - fixed)
    lines[#lines + 1] = 'Decisions stay local.'
    if fixed == #items then table.insert(lines, 2, 'All comments marked fixed.') end
    if item.location ~= 'unavailable' then
      actions[#actions + 1] = { id = 'code', label = 'Code', priority = 40, run = function() code(item) end }
    end
    if #items > 1 then
      actions[#actions + 1] = { id = 'next', label = 'Next', priority = 30, run = function() show(n % #items + 1) end }
      if fixed < #items then
        actions[#actions + 1] = { id = 'remaining', label = 'Remaining · ' .. (#items - fixed),
          priority = 32, run = function() choose(true) end }
      end
      actions[#actions + 1] = { id = 'list', label = 'All comments', priority = 5, run = function() choose(false) end }
      actions[#actions + 1] = { id = 'prev', label = 'Previous', run = function() show((n - 2) % #items + 1) end }
    end
    decisions(actions, item, false)
    reader:set(lines, actions, false)
    position(view or { lnum = 1, col = 0, topline = 1 })
  end
  refresh = function()
    local selected = items and items[index] and items[index].id
    call('checks', nil, function(data)
      if type(data.items) ~= 'table' or not vim.islist(data.items) then return false end
      local target
      for n, item in ipairs(data.items) do
        if not valid(item) then return false end
        if item.id == selected or not target and item.decision ~= 'fixed' then target = n end
      end
      items = data.items
      if source.update_hub then source.update_hub('checks', data) end
      show(target or 1)
      return true
    end)
  end
  decide = function(item, value)
    call('decide', { id = item.id, token = item.token, decision = value }, function()
      refresh()
      return true
    end)
  end
  code = function(item)
    detail_view = api.nvim_win_call(reader.win, vim.fn.winsaveview)
    call('code', { id = item.id, token = item.token }, function(data)
      if type(data.code) ~= 'string' or data.code:find('%z') then return false end
      local lines = vim.split(data.code, '\n', { plain = true })
      if #lines > 1 and lines[#lines] == '' then table.remove(lines) end
      local row = item.line or 1
      if not lines[row] or (item.line and data.line ~= row) then return false end
      for n, line in ipairs(lines) do
        lines[n] = (n == item.line and '› ' or '  ') .. n .. '  ' .. line:gsub('\r$', '')
      end
      local actions = common(function() show(index, detail_view) end)
      decisions(actions, item, true)
      local label = not item.line and 'Saved file · no exact line'
        or item.location == 'changed' and ('Saved file · old position L' .. row) or ('Saved file · L' .. row)
      reader:set(lines, actions, { kind = 'info', label = label, action_id = 'refresh' })
      code_view = { lnum = row, col = 0, topline = math.max(1, row - 3) }
      position(code_view)
      return true
    end)
  end
  if api.nvim_get_current_tabpage() ~= origin.tab or api.nvim_get_current_win() ~= origin.win
    or api.nvim_win_get_buf(origin.win) ~= origin.buf then return end
  reader = require('tessera_review.panel').open({ id = 'review-checks', label = 'Check fixes',
    origin = { win = origin.win, buf = origin.buf, tab = origin.tab, root = root },
    source = source, lines = { 'Reading saved files…' }, actions = common(back),
    on_close = function()
      if watchers then api.nvim_del_augroup_by_id(watchers) end
    end })
  if not reader then return end
  -- Neovim can move the cursor before the new chrome height is committed.
  -- Keep the user's last code position, including manual scrolling.
  watchers = api.nvim_create_augroup('TesseraChecks' .. reader.buf, {})
  api.nvim_create_autocmd({ 'CursorMoved', 'WinScrolled' }, { group = watchers, callback = function()
    if code_view and not resize and reader:valid() and api.nvim_get_current_win() == reader.win then
      code_view = vim.fn.winsaveview()
    end
  end })
  api.nvim_create_autocmd('VimResized', { group = watchers, callback = function()
    if not code_view or not reader:valid() or api.nvim_get_current_tabpage() ~= reader.tab then return end
    local marker = {}
    resize = marker
    position(code_view)
    vim.schedule(function() if resize == marker then resize = nil end end)
  end })
  refresh()
end

return M
