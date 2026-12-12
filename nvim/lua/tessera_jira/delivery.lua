local M = {}
local statuses = { prepared = true, accepted = true, unconfirmed = true, rejected = true }

local function state(s)
  s.delivery = s.delivery or { drafts = {}, busy = false }
  return s.delivery
end

local function validate(data, entry, preparing)
  assert(statuses[data.status], "Invalid submission status")
  assert(not preparing or data.status == "prepared", "Prepare must not submit a message")
  assert(type(data.submission_path) == "string" and data.submission_path:sub(1, 1) == "/",
    "Invalid submission path")
  assert(type(data.target) == "table" and type(data.target.host) == "string" and data.target.host ~= ""
    and type(data.target.session) == "string" and data.target.session ~= "", "Invalid submission target")
  assert(type(data.native_message_id) == "string" and data.native_message_id:match("^msg_.+"),
    "Invalid native message identity")
  assert(data.message == entry.draft.message, "Submission message identity mismatch")
  assert(data.destination == entry.draft.destination, "Submission destination identity mismatch")
  assert(data.origin_project == nil or data.origin_project == entry.origin, "Submission origin identity mismatch")
  assert(data.issue_key == nil or data.issue_key == entry.issue, "Submission issue identity mismatch")
  if entry.data then
    assert(data.submission_path == entry.data.submission_path, "Submission path identity mismatch")
    assert(data.target.host == entry.data.target.host and data.target.session == entry.data.target.session,
      "Submission target identity mismatch")
    assert(data.native_message_id == entry.data.native_message_id, "Native message identity mismatch")
  end
  assert(not entry.accepted or data.status == "accepted", "Accepted submission cannot be downgraded")
end

local function invoke(s, ui, entry, operation)
  local current = state(s)
  if current.busy then return end
  local sending = operation == "send" or operation == "retry"
  if sending and (entry.accepted or (operation == "send" and entry.status ~= "prepared")
    or (operation == "retry" and entry.status ~= "unconfirmed")) then
    return
  end
  local fields = { origin_project = entry.origin, issue_key = entry.issue }
  if operation == "prepare" then
    fields.draft_path = entry.draft.draft_path
  else
    fields.submission_path = entry.data.submission_path
  end
  current.busy = true
  if sending then entry.status = "pending" end
  local function interrupted()
    current.busy = false
    if sending and not entry.accepted then entry.status = "needs_status" end
  end
  ui.request(s, operation, fields, function(data)
    validate(data, entry, operation == "prepare")
    entry.data = vim.deepcopy(data)
    entry.status = data.status
    entry.accepted = entry.accepted or data.status == "accepted"
    current.drafts[entry.draft.draft_path] = entry
    current.active = entry
    current.busy = false
    s.context, s.snapshot = entry.context, entry.snapshot
    s.selected = entry.issue
    s.mode = "submission"
    s.status = data.status == "accepted" and "Accepted by OpenCode — not completed"
      or "Submission: " .. data.status
  end, entry.runner, {
    cancel = interrupted,
    error = function(err)
      interrupted()
      if sending and not entry.accepted and err.kind == "unconfirmed" then
        entry.status = "unconfirmed"
      end
    end,
  })
end

function M.controls(s, button, ui)
  if not s.profile.delivery then return end
  local current = state(s)
  if current.busy then
    button("Working...", function() end, false)
    return
  end
  if s.mode == "draft" then
    local existing = current.drafts[s.draft.draft_path]
    if existing then
      button("Status", function() invoke(s, ui, existing, "show") end)
    else
      button("Prepare send", function()
        if current.busy or current.drafts[s.draft.draft_path] then return end
        invoke(s, ui, {
          draft = vim.deepcopy(s.draft),
          origin = s.root,
          issue = s.selected,
          runner = vim.deepcopy(s.profile.delivery),
          context = s.context,
          snapshot = s.snapshot,
          detail = s.detail,
        }, "prepare")
      end)
    end
  elseif s.mode == "submission" then
    local entry = current.active
    if entry.status == "prepared" and not entry.accepted then
      button("Send", function() invoke(s, ui, entry, "send") end)
    elseif entry.status == "unconfirmed" and not entry.accepted then
      button("Retry", function() invoke(s, ui, entry, "retry") end)
    end
    button("Status", function() invoke(s, ui, entry, "show") end)
  elseif current.active and (not s.profile.project_handoff or current.active.issue == s.selected) then
    local entry = current.active
    button("Status", function() invoke(s, ui, entry, "show") end)
  end
end

function M.back(s)
  local current = state(s)
  s.draft = current.active.draft
  s.context = current.active.context
  s.snapshot = current.active.snapshot
  s.draft_snapshot = s.snapshot
  s.detail = current.active.detail
  s.selected = current.active.issue
  s.mode = "draft"
  s.status = "Local draft — use Status for saved submission evidence."
end

function M.draft_notice(s)
  local entry = s.delivery and s.delivery.drafts[s.draft.draft_path]
  if entry then return "Local draft — submission " .. entry.status .. "; use Status for saved evidence." end
end

function M.lines(s, label)
  local entry = state(s).active
  local data = entry.data
  local descriptions = {
    prepared = "Prepared submission — not sent",
    accepted = "Accepted by OpenCode — not completed",
    unconfirmed = "Unconfirmed — acceptance is unknown; Retry reuses this saved request",
    rejected = "Rejected — no acceptance confirmed",
    pending = "Submission in progress — acceptance is not yet confirmed",
    needs_status = "Outcome unknown — use Status to read saved evidence",
  }
  local lines = {
    descriptions[entry.status],
    "Submission: " .. label(data.submission_path),
    "Target host: " .. label(data.target.host),
    "Exact session: " .. label(data.target.session),
    "Destination: " .. label(data.destination),
    "Native message ID: " .. label(data.native_message_id),
    "Send queues the message and requests resume in this existing session.",
    "Directory observation is not an execution lease; the session may move later.",
    "Closing does not revoke a potentially accepted message.",
    "Retry uses the same saved ID; permanent exactly-once delivery is not guaranteed.",
    "Exact submission preview:",
  }
  vim.list_extend(lines, vim.split(data.message, "\n", { plain = true, trimempty = false }))
  return lines
end

return M
