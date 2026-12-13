local M = {}
local configuration = require("tessera_jira.config")
local draft = require("tessera_jira.draft")
local delivery = require("tessera_jira.delivery")
local renderer = require("tessera_jira.renderer")
local chrome = require("tessera_jira.panel_chrome")
local registration = require("tessera_jira.registration")
local dependency = require("tessera_jira.core_dependency")
local reader = require("tessera_jira.reader")
local presentation = require("tessera_jira.presentation")
local active
local task_for
local resize_autocmd
local text = renderer.text

local function valid(s)
  return not s.closed and vim.api.nvim_buf_is_valid(s.buf) and vim.api.nvim_win_is_valid(s.win)
    and vim.api.nvim_win_get_buf(s.win) == s.buf and vim.api.nvim_win_get_tabpage(s.win) == s.tab
end

local function cancel(s)
  if s.reader then s.reader:accept({ kind = "cancel" }) end
end

local function dispose(s)
  if s.closed then
    return
  end
  s.closed = true
  if s.reader then s.reader:dispose() end
  if s.win_closed then pcall(vim.api.nvim_del_autocmd, s.win_closed) end
  if s.leave then pcall(vim.api.nvim_del_autocmd, s.leave) end
  if s.chrome then s.chrome:detach() end
  if active == s then
    active = nil
  end
  registration.changed()
end

local function close(s)
  dispose(s)
  if vim.api.nvim_tabpage_is_valid(s.tab) then
    if #vim.api.nvim_list_tabpages() > 1 then
      vim.cmd("tabclose " .. vim.api.nvim_tabpage_get_number(s.tab))
    elseif vim.api.nvim_buf_is_valid(s.buf) then
      vim.api.nvim_buf_delete(s.buf, { force = true })
    end
  end
end

local render, search, issue, prepare, back, request, read_comments
local function prompt(s, options, callback)
  s.inputs = (s.inputs or 0) + 1
  local answered = false
  local host = _G.AgentLayout
  local input = type(host) == "table" and type(host.touch_input) == "function" and host.touch_input or vim.ui.input
  local ok, err = pcall(input, options, function(value)
    if answered then return end
    answered = true
    s.inputs = s.inputs - 1
    callback(value)
    vim.schedule(function() registration.reconcile() end)
  end)
  if not ok then
    if not answered then s.inputs = s.inputs - 1 end
    error(err)
  end
end

local function guarded(s, revision, enabled, fn, allow_terminal)
  return function()
    if valid(s) and not s.transferring and s.revision == revision and enabled
      and vim.api.nvim_get_current_tabpage() == s.tab
      and (allow_terminal or (dependency.cached() and s.reader
        and s.reader.store:status().lifecycle == "active")) then fn() end
  end
end

local function draft_ui(s)
  return { cancel = cancel, valid = valid, render = function()
    s.reader:accept({ kind = "overlay", mode = s.mode, selected = s.selected, status = s.status })
  end, request = request,
    input = function(options, callback) prompt(s, options, callback) end }
end

request = function(s, operation, fields, callback, runner, hooks)
  return s.reader:request(operation, fields, function(data, raw)
    callback(data, raw)
    return { mode = s.mode, selected = s.selected, status = s.status }
  end, runner, hooks)
end

