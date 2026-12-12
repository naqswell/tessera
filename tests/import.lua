-- SPDX-License-Identifier: MIT
-- Standalone LuaJIT import/preflight tests: vim does not exist in this process.
assert(rawget(_G, "vim") == nil, "run this test with standalone Lua/LuaJIT")
local before = {}
for key, value in pairs(_G) do before[key] = value end
package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
local kit = require("tessera_nvim_presentation")
assert(kit.api_version == 1)
for key, value in pairs(_G) do assert(before[key] == value, "global write: " .. key) end
for key, value in pairs(before) do assert(_G[key] == value, "global removal: " .. key) end
local ok, err = pcall(kit.setup)
assert(not ok and err:find("requires Neovim", 1, true))
local activate = dofile("examples/activation.lua")
local calls = 0
local function fake()
  local module = { api_version = 1, native = { byte_span = function() end } }
  for _, name in ipairs({ "fit", "button", "compact", "highlights" }) do module[name] = function() end end
  module.setup = function(...) assert(select("#", ...) == 0); calls = calls + 1 end
  return module
end
local function failure(load)
  local value, diagnostic = activate(load)
  assert(value == nil and diagnostic:find("API 1", 1, true))
end
failure(function() error("missing") end)
failure(function() local m = fake(); m.api_version = 2; return m end)
for _, name in ipairs({ "setup", "fit", "button", "compact", "highlights" }) do
  failure(function() local m = fake(); m[name] = nil; return m end)
end
failure(function() local m = fake(); m.native = {}; return m end)
failure(function() local m = fake(); m.setup = function() error("unsupported native") end; return m end)
assert(calls == 0)
local mock = fake()
assert(activate(function() return mock end) == mock and calls == 1)
print("PASS side-effect-free import and minimal consumer preflight (" .. _VERSION .. ")")
