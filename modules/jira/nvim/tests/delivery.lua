local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
vim.env.NVIM_UI = "desktop"
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_JIRA_TEST_PLUGIN))
vim.cmd("runtime plugin/tessera_jira.lua")
local jira = require("tessera_jira")
local root, destination = sandbox .. "/delivery-origin", sandbox .. "/delivery-destination"
vim.fn.mkdir(root, "p", 448)
vim.fn.mkdir(destination, "p", 448)
root, destination = vim.uv.fs_realpath(root), vim.uv.fs_realpath(destination)
local calls, inputs = {}, {}
vim.system = function(argv, options, callback)
  local call = { argv = argv, options = options, callback = callback, request = vim.json.decode(options.stdin) }
  calls[#calls + 1] = call
  return { kill = function() call.killed = true end }
end
vim.ui.input = function(_, callback) callback(table.remove(inputs, 1)) end
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local function flush() vim.wait(10, function() return false end) end
local function key(lhs) assert(vim.fn.maparg(lhs, "n", false, true).callback)() end
local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
local function contents() return table.concat(lines(), "\n") end
local chrome = dofile(vim.env.TESSERA_JIRA_TEST_PLUGIN .. "/tests/chrome_helper.lua")
local function contains(value) assert(chrome.has(value) or contents():find(value, 1, true), value .. "\n" .. contents()) end
local function absent(value) assert(not chrome.has(value) and not contents():find(value, 1, true), value) end
local control = chrome.control
local function answer(call, data, source)
  call.callback({ code = 0, stdout = vim.json.encode({
    schema_version = 1, source_id = source or call.options.env.TESSERA_JIRA_SOURCE_ID, ok = true, data = data,
  }) })
  flush()
end
local function failure(call, kind)
  call.callback({ code = 1, stdout = vim.json.encode({
    schema_version = 1, source_id = call.options.env.TESSERA_JIRA_SOURCE_ID,
    ok = false, error = { kind = kind, message = "Provider " .. kind },
  }) })
  flush()
end
local issue = { key = "DEMO-1", fields = { summary = "Delivery issue", description = "Reference" } }
local context = { issue = issue, comments = {},
  coverage = { issue = true, comments = "complete", started_at = 1, finished_at = 2 } }
local draft = {
  draft_path = sandbox .. "/draft-delivery.json", draft_id = "draft-local",
  destination = destination, message = "Exact instruction\n\nReference\t9007199254740993\n",
  status = "saved_local",
}
local options = {
  profiles = {
    work = {
      source_id = "delivery-work", command = { "access" },
      env = { ACCESS_ONLY = "yes", TESSERA_JIRA_FIXTURE_DIR = "./access-fixtures" },
      handoff = { command = { "handoff" }, env = { HANDOFF_ONLY = "yes" } },
    },
    other = { source_id = "other", command = { "other-access" } },
  },
  projects = { [root] = "work", [destination] = "other" },
}
local function open_draft()
  vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
  vim.cmd("Jira")
  answer(calls[#calls], { issues = { issue }, start_at = 0 })
  for row, line in ipairs(lines()) do
    if line:find("DEMO-1", 1, true) then vim.api.nvim_win_set_cursor(0, { row, 0 }) break end
  end
  key("p")
  answer(calls[#calls], context)
  inputs = { destination, "Exact instruction" }
  control("Draft")
  answer(calls[#calls], draft)
end
jira.setup(options)
open_draft()
absent("[Prepare send]")
absent("[Send]")
absent("[Retry]")
absent("[Status]")
key("q")
options.profiles.work.delivery = {
  command = { "./tools/provider", "--explicit" },
  env = { DELIVERY_ONLY = "yes", TESSERA_JIRA_SOURCE_ID = "wrong" },
}
vim.env.TESSERA_JIRA_OPENCODE_PASSWORD = "ambient-not-inherited"
vim.env.TESSERA_JIRA_FIXTURE_DIR = "ambient-fixture"
jira.setup(options)
open_draft()
contains("[Prepare send]")
local submission = {
  submission_path = sandbox .. "/submission-local.json",
  status = "prepared", message = draft.message, destination = destination,
  target = { host = "opencode", session = "ses_exact" }, native_message_id = "msg_exact",
  origin_project = root, issue_key = "DEMO-1",
}
-- Prepare is explicit and read-only; cwd/profile changes cannot reroute.
options.profiles.work.delivery.command[1] = "mutated-provider"
options.profiles.work.delivery.env.DELIVERY_ONLY = "mutated"
jira.setup({ profiles = options.profiles, projects = { [root] = "other" } })
vim.cmd("cd " .. vim.fn.fnameescape(destination))
local count = #calls
control("Prepare send")
eq(#calls, count + 1)
local preflight = calls[#calls]
eq(preflight.argv, { root .. "/tools/provider", "--explicit", "request" })
eq(preflight.options.cwd, root)
eq(preflight.options.env.TESSERA_JIRA_SOURCE_ID, "delivery-work")
eq(preflight.options.env.TESSERA_JIRA_OPENCODE_PASSWORD, nil)
eq(preflight.options.env.TESSERA_JIRA_FIXTURE_DIR, nil)
eq(preflight.options.env.ACCESS_ONLY, nil)
eq(preflight.options.env.HANDOFF_ONLY, nil)
eq(preflight.options.env.DELIVERY_ONLY, "yes")
eq(preflight.request, {
  schema_version = 1, operation = "prepare", draft_path = draft.draft_path,
  origin_project = root, issue_key = "DEMO-1",
})
control("Working...")
eq(#calls, count + 1)
failure(preflight, "blocked")
contains("Provider blocked")
contains("Exact draft preview:")
control("Prepare send")
local bad = vim.deepcopy(submission)
bad.message = "Altered message"
answer(calls[#calls], bad)
contains("Submission message identity mismatch")
absent("[Send]")
control("Prepare send")
answer(calls[#calls], submission, "other")
contains("delivery response source identity mismatch")
absent("[Send]")
control("Prepare send")
answer(calls[#calls], submission)
count = #calls
contains("Prepared submission — not sent")
contains("Exact session: ses_exact")
contains("Send queues the message and requests resume")
contains("[Send]")
absent("[Retry]")
local preview
for row, line in ipairs(lines()) do
  if line:gsub("^  ", "") == "Exact submission preview:" then preview = row + 1 end
end
eq(table.concat(lines(), "\n", assert(preview)), draft.message)
eq(#calls, count) -- No automatic send after a successful Prepare.
for field, value in pairs({
  submission_path = sandbox .. "/replacement-submission.json",
  native_message_id = "msg_replacement",
  destination = root,
  origin_project = destination,
  issue_key = "OTHER-1",
}) do
  control("Status")
  local conflicting = vim.deepcopy(submission)
  conflicting[field] = value
  answer(calls[#calls], conflicting)
  contains("identity mismatch")
  contains("Exact session: ses_exact")
  contains("Submission: " .. submission.submission_path)
end
control("Send")
local sending = calls[#calls]
key("<CR>") -- The cursor stays on an inert in-flight control after reflow.
eq(calls[#calls], sending)
eq(sending.request, {
  schema_version = 1, operation = "send", submission_path = submission.submission_path,
  origin_project = root, issue_key = "DEMO-1",
})
control("Working...")
eq(calls[#calls], sending)
absent("[Send]")
absent("[Retry]")
-- Unknown errors require Status, not an automatic/new-ID attempt.
failure(sending, "process")
contains("Outcome unknown")
absent("[Send]")
absent("[Retry]")
control("Status")
eq(calls[#calls].request.operation, "show")
eq(calls[#calls].request.submission_path, submission.submission_path)
local unconfirmed = vim.deepcopy(submission)
unconfirmed.status = "unconfirmed"
answer(calls[#calls], unconfirmed)
contains("[Retry]")
absent("[Send]")
control("Retry")
local retry = calls[#calls]
eq(retry.request.operation, "retry")
eq(retry.request.submission_path, sending.request.submission_path)
eq(retry.options.cwd, root)
eq(retry.options.env.DELIVERY_ONLY, "yes")
failure(retry, "unconfirmed")
contains("[Retry]")
control("Retry")
retry = calls[#calls]
local changed = vim.deepcopy(submission)
changed.status = "accepted"
changed.target.session = "ses_substitute"
answer(retry, changed)
contains("Submission target identity mismatch")
absent("[Retry]")
absent("[Send]")
control("Status")
answer(calls[#calls], unconfirmed)
control("Retry")
local accepted = vim.deepcopy(submission)
accepted.status = "accepted"
answer(calls[#calls], accepted)
contains("Accepted by OpenCode — not completed")
absent("[Send]")
absent("[Retry]")
control("Status")
answer(calls[#calls], unconfirmed)
contains("Accepted submission cannot be downgraded")
absent("[Retry]")
key("b")
contains("Local draft — submission accepted")
absent("[Prepare send]")
absent("[Send]")
control("Status")
eq(calls[#calls].request.submission_path, submission.submission_path)
answer(calls[#calls], accepted)
key("q")
-- Closing during preflight prevents stale completion from exposing Send.
jira.setup(options)
open_draft()
control("Prepare send")
preflight = calls[#calls]
local panel = vim.api.nvim_get_current_buf()
key("q")
eq(preflight.killed, true)
answer(preflight, submission)
eq(vim.api.nvim_buf_is_valid(panel), false)
-- Refresh after a Send invalidates UI response, never auto-retries or retargets.
open_draft()
control("Prepare send")
answer(calls[#calls], submission)
control("Send")
sending = calls[#calls]
key("r")
eq(sending.killed, true)
local refreshed = calls[#calls]
eq(refreshed.request.operation, "issue")
eq(refreshed.request.key, "DEMO-1")
answer(refreshed, { issue = issue })
count = #calls
answer(sending, accepted)
eq(#calls, count)
contains("Reference")
absent("Exact submission preview:")
control("Status")
eq(calls[#calls].request.submission_path, submission.submission_path)
eq(calls[#calls].request.origin_project, root)
eq(calls[#calls].request.issue_key, "DEMO-1")
answer(calls[#calls], accepted)
contains("Accepted by OpenCode — not completed")
absent("[Send]")
absent("[Retry]")
key("q")
-- Close after dispatch does not imply revocation; no compensating operations.
open_draft()
control("Prepare send")
answer(calls[#calls], submission)
control("Send")
sending = calls[#calls]
panel = vim.api.nvim_get_current_buf()
count = #calls
key("q")
answer(sending, accepted)
eq(#calls, count)
eq(vim.api.nvim_buf_is_valid(panel), false)
-- Another configured Jira project without delivery never inherits these controls.
vim.cmd("edit " .. vim.fn.fnameescape(destination .. "/file"))
vim.cmd("Jira")
eq(calls[#calls].options.env.TESSERA_JIRA_SOURCE_ID, "other")
answer(calls[#calls], { issues = { issue }, start_at = 0 })
absent("[Prepare send]")
absent("[Send]")
absent("[Retry]")
absent("[Status]")
key("q")
-- A project handoff is opt-in, has one text prompt and never starts delivery.
options.profiles.work.project_handoff = true
jira.setup(options)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
vim.cmd("Jira")
answer(calls[#calls], { issues = { issue }, start_at = 0 })
for row, line in ipairs(lines()) do
  if line:find(issue.key, 1, true) then vim.api.nvim_win_set_cursor(0, { row, 0 }) break end
end
key("<CR>")
answer(calls[#calls], { issue = issue })
local prompts = {}
vim.ui.input = function(opts, done) prompts[#prompts+1] = { opts = opts, done = done } end
control("To agent")
eq(calls[#calls].request.operation, "context")
answer(calls[#calls], context)
eq(#prompts, 1)
local before = #calls
vim.cmd("tabnew")
vim.cmd("tabclose")
prompts[1].done("Stale instruction")
eq(#calls, before)
control("To agent")
prompts[2].done("  Check UTF-8 原文  ")
eq(#calls, before + 1)
local request = calls[#calls].request
eq(request.operation, "draft")
eq(request.destination, root)
eq(request.instruction, "  Check UTF-8 原文  ")
answer(calls[#calls], vim.tbl_extend("force", draft, {destination = root, message = request.instruction}))
control("Edit")
eq(prompts[3].opts.default, request.instruction)
prompts[3].done(nil)
key("b")
control("Resume")
contains("[Prepare send]")
contains(request.instruction)
key("b")
key("b")
contains("Description:")
absent("[Resume]")
eq(#calls, before + 1)
key("q")
for _, call in ipairs(calls) do
  assert(call.request.operation ~= "create_session" and call.request.operation ~= "cancel")
end
print("PASS: optional explicit delivery UI, frozen identity, uncertain retry, accepted-no-resend and stale callbacks")
vim.cmd("qa!")
