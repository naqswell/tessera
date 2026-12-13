local M = {}
local api = vim.api
local layout
local records = {}
local retiring = {}
local window_owners = {}
local serial = 0
local ns = api.nvim_create_namespace('TesseraPanelChrome')
local interaction = require('panel_interaction')
local dependency = require('panel_core')
local contexts = require('source_context')
local presentation = require('presentation')
local envelopes, input_sequence = {}, 0
local function valid(win) return win and api.nvim_win_is_valid(win) end
local function active(r) return not r.store or r.store:status().lifecycle == 'active' end
local function state(r) return r.store:getState() or {} end
local function identity(r)
  return not r.detached and active(r) and records[r.tab] == r and api.nvim_tabpage_is_valid(r.tab)
    and valid(r.win) and api.nvim_win_get_tabpage(r.win) == r.tab
    and api.nvim_buf_is_valid(r.buf) and api.nvim_win_get_buf(r.win) == r.buf
end
local function origin_valid(r)
  local o = r.origin
  return type(o) == 'table' and type(o.tab) == 'number' and type(o.win) == 'number'
    and type(o.buf) == 'number' and api.nvim_tabpage_is_valid(o.tab) and valid(o.win)
    and api.nvim_win_get_tabpage(o.win) == o.tab and api.nvim_win_get_buf(o.win) == o.buf
    and vim.w[o.win].tessera_panel_role ~= 'chrome'
end
local function return_to_project(r)
  if not origin_valid(r) then return false end
  local source = layout.states and layout.states[r.origin.tab]
  return source and source.start and source.win == r.origin.win and source.buf == r.origin.buf
end
local function signature(r)
  if not identity(r) or not valid(r.chrome) then return end
  return vim.inspect({ api.nvim_win_get_position(r.chrome), api.nvim_win_get_width(r.chrome),
    api.nvim_win_get_height(r.chrome), api.nvim_win_get_position(r.win),
    api.nvim_win_get_width(r.win), api.nvim_win_get_height(r.win), layout.native_panel_mobile() })
end
local function snapshot(r)
  return { record = r, generation = r.generation, revision = r.revision, epoch = r.epoch,
    geometry = signature(r), cursor = api.nvim_win_get_cursor(r.win),
    invocation_tab = api.nvim_get_current_tabpage(), invocation_win = api.nvim_get_current_win() }
end
local function current(r, token)
  return identity(r) and token.record == r and api.nvim_get_current_tabpage() == r.tab
    and token.generation == r.generation and token.revision == r.revision
    and token.epoch == r.epoch and token.geometry == signature(r)
end
local function authority(r, token)
  return identity(r) and token.record == r and token.generation == r.generation
    and token.revision == r.revision
end
local function clear_inputs(r)
  r.resources, r.pointer_resource, r.input_pending, r.menu_resource = {}, nil, nil, nil
  for id, envelope in pairs(envelopes) do if envelope.record == r then envelopes[id] = nil end end
end
local function resource(r, token)
  r.resource_sequence = r.resource_sequence + 1
  r.resources[r.resource_sequence] = token or snapshot(r)
  return r.resource_sequence
end
local function control_id(r, id)
  if not id then return end
  if not r.control_ids[id] then
    r.control_sequence = r.control_sequence + 1
    local key = 'control:' .. r.control_sequence
    r.control_ids[id], r.control_names[key] = key, id
  end
  return r.control_ids[id]
end
local function make_intent(r, kind, id, token)
  return { kind = kind, id = control_id(r, id), token = resource(r, token), lifetime = r.serial,
    presentation = r.generation, geometry = r.epoch }
end
local function submit(r, kind, id, token)
  if not identity(r) then return false end
  return r.store:accept(make_intent(r, kind, id, token))
end
local function invalidate_geometry(r, view_left)
  r.epoch = r.epoch + 1
  clear_inputs(r)
  local cancel_navigation = r.navigation_running == nil
  if cancel_navigation then r.navigation_requests = {} end
  if r.store then r.store:accept({ kind = 'geometry', geometry = r.epoch,
    cancel_navigation = cancel_navigation, view_left = view_left == true }) end
end
local function focus_content(r)
  if identity(r) and api.nvim_get_current_tabpage() == r.tab then api.nvim_set_current_win(r.win) end
end
local function dispatch(r, id, token)
  if not current(r, token) then return end
  submit(r, 'activate', id, token)
end
local function execute_action(r, id, token, navigate)
  if not current(r, token) then return end
  if id == 'nav:files' or id == 'nav:module' then navigate(id, token); return end
  if id == 'nav:close' then
    focus_content(r)
    if current(r, token) and api.nvim_get_current_win() == r.win then r.close() end
    return
  end
  if id == 'nav:more' or id == 'nav:actions' then M.menu(r, id == 'nav:more', token); return end
  local action = r.by_id[id]
  if not action or not action.enabled then return end
  focus_content(r)
  if not current(r, token) or api.nvim_get_current_win() ~= r.win then return end
  api.nvim_win_set_cursor(r.win, token.cursor)
  if not current(r, token) or api.nvim_get_current_win() ~= r.win then return end
  action.run()
