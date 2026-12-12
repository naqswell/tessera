-- Explicitly selected dependency only; never search a host or install a fallback.
local M = {}
M.diagnostic = 'Review readers require Tessera UI Core API 1; select a compatible core explicitly and reload Review'
function M.setup()
  local ok, core = pcall(require, 'tessera_ui_core')
  M.core = ok and type(core) == 'table' and core.API_VERSION == 1
    and type(core.new) == 'function' and core or nil
  if M.core then
    local checked = pcall(function()
      local probe = require('tessera_review.reader_state').new(core, {})
      for _, name in ipairs({ 'accept', 'getState', 'states', 'labels', 'status', 'dispose' }) do
        assert(type(probe[name]) == 'function')
      end
      assert(probe:status().lifecycle == 'active' and probe:getState().attachment == 'none')
      probe:dispose()
    end)
    if not checked then M.core = nil end
  end
  return M.core ~= nil
end
function M.available() return M.core ~= nil end
function M.require_ready()
  if M.available() then return true end
  vim.notify(M.diagnostic, vim.log.levels.WARN)
  return false
end
return M