render = function(s)
  if not valid(s) or s.transferring then
    return
  end
  local controls = {}
  s.simple = vim.g.tessera_task_navigation == true
    and require("tessera_jira.toolbar").mode(s.win, vim.api.nvim_win_get_width(s.win)) == "mobile"
  s.handlers = {}
  s.revision = (s.revision or 0) + 1
  local revision = s.revision
  local priorities = { search = 100, prepare = 90, send = 120, retry = 120, prepare_send = 120 }
  priorities.to_agent, priorities.resume, priorities.edit = 115, 116, 110
  priorities.start_task, priorities.comments = 121, 114
  if s.profile.project_handoff and s.mode ~= "submission" then priorities.status = 119 end
  -- A paginated list also has a retained destination. Only committed
  -- history counts: a pending or failed Next does not create a page.
  local can_back = s.mode ~= "list" or #(s.history or {}) > 0
  local function priority(id)
    if s.profile.project_handoff and s.mode == "issue" and id == "prepare" then return 105 end
    if id == "back" then return can_back and 110 or 40 end
    if id == "close" then return can_back and 30 or 110 end
    if s.mode == "list" then
      if id == "next" and s.page and type(s.page.next_start_at) == "number" then return 98 end
      if id == "refresh" then return 95 end
    end
    return priorities[id] or 50
  end
  local ids = { Search = "search", Refresh = "refresh", Next = "next", Back = "back",
    ["Start task"] = "start_task", Comments = "comments",
    Prepare = "prepare", Close = "close", Draft = "draft", Details = "details",
    ["Prepare send"] = "prepare_send", Send = "send", Retry = "retry", Status = "status",
    ["To agent"] = "to_agent", Resume = "resume", Edit = "edit", ["Working..."] = "working" }
  local function button(label, fn, enabled, hint)
    local id = assert(ids[label], "Action needs a stable ID")
    if s.comments_view and id ~= "refresh" and id ~= "back" and id ~= "close" and id ~= "details" then return end
    local readonly = id == "close" or id == "back" or (s.kit and id == "details")
    local busy = s.kit and s.loading and (s.comments_view and "refresh" or s.pending_action) == id or false
    local menu_only = false
    if s.simple and s.mode == "issue" then
      local main = s.comments_view and "refresh" or s.start_task and "start_task"
        or s.profile.project_handoff and "to_agent" or "prepare"
      menu_only = id ~= main and id ~= "comments" and id ~= "back" and id ~= "close"
    elseif s.simple and s.mode == "list" then
      menu_only = id ~= "search" and id ~= "back" and id ~= "close"
        and not (id == "next" and enabled ~= false)
    end
    enabled = enabled ~= false and not busy and (readonly or (not s.reader_fault and dependency.cached() ~= nil))
    s.handlers[id] = fn
    controls[#controls + 1] = { id = id, label = busy and ("Loading " .. label) or label, enabled = enabled,
      busy = busy, menu_only = menu_only,
      unavailable_reason = not enabled and (busy and "Operation in progress" or "Action unavailable") or nil,
      priority = priority(id), primary = id == "start_task" or (id == "back" and can_back)
        or (s.profile.project_handoff == true and (id == "prepare_send" or id == "send" or id == "retry"
          or (id == "status" and s.mode ~= "submission") or id == "to_agent" or id == "resume" or id == "edit"))
        or (id == "close" and not can_back),
      hint = hint, run = guarded(s, revision, enabled, fn, readonly) }
  end
  button("Search", function()
    cancel(s)
    local generation = s.generation
    prompt(s, { prompt = "Jira JQL: ", default = s.jql, submit = "Search" }, function(value)
      if valid(s) and generation == s.generation and value and value:match("%S") then
        search(s, 0, {}, value)
      end
    end)
  end)
  button("Refresh", function()
    if s.comments_view then read_comments(s) else s.reader:accept({ kind = "refresh" }) end
  end)
  button("Next", function()
    s.reader:accept({ kind = "next" })
  end, s.mode == "list" and s.page ~= nil and type(s.page.next_start_at) == "number")
  button("Back", function() back(s) end)
  button("Prepare", function() prepare(s) end)
  button("Close", function() close(s) end)
  if s.simple and s.mode == "issue" and s.detail and s.detail.key == s.selected then
    button("Comments", function() read_comments(s) end, not s.loading)
  end
  if s.start_task and s.mode == "issue" and s.detail and s.detail.key == s.selected then
    button("Start task", function()
      -- Keyboard geometry repaints the panel without replacing the issue.
      local epoch, key, generation, detail = s.handoff_epoch, s.selected, s.generation, s.detail
      local function current()
        return active == s and valid(s) and s.generation == generation and not s.loading
          and s.mode == "issue" and not s.comments_view and s.detail == detail and not s.reader_fault
          and not s.transferring and s.handoff_epoch == epoch and s.selected == key
          and vim.api.nvim_get_current_tabpage() == s.tab
      end
      if current() then
        local fields = type(s.detail.fields) == "table" and s.detail.fields or {}
        local kind = type(fields.issuetype) == "table" and fields.issuetype.name
        s.start_task(key, current, vim.deepcopy(s.origin), {
          type = type(kind) == "string" and kind or "",
          summary = type(fields.summary) == "string" and fields.summary or "",
        })
      end
    end, not s.loading)
  end
  if draft.editable(s) then
    button("Edit", function() draft.begin(s, draft_ui(s), true) end, not s.loading)
  end
  if s.profile.project_handoff and (s.mode == "issue" or draft.available(s)) then
    local prior = s.delivery and s.delivery.active
    local unresolved = prior and prior.issue == s.selected and (prior.status == "unconfirmed"
      or prior.status == "needs_status" or prior.status == "pending")
    button("To agent", function()
      if s.loading or (s.inputs or 0) > 0 then return end
      if s.mode == "issue" then prepare(s, true)
      else draft.begin(s, draft_ui(s), true) end
    end, not s.loading and not unresolved)
    if s.mode == "context" and s.draft_snapshot == s.snapshot and s.draft then
      button("Resume", function()
        s.reader:accept({ kind = "overlay", mode = "draft", selected = s.selected,
          status = delivery.draft_notice(s) or "Saved locally — not sent" })
      end, not s.loading)
    end
  end
  if draft.available(s) then
    button("Draft", function()
      draft.begin(s, draft_ui(s))
    end)
  end
  delivery.controls(s, button, { request = request })
  button("Details", function()
    s.details = not s.details
    render(s)
    if s.kit and s.presentation.status then
      vim.api.nvim_set_current_win(s.win)
      for row, anchor in pairs(s.anchors or {}) do
        if anchor == "status:1" then
          vim.api.nvim_win_set_cursor(s.win, { row, 0 })
          vim.api.nvim_win_call(s.win, function() vim.cmd("normal! zt") end)
          break
        end
      end
    end
  end, true, s.details and "expanded" or "collapsed")
  renderer.draw(s, controls, {
    submission = delivery.lines,
    draft = function(panel, label)
      return draft.lines(panel, label, delivery.draft_notice(panel))
    end,
  })
  s.actions = {}
  for _, action in ipairs(controls) do s.actions[action.id] = action end
  local notice
  if s.kit then
    local kind, label
    if s.reader_fault then kind, label = "error", "Reader unavailable — Details"
    elseif s.loading and s.comments_view then kind, label = "busy", "Reading comments"
    elseif s.loading then
      kind = "busy"
      label = ({ search = "Loading issues", issue = "Loading issue", context = "Preparing context",
        draft = "Preparing draft", prepare = "Preparing submission", send = "Sending request",
        retry = "Retrying saved request", show = "Reading status" })[s.pending] or "Working"
    elseif s.reader_error then kind, label = "error", "Request failed — Details"
    elseif s.mode == "draft" and delivery.draft_notice(s) then kind, label = "info", "Saved submission — Status"
    elseif s.mode == "context" then
      kind, label = "info", text(s.context.issue.key) .. " · " .. #s.context.comments .. " comments"
    elseif s.mode == "draft" then kind, label = "info", "Saved locally — not sent"
    elseif s.mode == "submission" then kind, label = "info", "Submission evidence — Details" end
    if label then notice = { kind = kind, label = label, action_id = "details" } end
  end
  s.presentation = { revision = revision, actions = controls, status = notice }
  if s.chrome then
    if s.chrome:update(s.presentation) == false then
      vim.notify("Jira chrome rejected presentation.", vim.log.levels.WARN)
    end
  end
  registration.changed()
  registration.reconcile()
