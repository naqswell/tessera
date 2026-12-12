-- Review welcome/empty state: explain the flow before opening a comparison.
local M = {}
local api = vim.api

local function ui() return require('layout_ui') end

local function close()
  local state = M.state
  M.state = nil
  if not state then return end
  for _, win in ipairs({ state.body_win, state.footer_win }) do
    if win and api.nvim_win_is_valid(win) then pcall(api.nvim_win_close, win, true) end
  end
  for _, buf in ipairs({ state.body_buf, state.footer_buf }) do
    if buf and api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
  end
  if state.origin and api.nvim_win_is_valid(state.origin) then
    pcall(api.nvim_set_current_win, state.origin)
  end
end

function M.close() close() end

local function choose()
  close()
  vim.schedule(function() require('agent_ui').change_mode() end)
end

local function window_click()
  local state = M.state
  if not state then return end
  local pos = vim.fn.getmousepos()
  if pos.winid == state.footer_win then
    if pos.wincol <= (state.choose_last or 0) then (state.primary or choose)() else close() end
  elseif pos.winid ~= state.body_win then
    close()
  end
end

local function body_lines(comparison, root)
  local name = vim.fn.fnamemodify(root, ':t')
  local lines = {
    ' Review · no changes to show',
    ' ' .. (name ~= '' and name or root) .. ' · ' .. comparison,
    '',
  }
  if comparison == 'Unpushed changes' then
    vim.list_extend(lines, {
      ' No local work is waiting to be pushed. Choose Uncommitted,',
      ' Last commit or Last Turn to review another range.',
    })
  elseif comparison == 'Uncommitted changes' then
    vim.list_extend(lines, {
      ' No staged, unstaged or untracked changes here.',
    })
  elseif comparison == 'Staged changes' then
    vim.list_extend(lines, {
      ' No staged changes here. Choose Working, Uncommitted,',
      ' Last commit or Last Turn.',
    })
  elseif comparison == 'Working changes' then
    vim.list_extend(lines, {
      ' No unstaged or untracked changes here. If the agent already',
      ' staged or committed its work, choose Uncommitted, Staged,',
      ' Last commit or Last Turn instead.',
    })
  else
    vim.list_extend(lines, {
      ' No changes in this comparison. Choose another range.',
    })
  end
  vim.list_extend(lines, {
    '',
    ' Tessera reviews saved Git changes. Comments stay in drafts',
    ' until you explicitly send them to the assigned agent.',
    '',
    ' 1  Edit and save one or more files',
    ' 2  Choose Working, Staged, Last commit, Branch or Last Turn',
    ' 3  Add line, file or global comments in Plannotator',
    ' 4  Press Send Feedback to deliver the batch',
    '',
    ' Notes and the browser review stay available from Changes and',
    ' More. Plannotator itself is unchanged.',
  })
  return lines
end

function M.explain(root, opts)
  local name = vim.fn.fnamemodify(root, ':t')
  local lines = {
    ' Review · cannot compare',
    ' ' .. (name ~= '' and name or root) .. ' · ' .. opts.comparison,
    '',
    ' ' .. opts.reason,
    '',
    ' Nothing was opened. Use ' .. opts.primary_label .. ' below, or',
    ' Close and choose another scope.',
    '',
    ' Working = unstaged + untracked',
    ' Uncommitted = staged + unstaged + untracked',
    ' Unpushed = local commits + pending changes not on upstream',
  }
  M.show(root, {}, opts.comparison, {
    lines = lines, primary_label = opts.primary_label, primary = opts.primary,
    title = 'scope unavailable',
  })
end

function M.show(root, revisions, comparison, opts)
  opts = opts or {}
  close()
  local origin = api.nvim_get_current_win()
  local mobile = ui().active()
  local width = mobile and vim.o.columns or math.min(72, math.max(36, vim.o.columns - 10))
  local lines = opts.lines or body_lines(comparison or 'Working changes', root)
  local height = math.min(#lines + 4, vim.o.lines - vim.o.cmdheight - 1)
  local top = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local body_height = math.max(4, height - 3)
  local body_buf = api.nvim_create_buf(false, true)
  vim.bo[body_buf].bufhidden = 'wipe'
  vim.bo[body_buf].modifiable = true
  api.nvim_buf_set_lines(body_buf, 0, -1, false, lines)
  vim.bo[body_buf].modifiable = false
  local body_win = api.nvim_open_win(body_buf, true, {
    relative = 'editor', row = top, col = col, width = width, height = body_height,
    border = 'none', style = 'minimal', zindex = 90,
  })
  vim.wo[body_win].wrap = true
  vim.wo[body_win].linebreak = true
  vim.wo[body_win].number = false
  vim.wo[body_win].relativenumber = false
  vim.wo[body_win].signcolumn = 'no'
  vim.wo[body_win].foldcolumn = '0'
  vim.wo[body_win].winbar = ' Review · ' .. (opts.title or 'getting started') .. ' '
  vim.wo[body_win].winhighlight = 'Normal:NormalFloat,WinBar:Title,WinBarNC:Title'

  local footer_buf = api.nvim_create_buf(false, true)
  vim.bo[footer_buf].bufhidden = 'wipe'
  local footer_win = api.nvim_open_win(footer_buf, false, {
    relative = 'editor', row = top + body_height, col = col, width = width,
    height = 3, border = 'none', style = 'minimal', zindex = 90,
  })
  local primary = opts.primary or choose
  local primary_label = opts.primary_label or (mobile and 'Choose' or 'Choose comparison')
  M.state = { origin = origin, body_buf = body_buf, body_win = body_win,
    footer_buf = footer_buf, footer_win = footer_win, primary = primary }
  local left = math.max(10, math.floor((width - 1) * 2 / 3))
  local right = math.max(8, width - left)
  local choose_card = ui().button_lines(primary_label, left, ui().icon('Changes'))
  local close_card = ui().button_lines('Close', right, ui().icon('Close'))
  local buttons = {}
  for row = 1, 3 do buttons[row] = choose_card[row] .. close_card[row] end
  vim.bo[footer_buf].modifiable = true
  api.nvim_buf_set_lines(footer_buf, 0, -1, false, buttons)
  vim.bo[footer_buf].modifiable = false
  M.state.choose_last = left
  for _, key in ipairs({ '<Esc>', 'q' }) do
    vim.keymap.set('n', key, close, { buffer = body_buf, desc = 'Close review help' })
    vim.keymap.set('n', key, close, { buffer = footer_buf, desc = 'Close review help' })
  end
  vim.keymap.set('n', '<CR>', primary, { buffer = body_buf, desc = 'Choose a comparison' })
  -- Mouse mappings belong to the focused body buffer and the footer buffer.
  -- Otherwise the global editor mouse handler treats these floats as popups.
  vim.keymap.set('n', '<LeftMouse>', window_click, { buffer = body_buf, desc = 'Choose comparison or close' })
  vim.keymap.set('n', '<LeftMouse>', window_click, { buffer = footer_buf, desc = 'Choose comparison or close' })
  vim.api.nvim_create_autocmd('WinClosed', {
    once = true, callback = function(args)
      if M.state and tonumber(args.match) == M.state.body_win then vim.schedule(close) end
    end,
  })
end

function M.available() return true end

return M