-- Host feature tests against the explicitly selected real API 1 core.
-- Generic conformance belongs to ui-core/tests, not a copied host Store.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
package.path = root .. '/lua/?.lua;' .. package.path
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_TEST_UI_CORE, 'Select TESSERA_TEST_UI_CORE'))
local core = require('tessera_ui_core')
local feature = require('panel_interaction')
assert(core.API_VERSION == 1 and feature.new == nil)
local initial = feature.initial(7)
local previous = vim.deepcopy(initial)
local present = feature.reduce(initial, { kind = 'present', presentation = 1 })
assert(vim.deep_equal(initial, previous))
local press = { kind = 'press', presentation = 1, geometry = 0, lifetime = 7,
  id = 'control:1', token = 1, row = 2, col = 3 }
local pressed = feature.reduce(present, press)
local detached = assert(feature.snapshot('state', pressed))
detached.pressed.id = 'control:2'
assert(pressed.pressed.id == 'control:1' and present.pressed == nil)
for _, invalid in ipairs({
  { lifetime = 7, presentation = 0, geometry = 0, resource = {} },
  { lifetime = 7, presentation = 0, geometry = 0, selected = string.rep('x', 100) },
  { lifetime = math.huge, presentation = 0, geometry = 0 },
  { lifetime = 7, presentation = 0, geometry = 0, pressed = { id = 'control:1', token = 1, row = 1, col = function() end } },
  setmetatable(feature.initial(7), {}),
}) do assert(feature.snapshot('state', invalid) == nil) end
local cycle = feature.initial(7);cycle.pressed = cycle
assert(feature.snapshot('state', cycle) == nil)
assert(not feature.snapshot('intent', { kind = 'unknown' }))
assert(not feature.snapshot('intent', { kind = 'paint', callback = function() end }))
assert(not feature.snapshot('label', { kind = 'NavigationRequested', request_id = 1, origin_ref_id = 1, lifetime = 0 }))
assert(not feature.snapshot('message', { kind = 'present', presentation = 0/0 }))

local store, effects, cleaned, labels = nil, {}, 0, 0
local adapter = {
  authorized = function() return true end,
  active = function() return store:status().lifecycle == 'active' end,
  record = function() end, failed = function() end,
  cleanup = function() cleaned = cleaned + 1 end,
  effect = function(kind, _, state, dispatch, publish)
    effects[#effects + 1] = kind
    if kind == 'focus' then assert(state.pressed.id == 'control:1') end
    if kind == 'activate' and state.activation then
      assert(dispatch({ kind = 'navigation_pending', presentation = 1, request = 9 }))
      assert(store:getState().pending_navigation == 9)
      publish({ kind = 'NavigationRequested', origin_ref_id = 9, request_id = 9, lifetime = 7 })
      assert(store:getState().selected_view == nil, 'completion Intent ran recursively')
    end
  end,
}
store = core.new({ initialState = initial, reducer = feature.reduce,
  snapshot = feature.snapshot, executor = feature.executor(adapter) })
store:labels(function(label)
  labels = labels + 1
  assert(store:getState().pending_navigation == label.request_id)
  store:accept({ kind = 'navigation_result', lifetime = 7, presentation = 1,
    request = 9, success = true, view = 'files' })
end)
assert(store:accept({ kind = 'present', presentation = 1 }))
assert(store:accept(press))
press.id = 'control:2'
assert(store:getState().pressed.id == 'control:1')
assert(store:accept({ kind = 'release', lifetime = 7, presentation = 1, geometry = 0,
  id = 'control:1', row = 2, col = 3 }))
assert(labels == 1 and store:getState().selected_view == 'files')
assert(table.concat(effects, ',') == 'paint,focus,paint,activate,paint,navigation_done')
store:dispose();store:dispose()
assert(cleaned == 1 and store:status().lifecycle == 'disposed')

-- Independent real Stores: a feature reducer fault preserves prior State,
-- terminal cleanup runs once and cannot fault or dispose another panel.
local faults, broken_cleanup = 0, 0
local healthy = core.new({ initialState = feature.initial(8), reducer = feature.reduce,
  snapshot = feature.snapshot, executor = { execute = function(i, ctx) ctx.dispatch(i) end } })
local broken = core.new({ initialState = feature.initial(9),
  reducer = function(s) s.presentation = 99;error('RAW_PAYLOAD') end,
  snapshot = feature.snapshot,
  executor = { execute = function(i, ctx) ctx.dispatch(i) end,
    dispose = function() broken_cleanup = broken_cleanup + 1 end },
  onFault = function(code) assert(code == 'reducer_failed');faults = faults + 1 end })
assert(broken:accept({ kind = 'present', presentation = 1 }), 'admission is not execution success')
assert(broken:status().lifecycle == 'faulted' and broken:getState().presentation == 0)
assert(faults == 1 and broken_cleanup == 1)
broken:dispose();assert(broken_cleanup == 1)
assert(healthy:accept({ kind = 'present', presentation = 2 }))
assert(healthy:getState().presentation == 2 and healthy:status().lifecycle == 'active')
healthy:dispose()
print('PASS API 1 panel reducer, bounded detached snapshots, feature Executor/navigation and multi-Store fault isolation')
