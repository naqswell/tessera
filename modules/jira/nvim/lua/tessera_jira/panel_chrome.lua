local M = {}
local toolbar = require("tessera_jira.toolbar")
local presentation = require("tessera_jira.presentation")
local api = vim.api
local ns = api.nvim_create_namespace("tessera_jira_chrome")
local forwarded, sequence, input_epoch = nil, 0, 0
api.nvim_create_autocmd({ "TabLeave", "WinResized", "VimResized" }, {
  callback = function() input_epoch = input_epoch + 1 end,
})

local function geometry(win)
  return { api.nvim_win_get_position(win), api.nvim_win_get_width(win), api.nvim_win_get_height(win) }
end

local function press_mapping(buf)
  for _, mapping in ipairs(api.nvim_buf_get_keymap(buf, "n")) do
    if mapping.lhs == "<LeftMouse>" then return mapping.callback end
  end
end

-- Called by an ordered <Cmd> after native focus movement, never under expr
-- textlock. This runs before the next queued release, unlike vim.schedule().
function M.forward_pending(id)
  local saved = forwarded
  if not saved or saved.id ~= id then return end
  forwarded = nil
  if input_epoch ~= saved.epoch or api.nvim_get_current_tabpage() ~= saved.tab
    or not api.nvim_win_is_valid(saved.source) or not api.nvim_win_is_valid(saved.win)
    or api.nvim_win_get_buf(saved.source) ~= saved.source_buf
    or api.nvim_win_get_buf(saved.win) ~= saved.buf or api.nvim_get_current_win() ~= saved.win
    or not vim.deep_equal(geometry(saved.win), saved.geometry)
    or press_mapping(saved.buf) ~= saved.callback or not saved.valid() then return end
  local mouse = vim.fn.getmousepos()
  for _, key in ipairs({ "winid", "line", "column", "screenrow", "screencol", "wincol" }) do
    if mouse[key] ~= saved.mouse[key] then return end
  end
  saved.callback()
end

function M.forward_press(win, valid)
  local mouse = vim.fn.getmousepos()
  if mouse.winid == win and api.nvim_get_current_win() ~= win then
    local buf = api.nvim_win_get_buf(win)
    local callback = press_mapping(buf)
    if type(callback) ~= "function" then return end
    sequence = sequence + 1
    local source = api.nvim_get_current_win()
    forwarded = { id = sequence, epoch = input_epoch, tab = api.nvim_get_current_tabpage(),
      source = source, source_buf = api.nvim_win_get_buf(source), win = win, buf = buf,
      geometry = geometry(win), mouse = mouse, callback = callback, valid = valid }
    return "<LeftMouse><Cmd>lua require('tessera_jira.panel_chrome').forward_pending(" .. sequence .. ")<CR>"
  end
end

local function origin_valid(spec)
  local o = spec.origin
  return api.nvim_tabpage_is_valid(o.tab) and api.nvim_win_is_valid(o.win)
    and api.nvim_buf_is_valid(o.buf) and api.nvim_win_get_tabpage(o.win) == o.tab
    and api.nvim_win_get_buf(o.win) == o.buf
end

function M.window(spec)
  if not api.nvim_tabpage_is_valid(spec.tab) then return end
  for _, win in ipairs(api.nvim_tabpage_list_wins(spec.tab)) do
    if vim.w[win].tessera_panel_role == "chrome"
      and vim.w[win].tessera_panel_content_win == spec.win then return win end
  end
end

function M.focus(spec)
  local win = M.window(spec)
  if win then api.nvim_set_current_win(win) end
end

