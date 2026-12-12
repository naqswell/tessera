-- Synthetic module adapter. This is test code, not a second production host or
-- a dependency that standalone plugins must load.
local api = vim.api
local F = { owner = {}, fetches = 0, operations = 0, revision = 0 }
_G.RegistryFixture = F
local origin = { tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf() }
vim.cmd.tabnew()
F.tab, F.win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
F.buf = api.nvim_get_current_buf()
vim.b[F.buf].tessera_panel = true
api.nvim_buf_set_lines(F.buf, 0, -1, false, { 'reader', 'saved selection', 'third row' })
api.nvim_win_set_cursor(F.win, { 2, 3 })
F.source = { origin = origin, marker = {} }
local function standalone()
  local b = api.nvim_create_buf(false, true)
  F.chrome = api.nvim_open_win(b, false, { split = 'above', win = F.win, height = 3 })
  local contexts = package.loaded.source_context
  if contexts then contexts.set_panel_role(F.chrome, 'chrome', F.win)
  else
    -- Before host load there are no host-issued contexts to revoke.
    vim.w[F.chrome].tessera_panel_role = 'chrome'
    vim.w[F.chrome].tessera_panel_content_win = F.win
  end
  vim.bo[b].bufhidden = 'wipe'
  api.nvim_buf_set_lines(b, 0, -1, false, { 'Standalone Files / Third', 'Open / Close', '────────' })
  F.chrome_owner = 'standalone'
end
standalone()
F.presentation = function()
  return { revision = F.revision, actions = { { id = 'open', label = 'Third reader', enabled = true,
    run = function()
      -- Retained-view navigation is explicitly separate from an open/fetch.
      assert(api.nvim_win_is_valid(F.win))
      api.nvim_set_current_win(F.win)
    end } }, entries = { { id = 'reader', action = 'open', selected = api.nvim_get_current_tabpage() == F.tab,
      surfaces = { 'activity', 'general', 'context' } } } }
end
F.spec = { version = 1, id = 'third', label = 'Third', owner = F.owner, refresh = F.presentation }
F.panel = { version = 1, id = 'third', label = 'Third', tab = F.tab, win = F.win, buf = F.buf,
  origin = origin, close = function() F.operations = F.operations + 1 end }
function F.reconcile()
  local host = _G.AgentLayout
  if not host or not host.register_module or F.transferring then return end
  F.registration = assert(host.register_module(F.spec))
  if F.chrome_owner == 'host' then return end
  if api.nvim_get_current_tabpage() ~= F.tab or api.nvim_get_current_win() ~= F.win then
    F.deferred = true
    return
  end
  local focused, source = api.nvim_get_current_win(), F.source
  local saved = api.nvim_win_call(F.win, vim.fn.winsaveview)
  F.transferring, F.pending_input, F.deferred = true, nil, false
  F.revision = F.revision + 1
  api.nvim_win_close(F.chrome, true)
  F.chrome = nil
  local handle
  if F.failure ~= 'attach' then handle = host.attach_panel(F.panel) end
  local accepted = handle and F.failure ~= 'update' and handle:update({ revision = F.revision, actions = {
    { id = 'inspect', label = 'Inspect', enabled = true, run = function() F.operations = F.operations + 1 end },
  } })
  if not accepted then
    if handle then handle:detach() end
    standalone()
    F.rolled_back = (F.rolled_back or 0) + 1
  else
    F.attachment, F.chrome_owner = handle, 'host'
    F.chrome = require('panel_chrome').current().chrome
  end
  api.nvim_win_call(F.win, function() vim.fn.winrestview(saved) end)
  assert(api.nvim_get_current_win() == focused and F.source == source)
  F.transferring = false
  assert(F.registration:update(F.presentation()))
end
api.nvim_create_autocmd('User', { pattern = 'TesseraHostReady', callback = F.reconcile })
F.reconcile()