end

search = function(s, offset, history, candidate_jql)
  return s.reader:accept({ kind = "search", offset = offset, query = candidate_jql, reset = history ~= nil })
end

local function remember_list(s, key)
  s.list_view = vim.api.nvim_win_call(s.win, vim.fn.winsaveview)
  s.list_key = key
  s.list_line = vim.api.nvim_buf_get_lines(s.buf, s.list_view.lnum - 1, s.list_view.lnum, false)[1]
end

issue = function(s, key)
  return s.reader:accept({ kind = "issue", key = key })
end

local function context(s, key, done)
  request(s, "context", { key = key }, function(data, raw_response)
    assert(type(data.issue) == "table" and data.issue.key == key, "Context response identity mismatch")
    assert(type(data.comments) == "table" and vim.islist(data.comments), "Invalid comments")
    assert(type(data.coverage) == "table" and data.coverage.issue == true
      and data.coverage.comments == "complete"
      and type(data.coverage.started_at) == "number"
      and type(data.coverage.finished_at) == "number", "Context coverage is incomplete")
    for _, comment in ipairs(data.comments) do
      assert(type(comment) == "table", "Invalid comment")
    end
    done(data, raw_response)
  end)
end

read_comments = function(s)
  if s.loading or s.mode ~= "issue" or not s.detail or s.detail.key ~= s.selected then return end
  local view = s.comments_view or { origin = vim.api.nvim_win_call(s.win, vim.fn.winsaveview),
    detail = s.detail, details = s.details }
  s.comments_view, s.details = view, false
  context(s, s.selected, function(data)
    assert(s.comments_view == view and s.detail == view.detail, "Issue changed")
    view.comments, s.status = data.comments, "Ready"
  end)
