-- Review-owned native adapter for the selected shared kit. The kit receives
-- bounded labels/visual flags only; resources, source contexts and actions stay here.
local M = {}
local api = vim.api
local roles = { Action = 'TesseraUIAction', Disabled = 'TesseraUIDisabled',
  Active = 'TesseraUIActive', Focus = 'TesseraUIFocus', Pressed = 'TesseraUIPressed',
  Checked = 'TesseraUIChecked', Busy = 'TesseraUIBusy' }
local status_roles = { info = 'TesseraUIInfo', warning = 'TesseraUIWarning',
  error = 'TesseraUIError', success = 'TesseraUISuccess', busy = 'TesseraUIBusy' }
function M.attach(reader)
  local presentation = require('tessera_review.presentation')
  if not presentation.available() then return end
  local kit = presentation.kit
  local win, buf = reader.chrome_win, reader.chrome_buf
  local ns = api.nvim_create_namespace('tessera_review.presentation')
  local live, focus, pressed, controls, geometry = true, 1, nil, {}, 0
  local adapter = {}
  local function valid()
    return live and reader:valid() and reader.chrome_win == win and reader.chrome_buf == buf
      and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf
  end
  local function activate(control)
    if not valid() or not control or not control.enabled then return end
    if control.id == 'actions' then reader:menu()
    elseif control.id == 'content' and api.nvim_get_current_win() == reader.win then
      for _, action in ipairs(reader.actions) do
        if action.id == 'back' and action.primary then reader:invoke('back', reader.revision); return end
      end
      reader:back_to_source()
    elseif control.id == 'content' or control.id == 'title' then api.nvim_set_current_win(reader.win)
    elseif control.id == 'close' then reader:request_close()
    else reader:invoke(control.action_id, reader.revision) end
  end
  function adapter.resized()
    return valid() and adapter.width ~= api.nvim_win_get_width(win)
  end
  function adapter.draw()
    if not valid() then return false end
    local authority, revision = reader.authority, reader.revision
    local function intact() return valid() and reader.authority == authority and reader.revision == revision end
    local width = math.min(4096, api.nvim_win_get_width(win))
    adapter.width = api.nvim_win_get_width(win)
    local notice = kit and reader.status
    local corner = math.min(math.floor(width / 4), math.max(4, math.min(6, math.floor((width - 6) / 4))))
    local items = { { id = 'content', label = '←', width = corner },
      { id = 'actions', label = '≡', width = corner },
      { id = 'title', label = reader.label, width = width - 3 * corner },
      { id = 'close', label = '×', width = corner } }
    if notice then items[#items + 1] = { id = 'details', label = 'Details',
      width = math.min(width, 10), action_id = notice.action_id } end
    focus = math.min(focus, #items)
    local large = kit and vim.env.NVIM_UI == 'mobile' and vim.o.lines >= 24
    local height = large and 3 or 1
    local lines = {}
    for row = 1, height do lines[row] = '' end
    local new_controls, first = {}, 1
    for i, item in ipairs(items) do
      local cell = item.width
      item.enabled = true
      item.top, item.bottom = 1, height
      if item.id == 'details' then
        item.top, item.bottom = height + 1, height + 1
        first = width - cell + 1
        local summary = kit.fit(notice.label, first - 1)
        lines[item.top] = summary .. string.rep(' ', first - 1 - vim.fn.strdisplaywidth(summary))
      end
      local visual = { focused = i == focus and api.nvim_get_current_win() == win,
        pressed = pressed ~= nil and pressed.id == item.id and reader.pressed,
        enabled = true, active = item.id == 'title' }
      local rows
      if kit then
        rows = item.bottom > item.top and kit.button(item.label, cell, nil, false, 'center', visual)
          or { kit.compact(item.label, cell, visual) }
      else
        local label = item.label
        while vim.fn.strdisplaywidth(label) > math.max(0, cell - 2) do
          label = vim.fn.strcharpart(label, 0, vim.fn.strchars(label) - 1)
        end
        rows = { cell < 2 and string.rep(' ', cell) or (visual.focused and '>' or '[')
          .. label .. string.rep(' ', cell - 2 - vim.fn.strdisplaywidth(label)) .. ']' }
      end
      for row = item.top, item.bottom do lines[row] = lines[row] .. rows[row - item.top + 1] end
      item.first, item.last = first, first + cell - 1
      item.visual = visual
      new_controls[#new_controls + 1] = item
      first = first + cell
    end
    api.nvim_win_set_height(win, #lines)
    if not intact() then return false end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    if not intact() then return false end
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for _, item in ipairs(kit and new_controls or {}) do
      for row = item.top, item.bottom do
        local a, b = kit.native.byte_span(win, row, item.first, item.last)
        if b > a then
          for _, role in ipairs(kit.highlights(item.visual)) do
            api.nvim_buf_set_extmark(buf, ns, row - 1, a, { end_col = b, hl_group = assert(roles[role]) })
          end
        end
      end
    end
    if notice and items[#items].first > 1 then
      local _, last = kit.native.byte_span(win, #lines, 1, items[#items].first - 1)
      if last > 0 then
        api.nvim_buf_set_extmark(buf, ns, #lines - 1, 0, { end_col = last, hl_group = status_roles[notice.kind] })
      end
    end
    if not intact() then return false end
    local shape = vim.json.encode({ width, height, notice and notice.action_id or '', revision })
    if adapter.shape ~= shape then geometry = geometry + 1; pressed = nil; adapter.shape = shape end
    controls = new_controls
    -- Plain testing/accessibility metadata; no functions, contexts or source data.
    local public = {}
    for _, item in ipairs(controls) do
      public[#public + 1] = { id = item.id, label = item.label, first = item.first, last = item.last,
        top = item.top, bottom = item.bottom, enabled = item.enabled }
    end
    vim.b[buf].tessera_review_controls = public
    return true
  end
  local function draw()
    if not valid() then return end
    local ok, result = pcall(adapter.draw)
    if not ok or not result then reader:fail('presentation_failed') end
  end
  local function hit(pos)
    if valid() and pos.winid == reader.win then
      for _, action in ipairs(reader.actions) do
        if action.first_row and pos.line >= action.first_row and pos.line <= action.last_row then
          return { id = 'row:' .. action.id, action_id = action.id,
            enabled = action.enabled ~= false and not action.busy }, focus
        end
      end
    end
    if not valid() or pos.winid ~= win then return end
    local view = api.nvim_win_call(win, vim.fn.winsaveview)
    local cell = pos.wincol + view.leftcol
    for i, control in ipairs(controls) do
      if pos.line >= control.top and pos.line <= control.bottom and cell >= control.first and cell <= control.last then
        return control, i
      end
    end
  end
  local owned = {}
  local function map(key, callback, target, expr)
    vim.keymap.set('n', key, callback, { buffer = target or buf, silent = true, expr = expr })
    if target then owned[callback] = key end
  end
  local function enter()
    if valid() then api.nvim_set_current_win(win); draw() end
  end
  local function content() if valid() then pressed = nil; reader:accept({ type = 'dismiss' }); api.nvim_set_current_win(reader.win); draw() end end
  local function move(step)
    if not valid() or #controls == 0 then return end
    pressed = nil; reader:accept({ type = 'dismiss' })
    focus = ((focus - 1 + step) % #controls) + 1
    draw()
  end
  map('<F6>', enter, reader.buf)
  map('<Tab>', enter, reader.buf)
  map('<F6>', content); map('<Esc>', content)
  map('<Tab>', function() move(1) end); map('<S-Tab>', function() move(-1) end)
  map('<Right>', function() move(1) end); map('<Left>', function() move(-1) end)
  map('<CR>', function() if valid() then activate(controls[focus]); draw() end end)
  map('q', function() reader:request_close() end)
  local function press()
    local pos = vim.fn.getmousepos()
    local control, index = hit(pos)
    pressed = nil
    if control and control.enabled and reader:accept({ type = 'press' }) then
      focus = index
      pressed = { id = control.id, revision = reader.revision, interaction = reader:model().interaction,
        authority = reader.authority, geometry = geometry, row = pos.screenrow, col = pos.screencol }
    end
    draw()
  end
  local function release()
    local pos = vim.fn.getmousepos()
    local control = hit(pos)
    local old, state = pressed, reader:model()
    pressed = nil
    local accepted = valid() and old and state.pressed and control and control.id == old.id and control.enabled
      and state.interaction == old.interaction and reader.revision == old.revision
      and reader.authority == old.authority and old.geometry == geometry
      and old.row == pos.screenrow and old.col == pos.screencol
      and api.nvim_get_current_tabpage() == reader.tab
    reader:accept({ type = 'dismiss' })
    if accepted then activate(control) end
    draw()
  end
  local function cancel()
    pressed = nil
    reader:accept({ type = 'dismiss' })
    draw()
  end
  -- Preserve native content input. Route chrome gestures through ordered
  -- non-expression mappings so painting and navigation run outside textlock.
  local gestures = { LeftMouse = press, LeftRelease = release, LeftDrag = cancel }
  for key, command in pairs({ ScrollWheelDown = 'normal! 3\5', ScrollWheelUp = 'normal! 3\25' }) do
    gestures[key] = function()
      if pressed then cancel() end
      if valid() then api.nvim_win_call(reader.win, function() vim.cmd(command) end) end
    end
  end
  for key, callback in pairs(gestures) do
    local lhs, plug = '<' .. key .. '>', '<Plug>(TesseraReview' .. key .. ')'
    map(lhs, callback)
    map(plug, callback, reader.buf)
    map(lhs, function()
      local pos = vim.fn.getmousepos()
      if live and (pressed or pos.winid == win or key == 'LeftMouse' and hit(pos)) then return plug end
      return lhs
    end, reader.buf, true)
  end
  function adapter.dispose()
    live, pressed, controls = false, nil, {}
    if api.nvim_buf_is_valid(reader.buf) then
      for _, mapping in ipairs(api.nvim_buf_get_keymap(reader.buf, 'n')) do
        local key = owned[mapping.callback]
        if key then pcall(vim.keymap.del, 'n', key, { buffer = reader.buf }) end
      end
    end
  end
  return adapter
end
return M
