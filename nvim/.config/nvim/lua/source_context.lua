local M = {}
local api = vim.api
local issued = setmetatable({}, { __mode = 'k' })
local views = setmetatable({}, { __mode = 'k' })
local buffer_epochs, window_epochs, tab_epochs = {}, {}, {}
local owned = {}
local function bump(map, id) if id then map[id] = (map[id] or 0) + 1 end end
local function valid(win) return type(win) == 'number' and win > 0 and api.nvim_win_is_valid(win) end
function M.invalidate_window(win) bump(window_epochs, win) end
-- Audited host mutation boundary. Neovim has no autocmd for arbitrary window
-- variable writes; invalidate before changing either role or association.
function M.set_panel_role(win, role_name, content_win)
  if not valid(win) then return false end
  local w = vim.w[win]
  if w.tessera_panel_role == role_name and w.tessera_panel_content_win == content_win then return true end
  bump(window_epochs, win)
  w.tessera_panel_role, w.tessera_panel_content_win = role_name, content_win
  return true
end

-- LuaJIT 5.1 tables cannot be frozen and ignore table __len/__pairs. Read-only
-- userdata supports field/numeric access and # for nested arrays, without a
-- mutable backing table escaping to clients.
function M.readonly(data)
  if type(data) ~= 'table' then return data end
  local proxy = newproxy(true)
  local meta, children = getmetatable(proxy), {}
  views[proxy] = meta
  meta.__index = function(_, key)
    local value = data[key]
    if type(value) ~= 'table' then return value end
    if not children[key] then children[key] = M.readonly(value) end
    return children[key]
  end
  meta.__newindex = function() error('read-only context', 2) end
  meta.__len = function() return #data end
  meta.__metatable = 'read-only'
  meta.__tostring = function() return 'read-only native snapshot' end
  meta.__context_children = children
  return proxy
end
local function intact(proxy)
  local expected = views[proxy]
  if not expected or debug.getmetatable(proxy) ~= expected then return false end
  for _, child in pairs(expected.__context_children) do if not intact(child) then return false end end
  return true
end
function M.is_chrome(win)
  if not valid(win) then return false end
  local w = vim.w[win]
  return owned[win] ~= nil or w.tessera_panel_role == 'chrome' or w.tessera_host_chrome == true
    or w.agent_mobile_toolbar or w.agent_mobile_navigation or w.agent_mobile_tabs
    or w.agent_mobile_status or w.agent_mobile_menu or w.agent_popup_button
end
function M.mark_chrome(win, content)
  if not valid(win) then return end
  local previous = owned[win]
  if previous == nil or previous ~= (content or false) then bump(window_epochs, win) end
  owned[win] = content or false
  vim.w[win].tessera_host_chrome = true
end
function M.resolve(win)
  if not valid(win) then return nil, 'source window is unavailable' end
  if not M.is_chrome(win) then return win end
  local linked = vim.w[win].tessera_panel_content_win or owned[win]
  if not valid(linked) or linked == win or M.is_chrome(linked)
    or api.nvim_win_get_tabpage(linked) ~= api.nvim_win_get_tabpage(win) then
    return nil, 'chrome has no live content association'
  end
  return linked
end
local function native(win)
  local tab, buf = api.nvim_win_get_tabpage(win), api.nvim_win_get_buf(win)
  local nr, tnr = api.nvim_win_get_number(win), api.nvim_tabpage_get_number(tab)
  local scope = vim.fn.haslocaldir(nr, tnr)
  return { win = win, buf = buf, changedtick = api.nvim_buf_get_changedtick(buf),
    name = api.nvim_buf_get_name(buf), filetype = vim.bo[buf].filetype, buftype = vim.bo[buf].buftype,
    cwd = vim.fn.getcwd(nr, tnr), cwd_scope = scope == 1 and 'window' or scope == 2 and 'tab' or 'global',
    cursor = api.nvim_win_get_cursor(win) }