end

prepare = function(s, handoff)
  local epoch = s.handoff_epoch
  local origin_view = handoff and vim.api.nvim_win_call(s.win, vim.fn.winsaveview)
  local key = s.selected
  if s.mode == "list" then
    key = s.rows[vim.api.nvim_win_get_cursor(s.win)[1]]
  end
  if not key then
    s.reader:accept({ kind = "notice", status = "Select an issue before Prepare." })
    return
  end
  if s.mode == "list" then
    remember_list(s, key)
  end
  context(s, key, function(data, raw_response)
    local path = require("tessera_jira.snapshot").save(data, {
      source_id = s.profile.source_id,
      project_root = s.root,
      profile_name = s.profile_name,
    }, raw_response)
    s.selected = key
    s.context = data
    s.snapshot = path
    s.handoff_view = origin_view and { view = origin_view, detail = s.detail, snapshot = path } or nil
    s.mode = "context"
    s.status = "Saved locally — not sent"
    if handoff then
      -- Wait for the reader to commit and paint before opening a touch dialog.
      local generation = s.generation
      vim.schedule(function()
        if valid(s) and not s.transferring and s.generation == generation and s.handoff_epoch == epoch
          and vim.api.nvim_get_current_tabpage() == s.tab and s.mode == "context" and s.snapshot == path
          and s.selected == key and not s.loading and (s.inputs or 0) == 0 and not s.reader_fault then
          draft.begin(s, draft_ui(s), true)
        end
      end)
    end
  end)
end

back = function(s)
  if s.comments_view then
    local view = s.comments_view
    cancel(s)
    s.comments_view, s.details = nil, view.details
    s.reader:accept({ kind = "overlay", mode = "issue", selected = s.selected, status = "Ready" })
    if valid(s) then vim.api.nvim_win_call(s.win, function() vim.fn.winrestview(view.origin) end) end
  elseif s.mode == "submission" then
    cancel(s)
    delivery.back(s)
    s.reader:accept({ kind = "overlay", mode = s.mode, selected = s.selected, status = s.status })
  elseif s.mode == "draft" then
    cancel(s)
    s.reader:accept({ kind = "overlay", mode = "context", selected = s.selected, status = "Saved locally — not sent" })
  elseif s.mode == "context" and s.handoff_view and s.handoff_view.snapshot == s.snapshot
    and s.detail and s.handoff_view.detail == s.detail and s.detail.key == s.selected then
    local view = s.handoff_view.view
    cancel(s)
    s.reader:accept({ kind = "overlay", mode = "issue", selected = s.selected, status = "Ready" })
    if valid(s) then vim.api.nvim_win_call(s.win, function() vim.fn.winrestview(view) end) end
  else
    s.reader:accept({ kind = "back" })
  end
