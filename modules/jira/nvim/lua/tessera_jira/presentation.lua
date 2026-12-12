-- Explicit consumer selection. This module owns no renderer or native resources.
local M = {}
local selected, kit, diagnostic = false, nil, nil

function M.setup(options)
  selected = type(options) == "table" and options.enabled == true
  kit, diagnostic = nil, nil
  if not selected then return true end
  diagnostic = "Jira presentation requires tessera-nvim-presentation API 1 on runtimepath."
  local ok, value = pcall(require, "tessera_nvim_presentation")
  if not ok or type(value) ~= "table" or value.api_version ~= 1 then return false, diagnostic end
  for _, name in ipairs({ "setup", "fit", "button", "compact", "highlights" }) do
    if type(value[name]) ~= "function" then return false, diagnostic end
  end
  if type(value.native) ~= "table" or type(value.native.byte_span) ~= "function" then return false, diagnostic end
  if not pcall(value.setup) then return false, diagnostic end
  kit, diagnostic = value, nil
  return true
end

function M.current() return kit, diagnostic, selected end

-- Role mapping is local to this consumer, never passed to setup().
M.roles = {
  Action = "TesseraUIAction", Active = "TesseraUIActive", Checked = "TesseraUIChecked",
  Busy = "TesseraUIBusy", Focus = "TesseraUIFocus", Pressed = "TesseraUIPressed",
  Disabled = "TesseraUIDisabled",
}
M.tones = { info = "TesseraUIInfo", busy = "TesseraUIBusy", warning = "TesseraUIWarning",
  error = "TesseraUIError", success = "TesseraUISuccess" }

return M
