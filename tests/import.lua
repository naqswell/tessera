-- SPDX-License-Identifier: Apache-2.0
-- Import boundary checks; no editor configuration or global replacement.
local before = {}
for key, value in pairs(_G) do before[key] = value end
local old_path = package.path
package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
local core = require("tessera_ui_core")
package.path = old_path
for key, value in pairs(_G) do assert(before[key] == value, "changed global: " .. key) end
for key, value in pairs(before) do assert(_G[key] == value, "removed global: " .. key) end
assert(core.API_VERSION == 1 and core.PACKAGE_VERSION == "0.1.0")

-- Execute the actual module in a whitelist environment. Any use of vim, require,
-- filesystem, processes, globals, timers or native facilities fails immediately.
local environment = {
  type = type, getmetatable = getmetatable, pairs = pairs, ipairs = ipairs,
  error = error, pcall = pcall, table = { remove = table.remove },
}
setmetatable(environment, {
  __index = function(_, key) error("forbidden module dependency: " .. key) end,
  __newindex = function(_, key) error("global assignment: " .. key) end,
})
local chunk
if setfenv then
  chunk = assert(loadfile("lua/tessera_ui_core/init.lua"))
  setfenv(chunk, environment)
else
  chunk = assert(loadfile("lua/tessera_ui_core/init.lua", "t", environment))
end
local isolated = chunk()
local executed, states, labels = 0, {}, {}
local store = isolated.new({
  initialState = { n = 0 },
  snapshot = function(_, v) return { n = v.n } end,
  reducer = function(_, msg) return { n = msg.n } end,
  executor = { execute = function(intent, ctx)
    executed = executed + 1
    assert(ctx.dispatch(intent))
    assert(ctx.getState().n == intent.n)
    assert(ctx.publishLabel(intent))
  end },
})
assert(executed == 0)
store:states(function(v) states[#states + 1] = v.n end)
store:labels(function(v) labels[#labels + 1] = v.n end)
assert(store:accept({ n = 7 }))
assert(executed == 1 and states[1] == 0 and states[2] == 7 and labels[1] == 7)
store:dispose()
assert(store:status().lifecycle == "disposed")
print("PASS import/global boundary and whitelist execution (" .. _VERSION .. ")")