end

local function restore_list(s)
  render(s)
  if s.list_view then
    local view, fallback = vim.deepcopy(s.list_view), nil
    for row, line in ipairs(vim.api.nvim_buf_get_lines(s.buf, 0, -1, false)) do
      if s.rows[row] == s.list_key then
        fallback = fallback or row
        if line == s.list_line then fallback = row break end
      end
    end
    if fallback then
      view.topline = math.max(1, view.topline + fallback - view.lnum)
      view.lnum = fallback
    end
    vim.api.nvim_win_call(s.win, function() vim.fn.winrestview(view) end)
  end
end

local function activate(s, row, col)
  if not valid(s) or not dependency.cached() or not s.reader
    or s.reader.store:status().lifecycle ~= "active"
    or vim.api.nvim_get_current_tabpage() ~= s.tab then return end
  if s.rows[row] then
    issue(s, s.rows[row])
  end
end

function M.open(context)
  M.start()
  local kit, unavailable_presentation = presentation.current()
  if unavailable_presentation and not (active and valid(active)) then
    vim.notify(unavailable_presentation, vim.log.levels.WARN)
    return
  end
  local core, unavailable = dependency.cached()
  if not core then
    vim.notify(unavailable, vim.log.levels.WARN)
    return
  end
  if context ~= nil and not configuration.context_valid(context) then
    vim.notify("Jira source context is stale or unrecognized.", vim.log.levels.WARN)
    return
  end
  if active and valid(active) then
    vim.api.nvim_set_current_tabpage(active.tab)
    vim.api.nvim_set_current_win(active.win)
    render(active)
    return
  end
  local resolved = configuration.resolve(context)
  if not resolved then
    vim.notify("Jira project is not configured (or is explicitly disabled).", vim.log.levels.INFO)
    return
  end
  local origin = context and { tab = context.tab, win = context.win, buf = context.buf }
    or { tab = vim.api.nvim_get_current_tabpage(), win = vim.api.nvim_get_current_win(),
      buf = vim.api.nvim_get_current_buf() }
  local source = context and { tab = context.tab, win = context.win, buf = context.buf,
    name = context.name, cwd = context.cwd, buftype = context.buftype } or configuration.native_source(origin.win)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.b[buf].tessera_panel = true
  vim.api.nvim_buf_set_name(buf, "jira://panel/" .. buf .. "/Jira")
  vim.bo[buf].bufhidden = "wipe"
  vim.cmd("tab sbuffer " .. buf)
  local s = {
    tab = vim.api.nvim_get_current_tabpage(),
    win = vim.api.nvim_get_current_win(),
    buf = vim.api.nvim_get_current_buf(),
    generation = 0,
    mode = "list",
    history = {},
    jql = resolved.profile.jql,
    root = resolved.root,
    start_task = task_for and task_for(resolved.root, resolved.profile.source_id),
    profile_name = resolved.profile_name,
    profile = resolved.profile,
    environment = resolved.environment,
    kit = kit,
  }
  active = s
  s.origin = origin
  s.source = source
  local controller, error_message = reader.new({
    panel = "jira:" .. s.buf, query = resolved.profile.jql, max_results = resolved.profile.max_results,
    source_id = resolved.profile.source_id, valid = function() return valid(s) end, text = text,
    project = function(state, page, detail, history)
      s.generation, s.jql, s.mode, s.selected = state.generation, state.query, state.mode, state.selected
      s.page, s.detail, s.history = page, detail, history
      s.status = state.status
      s.loading, s.pending, s.pending_action, s.reader_error =
        state.loading, state.pending, state.pending_action, state.error
    end,
    paint = function() render(s) end,
    remember = function(key) if s.mode == "list" then remember_list(s, key) end end,
    navigate = function(label) if label.kind == "restore_list" then restore_list(s) end end,
    fault = function(code)
      s.reader_fault = "Jira reader Store fault: " .. code
      vim.schedule(function()
        if valid(s) then s.status = s.reader_fault; render(s) end
      end)
    end,
    start = function(operation, fields, callback, runner)
      local payload = vim.tbl_extend("force", fields, { schema_version = 1, operation = operation })
      local argv = vim.deepcopy(runner and runner.command or s.profile.command)
      argv[#argv + 1] = "request"
      return vim.system(argv, { stdin = vim.json.encode(payload), text = false, timeout = 135000,
        env = vim.deepcopy(runner and runner.environment or s.environment), clear_env = true, cwd = s.root,
      }, function(result) vim.schedule(function() callback(result) end) end)
    end,
  })
  if not controller then
    close(s)
    vim.notify(error_message, vim.log.levels.WARN)
    return
  end
  s.reader = controller
  vim.w[s.win].tessera_panel_role = "content"
  vim.bo[s.buf].buftype = "nofile"
  vim.bo[s.buf].bufhidden = "wipe"
  vim.bo[s.buf].swapfile = false
  vim.bo[s.buf].filetype = "tessera_jira"
  vim.bo[s.buf].undolevels = -1
  vim.wo[s.win].wrap = true
  vim.wo[s.win].linebreak = true
  vim.wo[s.win].breakindent = true
  vim.wo[s.win].breakindentopt = "min:10"
  vim.wo[s.win].showbreak = ""
  vim.wo[s.win].cursorline = false
  vim.wo[s.win].list = false
  vim.wo[s.win].spell = false
  vim.wo[s.win].foldenable = false
  vim.wo[s.win].conceallevel = 0
  vim.wo[s.win].colorcolumn = ""
  vim.wo[s.win].statuscolumn = ""
  vim.wo[s.win].number = false
  vim.wo[s.win].relativenumber = false
  vim.wo[s.win].signcolumn = "no"
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = s.buf,
    once = true,
    callback = function() dispose(s) end,
  })
  s.win_closed = vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(s.win), once = true,
    callback = function() vim.schedule(function() dispose(s) end) end,
  })
  if s.profile.project_handoff or s.start_task then
    s.leave = vim.api.nvim_create_autocmd("TabLeave", { callback = function()
      if vim.api.nvim_get_current_tabpage() == s.tab then s.handoff_epoch = (s.handoff_epoch or 0) + 1 end
    end })
  end
  if not resize_autocmd then
    local function repaint(event)
      local panel = active
      if event and type(event.data) == "table" and panel then
        if event.data.buf and event.data.buf ~= panel.buf then return end
        if event.data.win and event.data.win ~= panel.win then return end
      end
      if not panel or panel.transferring or panel.resize_pending or not valid(panel) then return end
      panel.resize_pending = true
      vim.schedule(function()
        panel.resize_pending = false
        if valid(panel) then render(panel) end
      end)
    end
    resize_autocmd = vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
      callback = repaint,
    })
    vim.api.nvim_create_autocmd("User", {
      pattern = "TesseraPanelLayoutChanged", callback = repaint,
    })
  end
  local function map(lhs, rhs, opts)
    vim.keymap.set("n", lhs, rhs, vim.tbl_extend("force", { buffer = s.buf, silent = true }, opts or {}))
  end
  map("<CR>", function()
    local pos = vim.api.nvim_win_get_cursor(s.win)
    activate(s, pos[1], pos[2] + 1)
  end)
  for key, id in pairs({ ["/"] = "search", r = "refresh", n = "next", b = "back", p = "prepare", q = "close" }) do
    map(key, function() if s.actions[id] then s.actions[id].run() end end)
  end
  map("<Tab>", function() chrome.focus(s) end)
  map("<S-Tab>", function() chrome.focus(s) end)
  if s.kit then map("<F6>", function() chrome.focus(s) end) end
  for _, wheel in ipairs({ "<ScrollWheelDown>", "<ScrollWheelUp>" }) do
    map(wheel, function()
      local win = chrome.window(s)
      if win and vim.fn.getmousepos().winid == win then
        local mapping = vim.api.nvim_win_call(win, function() return vim.fn.maparg(wheel, "n", false, true) end)
        if type(mapping.callback) == "function" then
          vim.schedule(function()
            if valid(s) and vim.api.nvim_win_is_valid(win) then
              vim.api.nvim_win_call(win, mapping.callback)
            end
          end)
          return ""
        end
      end
      return wheel
    end, { expr = true })
  end
  map("?", function()
    if s.kit then if s.actions.details then s.actions.details.run() end; return end
    s.details = not s.details
    render(s)
  end)
  if s.profile.handoff then
    map("d", function()
      if s.actions.draft then s.actions.draft.run() end
    end)
  end
  -- Pass native mouse events through. Activate only a stationary release:
  -- drag/selection and wheel events keep Neovim's usual behavior.
  map("<LeftMouse>", function()
    local chrome_win = chrome.window(s)
    local revision, layout = s.revision, s.layout
    local forward = chrome_win and chrome.forward_press(chrome_win, function()
      return valid(s) and s.revision == revision and s.layout == layout and not s.resize_pending
    end)
    if forward then return forward end
    s.press = vim.fn.getmousepos()
    s.press_layout = s.layout
    s.dragged = false
    return "<LeftMouse>"
  end, { expr = true })
  map("<LeftDrag>", function()
    s.dragged = true
    return "<LeftDrag>"
  end, { expr = true })
  map("<LeftRelease>", function()
    local press, release = s.press, vim.fn.getmousepos()
    local generation = s.generation
    local layout = s.layout
    s.press = nil
    if press and s.press_layout == layout and not s.dragged and press.winid == s.win and release.winid == s.win
      and press.line == release.line and press.column == release.column then
      vim.schedule(function()
        if valid(s) and s.generation == generation and s.layout == layout then
          activate(s, release.line, release.column)
        end
      end)
    end
    return "<LeftRelease>"
  end, { expr = true })
  s.chrome_spec = { version = 1, id = "jira", label = "Jira",
    tab = s.tab, win = s.win, buf = s.buf, origin = origin, close = function() close(s) end }
  -- The selected kit is local adapter data, not part of the host attach contract.
  s.chrome_spec.kit = s.kit
  local attached, handle = pcall(chrome.attach, s.chrome_spec)
  if not attached then
    close(s)
    vim.notify("Jira chrome attachment failed: " .. tostring(handle), vim.log.levels.ERROR)
    return
  end
  s.chrome = handle
  search(s, 0)