local function standalone(spec)
  local self = { owner = "standalone", spec = spec, revision = 0, epoch = 0, actions = {}, dead = false }
  local function repaint()
    if not spec.kit or self.repaint_pending then return end
    self.repaint_pending = true
    vim.schedule(function()
      self.repaint_pending = false
      if not self.dead and self.paint then self:paint() end
    end)
  end
  local leave = api.nvim_create_autocmd("TabLeave", {
    callback = function()
      if api.nvim_get_current_tabpage() == spec.tab then
        self.epoch = self.epoch + 1
        self.press = nil
        repaint()
      end
    end,
  })
  local function valid()
    return not self.dead and api.nvim_win_is_valid(spec.win) and api.nvim_buf_is_valid(spec.buf)
      and api.nvim_win_get_buf(spec.win) == spec.buf and api.nvim_win_get_tabpage(spec.win) == spec.tab
  end
  local function focus_content()
    if valid() and api.nvim_get_current_tabpage() == spec.tab then api.nvim_set_current_win(spec.win) end
  end
  local function menu()
    self.menu_pending = true
    local revision, epoch, tab = self.revision, self.epoch, api.nvim_get_current_tabpage()
    local choices = {
      { id = "workspace", label = "Files", enabled = origin_valid(spec), reason = "Original workspace unavailable" },
      { id = "panel", label = spec.label, enabled = true },
    }
    local prefixes = { back = "← ", close = "× " }
    for _, action in ipairs(self.actions) do
      choices[#choices + 1] = { id = action.id, label = (prefixes[action.id] or "") .. action.label,
        enabled = action.enabled and not action.busy, reason = action.unavailable_reason }
    end
    vim.ui.select(choices, {
      prompt = spec.label .. " actions:",
      format_item = function(item)
        return item.label .. (item.enabled and "" or (" (unavailable: " .. (item.reason or "Action unavailable") .. ")"))
      end,
    }, function(choice)
      self.menu_pending = false
      vim.schedule(function() require("tessera_jira").reconcile() end)
      if not choice or not choice.enabled or not valid() or self.revision ~= revision or self.epoch ~= epoch
        or api.nvim_get_current_tabpage() ~= tab or tab ~= spec.tab then return end
      self:dispatch(choice.id, revision, epoch)
    end)
  end
  function self:dispatch(id, revision, epoch)
    if not valid() or revision ~= self.revision or epoch ~= self.epoch
      or api.nvim_get_current_tabpage() ~= spec.tab then return end
    if id == "workspace" then
      if origin_valid(spec) then
        api.nvim_set_current_tabpage(spec.origin.tab)
        api.nvim_set_current_win(spec.origin.win)
      else
        vim.notify("Original workspace is unavailable.", vim.log.levels.INFO)
      end
    elseif id == "panel" then focus_content()
    elseif id == "more" or id == "actions" then menu()
    else
      for _, action in ipairs(self.actions) do
        if action.id == id and action.enabled and not action.busy then action.run(); return end
      end
    end
  end
  function self:busy()
    return self.menu_pending or self.press ~= nil or self.dispatch_pending
      or (forwarded and (forwarded.win == self.win or forwarded.source == self.win))
  end
  local function target(row, col)
    for _, item in ipairs(self.controls or {}) do
      if toolbar.hit(item, row, col) then return item.id end
    end
  end
  local function ensure_window()
    if self.win and api.nvim_win_is_valid(self.win) then return true end
    -- Never reopen or switch tabs because a background response arrived.
    if not valid() or api.nvim_get_current_tabpage() ~= spec.tab then return false end
    self.buf = api.nvim_create_buf(false, true)
    vim.bo[self.buf].bufhidden = "wipe"
    vim.bo[self.buf].filetype = "tessera_jira_chrome"
    api.nvim_buf_set_name(self.buf, "jira://chrome/" .. self.buf .. "/Jira-actions")
    self.win = api.nvim_open_win(self.buf, false, { split = "above", win = spec.win, height = 2 })
    vim.w[self.win].tessera_panel_role = "chrome"
    vim.w[self.win].tessera_panel_content_win = spec.win
    for option, value in pairs({
      number = false, relativenumber = false, signcolumn = "no", statuscolumn = "",
      wrap = false, cursorline = false, list = false, spell = false, winfixheight = true,
      foldenable = false, winbar = "", colorcolumn = "",
    }) do vim.wo[self.win][option] = value end
    if spec.kit then vim.wo[self.win].conceallevel = 0 end
    local function map(key, fn, opts)
      vim.keymap.set("n", key, fn, vim.tbl_extend("force", { buffer = self.buf, silent = true }, opts or {}))
    end
    map("<CR>", function()
      local p = api.nvim_win_get_cursor(self.win)
      local id = target(p[1], p[2] + 1)
      if id then self:dispatch(id, self.revision, self.epoch) end
    end)
    if spec.kit then
      local function move(delta)
        local p = api.nvim_win_get_cursor(self.win)
        local id, index = target(p[1], p[2] + 1), 0
        for i, item in ipairs(self.controls or {}) do if item.id == id then index = i end end
        if #(self.controls or {}) == 0 then return end
        local item = self.controls[(index - 1 + delta) % #self.controls + 1]
        api.nvim_win_set_cursor(self.win, { item.row, item.first - 1 })
        repaint()
      end
      for _, key in ipairs({ "<Tab>", "<Right>", "<Down>" }) do map(key, function() move(1) end) end
      for _, key in ipairs({ "<S-Tab>", "<Left>", "<Up>" }) do map(key, function() move(-1) end) end
      for _, key in ipairs({ "<Esc>", "<F6>" }) do map(key, focus_content) end
      self.focus_event = api.nvim_create_autocmd({ "CursorMoved", "WinEnter", "WinLeave" }, {
        callback = repaint,
      })
    else
      for _, key in ipairs({ "<Esc>", "<Tab>", "<S-Tab>" }) do map(key, focus_content) end
    end
    map("q", spec.close)
    local function wheel(key)
      if spec.kit then self.press, self.dragged = nil, true; repaint() end
      if valid() then
        api.nvim_win_call(spec.win, function()
          vim.cmd("normal! 3" .. api.nvim_replace_termcodes(key, true, false, true))
        end)
      end
    end
    map("<ScrollWheelDown>", function() wheel("<C-E>") end)
    map("<ScrollWheelUp>", function() wheel("<C-Y>") end)
    map("<LeftMouse>", function()
      local revision, epoch = self.revision, self.epoch
      local forward = M.forward_press(spec.win, function()
        return valid() and self.revision == revision and self.epoch == epoch
      end)
      if forward then return forward end
      local p = vim.fn.getmousepos()
      self.press = { id = target(p.line, p.column), row = p.line, col = p.column,
        screenrow = p.screenrow, screencol = p.screencol,
        win = p.winid, revision = self.revision, epoch = self.epoch, tab = api.nvim_get_current_tabpage() }
      self.dragged = false
      repaint()
      return "<LeftMouse>"
    end, { expr = true })
    map("<LeftDrag>", function()
      self.dragged = true
      if spec.kit then self.press = nil; repaint() end
      return "<LeftDrag>"
    end, { expr = true })
    map("<LeftRelease>", function()
      local p, press = vim.fn.getmousepos(), self.press
      self.press = nil
      repaint()
      if press and press.id and not self.dragged and press.win == self.win and p.winid == self.win
        and press.tab == api.nvim_get_current_tabpage() and p.line == press.row and p.column == press.col
        and press.screenrow == p.screenrow and press.screencol == p.screencol
        and target(p.line, p.column) == press.id then
        self.dispatch_pending = true
        vim.schedule(function()
          self.dispatch_pending = false
          self:dispatch(press.id, press.revision, press.epoch)
        end)
      end
      return "<LeftRelease>"
    end, { expr = true })
    return true
  end
  function self:update(update)
    if not valid() then return false end
    if spec.kit and update.status then
      local notice, found = update.status, false
      if type(notice) ~= "table" or not presentation.tones[notice.kind] or type(notice.label) ~= "string"
        or notice.label == "" or notice.label:find("[\r\n\t]") then return false end
      if not pcall(spec.kit.fit, notice.label, 1) then return false end
      for _, action in ipairs(update.actions or {}) do
        if action.id == notice.action_id and action.enabled and not action.busy then found = true end
      end
      if not found then return false end
    end
    self.revision, self.actions, self.status = update.revision, update.actions, update.status
    if spec.kit then self.press = nil end
    self:paint()
    return true
  end
  function self:paint()
    if not valid() then return end
    if not ensure_window() then return end
    local focused
    if spec.kit and api.nvim_get_current_win() == self.win then
      local cursor = api.nvim_win_get_cursor(self.win)
      focused = target(cursor[1], cursor[2] + 1)
    end
    local interaction = { focus = focused, press = self.press and not self.dragged and self.press.id or nil }
    local width = api.nvim_win_get_width(self.win)
    local total = api.nvim_win_get_height(self.win) + api.nvim_win_get_height(spec.win) + 1
    local mobile = toolbar.mode(spec.win, width) == "mobile"
    local style = mobile and total >= (spec.kit and self.status and 18 or 17) and "mobile" or "desktop"
    local ordered, back = {}, nil
    for _, action in ipairs(self.actions) do
      if action.id == "back" then
        if action.primary then back = action end
      elseif action.id ~= "close" and not action.menu_only then ordered[#ordered + 1] = action end
    end
    local corner = math.min(math.floor(width / 4), math.max(4, math.min(6, math.floor((width - 6) / 4))))
    local nav = { { id = "more", label = "≡", enabled = true, width = corner } }
    if back then
      table.insert(nav, 1, { id = "back", label = "←", enabled = back.enabled, width = corner })
    elseif width >= 26 then
      nav[2] = { id = "workspace", label = "Files", enabled = origin_valid(spec), width = 7 }
    end
    nav[#nav + 1] = { id = "panel", label = spec.label, enabled = true,
      width = math.min(4096, width - 2 * corner - (nav[2] and nav[2].width or 0)) }
    nav[#nav + 1] = { id = "close", label = "×", enabled = true, width = corner }
    table.sort(ordered, function(a, b)
      if a.primary ~= b.primary then return a.primary == true end
      if spec.kit and self.status then
        if a.id == self.status.action_id then return true end
        if b.id == self.status.action_id then return false end
      end
      if a.priority == b.priority then return a.id < b.id end
      return a.priority > b.priority
    end)
    local primary = {}
    for i = 1, math.min(2, #ordered) do primary[#primary + 1] = vim.tbl_extend("force", {}, ordered[i]) end
    local overflow = { id = "actions", label = "Actions", enabled = true }
    local function band()
      local items = vim.list_extend({}, primary)
      items[#items + 1] = overflow
      local output, marks = toolbar.draw(items, width, style, spec.kit, interaction)
      return items, output, marks
    end
    local items, action_lines, action_marks = band()
    while #action_lines > (style == "mobile" and 3 or 1) and #primary > 0 do
      table.remove(primary)
      items, action_lines, action_marks = band()
    end
    local lines, marks = toolbar.draw(nav, width, style, spec.kit, interaction)
    local offset = #lines
    for _, item in ipairs(items) do
      item.row = item.row + offset
      for _, span in ipairs(item.spans) do span.row = span.row + offset end
    end
    for _, mark in ipairs(action_marks) do mark[1] = mark[1] + offset; marks[#marks + 1] = mark end
    vim.list_extend(lines, action_lines)
    self.controls = vim.list_extend(vim.list_extend({}, nav), items)
    -- Very short viewports retain one compact navigation band plus overflow.
    if #lines > math.max(1, total - 2) then
      self.controls = nav
      lines, marks = toolbar.draw(self.controls, width, "desktop", spec.kit, interaction)
    end
    local notice_row
    if spec.kit and self.status and total - #lines - 2 >= 10 then
      lines[#lines + 1] = spec.kit.fit(self.status.label, math.min(width, 4096))
      notice_row = #lines
    end
    local height = math.max(1, math.min(#lines, total - 2))
    local geometry = table.concat({ width, height, style }, ":")
    if geometry ~= self.geometry then
      self.geometry = geometry; self.epoch = self.epoch + 1
      if spec.kit then self.press = nil; repaint() end
    end
    if api.nvim_win_get_height(self.win) ~= height then api.nvim_win_set_height(self.win, height) end
    api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
    -- Replacing identical rows retriggers CursorMoved at the right edge.
    if not vim.deep_equal(lines, api.nvim_buf_get_lines(self.buf, 0, -1, false)) then
      vim.bo[self.buf].modifiable = true
      api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
      vim.bo[self.buf].modifiable = false
    end
    for index, mark in ipairs(marks) do
      local first, last, group = mark[2], mark[3], "TesseraJira" .. mark[4]
      if mark.cells then
        first, last = spec.kit.native.byte_span(self.win, mark[1], first, last)
        group = presentation.roles[mark[4]] or "TesseraUIBorder"
      end
      if last > first then
        api.nvim_buf_set_extmark(self.buf, ns, mark[1] - 1, first, {
          end_col = last, hl_group = group, priority = 100 + index,
        })
      end
    end
    if notice_row then
      api.nvim_buf_set_extmark(self.buf, ns, notice_row - 1, 0, {
        end_col = #lines[notice_row], hl_group = presentation.tones[self.status.kind],
      })
    end
    local public = {}
    for _, item in ipairs(self.controls) do
      public[#public + 1] = { id = item.id, label = item.label, enabled = item.enabled ~= false,
        row = item.row, column = item.first, spans = vim.deepcopy(item.spans), win = self.win, buf = self.buf }
    end
    vim.b[self.buf].tessera_jira_controls = public
    vim.b[self.buf].tessera_jira_revision = self.revision
    vim.b[self.buf].tessera_jira_layout = mobile and "mobile" or "desktop"
    vim.b[spec.buf].tessera_jira_chrome = { owner = "standalone", win = self.win, buf = self.buf }
    vim.b[spec.buf].tessera_jira_layout = mobile and "mobile" or "desktop"
    api.nvim_win_call(self.win, function() vim.fn.winrestview({ topline = 1, leftcol = 0 }) end)
  end
  function self:detach()
    if self.dead then return end
    self.dead = true
    self.epoch = self.epoch + 1
    if self.focus_event then pcall(api.nvim_del_autocmd, self.focus_event) end
    pcall(api.nvim_del_autocmd, leave)
    if self.win and api.nvim_win_is_valid(self.win) then pcall(api.nvim_win_close, self.win, true) end
    if self.buf and api.nvim_buf_is_valid(self.buf) then pcall(api.nvim_buf_delete, self.buf, { force = true }) end
  end
  ensure_window()
  return self
end

M.standalone = standalone

function M.host_spec(spec)
  return { version = spec.version, id = spec.id, label = spec.label, tab = spec.tab,
    win = spec.win, buf = spec.buf, origin = spec.origin, close = spec.close, keep_project = true }
end

function M.attach(spec)
  local host = rawget(_G, "AgentLayout")
  if type(host) == "table" and type(host.attach_panel) == "function" then
    local handle = host.attach_panel(M.host_spec(spec))
    if handle ~= nil then
      assert(type(handle) == "table" and type(handle.update) == "function"
        and type(handle.detach) == "function", "Invalid host panel chrome handle")
      vim.b[spec.buf].tessera_jira_chrome = { owner = "host" }
      return handle
    end
  end
  return standalone(spec)
end

return M
