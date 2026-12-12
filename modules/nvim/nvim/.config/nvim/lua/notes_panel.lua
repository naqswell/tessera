-- A mouse-first sheet for editor notes: drafts, confirmation, pending delivery.
-- One surface, one primary action, no hidden state.
local M = { state = nil }
local api = vim.api
local ns = api.nvim_create_namespace('TesseraNotesPanel')

local function ui() return require('layout_ui') end

local function dims()
  local mobile = ui().active()
  local width = mobile and math.max(20, vim.o.columns)
    or math.min(84, math.max(20, vim.o.columns - 8))
  local height = mobile and math.max(8, vim.o.lines - vim.o.cmdheight)
    or math.min(24, vim.o.lines - 6)
  return width, height, mobile
end

local function byte_bounds(text, first, last)
  local chars = vim.fn.strchars(text)
  local function offset(target)
    local width, index = 0, 0
    while index < chars and width < target - 1 do
      width = width + vim.fn.strdisplaywidth(vim.fn.strcharpart(text, index, 1))
      index = index + 1
    end
    return vim.fn.byteidx(text, index)
  end
  return offset(first), offset(last + 1)
end

local function display_column(text, byte_column)
  return vim.fn.strdisplaywidth(text:sub(1, math.max(0, byte_column - 1))) + 1
end

local function fit(text, width)
  text = text or ''
  if vim.fn.strdisplaywidth(text) > width then
    local out = text
    while vim.fn.strdisplaywidth(out) > width - 1 and vim.fn.strchars(out) > 0 do
      out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1)
    end
    text = out .. '…'
  end
  return text .. string.rep(' ', math.max(0, width - vim.fn.strdisplaywidth(text)))
end

