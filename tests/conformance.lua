-- SPDX-License-Identifier: Apache-2.0 AND MIT
-- Source-aligned scenarios adapted from MVIKotlin (Arkadii Ivanov), commit
-- 3a2f0943e6fde9dc6afb8c474f22d90f720522d5: StoreGenericTests.kt,
-- BaseSubjectTest.kt, BehaviorSubjectTest.kt and their implementation sources.
-- Host prototype reference: panel_interaction.lua, Copyright (c) 2026 naqswell.
-- Changed: plain Lua assertions and bounded fixture schema; eight Tessera
-- terminal/failure goldens and snapshot/retention regressions. See UPSTREAM.md.

package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
local core = require("tessera_ui_core")
local total = 0
local function eq(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not eq(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end
local function describe(v)
  if type(v) ~= "table" then return tostring(v) end
  local out = {}
  for k, value in pairs(v) do out[#out + 1] = tostring(k) .. "=" .. describe(value) end
  table.sort(out)
  return "{" .. table.concat(out, ", ") .. "}"
end
local function same(actual, expected)
  assert(eq(actual, expected), "expected " .. describe(expected) .. ", got " .. describe(actual))
end
local function pack(...) return { n = select("#", ...), ... } end
local function result(expected, ...) same(pack(...), expected) end
local function yes(...) result({ n = 1, true }, ...) end
local function no(code, ...) result({ n = 2, false, code }, ...) end
local function void(...) result({ n = 0 }, ...) end
local function test(name, run)
  local ok, err = pcall(run)
  if not ok then error(name .. ": " .. tostring(err), 0) end
  total = total + 1
  print("ok " .. total .. " - " .. name)
end
local function plain(v) return type(v) == "table" and getmetatable(v) == nil end
local function number(v)
  return type(v) == "number" and v == v and math.abs(v) <= 1000000
end

-- Feature-owned, fixed two-level schema. Never a generic recursive copier.
local function snapshot(_, value)
  if not plain(value) then return nil end
  local out = {}
  for k, v in pairs(value) do
    if k == "n" then
      if not number(v) then return nil end
      out.n = v
    elseif k == "kind" or k == "ref" then
      if type(v) ~= "string" or #v > 64 then return nil end
      out[k] = v
    elseif k == "nested" then
      if not plain(v) or not number(v.n) then return nil end
      for key in pairs(v) do if key ~= "n" then return nil end end
      out.nested = { n = v.n }
    else return nil end
  end
  return out
end
local function fixture(config)
  config = config or {}
  local events, context = {}, nil
  local function emit(event) events[#events + 1] = event end
  local store = core.new({
    initialState = config.initial or { n = 0 },
    snapshot = config.snapshot or snapshot,
    reducer = config.reducer or function(_, msg) return { n = msg.n or 0 } end,
    executor = {
      execute = function(intent, ctx)
        context = ctx
        if intent.kind ~= "capture" and config.execute then config.execute(intent, ctx, emit) end
      end,
      dispose = function()
        emit("C")
        if config.cleanup then config.cleanup(emit) end
      end,
    },
    onFault = function(code)
      emit("F:" .. code)
      if config.fault then config.fault(code, emit) end
    end,
  })
  return store, events, emit, function()
    if not context then yes(store:accept({ kind = "capture" })) end
    return context
  end
end
local function subscribers(store, emit)
  store:states(function() end, function() emit("S.complete") end)
  store:labels(function() end, function() emit("A.complete") end)
end

test("golden 1: initial replay throw, terminal replay and arities", function()
  local s, events, emit = fixture()
  local unsub = s:states(function()
    emit("S.next"); error("private payload")
  end, function() emit("S.complete") end)
  same(type(unsub), "function")
  same(events, { "S.next", "F:state_observer_failed", "S.complete", "C" })
  same(s:status(), { lifecycle = "faulted" })
  void(unsub()); void(unsub()); void(s:dispose())
  s:states(function() emit("unexpected replay") end, function() emit("T.complete") end)
  same(events, { "S.next", "F:state_observer_failed", "S.complete", "C", "T.complete" })
end)

test("golden 1 variant: initial replay snapshot failure", function()
  local fail = false
  local s, events = fixture({ snapshot = function(kind, v)
    if fail then error("private snapshot") end
    return snapshot(kind, v)
  end })
  fail = true
  local unsub = s:states(function() error("must not run") end, function() events[#events + 1] = "S.complete" end)
  same(type(unsub), "function")
  same(events, { "F:snapshot_failed", "S.complete", "C" })
end)

test("golden 2: queued Intent and Label discarded, remaining observer skipped", function()
  local s, ctx
  local events, emit
  s, events, emit = fixture({ execute = function(intent, context, e)
    ctx = context
    e(intent.kind .. ".begin")
    yes(s:accept({ kind = "I2" })); e("I2.admitted")
    yes(ctx.publishLabel({ kind = "L1" })); e("L1.admitted")
    e("I1.end")
  end })
  s:states(function() end, function() emit("S.complete") end)
  s:labels(function(label)
    emit("A:" .. label.kind)
    yes(ctx.publishLabel({ kind = "L2" })); emit("L2.admitted")
    error("observer")
  end, function() emit("A.complete") end)
  s:labels(function(l) emit("B:" .. l.kind) end, function() emit("B.complete") end)
  yes(s:accept({ kind = "I1" }))
  same(events, { "I1.begin", "I2.admitted", "A:L1", "L2.admitted",
    "L1.admitted", "I1.end", "F:label_observer_failed", "S.complete", "A.complete", "B.complete", "C" })
  no("faulted", s:accept({}))
end)

test("golden 3: dispose then subscribe then Executor throw, first cause wins", function()
  for _, cancel in ipairs({ false, true }) do
    local s
    local events, emit
    s, events, emit = fixture({ execute = function(_, ctx, e)
      e("I.begin")
      void(s:dispose())
      same(s:status().lifecycle, "disposed")
      local unsubscribe = s:states(function() e("unexpected replay") end, function() e("T.complete") end)
      if cancel then void(unsubscribe()) end
      no("disposed", ctx.publishLabel({}))
      e("I.throw"); error("later executor fault")
    end })
    subscribers(s, emit)
    yes(s:accept({}))
    local expected = { "I.begin", "I.throw", "S.complete", "A.complete", "C" }
    if not cancel then expected[#expected + 1] = "T.complete" end
    same(events, expected)
    same(s:status().lifecycle, "disposed")
  end
end)

test("golden 4: committed dispatch returns true after observer failure", function()
  local s, events, emit = fixture({ execute = function(_, ctx, e)
    e("I.begin")
    yes(ctx.dispatch({ n = 1 })); e("dispatch.true")
    same(ctx.getState(), { n = 1 }); e("read.S1")
    e("I.end")
  end })
  s:states(function(v) if v.n == 1 then emit("S.next"); error("observer") end end,
    function() emit("S.complete") end)
  yes(s:accept({}))
  same(events, { "I.begin", "S.next", "dispatch.true", "read.S1", "I.end",
    "F:state_observer_failed", "S.complete", "C" })
end)

test("golden 4 variants: reducer throw and invalid result preserve State", function()
  for _, code in ipairs({ "reducer_failed", "invalid_reducer_result" }) do
    local s, events = fixture({
      reducer = function(state)
        state.n = 99
        if code == "reducer_failed" then error("private") end
        return false
      end,
      execute = function(_, ctx, emit)
        no(code, ctx.dispatch({ n = 1 })); emit("dispatch.false")
        same(ctx.getState(), { n = 0 })
      end,
    })
    yes(s:accept({}))
    same(events, { "dispatch.false", "F:" .. code, "C" })
    same(s:getState(), { n = 0 })
  end
end)

test("golden 5: nonfatal arguments, rejected admission and terminal failed read", function()
  local mode
  local s, events, emit = fixture({ snapshot = function(kind, value)
    if mode == "reject" then return nil end
    if mode == "throw" then error("private") end
    return snapshot(kind, value)
  end })
  subscribers(s, emit)
  no("invalid_intent", s:accept(1))
  result({ n = 2, [2] = "invalid_callback" }, s:states(false))
  same(s:status().lifecycle, "active")
  mode = "reject"
  no("snapshot_rejected", s:accept({}))
  same(events, { "F:snapshot_rejected", "S.complete", "A.complete", "C" })
  mode = "throw"
  result({ n = 2, [2] = "snapshot_failed" }, s:getState())
  same(events, { "F:snapshot_rejected", "S.complete", "A.complete", "C" })
end)

test("golden 5 variants: active failed read and failed construction", function()
  local fail = false
  local s, events = fixture({ snapshot = function(kind, value)
    if fail then error("private") end
    return snapshot(kind, value)
  end })
  fail = true
  result({ n = 2, [2] = "snapshot_failed" }, s:getState())
  same(events, { "F:snapshot_failed", "C" })
  local ownership_callbacks = 0
  local function unowned()
    ownership_callbacks = ownership_callbacks + 1
    error("not owned")
  end
  local function options()
    return { initialState = {}, snapshot = snapshot, reducer = function(v) return v end,
      executor = { execute = unowned, dispose = unowned },
      onFault = unowned }
  end
  local cases = {
    { "invalid_options", function(o) o.extra = true end },
    { "invalid_options", function(o) o.reducer = true end },
    { "invalid_options", function(o) o.executor.dispose = false end },
    { "invalid_options", function(o) o.onFault = {} end },
    { "invalid_initial_state", function(o) o.initialState = setmetatable({}, {}) end },
    { "snapshot_rejected", function(o) o.snapshot = function() return nil end end },
    { "snapshot_failed", function(o) o.snapshot = function() error("private") end end },
  }
  for _, case in ipairs(cases) do
    local o = options(); case[2](o)
    result({ n = 2, false, case[1] }, pcall(core.new, o))
    same(ownership_callbacks, 0)
  end
  result({ n = 2, false, "invalid_options" }, pcall(core.new, false))
end)

test("golden 6: State reentry nonfatal, other Store independent", function()
  local b, be = fixture({ execute = function(_, ctx, emit) emit("B.execute"); yes(ctx.dispatch({ n = 2 })) end })
  local a, ae, _, context = fixture()
  local ctx = context()
  local calls = 0
  a:states(function()
    calls = calls + 1
    no("state_observer_reentry", a:accept({}))
    no("state_observer_reentry", ctx.dispatch({}))
    no("state_observer_reentry", ctx.publishLabel({}))
    yes(b:accept({}))
  end)
  yes(ctx.dispatch({ n = 1 }))
  same(calls, 2); same(ae, {}); same(be, { "B.execute", "B.execute" })
  same(a:status().lifecycle, "active"); same(b:status().lifecycle, "active")
  a:labels(function() error("A only") end)
  yes(ctx.publishLabel({}))
  same(ae, { "F:label_observer_failed", "C" })
  yes(b:accept({})); same(be, { "B.execute", "B.execute", "B.execute" })
  same(b:getState(), { n = 2 })
end)

test("golden 7: throwing finalization and reentrant late completions", function()
  local s, events, emit
  s, events, emit = fixture({
    execute = function() error("executor") end,
    fault = function()
      no("faulted", s:accept({})); void(s:dispose())
      s:states(function() emit("unexpected T") end, function() emit("T.complete"); error("T") end)
      error("diagnostic")
    end,
    cleanup = function()
      s:states(function() emit("unexpected V") end, function() emit("V.complete") end)
      error("cleanup")
    end,
  })
  s:states(function() end, function()
    emit("S1.complete")
    s:labels(function() emit("unexpected U") end, function() emit("U.complete") end)
    error("S1")
  end)
  s:states(function() end, function() emit("S2.complete") end)
  s:labels(function() end, function() emit("A.complete") end)
  yes(s:accept({}))
  same(events, { "F:executor_failed", "S1.complete", "S2.complete", "A.complete",
    "C", "T.complete", "U.complete", "V.complete" })
  void(s:dispose()); void(s:dispose())
  same(s:status().lifecycle, "faulted")
  local before = #events
  s:labels(function() emit("unexpected W") end, function()
    emit("W.begin")
    s:labels(function() end, function() emit("X.complete") end)
    emit("W.end")
  end)
  same({ events[before + 1], events[before + 2], events[before + 3] },
    { "W.begin", "W.end", "X.complete" })
end)

test("golden 8: pre-latch subject controls retained, values discarded", function()
  for _, cancel in ipairs({ false, true }) do
    local s, events, emit, context = fixture()
    local ctx = context()
    s:states(function() end, function() emit("S.complete") end)
    s:labels(function()
      emit("A.next")
      local unsub = s:labels(function() emit("B.next") end, function() emit("B.complete") end)
      if cancel then void(unsub()) end
      yes(ctx.publishLabel({ kind = "L2" }))
      void(s:dispose()); emit("A.return")
    end, function() emit("A.complete") end)
    s:labels(function() emit("D.next") end, function() emit("D.complete") end)
    yes(ctx.publishLabel({ kind = "L1" }))
    local expected = { "A.next", "A.return", "S.complete", "A.complete", "D.complete" }
    if not cancel then expected[#expected + 1] = "B.complete" end
    expected[#expected + 1] = "C"
    same(events, expected)
  end
end)

-- StoreGenericTests / DefaultStore / Executor.Callbacks source-aligned cases.
test("synchronous private Message commit, equal-State emission, no implicit Label", function()
  local s, events, emit = fixture({ execute = function(_, ctx, e)
    e("execute")
    yes(ctx.dispatch({ n = 7 }))
    same(ctx.getState(), { n = 7 }); e("read.7")
    yes(ctx.dispatch({ n = 7 })); e("return")
  end })
  s:states(function(v) emit("state." .. v.n) end)
  s:labels(function() emit("unexpected label") end)
  yes(s:accept({}))
  same(events, { "state.0", "execute", "state.7", "read.7", "state.7", "return" })
end)

test("Label observer Intent waits, Message and Label delivery do not", function()
  local s
  local events, emit
  s, events, emit = fixture({ execute = function(i, ctx, e)
    e(i.kind .. ".begin")
    if i.kind == "I1" then
      yes(ctx.dispatch({ n = 1 }))
      yes(ctx.publishLabel({ kind = "L1" }))
      e("publish.return")
    end
    e(i.kind .. ".end")
  end })
  s:labels(function()
    same(s:getState(), { n = 1 })
    emit("label")
    yes(s:accept({ kind = "I2" })); emit("nested.return")
  end)
  yes(s:accept({ kind = "I1" }))
  same(events, { "I1.begin", "label", "nested.return", "publish.return", "I1.end", "I2.begin", "I2.end" })
end)

-- BaseSubjectTest / BaseSubject / Serializer source-aligned cases.
test("recursive Labels FIFO, subject subscribe event order both directions", function()
  for _, subscribe_first in ipairs({ false, true }) do
    local s, events, emit, context = fixture()
    local ctx = context()
    local function add_b() s:labels(function(l) emit("B:" .. l.kind) end) end
    s:labels(function(l)
      emit("A:" .. l.kind)
      if l.kind == "L1" then
        if subscribe_first then add_b() end
        yes(ctx.publishLabel({ kind = "L2" }))
        if not subscribe_first then add_b() end
        emit("A:L1.end")
      end
    end)
    yes(ctx.publishLabel({ kind = "L1" }))
    yes(ctx.publishLabel({ kind = "L3" }))
    local expected = { "A:L1", "A:L1.end", "A:L2" }
    if subscribe_first then expected[#expected + 1] = "B:L2" end
    expected[#expected + 1], expected[#expected + 2] = "A:L3", "B:L3"
    same(events, expected)
  end
end)

test("normal unsubscribe does not interrupt current Label traversal", function()
  local s, events, emit, context = fixture()
  local ctx, unsub = context()
  s:labels(function(l) emit("A:" .. l.n); if l.n == 1 then void(unsub()) end end)
  unsub = s:labels(function(l) emit("B:" .. l.n) end)
  yes(ctx.publishLabel({ n = 1 })); yes(ctx.publishLabel({ n = 2 }))
  same(events, { "A:1", "B:1", "A:2" })
  void(unsub())
end)

-- BehaviorSubjectTest / BehaviorSubject source-aligned cases.
test("State replay observes current value and Labels have no backlog", function()
  local s, events, emit, context = fixture()
  local ctx = context()
  yes(ctx.dispatch({ n = 3 })); yes(ctx.publishLabel({ n = 3 }))
  s:states(function(v) emit("S:" .. v.n) end)
  s:labels(function(v) emit("L:" .. v.n) end)
  yes(ctx.publishLabel({ n = 4 }))
  same(events, { "S:3", "L:4" })
end)

test("State subscriptions are serialized, replay-time unsubscribe ordered", function()
  local s, events, emit, context = fixture()
  local ctx, b = context()
  s:states(function(v)
    emit("A:" .. v.n)
    if v.n == 1 then
      b = s:states(function(w) emit("B:" .. w.n) end)
      void(b())
      emit("A.end")
    end
  end)
  yes(ctx.dispatch({ n = 1 })); yes(ctx.dispatch({ n = 2 }))
  same(events, { "A:0", "A:1", "A.end", "B:1", "A:2" })
end)

test("detached initial State, reads, reducer results, Messages and observers", function()
  local initial = { n = 0, nested = { n = 4 } }
  local retained_msg, retained_result
  local s, events, emit, context = fixture({
    initial = initial,
    reducer = function(_, msg)
      retained_msg = msg
      retained_result = { n = msg.n, nested = msg.nested }
      return retained_result
    end,
  })
  initial.nested.n = 99
  same(s:getState(), { n = 0, nested = { n = 4 } })
  local read = s:getState(); read.nested.n = 98
  local ctx = context()
  s:states(function(v) v.nested.n = 97 end)
  s:states(function(v) emit("S:" .. v.nested.n) end)
  local msg = { n = 1, nested = { n = 5 } }
  yes(ctx.dispatch(msg))
  msg.nested.n, retained_msg.nested.n, retained_result.nested.n = 90, 91, 92
  same(s:getState(), { n = 1, nested = { n = 5 } })
  same(events, { "S:4", "S:5" })
end)

test("queued Intent and Label nested payload snapshots and observer isolation", function()
  local s, ctx
  local events, emit
  s, events, emit = fixture({ execute = function(i, c, e)
    ctx = c
    if i.kind == "I1" then
      local next_intent = { kind = "I2", nested = { n = 2 } }
      yes(s:accept(next_intent)); next_intent.nested.n = 99
      yes(ctx.publishLabel({ kind = "L1", nested = { n = 1 } }))
    else e("I2:" .. i.nested.n) end
  end })
  s:labels(function(l)
    if l.kind == "L1" then
      local next_label = { kind = "L2", nested = { n = 2 } }
      yes(ctx.publishLabel(next_label)); next_label.nested.n = 98
    end
    l.nested.n = 97
  end)
  s:labels(function(l) emit(l.kind .. ":" .. l.nested.n) end)
  yes(s:accept({ kind = "I1" }))
  same(events, { "L1:1", "L2:2", "I2:2" })
end)

test("snapshot failure boundaries preserve last committed State", function()
  -- Message, reducer input, reducer output, observer delivery.
  for _, boundary in ipairs({ 1, 2, 3, 4 }) do
    local armed, calls = false, 0
    local s, events, _, context = fixture({ snapshot = function(kind, value)
      if armed then
        calls = calls + 1
        if calls == boundary then error("boundary") end
      end
      return snapshot(kind, value)
    end })
    local ctx = context()
    s:states(function() end)
    armed = true
    if boundary == 4 then yes(ctx.dispatch({ n = 1 }))
    else no("snapshot_failed", ctx.dispatch({ n = 1 })) end
    armed = false
    same(s:getState(), { n = boundary == 4 and 1 or 0 })
    same(events, { "F:snapshot_failed", "C" })
  end
end)

test("snapshot same-Store reentry methods throw fixed misuse code", function()
  local actions = {
    function(s) s:status() end, function(s) s:dispose() end,
    function(s) s:getState() end, function(s) s:accept({}) end,
    function(s) s:states(function() end) end, function(s) s:labels(function() end) end,
    function(_, c) c.getState() end, function(_, c) c.dispatch({}) end,
    function(_, c) c.publishLabel({}) end,
  }
  for _, action in ipairs(actions) do
    local s, ctx, armed, caught
    local events, context, ignored
    s, events, ignored, context = fixture({ snapshot = function(kind, value)
      if armed then
        local ok, code = pcall(action, s, ctx)
        caught = { ok, code }
        error(code, 0) -- Propagate; the contract forbids swallowing this misuse.
      end
      return snapshot(kind, value)
    end })
    ctx = context(); armed = true
    no("snapshot_failed", s:accept({}))
    same(caught, { false, "snapshot_reentry" })
    same(events, { "F:snapshot_failed", "C" })
  end
end)

test("bounded feature schema rejects resources, cycles and full responses", function()
  local cycle = {}; cycle.nested = cycle
  local values = {
    { nested = cycle }, { nested = setmetatable({ n = 1 }, {}) },
    { ref = function() end }, { ref = coroutine.create(function() end) },
    { n = 0 / 0 }, { n = math.huge }, { kind = string.rep("x", 65) },
    { fullPatchResponse = {} }, { source_context = {} },
  }
  for _, value in ipairs(values) do
    local s = fixture()
    no("snapshot_rejected", s:accept(value))
    same(s:status().lifecycle, "faulted")
  end
end)

test("terminal cancellation suppresses pending registered and late completions", function()
  local s, events, emit
  local cancel_s2, cancel_a, cancel_late
  s, events, emit = fixture({
    execute = function()
      void(s:dispose())
      cancel_late = s:states(function() end, function() emit("late") end)
    end,
  })
  s:states(function() end, function()
    emit("S1")
    void(cancel_s2()); void(cancel_a()); void(cancel_late())
  end)
  cancel_s2 = s:states(function() end, function() emit("S2") end)
  cancel_a = s:labels(function() end, function() emit("A") end)
  yes(s:accept({}))
  same(events, { "S1", "C" })
end)

test("terminal precedence over State-observer rejection and argument validation", function()
  local s, events, _, context = fixture()
  local ctx = context()
  local verified = false
  s:states(function()
    void(s:dispose())
    no("disposed", s:accept(false))
    no("disposed", ctx.dispatch(false)); no("disposed", ctx.publishLabel(false))
    verified = true
  end)
  assert(verified) -- A throw after disposal is intentionally swallowed by core.
  same(events, { "C" })
  result({ n = 2, [2] = "invalid_callback" }, s:labels(false))
end)

test("invalid Message/Label roots are nonfatal and all callback arities exact", function()
  local s, _, _, context = fixture()
  local ctx = context()
  no("invalid_message", ctx.dispatch(false)); no("invalid_label", ctx.publishLabel(1))
  no("invalid_intent", s:accept(setmetatable({}, {})))
  same(s:status().lifecycle, "active")
  local counts = {}
  local unsub = s:states(function(...) counts.next = select("#", ...) end,
    function(...) counts.complete = select("#", ...) end)
  yes(ctx.dispatch({})); void(s:dispose()); void(unsub())
  same(counts, { next = 1, complete = 0 })
end)

test("other Store's queued Intent survives a nested Store fault", function()
  local a, ae, _, context = fixture()
  local ac = context()
  a:labels(function() error("only A") end)
  local b, be
  b, be = fixture({ execute = function(intent, ctx, emit)
    emit(intent.kind .. ".begin")
    if intent.kind == "B1" then
      yes(b:accept({ kind = "B2" }))
      yes(ac.publishLabel({}))
      same(a:status().lifecycle, "faulted")
      same(b:status().lifecycle, "active")
    end
    yes(ctx.dispatch({ n = intent.kind == "B1" and 1 or 2 }))
    emit(intent.kind .. ".end")
  end })
  yes(b:accept({ kind = "B1" }))
  same(be, { "B1.begin", "B1.end", "B2.begin", "B2.end" })
  same(ae, { "F:label_observer_failed", "C" })
  same(b:getState(), { n = 2 })
end)

test("queued payload snapshots are released after terminal cancellation", function()
  local weak = setmetatable({}, { __mode = "v" })
  local s, ctx
  local events, emit
  s, events, emit = fixture({
    snapshot = function(kind, value)
      local copied = snapshot(kind, value)
      if copied and copied.kind == "queued" then weak[kind] = copied end
      return copied
    end,
    execute = function(_, c)
      ctx = c
      yes(s:accept({ kind = "queued" }))
      yes(ctx.publishLabel({ kind = "first" }))
    end,
  })
  s:labels(function()
    yes(ctx.publishLabel({ kind = "queued" }))
    void(s:dispose())
  end)
  yes(s:accept({ kind = "start" }))
  collectgarbage("collect"); collectgarbage("collect")
  same(weak.intent, nil); same(weak.label, nil)
  same(events, { "C" })
end)

test("dispose and unsubscribe release callback ownership with Store retained", function()
  local weak = setmetatable({}, { __mode = "v" })
  local store, keep_unsub
  do
    local marker = {}
    weak[1] = marker
    store = core.new({
      initialState = { n = 0 }, snapshot = snapshot,
      reducer = function(v) local _ = marker; return v end,
      executor = { execute = function() return marker end, dispose = function() return marker end },
      onFault = function() return marker end,
    })
    keep_unsub = store:labels(function() return marker end, function() return marker end)
  end
  void(store:dispose())
  collectgarbage("collect"); collectgarbage("collect")
  same(weak[1], nil)
  same(store:getState(), { n = 0 }); void(keep_unsub())
  local s = fixture()
  local unsubscribe
  do
    local marker = {}; weak[2] = marker
    unsubscribe = s:labels(function() return marker end)
  end
  void(unsubscribe())
  collectgarbage("collect"); collectgarbage("collect")
  same(weak[2], nil); same(s:status().lifecycle, "active")
end)

same(core.API_VERSION, 1)
same(core.PACKAGE_VERSION, "0.1.0")
print("PASS " .. total .. " conformance cases (" .. _VERSION .. ")")
