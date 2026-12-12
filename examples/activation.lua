-- SPDX-License-Identifier: MIT
-- Consumer-owned preflight, before registering dependent UI or starting work.
-- load_kit is injectable only to demonstrate missing/incompatible dependencies.
return function(load_kit)
  local diagnostic = "Presentation feature requires tessera-nvim-presentation API 1"
  local ok, kit = pcall(load_kit or function() return require("tessera_nvim_presentation") end)
  if not ok or type(kit) ~= "table" or kit.api_version ~= 1 then return nil, diagnostic end
  for _, name in ipairs({ "setup", "fit", "button", "compact", "highlights" }) do
    if type(kit[name]) ~= "function" then return nil, diagnostic end
  end
  if type(kit.native) ~= "table" or type(kit.native.byte_span) ~= "function" then
    return nil, diagnostic
  end
  if not pcall(kit.setup) then return nil, diagnostic .. " with supported Neovim functions" end
  return kit
end
