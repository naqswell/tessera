-- Feature-owned schemas/transitions against the independently selected core.
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local core = require('tessera_ui_core')
local feature = require('tessera_review.reader_state')
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect({ a, b })) end
local initial = feature.initial()
local next = feature.reduce(initial, { type = 'menu' })
assert(next.menu and next.interaction == 1 and not initial.menu and initial.interaction == 0)
local copied = feature.snapshot('state', next); copied.interaction = 99
assert(next.interaction == 1)
for _, value in ipairs({ function() end, newproxy(true), {}, setmetatable({}, {}) }) do
  assert(not feature.snapshot('intent', { type = 'invoke', id = value }))
end
assert(not feature.snapshot('state', { patch = 'no payloads' }))
assert(not feature.snapshot('intent', { type = 'invoke', id = string.rep('x', 129) }))
assert(not feature.snapshot('intent', { type = 'invoke', revision = math.huge }))
local clean, labels, transfers = 0, {}, 0
local a = feature.new(core, {
  valid_action = function() return true end,
  transfer = function() transfers = transfers + 1; return { attachment = 'standalone', outcome = 'rolled_back', error = 'attachment_failed' } end,
  dispose = function() clean = clean + 1 end,
})
local b = feature.new(core, { valid_action = function() return true end })
local denied
a:states(function()
  local accepted, reason = a:accept({ type = 'invalidate' })
  denied = not accepted and reason == 'state_observer_reentry'
end)
assert(denied)
a:labels(function(label)
  labels[#labels + 1] = label
  assert(a:getState().action == label.id, 'Label preceded synchronous Msg commit')
  a:accept({ type = 'action_done', interaction = label.sequence })
end)
a:accept({ type = 'menu' })
local menu = a:getState()
a:accept({ type = 'invalidate' })
a:accept({ type = 'menu_result', id = 'open', revision = menu.revision, interaction = menu.interaction })
assert(#labels == 0)
a:accept({ type = 'invoke', id = 'open', revision = a:getState().revision })
assert(#labels == 1 and a:getState().action == '')
a:accept({ type = 'menu' })
local leaving = a:getState()
a:accept({ type = 'leave' })
assert(a:getState().revision == leaving.revision and a:getState().interaction > leaving.interaction)
a:accept({ type = 'menu_result', id = 'open', revision = leaving.revision, interaction = leaving.interaction })
assert(#labels == 1, 'navigation retained old menu authority')
a:accept({ type = 'invoke', id = 'open', revision = leaving.revision })
assert(#labels == 2, 'navigation invalidated the unchanged published action map')
a:accept({ type = 'transfer' })
assert(transfers == 1 and a:getState().attachment == 'standalone' and a:getState().outcome == 'rolled_back')
eq(b:getState(), initial)
-- Admission true is not success: post-commit observer failure finalizes once.
a:states(function(state) if state.menu then error('private payload not a diagnostic') end end)
assert(a:accept({ type = 'menu' }) == true)
assert(a:status().lifecycle == 'faulted' and clean == 1)
a:dispose(); assert(clean == 1)
assert(b:accept({ type = 'menu' }) and b:getState().menu)
-- A bad snapshot faults one Store without exposing a native resource.
assert(b:accept({ type = 'invoke', id = newproxy(true) }) == false)
assert(b:status().lifecycle == 'faulted')
print('PASS: bounded Review reader schema, pure transitions, synchronous Msg/Label ordering, reentry and fault isolation')