end

function M.reconcile(host, retry)
  if host == nil then registration.reconcile(); return end
  local s = active
  if s and retry then s.transfer_failed_host = nil end
  if not s or not valid(s) or s.transferring or not s.chrome or s.chrome.owner ~= "standalone"
    or s.transfer_failed_host == host
    or type(host.attach_panel) ~= "function" or vim.api.nvim_get_current_win() ~= s.win
    or vim.api.nvim_get_current_tabpage() ~= s.tab or vim.fn.mode(1) ~= "n"
    or (s.inputs or 0) > 0 or s.press or s.resize_pending or s.chrome:busy() then return end
  local view = vim.api.nvim_win_call(s.win, vim.fn.winsaveview)
  local focus = vim.api.nvim_get_current_win()
  s.transferring = true
  s.revision = s.revision + 1
  local actions = {}
  s.actions = {}
  for _, item in ipairs(s.presentation.actions) do
    local action = vim.tbl_extend("force", {}, item, {
      run = guarded(s, s.revision, item.enabled, s.handlers[item.id],
        item.id == "close" or item.id == "back" or (s.kit and item.id == "details")),
    })
    actions[#actions + 1], s.actions[action.id] = action, action
  end
  s.presentation = { revision = s.revision, actions = actions, status = s.presentation.status }
  local previous, candidate = s.chrome, nil
  local ok, failure = pcall(function()
    previous:detach()
    assert(not chrome.window(s), "Standalone chrome did not detach")
    candidate = host.attach_panel(chrome.host_spec(s.chrome_spec))
    assert(type(candidate) == "table" and type(candidate.update) == "function"
      and type(candidate.detach) == "function", "Host declined panel attachment")
    assert(valid(s), "Content disappeared during attachment")
    assert(candidate:update(s.presentation) ~= false, "Host declined panel presentation")
    assert(valid(s), "Content disappeared during update")
  end)
  if ok then
    s.chrome = candidate
    vim.b[s.buf].tessera_jira_chrome = { owner = "host" }
  else
    s.transfer_failed_host = host
    local cleanup_ok, cleanup_error = true, nil
    if type(candidate) == "table" and type(candidate.detach) == "function" then
      cleanup_ok, cleanup_error = pcall(candidate.detach, candidate)
    end
    if valid(s) then
      if not cleanup_ok or chrome.window(s) then
        s.transferring = false
        error("Jira chrome transfer cleanup failed: " .. tostring(cleanup_error or failure))
      end
      local restored, restoration = pcall(chrome.standalone, s.chrome_spec)
      if not restored then
        s.transferring = false
        error("Jira standalone chrome restoration failed: " .. tostring(restoration))
      end
      s.chrome = restoration
      s.chrome:update(s.presentation)
    else
      s.chrome = nil
      dispose(s)
    end
  end
  if valid(s) then
    vim.api.nvim_win_call(s.win, function() vim.fn.winrestview(view) end)
    if vim.api.nvim_win_is_valid(focus) and vim.api.nvim_get_current_win() ~= focus then
      vim.api.nvim_set_current_win(focus)
    end
  end
  s.transferring = false
  if not ok then vim.notify("Jira kept standalone chrome: " .. tostring(failure), vim.log.levels.WARN) end
  registration.changed()
end

-- Optional read-only projection for a project dashboard. Never infer an
-- assignment or expose a draft, snapshot path, or issue from another root.
function M.current_issue(root)
  local s = active
  if not s or not valid(s) or s.root ~= root or s.loading or s.mode == "list" then return end
  local issue = s.mode == "issue" and s.detail or s.context and s.context.issue
  if not issue or not issue.key or issue.key ~= s.selected then return end
  return { worktree = root, source = s.profile.source_id, key = issue.key,
    summary = type(issue.fields) == "table" and issue.fields.summary or "" }
end

function M.start()
  dependency.check()
  registration.start({
    open = M.open,
    current_issue = M.current_issue,
    retained = function() return active and valid(active) and active or nil end,
    transferring = function() return active and active.transferring end,
    reconcile = M.reconcile,
    capability = function()
      local core, unavailable = dependency.cached()
      local _, presentation_error = presentation.current()
      if active and valid(active) then presentation_error = nil end
      return core ~= nil and not presentation_error and not (active and active.reader_fault),
        unavailable or presentation_error or (active and active.reader_fault)
    end,
  })
end

function M.teardown()
  registration.stop()
  if active then close(active) end
end

function M.setup(options)
  local ok, reason = presentation.setup(options and options.presentation)
  if not ok then vim.notify(reason, vim.log.levels.WARN) end
  configuration.setup(options)
  task_for = options and options.task_for
  M.start()
  registration.prime_sources()
  registration.changed()
end

return M
