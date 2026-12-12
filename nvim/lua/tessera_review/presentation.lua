-- Explicit package admission only. No host lookup or fallback renderer.
local M = { selected = false }
function M.setup(options)
  M.selected, M.kit, M.error = type(options) == 'table' and options.enabled == true, nil, nil
  if not M.selected then return end
  local ok, kit = pcall(require, 'tessera_nvim_presentation')
  if not ok or type(kit) ~= 'table' or kit.api_version ~= 1 then
    M.error = 'Selected presentation API 1 is unavailable'; return
  end
  for _, name in ipairs({ 'setup', 'fit', 'button', 'compact', 'highlights' }) do
    if type(kit[name]) ~= 'function' then M.error = 'Selected presentation function missing: ' .. name; return end
  end
  if type(kit.native) ~= 'table' or type(kit.native.byte_span) ~= 'function' then
    M.error = 'Selected presentation native.byte_span is unavailable'; return
  end
  ok = pcall(kit.setup) -- Standard defaults, no mutable role-map options.
  if not ok then M.error = 'Selected presentation setup failed'; return end
  M.kit = kit
end
function M.available() return not M.selected or M.kit ~= nil end
function M.require_ready()
  if M.available() then return true end
  vim.notify('Review: ' .. M.error, vim.log.levels.WARN)
  return false
end
return M
