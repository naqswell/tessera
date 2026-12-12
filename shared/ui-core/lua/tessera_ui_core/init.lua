-- SPDX-License-Identifier: Apache-2.0 AND MIT
-- Adapted from MVIKotlin (Arkadii Ivanov), commit
-- 3a2f0943e6fde9dc6afb8c474f22d90f720522d5:
-- DefaultStore.kt, Executor.kt, Serializer.kt, BaseSubject.kt, BehaviorSubject.kt.
-- Also derived from the host panel_interaction.lua, Copyright (c) 2026 naqswell.
-- Changed: Lua-only subset; schema snapshots, protected callbacks, admission
-- results and deterministic terminal policy. See UPSTREAM.md and LICENSES/.

local M = { API_VERSION = 1, PACKAGE_VERSION = "0.1.0" }

local function plain(value)
  return type(value) == "table" and getmetatable(value) == nil
end

-- Each subject and the Intent path owns a separate synchronous serializer.
-- No callback supplied by a feature reaches this handler without protection.
local function serializer(handle)
  local queue, head, tail, draining = {}, 1, 0, false
  local function send(event)
    tail = tail + 1
    queue[tail] = event
    if draining then return end
    draining = true
    while head <= tail do
      local item = queue[head]
      queue[head], head = nil, head + 1
      handle(item)
    end
    queue, head, tail, draining = {}, 1, 0, false
  end
  local function discard_values()
    local retained, count = {}, 0
    for i = head, tail do
      local event = queue[i]
      if event.kind ~= "next" then
        count = count + 1
        retained[count] = event
      end
    end
    queue, head, tail = retained, 1, count
  end
  return { send = send, discard_values = discard_values }
end

local option_keys = {
  initialState = true, reducer = true, executor = true,
  snapshot = true, onFault = true,
}