end
local function peers(tab)
  local result = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if not M.is_chrome(win) then result[#result + 1] = native(win) end
  end
  table.sort(result, function(a, b) return a.win < b.win end)
  return result
end
local function role(win)
  return { vim.w[win].tessera_panel_role, vim.w[win].tessera_panel_content_win, owned[win] }
end
local function capture(win, window_only)
  if not valid(win) then return nil, 'explicit source window required' end
  local source, reason = M.resolve(win)
  if not source then return nil, reason end
  local data = native(source)
  data.version, data.tab = 1, api.nvim_win_get_tabpage(source)
  data.windows = window_only and { native(source) } or peers(data.tab)
  if source == api.nvim_get_current_win() then
    local mode = vim.fn.mode()
    if mode == 'v' or mode == 'V' or mode == '\22' then
      local anchor = vim.fn.getpos('v')
      data.selection = { kind = mode == 'v' and 'character' or mode == 'V' and 'line' or 'block',
        anchor = { anchor[2], math.max(0, anchor[3] - 1) }, cursor = vim.deepcopy(data.cursor),
        exclusive = vim.o.selection == 'exclusive' }
    end
  end
  local record = { data = data, input = win, source = source, window_only = window_only,
    tab_epoch = tab_epochs[data.tab] or 0,
    input_epoch = window_epochs[win] or 0, input_role = role(win), epochs = {}, roles = {} }
  for _, p in ipairs(data.windows) do
    record.epochs[p.win] = { buffer_epochs[p.buf] or 0, window_epochs[p.win] or 0 }
    record.roles[p.win] = role(p.win)
  end
  local context = M.readonly(data)
  issued[context] = record
  return context
end
function M.capture(win) return capture(win, false) end
-- File-entry menus bind one explicit source; unrelated panels may refresh.
-- Comparison certificates continue to use the full peer-set capture above.
function M.capture_window(win) return capture(win, true) end
function M.validate(context)
  local record = issued[context]
  if not record or not intact(context) then return false, 'unrecognized or altered context' end
  if record.invalid then return false, record.invalid end
  local function fail(reason) record.invalid = reason; return false, reason end
  local data = record.data
  if not api.nvim_tabpage_is_valid(data.tab) or not valid(record.input)
    or M.resolve(record.input) ~= record.source or not valid(record.source) then return fail('source identity changed') end
  if api.nvim_win_get_tabpage(record.source) ~= data.tab
    or (not record.window_only and (tab_epochs[data.tab] or 0) ~= record.tab_epoch)
    or (window_epochs[record.input] or 0) ~= record.input_epoch
    or not vim.deep_equal(record.input_role, role(record.input)) then return fail('source association changed') end
  local now = record.window_only and { native(record.source) } or peers(data.tab)
  if #now ~= #data.windows then return fail('content window set changed') end
  for i, old in ipairs(data.windows) do
    local p = now[i]
    if p.win ~= old.win then return fail('content window set changed') end
    for _, key in ipairs({ 'buf', 'changedtick', 'name', 'filetype', 'buftype', 'cwd', 'cwd_scope' }) do
      if p[key] ~= old[key] then return fail('native source metadata changed') end
    end
    if not vim.deep_equal(record.epochs[p.win], { buffer_epochs[p.buf] or 0, window_epochs[p.win] or 0 })
      or not vim.deep_equal(record.roles[p.win], role(p.win)) then return fail('native source epoch changed') end
  end
  return true
end
function M.restore(context)
  local ok, reason = M.validate(context)
  if not ok then return false, reason end
  local data = issued[context].data
  api.nvim_set_current_tabpage(data.tab)
  api.nvim_set_current_win(data.win)
  api.nvim_win_set_cursor(data.win, data.cursor)
  return true
end
function M.setup()
  local group = api.nvim_create_augroup('TesseraSourceContext', { clear = true })
  api.nvim_create_autocmd({ 'BufFilePost', 'FileType', 'BufWipeout' }, { group = group,
    callback = function(event) bump(buffer_epochs, event.buf) end })
  api.nvim_create_autocmd('OptionSet', { group = group, pattern = { 'filetype', 'buftype' },
    callback = function() bump(buffer_epochs, api.nvim_get_current_buf()) end })
  api.nvim_create_autocmd('BufWinEnter', { group = group,
    callback = function() bump(window_epochs, api.nvim_get_current_win()) end })
  api.nvim_create_autocmd('DirChanged', { group = group, callback = function()
    for _, win in ipairs(api.nvim_list_wins()) do if not M.is_chrome(win) then bump(window_epochs, win) end end
  end })
  api.nvim_create_autocmd('WinNew', { group = group, callback = function()
    local win = api.nvim_get_current_win()
    vim.schedule(function()
      if valid(win) and not M.is_chrome(win) then bump(tab_epochs, api.nvim_win_get_tabpage(win)) end
    end)
  end })
  api.nvim_create_autocmd('WinClosed', { group = group, callback = function(event)
    local win = tonumber(event.match)
    if valid(win) and not M.is_chrome(win) then bump(tab_epochs, api.nvim_win_get_tabpage(win)) end
    owned[win] = nil
    bump(window_epochs, win)
  end })
end
return M
