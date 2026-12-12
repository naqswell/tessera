vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_JIRA_TEST_PLUGIN))
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_UI_CORE))
local dependency = require("tessera_jira.core_dependency")
assert(dependency.check())
local model = require("tessera_jira.reader_model")
local reader = require("tessera_jira.reader")
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local initial = model.initial("test", "A")
initial.history = { 1, 2 }
local copy = assert(model.snapshot("state", initial))
copy.history[1] = 99
eq(initial.history[1], 1)
assert(not model.snapshot("state", setmetatable(initial, {})))
setmetatable(initial, nil)
assert(not model.snapshot("intent", { kind = "result", panel = "test", raw_response = "must stay outside" }))
assert(not model.snapshot("intent", { kind = "issue", panel = "test", key = {} }))
assert(not model.snapshot("message", { kind = "begin", generation = 0 / 0, pending = "search" }))
local cycle = {}; cycle[1] = cycle
initial.history = cycle
assert(not model.snapshot("state", initial))
initial.history = {}
initial.profile = { command = { "opaque" } }
assert(not model.snapshot("state", initial))
assert(not model.snapshot("label", { kind = "search", panel = "test" }))
local pure = model.initial("pure", "committed")
local loading = model.reduce(pure, { kind = "begin", generation = 1, pending = "search" })
eq(pure.generation, 0)
eq(loading.generation, 1)
assert(loading.loading)
local failed = model.reduce(loading, { kind = "error", generation = 1, status = "Expected failure" })
eq(failed.query, "committed")
assert(not failed.loading and failed.error)
eq(model.reduce(failed, { kind = "begin", generation = 1, pending = "search" }), failed)
eq(model.reduce(failed, { kind = "issue", generation = 0, selected = "STALE-1", detail = 1 }), failed)

