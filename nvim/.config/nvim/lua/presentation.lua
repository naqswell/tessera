-- Host adapter only. Rendering belongs to the explicitly selected API 1 kit.
local M = {}
local kit, selected = nil, false
local roles = {
  Action = 'TesseraUIAction', Active = 'TesseraUIActive', Disabled = 'TesseraUIDisabled',
  Focus = 'TesseraUIFocus', Pressed = 'TesseraUIPressed', Checked = 'TesseraUIChecked',
  Busy = 'TesseraUIBusy',
}
function M.enabled() return selected and kit ~= nil end
function M.configure(options)
  if options ~= nil and (type(options) ~= 'table'
    or (options.enabled ~= nil and type(options.enabled) ~= 'boolean')) then
    return nil, 'Tessera presentation: expected presentation={enabled=true|false}'
  end
  local enable = type(options) == 'table' and options.enabled == true
  if not enable then kit, selected = nil, false; return true end
  kit, selected = nil, true
  local ok, candidate = pcall(require, 'tessera_nvim_presentation')
  local reason = 'Tessera presentation: explicitly selected API 1 kit is missing or incompatible'
  if not ok or type(candidate) ~= 'table' or candidate.api_version ~= 1 then return nil, reason end
  for _, name in ipairs({ 'setup', 'fit', 'button', 'compact', 'highlights' }) do
    if type(candidate[name]) ~= 'function' then return nil, reason .. ' (' .. name .. ')' end
  end
  if type(candidate.native) ~= 'table' or type(candidate.native.byte_span) ~= 'function' then
    return nil, reason .. ' (native.byte_span)'
  end
  local configured, error = pcall(candidate.setup)
  if not configured then return nil, reason .. ': ' .. tostring(error) end
  kit, selected = candidate, true
  return true
end
local function active()
  assert(M.enabled(), 'Tessera presentation is not activated')
  return kit
end
function M.button(...) return active().button(...) end
function M.compact(...) return active().compact(...) end
function M.fit(...) return active().fit(...) end
function M.byte_span(...) return active().native.byte_span(...) end
function M.highlights(visual)
  local groups = {}
  for _, role in ipairs(active().highlights(visual)) do
    groups[#groups + 1] = assert(roles[role], 'Unsupported presentation role: ' .. tostring(role))
  end
  return groups
end
return M
