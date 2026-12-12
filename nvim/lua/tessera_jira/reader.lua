local model = require("tessera_jira.reader_model")
local dependency = require("tessera_jira.core_dependency")
local M = {}

function M.new(options)
  local core, reason = dependency.cached()
  if not core then return nil, reason end
  -- Large responses, callbacks, runners and native capabilities never enter State.
  local pages, details, requests, results = {}, {}, {}, {}
  local serial, process, current, store = 0, nil, nil, nil
  local function id() serial = serial + 1; return serial end
  local function active() return store and store:status().lifecycle == "active" and options.valid() end
  local function status(value) return options.text(value):sub(1, model.MAX_STATUS) end
  local function stop()
    local previous = current
    current = nil
    if process then pcall(process.kill, process, 15); process = nil end
    if previous and previous.hooks and previous.hooks.cancel then previous.hooks.cancel() end
    results = {}
  end
  local function commit(ctx, msg)
    local committed = ctx.dispatch(msg)
    if not committed or not active() then return end
    return ctx.getState()
  end
  local function prune(state)
    local keep = { [state.page] = true }
    for _, page in ipairs(state.history) do keep[page] = true end
    for key in pairs(pages) do if not keep[key] then pages[key] = nil end end
    for key in pairs(details) do if key ~= state.detail then details[key] = nil end end
  end
  local function receive(request_id, generation, result)
    if not active() or not current or current.id ~= request_id then return end
    results[request_id] = result
    local admitted = store:accept({ kind = "result", panel = options.panel, id = request_id, generation = generation })
    if not admitted then results[request_id] = nil end
    if active() then options.paint() end
  end
  local function start(ctx, request)
    stop()
    local before = ctx.getState()
    if not before or not active() then return end
    local state = commit(ctx, { kind = "begin", generation = before.generation + 1,
      pending = request.operation, pending_action = request.action or request.operation })
    if not state then return end
    request.id, request.generation = id(), state.generation
    current = request
    local ok, handle = pcall(options.start, request.operation, request.fields,
      function(result) receive(request.id, request.generation, result) end, request.runner)
    if not active() or current ~= request then
      if ok and handle then pcall(handle.kill, handle, 15) end
      return
    end
    if ok then process = handle
    else
      current = nil
      if request.hooks then request.hooks.error({ kind = "process" }) end
      commit(ctx, { kind = "error", generation = state.generation, status = status("Error: " .. tostring(handle)) })
    end
  end
  local function search(ctx, state, offset, query, history, action)
    start(ctx, { operation = "search", action = action or "search", query = query, history = history,
      fields = { jql = query, start_at = offset, max_results = options.max_results } })
  end
  local function issue(ctx, key, action)
    options.remember(key)
    start(ctx, { operation = "issue", action = action or "issue", key = key, fields = { key = key } })
  end
  local function result(ctx, intent, state)
    local request, output = current, results[intent.id]
    results[intent.id] = nil
    if not request or request.id ~= intent.id or state.generation ~= intent.generation
      or request.generation ~= intent.generation or not output then return end
    current, process = nil, nil
    local failure, error_text
    local decoded, response = pcall(vim.json.decode, output.stdout or "")
    local provider = request.hooks and "delivery" or request.runner and "handoff" or "access"
    if not decoded or type(response) ~= "table" or response.schema_version ~= 1 then
      failure, error_text = { kind = "invalid_response" }, "invalid " .. provider .. " response"
    elseif response.source_id ~= options.source_id then
      failure, error_text = { kind = "identity" }, provider .. " response source identity mismatch"
    elseif response.ok ~= true or output.code ~= 0 then
      failure = type(response.error) == "table" and response.error or { kind = "process" }
      error_text = type(response.error) == "table" and response.error.message or output.stderr or "Command failed"
    elseif type(response.data) ~= "table" then
      failure, error_text = { kind = "invalid_response" }, "missing response data"
    else
      local applied, msg = pcall(function()
        local data = response.data
        if request.operation == "search" then
          assert(type(data.issues) == "table" and vim.islist(data.issues), "Invalid issue list")
          assert(type(data.start_at) == "number", "Invalid search offset")
          for _, entry in ipairs(data.issues) do
            assert(type(entry) == "table" and type(entry.key) == "string", "Invalid issue entry")
          end
          local page = id()
          pages[page] = data
          return { kind = "search", generation = state.generation, page = page, offset = data.start_at,
            next = type(data.next_start_at) == "number" and data.next_start_at or nil,
            query = request.query, history = request.history }
        elseif request.operation == "issue" then
          assert(type(data.issue) == "table" and data.issue.key == request.key, "Issue response identity mismatch")
          local detail = id()
          details[detail] = data.issue
          return { kind = "issue", generation = state.generation, selected = request.key, detail = detail }
        end
        local view = request.callback(data, output.stdout)
        return { kind = "overlay", generation = state.generation, mode = view.mode,
          selected = view.selected, status = status(view.status) }
      end)
      if applied then
        -- Malformed envelope fields are ordinary request failures, not Store
        -- faults. Validate this bounded UI projection before private dispatch.
        if not model.snapshot("message", msg) then
          applied, msg = false, "Invalid reader response fields"
        end
      end
      if applied then
        local committed = commit(ctx, msg)
        if committed then prune(committed) end
        return
      end
      failure, error_text = { kind = "invalid_response" }, msg
    end
    if request.hooks then request.hooks.error(failure) end
    prune(state)
    commit(ctx, { kind = "error", generation = state.generation, status = status("Error: " .. options.text(error_text)) })
  end
  local function execute(intent, ctx)
    if intent.panel ~= options.panel or not options.valid() then return end
    local state = ctx.getState()
    if not state or not active() then return end
    if intent.kind == "result" then result(ctx, intent, state)
    elseif intent.kind == "search" then
      search(ctx, state, intent.offset or 0, intent.query or state.query, intent.reset and {} or state.history)
    elseif intent.kind == "next" then
      if state.mode ~= "list" or not state.next then return end
      if #state.history >= model.MAX_HISTORY then
        commit(ctx, { kind = "notice", generation = state.generation, status = "History limit reached; start a new search." })
        return
      end
      local history = {}
      for i, page in ipairs(state.history) do history[i] = page end
      history[#history + 1] = state.page
      search(ctx, state, state.next, state.query, history, "next")
    elseif intent.kind == "issue" then issue(ctx, intent.key)
    elseif intent.kind == "refresh" then
      if state.mode == "list" then search(ctx, state, state.offset, state.query, state.history, "refresh")
      elseif state.selected then issue(ctx, state.selected, "refresh") end
    elseif intent.kind == "request" then
      local request = requests[intent.id]
      requests[intent.id] = nil
      if request then start(ctx, request) end
    elseif intent.kind == "cancel" or intent.kind == "back" then
      stop()
      local previous = state
      state = commit(ctx, { kind = "cancel", generation = state.generation + 1 })
      if not state or intent.kind == "cancel" then return end
      local page, history = state.page, {}
      for i, value in ipairs(state.history) do history[i] = value end
      if state.mode == "list" and #history > 0 then page = table.remove(history) end
      local data = pages[page]
      state = commit(ctx, { kind = "back", generation = state.generation, history = history, page = page,
        offset = data and data.start_at or 0,
        next = data and type(data.next_start_at) == "number" and data.next_start_at or nil })
      if state then
        prune(state)
        if previous.mode ~= "list" then ctx.publishLabel({ kind = "restore_list", panel = options.panel }) end
      end
    elseif intent.kind == "notice" then
      commit(ctx, { kind = "notice", generation = state.generation, status = intent.status })
    elseif intent.kind == "overlay" then
      commit(ctx, { kind = "overlay", generation = state.generation,
        mode = intent.mode, selected = intent.selected, status = intent.status })
    end
  end
  local ok, created = pcall(core.new, {
    initialState = model.initial(options.panel, options.query), snapshot = model.snapshot, reducer = model.reduce,
    executor = { execute = execute, dispose = function() stop(); pages, details, requests = {}, {}, {} end },
    onFault = options.fault,
  })
  if not ok then return nil, "Jira reader Store construction failed: " .. tostring(created) end
  store = created
  store:states(function(state)
    local history = {}
    for i, page in ipairs(state.history) do history[i] = pages[page] end
    options.project(state, pages[state.page], details[state.detail], history)
  end)
  store:labels(function(label)
    if active() and label.panel == options.panel then options.navigate(label) end
  end)
  if store:status().lifecycle ~= "active" then return nil, "Jira reader Store failed during subscription." end
  local controller = { store = store }
  function controller:accept(intent)
    local value = {}
    for key, field in pairs(intent) do value[key] = field end
    value.panel = options.panel
    local admitted, code = store:accept(value)
    -- Admission true is NOT operation success, nor proof that execution survived.
    -- Cancellation also precedes modal input setup; do not reconcile chrome in
    -- the gap before the caller has marked that input active.
    if active() and intent.kind ~= "cancel" then options.paint() end
    return admitted, code
  end
  function controller:request(operation, fields, callback, runner, hooks)
    local request_id = id()
    local action = ({ context = "prepare", prepare = "prepare_send", show = "status" })[operation] or operation
    requests[request_id] = { operation = operation, action = action,
      fields = fields, callback = callback, runner = runner, hooks = hooks }
    local admitted, code = self:accept({ kind = "request", id = request_id })
    if not admitted then requests[request_id] = nil end
    return admitted, code
  end
  function controller:dispose() store:dispose() end
  return controller
end

return M
