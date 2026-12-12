-- Single-line input and confirmations share the host's three-row controls.
-- Business actions remain with the caller, including Neo-tree's filesystem checks.
local M = {}
local api = vim.api

local function source()
  local win, buf, tab = api.nvim_get_current_win(), api.nvim_get_current_buf(), api.nvim_get_current_tabpage()
  return function()
    return api.nvim_get_current_tabpage() == tab and api.nvim_win_is_valid(win)
      and api.nvim_win_get_tabpage(win) == tab and api.nvim_win_get_buf(win) == buf
  end
end

local function open(layout, opts, callback)
  if M.current then callback(nil); return end
  local valid, origin = source(), api.nvim_get_current_win()
  local d = { prompt = vim.fn.strtrans(vim.trim(opts.prompt or '')), confirm = opts.confirm }
  local body = opts.body and vim.tbl_map(vim.fn.strtrans, vim.split(opts.body, '\n', { plain = true }))
  local function scratch()
    local b = api.nvim_create_buf(false, true)
    vim.bo[b].bufhidden = 'wipe'
    vim.bo[b].swapfile = false
    return b
  end
  local field, bar = scratch(), scratch()
  local function position()
    local width = math.min(64, vim.o.columns - 2)
    local available = vim.o.lines - vim.o.cmdheight - 1
    local bands = body and width + 2 < #opts.choices * 8 and 2 or 1
    local rows = available >= 5 + 3 * bands and 3 or 1
    local bar_height = rows * bands
    local flat = d.confirm and not body and available < rows + 4
    if flat then width = vim.o.columns - 2 end
    local border = flat and 0 or 2
    local height = d.confirm and math.max(1, math.min(available - rows - border,
      math.ceil(vim.fn.strdisplaywidth(d.prompt) / width) + 1)) or 1
    local prompt = d.confirm and not body
    if body or prompt then
      local wrapped = {}
      for _, line in ipairs(body or { d.prompt }) do
        local part, cells = '', 0
        for _, char in ipairs(vim.fn.split(line, '\\zs')) do
          local size = vim.fn.strdisplaywidth(char)
          if cells > 0 and cells + size > width then
            wrapped[#wrapped + 1], part = part, ''
            cells = 0
          end
          part, cells = part .. char, cells + size
        end
        wrapped[#wrapped + 1] = part
      end
      if body then
        height = math.max(1, math.min(#wrapped, available - bar_height - 2, math.floor(available / 2)))
      end
      if #wrapped > height and available >= bar_height + border + 2 then
        bar_height = bar_height + 1
        height = math.min(height, available - bar_height - border)
      end
      if prompt and (d.width ~= width or d.height ~= height) then d.page = 1 end
      d.width, d.height, d.pages = width, height, math.ceil(#wrapped / height)
      d.page = math.min(d.page or 1, d.pages)
      vim.bo[field].modifiable = true
      local page = vim.list_slice(wrapped, (d.page - 1) * height + 1, d.page * height)
      if flat then
        for i, line in ipairs(page) do page[i] = ' ' .. line end
      end
      api.nvim_buf_set_lines(field, 0, -1, false, page)
      vim.bo[field].modifiable = false
    end
    local top = math.max(0, math.floor((available - height - bar_height - border) / 3))
    if body then
      local line = vim.fn.screenpos(origin, opts.line, 1).row
      local size = height + bar_height + 2
      if line > 0 and line + size <= available then top = line
      elseif line > size then top = line - size - 1 end
    end
    local col = math.floor((vim.o.columns - width - 2) / 2)
    local config = { relative = 'editor', style = 'minimal', border = flat and 'none' or 'rounded', zindex = 100,
      row = top, col = col, width = flat and width+2 or width, height = height }
    if body or not d.confirm then config.title = layout.short_name(d.prompt, width) end
    local buttons = { relative = 'editor', style = 'minimal', border = 'none', zindex = 100,
      row = top + height + border, col = col, width = width + 2, height = bar_height, focusable = false, mouse = true }
    local clear_width = not d.confirm and buttons.width >= 26 and 9 or 0
    d.split = math.floor((buttons.width - clear_width) / 2)
    d.submit = d.split + clear_width + 1
    local left = layout.button_lines(opts.cancel or 'Cancel', d.split)
    local middle = clear_width > 0 and layout.button_lines('Clear', clear_width) or { '', '', '' }
    local right = layout.button_lines(prompt and d.page < d.pages and 'Read ↓' or opts.submit or 'OK', buttons.width - d.submit + 1)
    local lines = {}
    for i = 1, 3 do if rows == 3 or i == 2 then lines[#lines + 1] = left[i] .. middle[i] .. right[i] end end
    if body then
      lines, d.targets = {}, {}
      local columns = math.ceil(#opts.choices / bands)
      for index, label in ipairs(opts.choices) do
        local offset = math.floor((index - 1) / columns) * rows
        local column = (index - 1) % columns
        local first = math.floor(column * buttons.width / columns) + 1
        local last = math.floor((column + 1) * buttons.width / columns)
        local card = layout.button_lines(label, last - first + 1)
        for row = 1, rows do lines[offset+row] = (lines[offset+row] or '') .. card[rows == 1 and 2 or row] end
        d.targets[index] = { first = first, last = last, top = offset + 1, bottom = offset + rows, label = label }
      end
    end
    if prompt then d.targets = nil end
    if bar_height > rows * bands then
      d.targets = d.targets or {}
      local split = math.floor(buttons.width / 2)
      local next_label = buttons.width < 26 and '%d/%d ›' or 'Next %d/%d ›'
      if prompt and d.page == d.pages then next_label = '%d/%d' end
      lines[bar_height] = layout.button_lines('‹ Prev', split)[2]
        .. layout.button_lines(next_label:format(d.page,d.pages), buttons.width - split)[2]
      d.targets[#d.targets+1] = { first = 1, last = split, top = bar_height, bottom = bar_height, delta = -1 }
      d.targets[#d.targets+1] = { first = split+1, last = buttons.width, top = bar_height, bottom = bar_height, delta = 1 }
    end
    vim.bo[bar].modifiable = true
    api.nvim_buf_set_lines(bar, 0, -1, false, lines)
    vim.bo[bar].modifiable = false
    d.press = nil
    if d.win then
      api.nvim_win_set_config(d.win, config)
      api.nvim_win_set_config(d.buttons, buttons)
    else
      d.win = api.nvim_open_win(field, true, config)
      vim.w[d.win].tessera_host_chrome = true
      d.buttons = api.nvim_open_win(bar, false, buttons)
      vim.w[d.buttons].tessera_host_chrome = true
    end
  end
  api.nvim_buf_set_lines(field, 0, -1, false, body or { d.confirm and d.prompt or opts.default or '' })
  vim.bo[field].modifiable = not d.confirm
  vim.bo[field].filetype = opts.filetype or 'agent-mobile-input'
  position()
  vim.wo[d.win].wrap = d.confirm == true
  vim.wo[d.win].scrolloff = 0
  vim.wo[d.buttons].winhighlight = require('presentation').enabled() and 'Normal:TesseraUIAction' or 'Normal:AgentActivity'
  M.current = d
  local group = api.nvim_create_augroup('AgentMobileDialog', { clear = true })
  local function finish(accepted)
    if M.current ~= d then return end
    M.current = nil
    api.nvim_del_augroup_by_id(group)
    local result
    if accepted and valid() and api.nvim_get_current_win() == d.win and api.nvim_get_current_buf() == field then
      if body then result = accepted
      elseif d.confirm then result = true
      elseif api.nvim_buf_line_count(field) == 1 then result = api.nvim_get_current_line() end
    end
    if api.nvim_get_current_win() == d.win then vim.cmd.stopinsert() end
    for _, win in ipairs({ d.buttons, d.win }) do
      if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    end
    vim.schedule(function()
      if not valid() or api.nvim_get_current_win() ~= origin or M.current then result = nil end
      callback(result)
    end)
  end
  local function map(key, fn, expr)
    vim.keymap.set({ 'i', 'n' }, key, fn, { buffer = field, silent = true, expr = expr })
  end
  map('<Esc>', function() finish(false) end)
  map('<CR>', function() finish(not d.confirm) end)
  map('<LeftMouse>', function()
    local p = vim.fn.getmousepos()
    d.press = nil
    if p.winid == d.win then return '<LeftMouse>' end
    if p.winid == d.buttons then d.press = p else vim.schedule(function() finish(false) end) end
    return '<Ignore>'
  end, true)
  map('<LeftDrag>', function() d.press = nil; return '<Ignore>' end, true)
  map('<LeftRelease>', function()
    local p, old = vim.fn.getmousepos(), d.press
    d.press = nil
    if old and p.winid == d.buttons and p.screenrow == old.screenrow and p.screencol == old.screencol then
      if body or (d.targets and p.winrow == api.nvim_win_get_height(d.buttons)) then
        for _, target in ipairs(d.targets) do
          if p.winrow >= target.top and p.winrow <= target.bottom and p.wincol >= target.first and p.wincol <= target.last then
            if target.delta then
              local page = d.page + target.delta
              d.page = body and (page - 1) % d.pages + 1 or math.max(1, math.min(page, d.pages))
              position()
            else finish(target.label) end
            return
          end
        end
      elseif d.confirm and p.wincol >= d.submit and d.page < d.pages then
        return
      elseif p.wincol > d.split and p.wincol < d.submit then
        api.nvim_buf_set_lines(field, 0, -1, false, { '' })
        vim.cmd.startinsert()
      else finish(p.wincol >= d.submit) end
    end
  end)
  api.nvim_create_autocmd('VimResized', { group = group, callback = function()
    if M.current == d and api.nvim_win_is_valid(d.win) and api.nvim_win_is_valid(d.buttons) then position() end
  end })
  api.nvim_create_autocmd({ 'BufLeave', 'BufWipeout' }, { group = group, buffer = field,
    callback = function() vim.schedule(function() finish(false) end) end })
  if not d.confirm then vim.cmd.startinsert({ bang = true }) end
end

function M.setup(layout)
  local function mobile()
    return layout.native_panel() and layout.native_panel_mobile() or layout.active()
  end
  function layout.touch_input(opts, callback)
    if not mobile() and not opts.touch then return vim.ui.input(opts, callback) end
    open(layout, opts, callback)
  end
  function layout.touch_select(items, opts, callback)
    if not mobile() and not opts.touch then return vim.ui.select(items, opts, callback) end
    local valid, entries = source(), {}
    local prompt = vim.fn.strtrans(opts.prompt or 'Select')
    if opts.body and opts.line and #items > 0 and #items <= 4 and vim.o.columns >= 16 then
      open(layout, { prompt = prompt, body = opts.body, line = opts.line, confirm = true, choices = items },
        function(label)
          if label and valid() then
            for index, item in ipairs(items) do if item == label then callback(item, index); return end end
          end
          callback(nil)
        end)
      return
    end
    if opts.confirm and #items == 2 then
      open(layout, { prompt = prompt .. ' · ' .. items[2], confirm = true,
        cancel = items[1], submit = opts.confirm }, function(accepted)
          if not accepted then callback(nil); return end
          callback(items[2], 2)
        end)
      return
    end
    for index, item in ipairs(items) do
      local label = vim.fn.strtrans(opts.format_item and opts.format_item(item) or tostring(item))
      entries[index] = { label = label, description = opts.describe_item and vim.fn.strtrans(opts.describe_item(item)),
        action = function()
        if not valid() then callback(nil); return end
        if vim.fn.strdisplaywidth(label) > math.min(64, vim.o.columns) - 4 then
          open(layout, { prompt = label, confirm = true, submit = 'Select' }, function(accepted)
            if accepted and valid() then callback(item, index) else callback(nil) end
          end)
        else callback(item, index) end
      end }
    end
    layout.actions(entries, prompt, nil, false, nil, function(chosen)
      if not chosen then vim.schedule(function() callback(nil) end) end
    end, { valid = valid, escape = function() end, return_label = opts.return_label,
      viewport = opts.viewport })
  end
  local inputs = require('neo-tree.ui.inputs')
  local input, confirm = inputs.input, inputs.confirm
  local function files()
    local s = layout.active() and layout.state()
    return s and s.kind == 'files' and s.win == api.nvim_get_current_win()
  end
  -- Neo-tree force-wipes buffers after unlinking. Recheck the original node
  -- and its open descendants when the user actually confirms the operation.
  local function mutation_guard()
    local tree = require('neo-tree.sources.manager').get_state_for_window(api.nvim_get_current_win())
    local node = tree and tree.tree and tree.tree:get_node()
    local path = node and node:get_id()
    local stat = path and vim.uv.fs_lstat(path)
    return function()
      local current = files() and tree and tree.tree and tree.tree:get_node()
      local now = path and vim.uv.fs_lstat(path)
      if not current or current:get_id() ~= path or not stat or not now
        or stat.dev ~= now.dev or stat.ino ~= now.ino then
        AgentUI.feedback('Selection changed. Try again.')
        return false
      end
      for _, buf in ipairs(api.nvim_list_bufs()) do
        if vim.bo[buf].modified and vim.bo[buf].buftype == '' then
          local name = api.nvim_buf_get_name(buf)
          if name == path or vim.startswith(name, path .. '/') then
            AgentUI.feedback('Save or close edited files first')
            return false
          end
        end
      end
      return true
    end
  end
  inputs.input = function(prompt, default, callback, ...)
    if not files() then return input(prompt, default, callback, ...) end
    local create = prompt:find('Enter name for new', 1, true)
    local title = create and (prompt:find('new directory', 1, true) and 'New folder' or 'New file') or prompt
    local rename = prompt:find('Enter new name', 1, true)
    local allowed = rename and mutation_guard()
    open(layout, { prompt = title, default = default, filetype = 'neo-tree-popup',
      submit = create and 'Create' or rename and 'Rename' or 'Apply' }, function(value)
        if value and allowed and not allowed() then value = nil end
        callback(value)
      end)
  end
  inputs.confirm = function(message, callback)
    if not callback or not files() then return confirm(message, callback) end
    local deleting = message:find('want to delete ', 1, true)
    local allowed = deleting and mutation_guard()
    open(layout, { prompt = message, confirm = true, submit = deleting and 'Delete' or 'Confirm' },
      function(value) callback(value == true and (not allowed or allowed())) end)
  end
end
return M
