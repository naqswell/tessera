-- Explicit dependency preflight. Never install, search sibling paths or fall
-- back to another Store. Plain-file host UI can load without this dependency.
local M = {}
local checked, core, notified
function M.available()
  if not checked then
    checked = true
    local ok, candidate = pcall(require, 'tessera_ui_core')
    if ok and type(candidate) == 'table' and candidate.API_VERSION == 1
      and type(candidate.PACKAGE_VERSION) == 'string' and type(candidate.new) == 'function' then
      core = candidate
    end
  end
  return core
end
function M.require_available()
  local found = M.available()
  if not found and not notified then
    notified = true
    vim.notify('Fixed-panel UI requires Tessera UI Core API 1. Select a compatible checkout explicitly, then reload the feature.',
      vim.log.levels.WARN)
  end
  return found
end
function M.valid_store(store)
  if type(store) ~= 'table' then return false end
  for _, name in ipairs({ 'accept', 'getState', 'states', 'labels', 'status', 'dispose' }) do
    if type(store[name]) ~= 'function' then return false end
  end
  return true
end
return M