end
local function open_menu(r, navigation, token, surface, lease)
  if not identity(r) then return end
  token = token or snapshot(r)
  local entries = {}
  local function add(label, id, enabled, reason, busy)
    entries[#entries + 1] = { label = label, enabled = enabled ~= false, unavailable_reason = reason, busy = busy, action = function()
      if r.menu_resource == lease then dispatch(r, id, token) end
      r.resources[lease] = nil
    end }
  end
  if navigation then
    add(return_to_project(r) and '← Back to project' or 'Files', 'nav:files', origin_valid(r), 'Original Files source is unavailable')
    if not require('module_registry').owns(r.id) then add(r.label .. ' ✓', 'nav:module') end
    if layout.module_actions then
      for _, entry in ipairs(layout.module_actions(surface or 'general', r.win)) do entries[#entries + 1] = entry end
    end
  end
  for _, action in ipairs(r.actions) do
    local label = action.label
    if action.key == 'action:back' then label = '← ' .. label
    elseif action.key == 'action:close' then label = '× ' .. label end
    add(label, action.key, action.enabled, action.unavailable_reason, action.busy)
  end
  if navigation then
    local module_close = false
    for _, action in ipairs(r.actions) do if action.key == 'action:close' then module_close = true end end
    if not module_close then add('× Close', 'nav:close') end
  end
  if not current(r, token) then return end
  return layout.actions(entries, navigation and (surface == 'context' and 'Context actions' or 'General actions') or 'Actions', nil, false, nil,
    function(confirmed)
      r.store:accept({ kind = 'menu_close', token = lease })
      if not confirmed then r.resources[lease] = nil end
    end, {
    valid = function() return current(r, token) and state(r).menu == lease end,
    escape = function() if identity(r) then submit(r, 'focus_content') end end,
  })
end
function M.menu(r, navigation, token, surface)
  if not identity(r) or (token and not current(r, token)) then return end
  local value = make_intent(r, 'menu', nil, token)
  value.navigation, value.surface = navigation, surface
  r.store:accept(value)
  return layout.popup
end
local function hit(r, pos)
  if pos.winid == r.win and r.content_rows and r.content_tick == api.nvim_buf_get_changedtick(r.buf) then
    return r.content_rows[pos.line]
  end
  if pos.winid ~= r.chrome then return end
  for _, target in ipairs(r.targets or {}) do
    if pos.line >= target.top and pos.line <= target.bottom
      and pos.wincol >= target.first and pos.wincol <= target.last then return target end
  end
end
function M.content_target(pos)
  local r = M.current()
  return r and pos.winid == r.win and hit(r, pos)
end
function M.owns_pointer(win)
  local r = M.current()
  return r and (win == r.chrome or r.input_pending or (r.store and state(r).pressed ~= nil))
end
function M.is_chrome(win)
  local r = M.current()
  return r and win == r.chrome
end
local function capture(kind, key)
  local r = M.current()
  if not r or not r.store then return end
  local pos = vim.fn.getmousepos()
  local target = hit(r, pos)
  local value = { kind = kind, id = control_id(r, target and target.id), row = pos.screenrow, col = pos.screencol,
    lifetime = r.serial, presentation = r.generation, geometry = r.epoch, key = key }
  if kind == 'cancel' then value.id, value.row, value.col = nil, nil, nil end
  if kind == 'wheel' or (kind == 'press' and target) then
    local token = snapshot(r)
    token.content = pos.winid == r.win
    value.token = resource(r, token)
  end
  if kind == 'press' and target then r.input_pending = true end
  input_sequence = input_sequence + 1
  envelopes[input_sequence] = { record = r, value = contexts.readonly(value) }
  return input_sequence
end
function M.capture_pointer(kind)
  local id = capture(kind)
  return id and ('<Cmd>lua require("panel_chrome").admit(' .. id .. ')<CR>') or '<Ignore>'
end
function M.capture_wheel(key)
  local id = capture('wheel', key)
  return id and ('<Cmd>lua require("panel_chrome").admit(' .. id .. ')<CR>') or '<Ignore>'
end
function M.admit(id)
  local envelope = envelopes[id]
  envelopes[id] = nil
  if not envelope then return end
  local r, value = envelope.record, envelope.value
  if value.kind ~= 'press' then r.input_pending = nil end
  if identity(r) then
    -- Explicit projection from the immutable capture envelope, outside textlock.
    r.store:accept({ kind = value.kind, id = value.id, row = value.row, col = value.col,
      lifetime = value.lifetime, presentation = value.presentation, geometry = value.geometry,
      key = value.key, token = value.token })
  end
end
function M.pointer(kind)
  local id = capture(kind)
  if id then M.admit(id) end
end
function M.wheel(key)
  local id = capture('wheel', key:sub(1, 1) == '<' and key or vim.fn.keytrans(key))
  if id then M.admit(id) end
end
local function select_target(r, index)
  if not valid(r.chrome) or #r.targets == 0 then return end
  local t = r.targets[((index - 1) % #r.targets) + 1]
  submit(r, 'select', t.id)
end
local function selected_index(r)
  local selected = r.store and r.control_names[state(r).selected]
  for index, target in ipairs(r.targets or {}) do if target.id == selected then return index end end
end
local function bind(r)
  local function map(key, callback) vim.keymap.set('n', key, callback, { buffer = r.chrome_buf, silent = true }) end
  map('<LeftMouse>', function() M.pointer('press') end)
  map('<LeftRelease>', function() M.pointer('release') end)
  for _, key in ipairs({ '<LeftDrag>', '<2-LeftMouse>', '<3-LeftMouse>', '<4-LeftMouse>' }) do
    map(key, function() M.pointer('cancel') end)
  end
  for _, pair in ipairs({ { '<ScrollWheelUp>', '<C-y>' }, { '<ScrollWheelDown>', '<C-e>' },
    { '<ScrollWheelLeft>', 'zh' }, { '<ScrollWheelRight>', 'zl' } }) do
    map(pair[1], function() M.wheel(pair[1]) end)
  end
  for _, key in ipairs({ '<Right>', '<Down>', '<Tab>', 'l', 'j' }) do
    map(key, function() select_target(r, (selected_index(r) or 0) + 1) end)
  end
  for _, key in ipairs({ '<Left>', '<Up>', '<S-Tab>', 'h', 'k' }) do
    map(key, function() select_target(r, (selected_index(r) or 2) - 1) end)
  end
  map('<CR>', function()
    dispatch(r, r.control_names[state(r).selected] or 'nav:files', snapshot(r))
  end)
  for _, key in ipairs({ '<Esc>', '<F6>', '<S-F6>' }) do map(key, function() submit(r, 'focus_content') end) end
end
local function draw_native(r)
  local generation = r.generation
  local function alive() return identity(r) and r.generation == generation and api.nvim_get_current_tabpage() == r.tab end
  -- A module can write status winbars again before publishing a presentation.
  -- Attached chrome owns those rows on every paint, not just initial attach.
  for _, win in ipairs({ r.win, r.chrome }) do
    if valid(win) and vim.wo[win].winbar ~= '' then
      vim.wo[win].winbar = ''
      if not alive() then return end
    end
  end
  local saved = api.nvim_win_call(r.win, vim.fn.winsaveview)
  if not alive() then return end
  local available = api.nvim_win_get_height(r.win)
  if valid(r.chrome) then available = available + api.nvim_win_get_height(r.chrome) + 1 end
  local height = layout.native_panel_mobile() and available >= 18 and 6 or (available >= 6 and 2 or 1)
  height = math.min(height, math.max(1, available - 2))
  local rows = height == 6 and 3 or 1
  local aligned = vim.g.tessera_task_navigation == true and layout.native_panel_mobile()
  if aligned and vim.wo[r.win].wrap then
    if not vim.wo[r.win].breakindent then vim.wo[r.win].breakindent = true end
    if vim.wo[r.win].breakindentopt ~= 'min:12' then vim.wo[r.win].breakindentopt = 'min:12' end
  end
  -- A list whose actions already have touch targets needs only navigation.
  local list = aligned and not r.status and #r.actions > 1
  for _, action in ipairs(r.actions) do
    if not action.row_only and action.key ~= 'action:back' and action.key ~= 'action:close' then
      list = false
      break
    end
  end
  if list then height = rows end
  local status_row = presentation.enabled() and r.status and height >= 2 and available >= height + 4 and height + 1 or nil
  if status_row then height = height + 1 end
  if not valid(r.chrome) then
    r.chrome = api.nvim_open_win(r.chrome_buf, false, { split = 'above', win = r.win, height = height })
    if not alive() then return end
    require('source_context').set_panel_role(r.chrome, 'chrome', r.win)
    for name, value in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0',
      statuscolumn = '', wrap = false, cursorline = false, winfixheight = true, winbar = '',
      scrolloff = 0, sidescrolloff = 0 }) do
      vim.wo[r.chrome][name] = value
      if not alive() then return end
    end
    vim.wo[r.chrome].winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity,EndOfBuffer:AgentActivity'
    if not alive() then return end
  elseif api.nvim_win_get_height(r.chrome) ~= height then
    api.nvim_win_set_height(r.chrome, height)
    if not alive() then return end
  end
  local width = api.nvim_win_get_width(r.chrome)
  local lines, targets = {}, {}
  local model = state(r)
  local focused = api.nvim_get_current_win() == r.chrome
  local function band(items, top, rows)
    local base = math.floor(width / #items)
    local required = 0
    for _, item in ipairs(items) do required = required + (item.width or base) end
    local extra = math.max(0, math.floor((width - required) / #items))
    local first = 1
    for i, item in ipairs(items) do
      local size = item.width or (i == #items and width - first + 1 or base + extra)
      if item.spacer then
        for part = 1, rows do
          lines[top + part - 1] = (lines[top + part - 1] or '') .. string.rep(' ', size)
        end
        first = first + size
      else
      local visual = { active = item.selected, focused = focused and r.control_names[model.selected] == item.id,
        pressed = model.pressed and r.control_names[model.pressed.id] == item.id,
        enabled = item.enabled, busy = item.busy, checked = item.checked }
      local text
      if item.plain then
        local padded = item.text or item.label
        padded = padded .. string.rep(' ', math.max(0, size - vim.fn.strdisplaywidth(padded)))
        local blank = string.rep(' ', size)
        text = {}
        for part = 1, rows do text[part] = part == (rows == 3 and 2 or 1) and padded or blank end
      elseif presentation.enabled() then
        -- Focus and press use highlights; don't shift the label during a tap.
        local marks = aligned and { checked = visual.checked, busy = visual.busy, enabled = visual.enabled } or visual
        text = rows == 3 and presentation.button(item.label, size, nil, false, 'center', marks)
          or { presentation.compact(item.label, size, marks) }
      elseif rows == 3 then text = layout.button_lines(item.label, size)
      else
        local label = item.label
        while vim.fn.strdisplaywidth(label) > size do label = vim.fn.strcharpart(label, 0, vim.fn.strchars(label) - 1) end
        text = { label .. string.rep(' ', math.max(0, size - vim.fn.strdisplaywidth(label))) }
      end
      for part = 1, rows do lines[top + part - 1] = (lines[top + part - 1] or '') .. text[part] end
      targets[#targets + 1] = { id = item.id, first = first, last = first + size - 1,
        top = top, bottom = top + rows - 1, enabled = item.enabled, selected = item.selected, label = item.label,
        visual = visual, first_cell = first, last_cell = first + size - 1 }
      first = first + size
      end
    end
  end
  local back = r.by_id['action:back']
  if back and not back.primary then back = nil end
  -- Corner controls are touch targets: widen them with the chrome instead of
  -- keeping a three-cell glyph slot on a phone.
  local icon_width = math.max(4, math.min(6, math.floor((width - 6) / 4)))
  local roomy = rows == 3 and width >= 43 and vim.g.tessera_task_navigation == true
  if roomy then icon_width = 8 end
  local nav = { { id = 'nav:more', label = roomy and 'Menu' or '≡', width = icon_width, enabled = true } }
  local project = (not back or r.keep_project) and return_to_project(r)
  local arrow = roomy and '← Back' or '←'
  if back then table.insert(nav, 1, { id = back.key, label = arrow, width = icon_width, enabled = back.enabled })
  elseif project then table.insert(nav, 1, { id = 'nav:files', label = arrow, width = icon_width, enabled = true })
  elseif not project and width >= 26 then nav[#nav + 1] = { id = 'nav:files', label = 'Files', width = roomy and 9 or 7, enabled = origin_valid(r) } end
  local title = { id = 'nav:module', label = r.label, selected = true, enabled = true }
  nav[#nav + 1] = title
  -- Landscape with a software keyboard may leave just one chrome row.
  -- Keep content height and put the leading action beside the title.
  if height == 1 and width >= 48 and layout.native_panel_mobile() then
    for _, action in ipairs(r.actions) do
      if not action.row_only and not action.menu_only and action.key ~= 'action:back' and action.key ~= 'action:close' then
        local size = math.max(8, vim.fn.strdisplaywidth(action.label) + 4)
        if size + 44 <= width then
          nav[#nav+1] = { id = action.key, label = action.label, width = size, enabled = action.enabled,
            busy = action.busy, checked = action.checked }
        end
        nav[#nav+1] = { id = 'nav:actions', label = 'Actions', width = 11, enabled = true }
        break
      end
    end
  end
  if project and back then
    nav[#nav + 1] = { id = 'nav:files', label = width >= 30 and 'Project' or '⌂',
      width = width >= 30 and 9 or icon_width, enabled = true }
  elseif not project then
    nav[#nav + 1] = { id = 'nav:close', label = '×', width = icon_width, enabled = true }
  end
  local fixed = 0
  for _, item in ipairs(nav) do if item.id ~= 'nav:module' then fixed = fixed + item.width end end
  title.width = math.max(1, width - fixed)
  band(nav, 1, rows)
  if height > 1 and not list then
    local primary = {}
    -- A dedicated Actions control is worth 12 cells only when a labeled action
    -- still fits beside it. On a 20-cell narrow Desktop chrome it would force
    -- Back/Close into overflow; More already lists every action, so drop the
    -- redundant Actions control and keep the critical action reachable.
    local has_primary = false
    for _, action in ipairs(r.actions) do if action.primary then has_primary = true end end
    local overflow = rows == 3 and width >= 26 and 10 or 12
    local reserve = width >= 22 and overflow or (has_primary and 0 or overflow)
    local used = reserve
    local ordered, seen = {}, {}
    local function edge(action) return action.key == 'action:back' or action.key == 'action:close' end
    local function add_order(action)
      if action and not action.row_only and not action.menu_only and not edge(action) and not seen[action.key] then
        seen[action.key] = true; ordered[#ordered + 1] = action
      end
    end
    for _, action in ipairs(r.actions) do if action.primary then add_order(action) end end
    if r.status then add_order(r.by_id['action:' .. r.status.action_id]) end
    for _, action in ipairs(r.actions) do if not action.primary then add_order(action) end end
    for _, action in ipairs(ordered) do
      local size = math.max(8, math.min(20, vim.fn.strdisplaywidth(action.label) + 5))
      -- On a short phone (software keyboard visible) keep two actions
      -- beside Actions by dropping spare padding, not the labels.
      if rows == 1 and (layout.native_panel_mobile() or width <= 35) then
        size = math.max(8, math.min(20, vim.fn.strdisplaywidth(action.label) + 3))
      end
      if r.status and action.key == 'action:' .. r.status.action_id and width - used >= 3 then
        size = math.min(size, width - used)
      end
      if used + size <= width and #primary < 3 then
        primary[#primary + 1] = { id = action.key, label = action.label, enabled = action.enabled,
          busy = action.busy, checked = action.checked, width = size }
        used = used + size
      end
    end
    if reserve > 0 then
      -- Share unused space among primary actions, keeping overflow flush right.
      if rows == 3 then
        local equal = aligned and #primary > 0
        for _, item in ipairs(primary) do
          if vim.fn.strdisplaywidth(item.label) + 2 > math.floor((width - reserve) / #primary) then equal = false end
        end
        local edge = 0
        for i, item in ipairs(primary) do
          if equal then
            local last = math.floor(i * (width - reserve) / #primary)
            item.width, edge = last - edge, last
          else
            local extra = math.floor((width - used) / (#primary - i + 1))
            item.width, used = item.width + extra, used + extra
          end
        end
      end
      primary[#primary + 1] = { id = 'nav:actions', label = 'Actions', enabled = true,
        width = rows == 3 and #primary == 0 and width or reserve }
    end
    band(primary, rows + 1, rows)
  end
  if status_row then
    local text = presentation.fit(r.status.label, width)
    lines[status_row] = text .. string.rep(' ', width - vim.fn.strdisplaywidth(text))
  end
  local changed = not vim.deep_equal(r.lines, lines) or not vim.deep_equal(r.targets, targets)
  if changed then
    -- These caches describe applied native content, never a desired paint.
    -- Even an interrupted write must force the next presentation to repaint.
    r.lines = nil
    local buf, previous = r.chrome_buf, vim.bo[r.chrome_buf].modifiable
    local ok, applied = pcall(function()
      vim.bo[buf].modifiable = true
      if not alive() then return false end
      api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      return alive()
    end)
    -- Restore the temporary option even when OptionSet revoked presentation
    -- authority. Buffer ownership, unlike presentation authority, still holds.
    if r.chrome_buf == buf and api.nvim_buf_is_valid(buf) then
      local restore = previous
      if ok and applied then restore = false end
      vim.bo[buf].modifiable = restore
    end
    if not ok then error('panel_paint_failed', 0) end
    if not applied then return end
    if not alive() then return end
  end
  api.nvim_buf_clear_namespace(r.chrome_buf, ns, 0, -1)
  if status_row then
    local groups = { info = 'TesseraUIInfo', warning = 'TesseraUIWarning', error = 'TesseraUIError',
      success = 'TesseraUISuccess', busy = 'TesseraUIInfo' }
    api.nvim_buf_set_extmark(r.chrome_buf, ns, status_row - 1, 0,
      { end_col = #lines[status_row], hl_group = groups[r.status.kind] })
  end
  for _, target in ipairs(targets) do
    local hl = presentation.enabled() and presentation.highlights(target.visual)
      or (target.selected and 'AgentActivityActive' or (target.enabled and 'AgentWinBarButton' or 'Comment'))
    for row = target.top, target.bottom do
      local first, last = layout.button_byte_span(r.chrome, row, target.first, target.last)
      api.nvim_buf_set_extmark(r.chrome_buf, ns, row - 1, math.max(0, first),
        { end_col = math.max(0, last), hl_group = hl })
    end
  end
  api.nvim_win_call(r.chrome, function()
    if not alive() then return end
    local view = vim.fn.winsaveview()
    view.topline, view.leftcol = 1, 0
    vim.fn.winrestview(view)
  end)
  if not alive() then return end
  api.nvim_win_call(r.win, function() if alive() then vim.fn.winrestview(saved) end end)
  if not alive() then return end
  r.lines, r.targets = lines, targets
  vim.b[r.chrome_buf].tessera_panel_controls = targets
  local geometry = signature(r)
  if geometry ~= r.geometry then r.geometry = geometry; invalidate_geometry(r) end
  return true
end
local function draw_panel(r)
  if not identity(r) or r.tab ~= api.nvim_get_current_tabpage() or r.drawing then return end
  r.drawing = true
  local ok, complete = pcall(draw_native, r)
  r.drawing = false
  if not ok then error('panel_paint_failed', 0) end
  return complete == true
end
function M.layout(r)
  r = r or M.current()
  if not r or not r.store or not identity(r) or r.tab ~= api.nvim_get_current_tabpage() or r.paint_requested then return end
  r.paint_requested = true
  if not r.store:accept({ kind = 'paint' }) then r.paint_requested = false end
end
function M.current()
  local r = records[api.nvim_get_current_tabpage()]
  return r and identity(r) and r or nil
end
function M.navigation()
  local found = {}
  for _, r in pairs(records) do
    if identity(r) and (r.tab == api.nvim_get_current_tabpage()
      or (type(r.origin) == 'table' and r.origin.tab == api.nvim_get_current_tabpage())) then found[#found + 1] = r end
  end
  table.sort(found, function(a, b) return a.serial < b.serial end)
  return found
end
function M.open(id)
  local found
  for _, r in ipairs(M.navigation()) do
    if r == id or r.id == id then
      if found then vim.notify('Multiple panels are open; select the intended panel entry.', vim.log.levels.WARN); return true end
      found = r
    end
  end
  if found then submit(found, 'navigate', 'nav:module'); return true end
  return false
end
function M.files()
  local r = M.current()
  if not r then return false end
  dispatch(r, 'nav:files', snapshot(r))
  return true
end
function M.close()
  local r = M.current()
  if not r then return false end
  dispatch(r, 'nav:close', snapshot(r))
  return true
end
local function saved_mapping(buf)
  for _, mapping in ipairs(api.nvim_buf_get_keymap(buf, 'n')) do
    if mapping.lhs == '<F6>' then return mapping end
  end
end
local function make_store(r, cleanup, core)
  local store
  local trace, sequence = {}, 0
  local limit = type(M.trace_limit) == 'number' and math.max(1, math.min(512, math.floor(M.trace_limit)))
  local function record(category, code)
    if not limit or r.detached then return end
    sequence = sequence + 1
    trace[#trace + 1] = { sequence = sequence, category = category, code = code }
    if #trace > limit then table.remove(trace, 1) end
  end
  r.trace = function() return contexts.readonly(trace) end
  r.clear_trace = function() for i = #trace, 1, -1 do trace[i] = nil end end
  local function request_navigation(id, token, send, publish)
    if not authority(r, token) or token.invocation_tab ~= api.nvim_get_current_tabpage() then return end
    local destination = id == 'nav:files' and r.origin or { tab = r.tab, win = r.win, buf = r.buf }
    if id == 'nav:files' and not origin_valid(r) then
      vim.notify('Original workspace is unavailable.', vim.log.levels.WARN)
      return
    end
    r.navigation_sequence = r.navigation_sequence + 1
    local request = r.navigation_sequence
    r.navigation_requests[request] = { token = token, generation = r.generation,
      destination = { tab = destination.tab, win = destination.win, buf = destination.buf },
      view = id == 'nav:files' and 'files' or 'module' }
    send({ kind = 'navigation_pending', presentation = r.generation, request = request })
    if authority(r, token) then
      publish({ kind = 'NavigationRequested', origin_ref_id = request, request_id = request, lifetime = r.serial })
    end
  end
  local function authorized(value)
    if not identity(r) then return false end
    if value.kind == 'paint' then return true end
    if value.kind == 'present' then return value.presentation == r.generation end
    if value.kind == 'geometry' then return value.geometry == r.epoch end
    if value.kind == 'menu_close' then return true end
    if value.kind == 'navigation_result' then
      local request = r.navigation_requests[value.request]
      return request ~= nil and value.lifetime == r.serial and request.generation == r.generation
        and value.presentation == r.generation and authority(r, request.token)
    end
    if r.paint_failed then return false end
    return value.lifetime == r.serial and value.presentation == r.generation and value.geometry == r.epoch
  end
  local adapter = {
    authorized = authorized,
    active = function() return identity(r) end,
    record = record,
    cleanup = cleanup,
    failed = function(kind)
      r.executing_effect, r.drawing, r.paint_requested = nil, false, false
      r.last_error_code = 'effect_failed'
      r.error_sequence = (r.error_sequence or 0) + 1
      if kind == 'paint' then r.paint_failed = true end
      clear_inputs(r)
    end,
    effect = function(kind, value, state, send, publish)
      r.executing_effect = kind
      local release_resource
      local ok = pcall(function()
        if kind == 'paint' then
          r.paint_requested = false
          if value.kind == 'paint' or value.presentation == r.generation then
            if draw_panel(r) then r.paint_failed = false end
          end
          return
        end
        if kind == 'navigation_done' then r.navigation_requests[value.request] = nil;return end
        if kind == 'activate' then
          local active = state.activation
          local key = active and active.token
          release_resource = key or r.pointer_resource
          local token = key and r.resources[key]
          if token and state.presentation == r.generation then
            execute_action(r, r.control_names[active.id], token, function(id, origin) request_navigation(id, origin, send, publish) end)
          end
          r.pointer_resource = nil
          if key then send({ kind = 'consumed', token = key }) end
          return
        end
        local token = value.token and r.resources[value.token]
        if not token then return end
        release_resource = value.token
        if kind == 'navigate' then request_navigation(r.control_names[value.id], token, send, publish);return end
        if not current(r, token) or state.presentation ~= r.generation then return end
        if kind == 'focus' then
          if r.pointer_resource and r.pointer_resource ~= value.token then r.resources[r.pointer_resource] = nil end
          r.pointer_resource = value.token
          release_resource = nil
          if state.pressed and state.pressed.token == value.token and valid(r.chrome) then
            api.nvim_set_current_win(token.content and r.win or r.chrome)
            if not current(r, token) then r.resources[value.token] = nil end
          end
        elseif kind == 'focus_content' then
          focus_content(r)
          if not current(r, token) then return end
        elseif kind == 'select' then
          local target
          for _, item in ipairs(r.targets) do if item.id == r.control_names[state.selected] then target = item;break end end
          if not target or not valid(r.chrome) then return end
          api.nvim_set_current_win(r.chrome)
          if not current(r, token) or api.nvim_get_current_win() ~= r.chrome then return end
          local row = math.floor((target.top + target.bottom) / 2)
          local col = vim.fn.virtcol2col(r.chrome, row, math.min(target.last, target.first + 1))
          api.nvim_win_set_cursor(r.chrome, { row, math.max(0, col - 1) })
          if not current(r, token) then return end
        elseif kind == 'wheel' then
          local commands = { ['<ScrollWheelUp>'] = '<C-y>', ['<ScrollWheelDown>'] = '<C-e>',
            ['<ScrollWheelLeft>'] = 'zh', ['<ScrollWheelRight>'] = 'zl' }
          local command = commands[value.key] or commands[vim.fn.keytrans(value.key)]
          if not command then return end
          api.nvim_win_call(r.win, function()
            if current(r, token) then vim.cmd.normal({ api.nvim_replace_termcodes(command, true, false, true), bang = true }) end
          end)
          if not current(r, token) then return end
        elseif kind == 'menu' then
          r.menu_resource = value.token
          release_resource = nil
          open_menu(r, value.navigation, token, value.surface, value.token)
          if not current(r, token) then r.resources[value.token] = nil end
        end
      end)
      if release_resource then r.resources[release_resource] = nil end
      r.executing_effect = nil
      if not ok then error('panel_effect_failed', 0) end
    end,
  }
  store = core.new({ initialState = interaction.initial(r.serial), reducer = interaction.reduce,
    snapshot = interaction.snapshot, executor = interaction.executor(adapter),
    onFault = function(code)
      record('fault', code)
      r.last_error_code = 'interaction_fault'
      r.handle:detach()
    end,
  })
  if not dependency.valid_store(store) then error('invalid_core_store', 0) end
  r.store = store
  -- One executing coordinator, bound before any initialization/input can emit.
  r.coordinate_navigation = function(label)
    if label.kind ~= 'NavigationRequested' or label.lifetime ~= r.serial then return end
    local request = r.navigation_requests[label.request_id]
    if not request or label.origin_ref_id ~= label.request_id then return end
    local function allowed()
      local current_state = state(r)
      return authority(r, request.token) and r.navigation_requests[label.request_id] == request
        and current_state.pending_navigation == label.request_id
        and current_state.presentation == request.generation and active(r)
    end
    local destination = request.destination
    local function destination_valid()
      return api.nvim_tabpage_is_valid(destination.tab) and valid(destination.win)
        and api.nvim_win_get_tabpage(destination.win) == destination.tab
        and api.nvim_win_get_buf(destination.win) == destination.buf
    end
    if not allowed() or request.token.invocation_tab ~= api.nvim_get_current_tabpage()
      or request.token.epoch ~= r.epoch or request.token.geometry ~= signature(r) then return end
    r.navigation_running = label.request_id
    local ok, success = pcall(function()
      if not destination_valid() then return false end
      api.nvim_set_current_tabpage(destination.tab)
      if not allowed() or not destination_valid() or api.nvim_get_current_tabpage() ~= destination.tab then return false end
      api.nvim_set_current_win(destination.win)
      if not allowed() or not destination_valid() or api.nvim_get_current_win() ~= destination.win then return false end
      return true
    end)
    r.navigation_running = nil
    if allowed() then
      store:accept({ kind = 'navigation_result', request = label.request_id, lifetime = r.serial,
        presentation = request.generation, success = ok and success == true, view = request.view })
    end
  end
  r.unsubscribe_navigation = store:labels(r.coordinate_navigation)
  return store
end
function M.attach(spec, prepare)
  local core = dependency.require_available()
  if not core then return nil end
  if type(spec) ~= 'table' or spec.version ~= 1 then return nil end
  if type(spec.id) ~= 'string' or type(spec.label) ~= 'string' or type(spec.close) ~= 'function'
    or type(spec.win) ~= 'number' or type(spec.buf) ~= 'number'
    or not valid(spec.win) or not api.nvim_buf_is_valid(spec.buf)
    or api.nvim_win_get_tabpage(spec.win) ~= spec.tab or api.nvim_win_get_buf(spec.win) ~= spec.buf
    or api.nvim_win_get_config(spec.win).relative ~= '' then return nil end
  if retiring[spec.tab] then return nil end
  local old = records[spec.tab]
  if old and identity(old) and old.win == spec.win and old.buf == spec.buf and old.id == spec.id then return old.handle end
  if old and identity(old) then return nil end
  if old then old.handle:detach() end
  -- Detach can defer cleanup until the old Executor unwinds. It can also
  -- invoke native callbacks; neither case authorizes replacing its owner.
  if retiring[spec.tab] or records[spec.tab] then return nil end
  if not valid(spec.win) or api.nvim_win_get_buf(spec.win) ~= spec.buf
    or api.nvim_win_get_tabpage(spec.win) ~= spec.tab then return nil end
  serial = serial + 1
  local r = { id = spec.id, label = spec.label, tab = spec.tab, win = spec.win, buf = spec.buf,
    origin = type(spec.origin) == 'table' and { tab = spec.origin.tab, win = spec.origin.win, buf = spec.origin.buf } or nil,
    close = spec.close, serial = serial, keep_project = spec.keep_project == true,
    generation = 0, epoch = 0, actions = {}, by_id = {}, previous_role = vim.w[spec.win].tessera_panel_role,
    previous_winbar = vim.wo[spec.win].winbar,
    previous_chrome = vim.b[spec.buf].tessera_panel_chrome,
    previous_panel = vim.b[spec.buf].tessera_panel,
    previous_content_win = vim.w[spec.win].tessera_panel_content_win,
    resources = {}, resource_sequence = 0, navigation_requests = {}, navigation_sequence = 0,
    control_ids = {}, control_names = {}, control_sequence = 0,
    previous_mapping = saved_mapping(spec.buf), mapping_desc = 'Tessera panel focus ' .. serial }
  records[r.tab] = r
  window_owners[r.win] = r
  r.navigate = function() return M.open(r) end
  local handle = {}
  r.handle = handle
  function handle:update(presentation)
    if not identity(r) or type(presentation) ~= 'table' or presentation.revision == nil then return false end
    if presentation.actions ~= nil and type(presentation.actions) ~= 'table' then return false end
    local actions, by_id, rows = {}, {}, {}
    for index, item in ipairs(presentation.actions or {}) do
      if type(item) ~= 'table' or type(item.id) ~= 'string' or type(item.label) ~= 'string'
        or #item.label > 4096 or (item.checked ~= nil and type(item.checked) ~= 'boolean')
        or (item.enabled == true and type(item.run) ~= 'function') or by_id['action:' .. item.id] then return false end
      local action = { key = 'action:' .. item.id, label = item.label, enabled = item.enabled == true and item.busy ~= true,
        busy = item.busy == true, checked = item.checked, unavailable_reason = item.unavailable_reason
          or (item.busy and 'Operation in progress' or 'Action unavailable'),
        priority = type(item.priority) == 'number' and item.priority or 0, run = item.run, order = index,
        primary = item.primary == true, row_only = item.row_only == true and item.first_row ~= nil,
        menu_only = item.menu_only == true }
      actions[#actions + 1] = action
      by_id[action.key] = action
      if item.first_row ~= nil or item.last_row ~= nil then
        local first, last = item.first_row, item.last_row
        if type(first) ~= 'number' or type(last) ~= 'number' or first % 1 ~= 0 or last % 1 ~= 0
          or first < 1 or last < first or last > api.nvim_buf_line_count(r.buf) or last - first > 64 then return false end
        for row = first, last do
          if rows[row] then return false end
          rows[row] = { id = action.key }
        end
      end
    end
    local notice = presentation.status
    if notice ~= nil then
      if type(notice) ~= 'table' or type(notice.label) ~= 'string' or notice.label == '' or #notice.label > 4096
        or notice.label:find('[\r\n\t]') or not vim.tbl_contains({ 'info', 'warning', 'error', 'success', 'busy' }, notice.kind)
        or type(notice.action_id) ~= 'string' or not by_id['action:' .. notice.action_id]
        or not by_id['action:' .. notice.action_id].enabled then return false end
      notice = { kind = notice.kind, label = notice.label, action_id = notice.action_id }
    end
    table.sort(actions, function(a, b) return a.priority == b.priority and a.order < b.order or a.priority > b.priority end)
    r.revision, r.actions, r.by_id, r.status = presentation.revision, actions, by_id, notice
    r.content_rows, r.content_tick = next(rows) and rows or nil, api.nvim_buf_get_changedtick(r.buf)
    r.generation = r.generation + 1
    clear_inputs(r)
    r.navigation_requests = {}
    local errors = r.error_sequence or 0
    local accepted = r.store:accept({ kind = 'present', presentation = r.generation })
    return accepted and identity(r) and (r.error_sequence or 0) == errors
  end
  function handle:detach()
    if r.detached then return end
    r.detached = true
    retiring[r.tab] = r
    if records[r.tab] == r then records[r.tab] = nil end
    clear_inputs(r)
    if r.clear_trace then r.clear_trace() end
    r.navigation_requests = {}
    if r.unsubscribe_navigation then r.unsubscribe_navigation() end
    if r.store then r.store:dispose() end
  end
  local function cleanup()
    if r.cleaned then return end
    r.cleaned = true
    r.cleanup_attempts = (r.cleanup_attempts or 0) + 1
    local ok = pcall(function()
    if valid(r.chrome) and api.nvim_win_get_buf(r.chrome) == r.chrome_buf then pcall(api.nvim_win_close, r.chrome, true) end
    if r.chrome_buf and api.nvim_buf_is_valid(r.chrome_buf) then pcall(api.nvim_buf_delete, r.chrome_buf, { force = true }) end
    if r.native_started and window_owners[r.win] == r and valid(r.win) and vim.w[r.win].tessera_panel_role == 'content' then
      require('source_context').set_panel_role(r.win, r.previous_role, r.previous_content_win)
      if window_owners[r.win] == r and valid(r.win) and vim.wo[r.win].winbar == '' then
        vim.wo[r.win].winbar = r.previous_winbar
      end
    end
    if r.native_started and api.nvim_buf_is_valid(r.buf) then
      if vim.b[r.buf].tessera_panel_chrome == r.chrome_buf then vim.b[r.buf].tessera_panel_chrome = r.previous_chrome end
      if vim.b[r.buf].tessera_panel == true then vim.b[r.buf].tessera_panel = r.previous_panel end
      local active = saved_mapping(r.buf)
      if active and active.desc == r.mapping_desc then
        api.nvim_buf_del_keymap(r.buf, 'n', '<F6>')
        local m = r.previous_mapping
        if m then
          api.nvim_buf_set_keymap(r.buf, 'n', '<F6>', m.rhs or '', { callback = m.callback,
            silent = m.silent == 1, expr = m.expr == 1, noremap = m.noremap == 1, nowait = m.nowait == 1, desc = m.desc })
        end
      end
    end
    end)
    if window_owners[r.win] == r then window_owners[r.win] = nil end
    r.executing_effect, r.navigation_running, r.drawing, r.paint_requested = nil, nil, false, false
    local remaining = (valid(r.chrome) and api.nvim_win_get_buf(r.chrome) == r.chrome_buf)
      or (r.chrome_buf and api.nvim_buf_is_valid(r.chrome_buf))
    if not ok or remaining then r.last_error_code = 'cleanup_failed' end
    if not remaining and retiring[r.tab] == r then retiring[r.tab] = nil end
  end
  local ok, result = pcall(make_store, r, cleanup, core)
  if not ok then
    r.last_error_code = 'interaction_construction_failed'
    r.detached = true
    if records[r.tab] == r then records[r.tab] = nil end
    if r.store then pcall(r.store.dispose, r.store) end
    cleanup()
    vim.notify('Fixed-panel UI could not initialize Tessera UI Core API 1.', vim.log.levels.WARN)
    return nil
  end
  r.store = result
  r.native_started = true
  vim.b[r.buf].tessera_panel = true
  require('source_context').set_panel_role(r.win, 'content', r.previous_content_win)
  vim.wo[r.win].winbar = ''
  if not identity(r) then handle:detach();return nil end
  if prepare and r.tab == api.nvim_get_current_tabpage() then prepare(r.win) end
  if not identity(r) then handle:detach();return nil end
  r.chrome_buf = api.nvim_create_buf(false, true)
  vim.b[r.buf].tessera_panel_chrome = r.chrome_buf
  vim.bo[r.chrome_buf].filetype = 'tessera_panel_chrome'
  if not identity(r) then handle:detach();return nil end
  vim.bo[r.chrome_buf].bufhidden = 'hide'
  if not identity(r) then handle:detach();return nil end
  bind(r)
  vim.keymap.set('n', '<F6>', function()
    if identity(r) and r.tab == api.nvim_get_current_tabpage() and valid(r.chrome) then
      select_target(r, 1)
    end
  end, { buffer = r.buf, desc = r.mapping_desc })
  M.layout(r)
  return identity(r) and handle or nil
end
function M.setup(host)
  layout = host
  if not dependency.require_available() then return end
  local group = api.nvim_create_augroup('TesseraPanelChrome', { clear = true })
  api.nvim_create_autocmd({ 'WinEnter', 'WinLeave', 'ColorScheme' }, { group = group, callback = function()
    vim.schedule(function() M.layout() end)
  end })
  api.nvim_create_autocmd('TabLeave', { group = group, callback = function()
    local r = M.current()
    if r then invalidate_geometry(r, true) end
  end })
  api.nvim_create_autocmd({ 'VimResized', 'WinResized' }, { group = group, callback = function()
    local r = M.current()
    local geometry = r and signature(r)
    if r and geometry ~= r.geometry then
      r.geometry = geometry
      invalidate_geometry(r)
    end
  end })
  api.nvim_create_autocmd({ 'WinClosed', 'BufWipeout', 'BufWinEnter', 'TabClosed' }, { group = group,
    callback = function()
      vim.schedule(function()
        local stale = {}
        for _, r in pairs(records) do if not identity(r) then stale[#stale + 1] = r end end
        for _, r in ipairs(stale) do r.handle:detach() end
      end)
    end })
end
return M
