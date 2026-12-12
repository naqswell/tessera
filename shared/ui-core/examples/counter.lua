-- SPDX-License-Identifier: Apache-2.0
-- Consumer-owned model/reducer/Executor/snapshot; no adapter resources in State.
package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
local ok, core = pcall(require, "tessera_ui_core")
assert(ok and type(core) == "table" and core.API_VERSION == 1
  and type(core.new) == "function", "Counter requires Tessera UI Core API 1")

local function snapshot(kind, value)
  if type(value) ~= "table" or getmetatable(value) ~= nil then return nil end
  -- This feature has exactly one field per payload kind, bounded scalar values.
  local field = kind == "intent" and "delta" or "count"
  for key in pairs(value) do if key ~= field then return nil end end
  local n = value[field]
  if type(n) ~= "number" or n ~= n or math.abs(n) > 1000 then return nil end
  return { [field] = n }
end

local store = core.new({
  initialState = { count = 0 },
  snapshot = snapshot,
  reducer = function(_, msg) return { count = msg.count } end,
  executor = {
    execute = function(intent, ctx)
      local state = ctx.getState()
      if not state then return end
      local committed = ctx.dispatch({ count = state.count + intent.delta })
      if committed then
        local current = ctx.getState()
        if current then ctx.publishLabel({ count = current.count }) end
      end
    end,
  },
})
local rendered, announced
local unsubscribe = store:states(function(state) rendered = state.count end)
store:labels(function(label) announced = label.count end)
assert(store:accept({ delta = 1 }))
assert(rendered == 1 and announced == 1 and store:getState().count == 1)
unsubscribe()
store:dispose()
print("PASS consumer-owned counter example")