function M.new(options)
  if not plain(options) then error("invalid_options", 0) end
  for key in pairs(options) do
    if not option_keys[key] then error("invalid_options", 0) end
  end
  if type(options.reducer) ~= "function"
    or type(options.snapshot) ~= "function"
    or not plain(options.executor)
    or type(options.executor.execute) ~= "function"
    or (options.executor.dispose ~= nil and type(options.executor.dispose) ~= "function")
    or (options.onFault ~= nil and type(options.onFault) ~= "function")
  then
    error("invalid_options", 0)
  end
  if not plain(options.initialState) then error("invalid_initial_state", 0) end

  local snapshot, reducer = options.snapshot, options.reducer
  local execute, cleanup, on_fault = options.executor.execute, options.executor.dispose, options.onFault
  local ok, initial = pcall(snapshot, "state", options.initialState)
  if not ok then error("snapshot_failed", 0) end
  if not plain(initial) then error("snapshot_rejected", 0) end

  local state = initial
  local lifecycle, fault_code = "active", nil
  local depth, observing_state, snapshot_active = 0, 0, false
  local finalized, finalizing = false, false
  local late, late_head, late_tail = {}, 1, 0
  local states, labels, intents
  local store, ctx = {}, {}
  local settle

  local function guard()
    if snapshot_active then error("snapshot_reentry", 0) end
  end
  local function enter()
    guard()
    depth = depth + 1
  end
  local function finish(...)
    depth = depth - 1
    settle()
    return ...
  end
  local function stop(code)
    if lifecycle ~= "active" then return end
    lifecycle, fault_code = code and "faulted" or "disposed", code
    intents.discard_values()
    states.events.discard_values()
    labels.events.discard_values()
  end
  local function copy(kind, value)
    snapshot_active = true
    local success, result = pcall(snapshot, kind, value)
    snapshot_active = false
    local code
    if not success then code = "snapshot_failed"
    elseif not plain(result) then code = "snapshot_rejected" end
    if code then
      stop(code)
      return nil, code
    end
    return result
  end
  local function reject(kind, value)
    if lifecycle ~= "active" then return lifecycle end
    if observing_state > 0 then return "state_observer_reentry" end
    if not plain(value) then return "invalid_" .. kind end
  end

  local function release(subscription)
    subscription.next, subscription.complete = nil, nil
  end
  local function complete(subscription)
    if subscription.cancelled or subscription.completed then
      release(subscription)
      return
    end
    subscription.completed = true
    local callback = subscription.complete
    release(subscription)
    if callback then pcall(callback) end
  end
  local function queue_late(subscription)
    late_tail = late_tail + 1
    late[late_tail] = subscription
  end

  local function subject(kind)
    local self = { observers = {} }
    local function notify(subscription, value)
      if lifecycle ~= "active" then return end
      local detached = copy(kind, value)
      if not detached then return end
      if kind == "state" then observing_state = observing_state + 1 end
      local success = pcall(subscription.next, detached)
      if kind == "state" then observing_state = observing_state - 1 end
      if not success then stop(kind .. "_observer_failed") end
    end
    self.events = serializer(function(event)
      local subscription = event.subscription
      if event.kind == "subscribe" then
        self.observers[#self.observers + 1] = subscription
        if kind == "state" and lifecycle == "active" then notify(subscription, state) end
      elseif event.kind == "unsubscribe" then
        for i, observer in ipairs(self.observers) do
          if observer == subscription then table.remove(self.observers, i); break end
        end
        subscription.cancelled = true
        release(subscription)
      elseif event.kind == "next" and lifecycle == "active" then
        for _, observer in ipairs(self.observers) do
          if lifecycle ~= "active" then break end
          notify(observer, event.value)
        end
      end
    end)
    function self.subscribe(on_next, on_complete)
      enter()
      if type(on_next) ~= "function"
        or (on_complete ~= nil and type(on_complete) ~= "function")
      then
        return finish(nil, "invalid_callback")
      end
      local subscription = { next = on_next, complete = on_complete }
      local requested = false
      local function unsubscribe()
        enter()
        if not requested then
          requested = true
          if lifecycle ~= "active" then
            subscription.cancelled = true
            release(subscription)
          else
            self.events.send({ kind = "unsubscribe", subscription = subscription })
          end
        end
        return finish()
      end
      if lifecycle == "active" then
        self.events.send({ kind = "subscribe", subscription = subscription })
      else
        queue_late(subscription)
      end
      return finish(unsubscribe)
    end
    return self
  end

  states, labels = subject("state"), subject("label")
  intents = serializer(function(event)
    if lifecycle ~= "active" then return end
    local success = pcall(execute, event.value, ctx)
    if not success then stop("executor_failed") end
  end)

  settle = function()
    if depth ~= 0 or lifecycle == "active" or finalizing then return end
    finalizing = true
    if not finalized then
      -- All serializers have unwound before this boundary, so queued control
      -- events are already applied without replay. Late subscribers are separate.
      local state_observers, label_observers = states.observers, labels.observers
      states.observers, labels.observers = {}, {}
      local diagnostic, dispose_executor = on_fault, cleanup
      on_fault, cleanup, execute, reducer = nil, nil, nil, nil
      if fault_code and diagnostic then pcall(diagnostic, fault_code) end
      for _, subscription in ipairs(state_observers) do complete(subscription) end
      for _, subscription in ipairs(label_observers) do complete(subscription) end
      if dispose_executor then pcall(dispose_executor) end
      finalized = true
    end
    while late_head <= late_tail do
      local subscription = late[late_head]
      late[late_head], late_head = nil, late_head + 1
      complete(subscription)
    end
    late, late_head, late_tail = {}, 1, 0
    finalizing = false
  end

  function ctx.getState()
    enter()
    local value, code = copy("state", state)
    if not value then return finish(nil, code) end
    return finish(value)
  end
  function ctx.dispatch(msg)
    enter()
    local code = reject("message", msg)
    if code then return finish(false, code) end
    local input
    input, code = copy("message", msg)
    if not input then return finish(false, code) end
    local prior
    prior, code = copy("state", state)
    if not prior then return finish(false, code) end
    local success, result = pcall(reducer, prior, input)
    if not success then
      stop("reducer_failed")
      return finish(false, "reducer_failed")
    end
    if not plain(result) then
      stop("invalid_reducer_result")
      return finish(false, "invalid_reducer_result")
    end
    -- Reducers are pure by contract; still do not resurrect a terminated Store.
    if lifecycle ~= "active" then return finish(false, lifecycle) end
    local next_state
    next_state, code = copy("state", result)
    if not next_state then return finish(false, code) end
    state = next_state
    states.events.send({ kind = "next", value = state })
    return finish(true)
  end
  function ctx.publishLabel(label)
    enter()
    local code = reject("label", label)
    if code then return finish(false, code) end
    local value
    value, code = copy("label", label)
    if not value then return finish(false, code) end
    labels.events.send({ kind = "next", value = value })
    return finish(true)
  end
  function store:accept(intent)
    enter()
    local code = reject("intent", intent)
    if code then return finish(false, code) end
    local value
    value, code = copy("intent", intent)
    if not value then return finish(false, code) end
    intents.send({ kind = "next", value = value })
    return finish(true)
  end
  function store:getState() return ctx.getState() end
  function store:states(on_next, on_complete) return states.subscribe(on_next, on_complete) end
  function store:labels(on_next, on_complete) return labels.subscribe(on_next, on_complete) end
  function store:status()
    guard()
    return { lifecycle = lifecycle }
  end
  function store:dispose()
    enter()
    stop()
    return finish()
  end
  return store
end

return M
