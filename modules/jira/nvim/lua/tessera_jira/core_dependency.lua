local M = {}
local core, reason

function M.check()
  local ok, value = pcall(require, "tessera_ui_core")
  core = ok and type(value) == "table" and value.API_VERSION == 1
    and type(value.new) == "function" and value or nil
  reason = not core and "Jira reader requires Tessera UI Core API 1 on runtimepath." or nil
  return core, reason
end

function M.cached() return core, reason end
return M