local function button_row(buttons, width)
  if width < 32 and #buttons > 1 then
    local lines, ranges = {}, {}
    for _, button in ipairs(buttons) do
      local card = ui().button_lines(button.label, width, button.icon or ui().icon(button.label))
      local start = #lines + 1
      for row = 1, 3 do lines[start + row - 1] = card[row] end
      ranges[#ranges + 1] = { label = button.label, first = 1, last = width, row = start,
        action = button.action, primary = button.primary }
    end
    return lines, ranges
  end
  local weights, total = {}, 0
  for index, button in ipairs(buttons) do
    weights[index] = button.primary and 1.45 or 1
    total = total + weights[index]
  end
  local sizes, used = {}, 0
  for index = 1, #buttons do
    local size = index == #buttons and (width - used)
      or math.floor(width * weights[index] / total)
    size = math.max(8, size)
    sizes[index] = size
    used = used + size
  end
  if used > width then sizes[#sizes] = math.max(1, sizes[#sizes] - (used - width)) end
  local lines, ranges, first = { '', '', '' }, {}, 1
  for index, button in ipairs(buttons) do
    local size = sizes[index]
    local card = ui().button_lines(button.label, size, button.icon or ui().icon(button.label))
    for row = 1, 3 do lines[row] = lines[row] .. card[row] end
    ranges[#ranges + 1] = {
      label = button.label,
      first = first,
      last = first + size - 1,
      action = button.action,
      primary = button.primary,
    }
    first = first + size
  end
  return lines, ranges
end

local function build(spec)
  local state = M.state
  local width, height = state.width, state.height
  local inner = math.max(10, width)
  local lines, hits, marks = {}, {}, {}

  local function push(text, hl, action, action_first, action_last)
    local line = fit(text, inner)
    lines[#lines + 1] = line
    local row = #lines
    if hl then marks[#marks + 1] = { row = row, hl = hl } end
    if action then
      hits[#hits + 1] = { line = row, first = action_first or 1, last = action_last or inner, action = action }
    end
    return row
  end

  local body = spec.body or {}
  local buttons = spec.buttons or {}
  local button_lines, button_ranges = button_row(buttons, width)
  local total_buttons = #button_lines

  if height < 4 + total_buttons + 3 then
    push('Screen too small', 'Title')
    push('Raise the window or widen the terminal.', 'Comment')
    local close_lines, close_ranges = button_row({
      { label = 'Close', icon = '×', action = function() M.close() end },
    }, width)
    local start = #lines + 1
    for _, line in ipairs(close_lines) do lines[#lines + 1] = line end
    for _, range in ipairs(close_ranges) do
      for row = 0, 2 do
        hits[#hits + 1] = { line = start + row, first = range.first, last = range.last,
          action = range.action }
      end
    end
    while #lines < height do push('') end
    return lines, hits, marks, start, close_ranges
  end

  local function append_buttons()
    local start = #lines + 1
    for _, line in ipairs(button_lines) do lines[#lines + 1] = line end
    for _, range in ipairs(button_ranges) do
      local base = start + (range.row or 1) - 1
      for row = 0, 2 do
        hits[#hits + 1] = { line = base + row, first = range.first,
          last = range.last, action = range.action, primary = range.primary }
      end
    end
    return start
  end

  local function append_body(room)
    local total = #body
    local max_scroll = math.max(0, total - room)
    state.scroll = math.max(0, math.min(state.scroll or 0, max_scroll))
    local first = state.scroll + 1
    local last = math.min(total, first + room - 1)
    if state.scroll > 0 then push(('  ▲ %d more'):format(state.scroll), 'Comment') end
    for index = first, last do
      local item = body[index]
      if type(item) == 'string' then item = { text = item } end
      local row = push(item.text, item.hl)
      for _, range in ipairs(item.hits or {}) do
        hits[#hits + 1] = { line = row, first = range.first or 1, last = range.last or inner,
          action = range.action }
      end
      if item.action then
        hits[#hits + 1] = { line = row, first = item.first or 1, last = item.last or inner,
          action = item.action }
      end
    end
    local below = total - last
    if below > 0 then push(('  ▼ %d more'):format(below), 'Comment') end
  end

  push(spec.title or 'Drafts', 'Title')
  for _, line in ipairs(spec.subtitle or {}) do push(line, 'Comment') end
  if not spec.subtitle or #spec.subtitle == 0 then push('') end
  push('')

  local button_start
  if state.mobile then
    button_start = append_buttons()
    append_body(math.max(1, height - #lines - 3))
    while #lines < height do push('') end
  else
    append_body(math.max(1, height - #lines - total_buttons - 3))
    while #lines < height - total_buttons do push('') end
    button_start = append_buttons()
  end

  return lines, hits, marks, button_start, button_ranges
end

function M.render()
  local state = M.state
  if not state or not api.nvim_buf_is_valid(state.buf) then return end
  local spec = state.builder()
  local lines, hits, marks, button_start, button_ranges = build(spec)
  state.spec = spec
  state.hits, state.button_start, state.buttons = hits, button_start, button_ranges
  vim.bo[state.buf].modifiable = true
  api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
  vim.bo[state.buf].modifiable = false
  api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)
  for _, mark in ipairs(marks) do
    api.nvim_buf_set_extmark(state.buf, ns, mark.row - 1, 0, {
      end_col = #lines[mark.row], hl_group = mark.hl,
    })
  end
  for _, range in ipairs(button_ranges) do
    if range.primary and range.action then
      local base = button_start + (range.row or 1) - 1
      for row = 0, 2 do
        local text = lines[base + row]
        local first_byte, last_byte = byte_bounds(text, range.first, range.last)
        api.nvim_buf_set_extmark(state.buf, ns, base + row - 1, first_byte, {
          end_col = last_byte, hl_group = 'AgentWinBarButton',
        })
      end
    end
  end
end

function M.hit(line, column, units)
  local state = M.state
  if not state or not api.nvim_buf_is_valid(state.buf) then return false end
  local text = api.nvim_buf_get_lines(state.buf, line - 1, line, false)[1] or ''
  local visible = units == 'display' and column or display_column(text, column)
  for _, hit in ipairs(state.hits or {}) do
    if line == hit.line and visible >= hit.first and visible <= hit.last and hit.action then
      hit.action()
      return true
    end
  end
  return false
end

local function click()
  local state = M.state
  if not state or not api.nvim_win_is_valid(state.win) then return end
  local pos = vim.fn.getmousepos()
  if pos.winid ~= state.win then return end
  M.hit(pos.line, pos.column)
end

local function scroll(delta)
  local state = M.state
  if not state then return end
  state.scroll = math.max(0, (state.scroll or 0) + delta)
  M.render()
end

function M.close()
  local state = M.state
  M.state = nil
  if not state then return end
  if state.autocmd then pcall(api.nvim_del_autocmd, state.autocmd) end
  if state.leave then pcall(api.nvim_del_autocmd, state.leave) end
  local on_close = state.on_close
  if state.win and api.nvim_win_is_valid(state.win) then pcall(api.nvim_win_close, state.win, true) end
  if state.buf and api.nvim_buf_is_valid(state.buf) then pcall(api.nvim_buf_delete, state.buf, { force = true }) end
  if state.origin and api.nvim_win_is_valid(state.origin) then pcall(api.nvim_set_current_win, state.origin) end
  if on_close then on_close() end
end

function M.open(builder, opts)
  M.close()
  opts = opts or {}
  local width, height, mobile = dims()
  local origin = api.nvim_get_current_win()
  if mobile then
    local current = ui().state()
    if current and current.win and api.nvim_win_is_valid(current.win) then origin = current.win end
  end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].filetype = 'text'
  local row = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local win = api.nvim_open_win(buf, true, {
    relative = 'editor', row = row, col = col, width = width, height = height,
    border = 'none', style = 'minimal', zindex = 100, mouse = true,
  })
  vim.wo[win].wrap = false
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].foldcolumn = '0'
  vim.wo[win].winhighlight = 'Normal:NormalFloat,WinBar:Title'
  M.state = { buf = buf, win = win, origin = origin, builder = builder,
    width = width, height = height, mobile = mobile, scroll = 0, on_close = opts.on_close }
  local state = M.state
  state.autocmd = api.nvim_create_autocmd('WinClosed', {
    callback = function(args)
      if M.state == state and tonumber(args.match) == state.win then M.close() end
    end,
  })
  state.leave = api.nvim_create_autocmd('WinLeave', {
    callback = function()
      vim.schedule(function()
        if M.state == state and api.nvim_get_current_win() ~= state.win then M.close() end
      end)
    end,
  })
  vim.keymap.set('n', '<LeftMouse>', click, { buffer = buf, desc = 'Choose sheet action' })
  vim.keymap.set('n', '<Esc>', function() M.close() end, { buffer = buf, desc = 'Close sheet' })
  vim.keymap.set('n', 'q', function() M.close() end, { buffer = buf, desc = 'Close sheet' })
  vim.keymap.set('n', '<Down>', function() scroll(1) end, { buffer = buf })
  vim.keymap.set('n', '<Up>', function() scroll(-1) end, { buffer = buf })
  vim.keymap.set('n', '<C-d>', function() scroll(5) end, { buffer = buf })
  vim.keymap.set('n', '<C-u>', function() scroll(-5) end, { buffer = buf })
  vim.keymap.set('n', '<ScrollWheelDown>', function() scroll(2) end, { buffer = buf })
  vim.keymap.set('n', '<ScrollWheelUp>', function() scroll(-2) end, { buffer = buf })
  M.render()
end

function M.update(builder)
  if not M.state then return end
  if builder then M.state.builder = builder end
  M.render()
end

-- Test and keyboard hooks: activate a button by its visible label.
function M.activate(label)
  local state = M.state
  if not state then return false end
  for _, button in ipairs(state.buttons or {}) do
    if button.label == label or button.label:find(label, 1, true) == 1 then
      if button.action then button.action() end
      return true
    end
  end
  return false
end

function M.active() return M.state ~= nil end

return M