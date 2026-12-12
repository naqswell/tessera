-- Public, optional host services only. No host module imports or second registry.
local M = {}
function M.setup(adapter) M.adapter = adapter end
function M.api()
  return M.adapter or type(_G.AgentLayout) == 'table' and _G.AgentLayout or nil
end
function M.select(...)
  local host = M.api()
  if host and type(host.touch_select) == 'function' then return host.touch_select(...) end
  return vim.ui.select(...)
end
function M.input(...)
  local host = M.api()
  if host and type(host.touch_input) == 'function' then return host.touch_input(...) end
  return vim.ui.input(...)
end
function M.registry()
  local adapter = M.api()
  if adapter and type(adapter.register_module) == 'function'
    and type(adapter.capture_context) == 'function' and type(adapter.context_valid) == 'function' then return adapter end
end
function M.handoff_available()
  if M.adapter then return type(M.adapter.attach_panel) == 'function' end
  local registration = package.loaded['tessera_review.registration']
  -- A legacy global with only attach_panel cannot advertise the approved
  -- registration/transactional-readiness contract.
  return registration and registration.live and registration.handle ~= nil
    and registration.host == M.registry() and registration.error == nil
end
function M.attach(spec)
  local adapter = M.api()
  if not adapter or type(adapter.attach_panel) ~= 'function' then return end
  local ok, handle = pcall(adapter.attach_panel, spec)
  if ok and type(handle) == 'table' and type(handle.update) == 'function'
    and type(handle.detach) == 'function' then return handle end
  return nil, ok and 'Host declined panel attachment' or tostring(handle)
end
return M