local calls, labels, faults, paints = {}, {}, {}, 0
local projected
local snapshot = model.snapshot
local largest = 0
model.snapshot = function(kind, value)
  for _, item in pairs(value) do if type(item) == "string" then largest = math.max(largest, #item) end end
  return snapshot(kind, value)
end
local controller = assert(reader.new({
  panel = "test", query = "A", source_id = "fixture", max_results = 50,
  valid = function() return true end, text = tostring,
  project = function(state, page, detail, history)
    projected = { state = state, page = page, detail = detail, history = history }
  end,
  paint = function() paints = paints + 1 end, remember = function() end,
  navigate = function(label) labels[#labels + 1] = label.kind end,
  fault = function(code) faults[#faults + 1] = code end,
  start = function(operation, fields, callback)
    local call = { operation = operation, fields = fields, callback = callback }
    calls[#calls + 1] = call
    return { kill = function() call.killed = (call.killed or 0) + 1 end }
  end,
}))
model.snapshot = snapshot
local function state() return assert(controller.store:getState()) end
local function accept(value) assert(controller:accept(value)); eq(controller.store:status().lifecycle, "active") end
local function answer(data, success, source)
  local raw = vim.json.encode({ schema_version = 1, source_id = source or "fixture", ok = success ~= false,
    data = data, error = success == false and { kind = "fixture_error", message = "Expected failure" } or nil })
  calls[#calls].callback({ code = success == false and 1 or 0, stdout = raw })
  return raw
end
accept({ kind = "search", offset = 0 })
eq(state().pending, "search")
assert(state().loading)
local long_body = string.rep("raw 原文 ", 40000)
answer({ issues = { { key = "DEMO-1", fields = { description = long_body } } },
  start_at = 0, next_start_at = 10 })
eq(projected.page.issues[1].fields.description, long_body)
assert(largest < 100, "Response bodies entered the snapshot hook")
local first = state().page
eq(#labels, 0) -- Private reductions are not Labels.
accept({ kind = "next" })
answer({ issues = {}, start_at = 10, next_start_at = 20 })
eq(state().history, { first })
local second = state().page
accept({ kind = "search", query = "B", offset = 0, reset = true })
answer(nil, false)
eq(state().query, "A")
eq(state().page, second)
eq(state().history, { first })
assert(state().error and not state().loading)
accept({ kind = "refresh" })
eq(calls[#calls].fields.jql, "A")
eq(calls[#calls].fields.start_at, 10)
answer({ issues = {}, start_at = 10, next_start_at = 20 }, true, "wrong-source")
assert(state().error:find("identity mismatch", 1, true))
accept({ kind = "refresh" })
answer({ issues = {}, start_at = -1, next_start_at = 20 })
eq(controller.store:status().lifecycle, "active")
eq(state().query, "A")
eq(state().page, second)
assert(state().error:find("Invalid reader response fields", 1, true))
accept({ kind = "next" })
eq(calls[#calls].fields.jql, "A")
eq(calls[#calls].fields.start_at, 20)
local canceled = calls[#calls]
accept({ kind = "cancel" })
eq(canceled.killed, 1)
local generation = state().generation
canceled.callback({ code = 0, stdout = vim.json.encode({ schema_version = 1, source_id = "fixture", ok = true,
  data = { issues = {}, start_at = 20 } }) })
eq(state().generation, generation)
eq(state().page, second)
accept({ kind = "issue", key = "DEMO-2" })
answer({ issue = { key = "DEMO-2", fields = { description = long_body } } })
eq(state().mode, "issue")
eq(state().selected, "DEMO-2")
eq(projected.detail.fields.description, long_body)
local count = #calls
accept({ kind = "back" })
eq(state().mode, "list")
eq(state().page, second)
eq(labels, { "restore_list" })
accept({ kind = "back" })
eq(state().page, first)
eq(state().history, {})
eq(#calls, count)
eq(labels, { "restore_list" })

-- Raw bytes and auxiliary context/draft/delivery callbacks remain adapter-owned.
local raw_seen
assert(controller:request("context", { key = "DEMO-1" }, function(_, raw)
  raw_seen = raw
  return { mode = "context", selected = "DEMO-1", status = "Saved locally — not sent" }
end))
local raw = answer({ issue = { key = "DEMO-1" }, raw_number = "9007199254740993", body = long_body })
eq(raw_seen, raw)
eq(state().mode, "context")
local cancelled_hooks = 0
assert(controller:request("send", { submission_path = "/fixture/submission" }, function() error("late callback") end,
  {}, { cancel = function() cancelled_hooks = cancelled_hooks + 1 end, error = function() end }))
local pending = calls[#calls]
controller:dispose()
eq(cancelled_hooks, 1)
eq(pending.killed, 1)
pending.callback({ code = 0, stdout = raw })
local admitted, reason = controller:accept({ kind = "refresh" })
eq(admitted, false); eq(reason, "disposed")
eq(cancelled_hooks, 1)
eq(#faults, 0)

-- Commit/admission true must not start an effect after notification faults.
local starts, fault_count = 0, 0
local broken = assert(reader.new({
  panel = "fault", query = "A", source_id = "fixture", max_results = 50, valid = function() return true end,
  text = tostring, paint = function() error("paint after fault") end, remember = function() end,
  navigate = function() error("label after fault") end,
  project = function(value) if value.loading then error("private observer failure") end end,
  fault = function(code) eq(code, "state_observer_failed"); fault_count = fault_count + 1 end,
  start = function() starts = starts + 1 end,
}))
admitted, reason = broken:accept({ kind = "search" })
eq(admitted, true); eq(reason, nil)
eq(broken.store:status().lifecycle, "faulted")
eq(starts, 0); eq(fault_count, 1)
assert(broken.store:getState().loading) -- Committed despite notification failure.
admitted, reason = broken:accept({ kind = "refresh" })
eq(admitted, false); eq(reason, "faulted")
broken:dispose(); eq(fault_count, 1)
print("PASS: bounded reader schema, successful-only query/history commit, result admission, cancellation and terminal effects")
vim.cmd("qa!")
