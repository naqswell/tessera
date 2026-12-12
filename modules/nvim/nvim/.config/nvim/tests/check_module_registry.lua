local source = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
package.path = source .. '/lua/?.lua;' .. package.path
local api = vim.api
local contexts, registry = require('source_context'), require('module_registry')
local host, calls, refreshes, notices = {}, 0, 0, 0
local function settle() vim.wait(30, function() return false end) end
local function state(enabled)
  return { revision = 1, actions = { { id = 'open', label = 'Third reader', enabled = enabled,
    run = function(c)
      assert(host.context_valid(c))
      assert(vim.deep_equal(api.nvim_win_get_cursor(c.win), { c.cursor[1], c.cursor[2] }))
      calls = calls + 1
    end } }, entries = { { id = 'main', action = 'open', selected = true,
      surfaces = { 'activity', 'general', 'context' } } } }
end
local owner, enabled = {}, true
local refresh = function(c) assert(host.context_valid(c)); refreshes = refreshes + 1; return state(enabled) end
local spec = { version = 1, id = 'third', label = 'Third', owner = owner, refresh = refresh }
local handle
local function connect()
  if host.register_module then handle = assert(host.register_module(spec)) end
end
api.nvim_create_autocmd('User', { pattern = 'TesseraHostReady', callback = connect })
api.nvim_create_autocmd('User', { pattern = 'TesseraModuleReady', callback = function() notices = notices + 1 end })
connect()
assert(not handle)
registry.setup(host)
registry.ready()
assert(handle and host.register_module(spec) == handle)
local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
api.nvim_buf_set_lines(buf, 0, -1, false, { 'first', 'second', 'third' })
api.nvim_win_set_cursor(win, { 2, 2 })
settle()
local c = assert(host.capture_context(win))
assert(host.context_valid(c) and #c.windows == 1)
for _, attempt in ipairs({
  function() c.win = 999 end, function() c.cursor[1] = 3 end,
  function() c.windows[1].buf = 0 end, function() c.windows[1].cursor[1] = 3 end,
}) do assert(not pcall(attempt), 'mutable context') end
assert(not host.context_valid({ version = 1, win = win, buf = buf }))
assert(not host.capture_context(nil))
assert(not host.capture_context(0), 'current-window alias accepted as explicit identity')
assert(not host.context_valid(vim.empty_dict()))
assert(handle:update(state(true)) and notices == 1)
local batch = assert(registry.begin(win))
assert(refreshes == 1 and notices == 1)
for _, surface in ipairs({ 'activity', 'general', 'context' }) do
  local entries = registry.entries(surface, batch)
  assert(#entries == 1 and entries[1].label == 'Third reader' and entries[1].selected)
end
assert(refreshes == 1, 'surface repaint refreshed module')
local token = registry.entries('general', batch)[1].token
api.nvim_exec_autocmds('WinResized', { modeline = false })
assert(registry.valid(token), 'unchanged/delayed resize notification revoked fresh input')
api.nvim_win_set_cursor(win, { 3, 0 })
assert(registry.dispatch(token) and calls == 1)
assert(not registry.dispatch(token), 'duplicate delivery')
batch = registry.begin(win); token = registry.entries('context', batch)[1].token
assert(handle:update(state(true)))
assert(not registry.dispatch(token), 'same revision update retained input')
batch = registry.begin(win); token = registry.entries('context', batch)[1].token
local old_columns = vim.o.columns
vim.o.columns = old_columns + 1
assert(not registry.dispatch(token), 'geometry change retained input')
vim.o.columns = old_columns
batch = registry.begin(win); token = registry.entries('context', batch)[1].token
vim.cmd.tabnew();vim.cmd.tabclose()
assert(not registry.dispatch(token), 'tab roundtrip retained input')
assert(not handle:update({ revision = 1, actions = { false }, entries = {} }))
assert(#registry.entries('general') == 1, 'rejected update lost presentation')
enabled = false
batch = registry.begin(win)
assert(not registry.entries('general', batch)[1].enabled)
assert(not registry.dispatch(registry.entries('general', batch)[1].token))
local mismatch = vim.tbl_extend('force', spec, { label = 'Replacement' })
assert(not host.register_module(mismatch))
assert(not host.register_module(vim.tbl_extend('force', spec, { owner = {} })))
local old = handle
old:dispose()
assert(not old:update(state(true)) and #host.module_snapshot() == 0)
handle = assert(host.register_module(spec))
old:dispose()
assert(handle ~= old and registry.owns('third'))
assert(handle:update(state(true)) and notices == 2)
local snapshot = host.module_snapshot()
assert(not pcall(function() snapshot[1].label = 'bad' end))
local function invalidated(change)
  settle()
  local before = assert(host.capture_context(win))
  assert(host.context_valid(before))
  change()
  assert(not host.context_valid(before), 'native change retained context')
end
invalidated(function()
  local original = vim.w[win].tessera_panel_role
  contexts.set_panel_role(win, 'content', vim.w[win].tessera_panel_content_win)
  contexts.set_panel_role(win, original, vim.w[win].tessera_panel_content_win)
end)
invalidated(function()
  local original = vim.w[win].tessera_panel_content_win
  contexts.set_panel_role(win, vim.w[win].tessera_panel_role, win)
  contexts.set_panel_role(win, vim.w[win].tessera_panel_role, original)
end)
settle()
local unchanged_role = host.capture_context(win)
contexts.set_panel_role(win, vim.w[win].tessera_panel_role, vim.w[win].tessera_panel_content_win)
assert(host.context_valid(unchanged_role), 'unchanged metadata revoked context')
invalidated(function() api.nvim_buf_set_name(buf, vim.fn.tempname()) end)
invalidated(function() vim.bo[buf].filetype = 'registry_fixture' end)
invalidated(function() vim.bo[buf].buftype = 'nofile' end)
invalidated(function()
  local ft = vim.bo[buf].filetype
  vim.bo[buf].filetype = 'temporary_registry_type';vim.bo[buf].filetype = ft
end)
invalidated(function()
  local name = api.nvim_buf_get_name(buf)
  api.nvim_buf_set_name(buf, name .. '-renamed'); api.nvim_buf_set_name(buf, name)
end)
local cwd = vim.fn.getcwd()
local temp = vim.fn.tempname(); vim.fn.mkdir(temp, 'p')
invalidated(function() vim.cmd.lcd(vim.fn.fnameescape(temp)); vim.cmd.lcd(vim.fn.fnameescape(cwd)) end)
local peer
invalidated(function()
  peer = api.nvim_open_win(api.nvim_create_buf(false, true), false,
    { relative = 'editor', row = 1, col = 1, width = 10, height = 3 })
end)
invalidated(function() api.nvim_win_close(peer, true) end)
settle()
local stable = host.capture_context(win)
enabled = true
local menu_batch = registry.begin(win)
local menu_token = registry.entries('general', menu_batch)[1].token
local chrome = api.nvim_open_win(api.nvim_create_buf(false, true), false,
  { relative = 'editor', row = 1, col = 1, width = 10, height = 3 })
contexts.mark_chrome(chrome, win)
settle()
assert(host.context_valid(stable), 'owned chrome changed peer set')
api.nvim_exec_autocmds('WinResized', { modeline = false })
assert(registry.valid(menu_token), 'menu chrome invalidated native interaction')
local linked = assert(host.capture_context(chrome))
assert(linked.win == win)
api.nvim_win_close(chrome, true)
assert(host.context_valid(stable) and not host.context_valid(linked))
api.nvim_exec_autocmds('WinResized', { modeline = false })
assert(registry.valid(menu_token), 'menu dismissal invalidated native interaction')
local source = win
local unlinked = api.nvim_open_win(api.nvim_create_buf(false, true), false,
  { relative = 'editor', row = 1, col = 1, width = 10, height = 3 })
contexts.mark_chrome(unlinked)
assert(not host.capture_context(unlinked), 'unassociated chrome substituted a source')
api.nvim_win_close(unlinked, true)
settle()
local bad_owner = {}
local failing = assert(host.register_module({ version = 1, id = 'failing', label = 'Failing', owner = bad_owner,
  refresh = function() error('fixture refresh failure') end }))
assert(failing:update(state(true)))
batch = registry.begin(source)
for _, e in ipairs(registry.entries('general', batch)) do assert(e.module ~= 'failing') end
failing:dispose()
local nested, recurse = nil, false
nested = assert(host.register_module({ version = 1, id = 'nested', label = 'Nested', owner = {},
  refresh = function()
    if not recurse then recurse = true;assert(nested:update({revision=2,actions={},entries={}})) end
    return state(true)
  end }))
registry.begin(source)
for _, e in ipairs(registry.entries('general')) do assert(e.module ~= 'nested', 'refresh overwrote nested update') end
nested:dispose()
local before_refresh, before_calls = refreshes, calls
api.nvim_buf_set_name(buf, api.nvim_buf_get_name(buf) .. '-observer')
settle()
assert(refreshes > before_refresh and calls == before_calls, 'context change did not perform cached-only refresh')
handle:dispose()
vim.fn.delete(temp, 'd')
print('PASS registry lifecycle/readiness, shared presentation, immutable recognized context and native invalidation')
