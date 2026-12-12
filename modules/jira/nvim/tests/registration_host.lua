-- Synthetic boundary fixture, not a runtime registry implementation.
return function()
  local api = vim.api
  local f = { registrations = 0, attaches = 0, detaches = 0 }
  local issued = setmetatable({}, { __mode = "k" })
  local function native(win)
    if not api.nvim_win_is_valid(win) then return end
    local buf = api.nvim_win_get_buf(win)
    return { win = win, buf = buf, tab = api.nvim_win_get_tabpage(win),
      name = api.nvim_buf_get_name(buf), changedtick = api.nvim_buf_get_changedtick(buf),
      filetype = vim.bo[buf].filetype, buftype = vim.bo[buf].buftype,
      cwd = api.nvim_win_call(win, vim.fn.getcwd) }
  end
  local function immutable(value)
    if type(value) ~= "table" then return value end
    local data = {}
    for key, item in pairs(value) do data[key] = immutable(item) end
    return setmetatable({}, { __index = data, __newindex = function() error("immutable context") end })
  end
  f.api = {}
  function f.api.capture_context(win)
    if type(win) ~= "number" then return nil, "explicit source required" end
    if api.nvim_win_is_valid(win) and vim.w[win].tessera_panel_role == "chrome" then
      win = vim.w[win].tessera_panel_content_win
    end
    if not win then return nil, "missing association" end
    local saved = native(win)
    if not saved then return nil, "missing window" end
    saved.version, saved.cwd_scope = 1, "global"
    saved.cursor = api.nvim_win_get_cursor(win)
    saved.windows = {}
    for _, peer in ipairs(api.nvim_tabpage_list_wins(saved.tab)) do
      if vim.w[peer].tessera_panel_role ~= "chrome" then saved.windows[#saved.windows + 1] = native(peer) end
    end
    table.sort(saved.windows, function(a, b) return a.win < b.win end)
    local context = immutable(saved)
    issued[context] = saved
    return context
  end
  function f.api.context_valid(context)
    local saved = issued[context]
    if not saved then return false, "unrecognized" end
    local current = native(saved.win)
    if not current then return false end
    for key, value in pairs(current) do if saved[key] ~= value then return false, key end end
    local peers = {}
    for _, win in ipairs(api.nvim_tabpage_list_wins(saved.tab)) do
      if vim.w[win].tessera_panel_role ~= "chrome" then peers[#peers + 1] = native(win) end
    end
    table.sort(peers, function(a, b) return a.win < b.win end)
    return vim.deep_equal(peers, saved.windows)
  end
  function f.api.register_module(spec)
    assert(spec.version == 1 and spec.id == "jira" and spec.label == "Jira")
    assert(type(spec.owner) == "table" and type(spec.refresh) == "function")
    if f.live then
      assert(f.spec.owner == spec.owner and f.spec.refresh == spec.refresh)
      return f.live
    end
    f.registrations = f.registrations + 1
    f.spec = spec
    local handle = { generation = 0 }
    function handle:update(value)
      if self.disposed then return false, "disposed" end
      if f.fail == "registration" then return false, "injected registration update failure" end
      assert(value.revision ~= nil and type(value.actions) == "table" and type(value.entries) == "table")
      self.generation = self.generation + 1
      self.value = value
      return true
    end
    function handle:dispose()
      if self.disposed then return end
      self.disposed = true
      if f.live == self then f.live = nil end
    end
    f.live = handle
    return handle
  end
  function f.api.module_snapshot()
    return f.live and { { id = "jira", label = "Jira", revision = f.live.value.revision,
      generation = f.live.generation } } or {}
  end
  function f.begin(context)
    assert(f.live:update(f.spec.refresh(context)))
    return { context = context, handle = f.live, generation = f.live.generation, value = f.live.value }
  end
  function f.dispatch(menu)
    if menu.handle ~= f.live or menu.handle.disposed or menu.generation ~= f.live.generation
      or not f.api.context_valid(menu.context) then return false end
    local action = f.live.value.actions[1]
    if not action or not action.enabled then return false end
    local saved = issued[menu.context]
    api.nvim_set_current_win(saved.win)
    api.nvim_win_set_cursor(saved.win, saved.cursor)
    action.run(menu.context)
    return true
  end
  function f.api.attach_panel(spec)
    f.attaches = f.attaches + 1
    assert(not require("tessera_jira.panel_chrome").window(spec), "Two chrome owners")
    assert(api.nvim_win_get_buf(spec.win) == spec.buf)
    f.last_spec = spec
    if f.fail == "decline" then return nil end
    if f.fail == "attach" then error("injected transactional attach failure") end
    local buf = api.nvim_create_buf(false, true)
    local win = api.nvim_open_win(buf, false, { split = "above", win = spec.win, height = 2 })
    vim.w[win].tessera_panel_role = "chrome"
    vim.w[win].tessera_panel_content_win = spec.win
    local h = { win = win, buf = buf }
    f.panel = h
    function h:update(value)
      if f.fail == "update" then return false end
      self.value = value
      return true
    end
    function h:detach()
      if self.dead then return end
      self.dead = true
      f.detaches = f.detaches + 1
      if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
      if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    end
    return h
  end
  return f
end
