local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
vim.env.NVIM_UI = "desktop"
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_JIRA_TEST_PLUGIN))
vim.cmd("runtime plugin/tessera_jira.lua")
local jira = require("tessera_jira")
local uv = vim.uv
local root, destination = sandbox .. "/draft-origin", sandbox .. "/draft-destination"
vim.fn.mkdir(root, "p", 448)
vim.fn.mkdir(destination, "p", 448)
root, destination = uv.fs_realpath(root), uv.fs_realpath(destination)
local calls, prompts = {}, {}
vim.system = function(argv, options, callback)
  local call = { argv = argv, options = options, callback = callback, request = vim.json.decode(options.stdin) }
  calls[#calls + 1] = call
  return { kill = function() call.killed = true end }
end
vim.ui.input = function(options, callback)
  prompts[#prompts + 1] = { options = options, callback = callback }
end
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local function flush() vim.wait(10, function() return false end) end
local function key(lhs)
  local mapping = vim.fn.maparg(lhs, "n", false, true)
  assert(mapping.callback, "Missing mapping: " .. lhs)
  mapping.callback()
end
local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
local function contents()
  local values = lines()
  for i, value in ipairs(values) do values[i] = value:gsub("^  ", "") end
  return table.concat(values, "\n")
end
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
local issue = { key = "DEMO-1", fields = { summary = "Draft issue", description = "Original\n\ncontext" } }
local context = {
  issue = issue, comments = {},
  coverage = { issue = true, comments = "complete", started_at = 1, finished_at = 2 },
}
local page = { issues = { issue }, start_at = 0, next_start_at = vim.NIL }
local config = {
  profiles = {
    work = {
      source_id = "draft-work", command = { "fake-access" },
      env = { TESSERA_JIRA_FIXTURE_DIR = "./fixture-access-only", ACCESS_ONLY = "access" },
    },
    second = {
      source_id = "draft-second", command = { "second-access" },
      handoff = { command = { "second-handoff" }, env = { HANDOFF_ONLY = "second" } },
    },
  },
  projects = { [root] = "work", [destination] = "second" },
}
local function open_prepared()
  vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
  vim.cmd("Jira")
  answer(calls[#calls], page)
  absent("[Draft]")
  for row, value in ipairs(lines()) do
    if value:find("DEMO-1", 1, true) then
      vim.api.nvim_win_set_cursor(0, { row, 0 })
      break
    end
  end
  key("p")
  answer(calls[#calls], context)
  contains("Saved locally — not sent")
end
jira.setup(config)
eq(#calls, 0)
open_prepared()
absent("[Draft]")
eq(vim.fn.maparg("d", "n"), "")
eq(#prompts, 0)
key("q")
config.profiles.work.handoff = {
  command = { "./bin/handoff", "--local" },
  env = { HANDOFF_ONLY = "work", TESSERA_JIRA_SOURCE_ID = "override-refused" },
}
vim.env.TESSERA_JIRA_FIXTURE_DIR = "ambient-fixture"
vim.env.TESSERA_JIRA_MSKMAC = "ambient-transport"
vim.env.TESSERA_AGENT_SESSION = "ambient-agent"
jira.setup(config)
open_prepared()
contains("[Close]")
contains("[Draft]")
local snapshot = assert(contents():match("Snapshot: ([^\n]+)"))
local snapshot_bytes = table.concat(vim.fn.readfile(snapshot), "\n")
-- Cancellation of either input never starts a process or writes a draft.
local count = #calls
control("Draft")
local canceled_destination = prompts[#prompts].callback
canceled_destination(nil)
local canceled_count = #prompts
canceled_destination(destination)
eq(#prompts, canceled_count)
eq(#calls, count)
control("Draft")
prompts[#prompts].callback(destination)
local canceled_instruction = prompts[#prompts].callback
canceled_instruction(nil)
canceled_instruction("Late callback")
eq(#calls, count)
control("Draft")
prompts[#prompts].callback("relative/path")
contains("Destination must be an existing absolute directory")
eq(#calls, count)
control("Draft")
prompts[#prompts].callback(root .. "/missing")
eq(#calls, count)
control("Draft")
prompts[#prompts].callback(destination)
prompts[#prompts].callback(" \t ")
contains("Instruction must not be empty")
eq(#calls, count)
-- Freeze runner/source/cwd independently of access env and later configuration.
config.profiles.work.handoff.command[1] = "mutated-handoff"
config.profiles.work.handoff.env.HANDOFF_ONLY = "mutated"
jira.setup({ profiles = config.profiles, projects = { [root] = "second" } })
vim.cmd("cd " .. vim.fn.fnameescape(destination))
local instruction = "  Исправь задачу — preserve original text\t\nSecond line  "
local function submit()
  control("Draft")
  prompts[#prompts].callback(destination)
  prompts[#prompts].callback(instruction)
  return calls[#calls]
end
local request = submit()
eq(request.argv, { root .. "/bin/handoff", "--local", "request" })
eq(request.options.cwd, root)
eq(request.options.clear_env, true)
eq(request.options.env.TESSERA_JIRA_SOURCE_ID, "draft-work")
eq(request.options.env.TESSERA_JIRA_FIXTURE_DIR, nil)
eq(request.options.env.TESSERA_JIRA_MSKMAC, nil)
eq(request.options.env.TESSERA_AGENT_SESSION, nil)
eq(request.options.env.ACCESS_ONLY, nil)
eq(request.options.env.HANDOFF_ONLY, "work")
eq(request.request, {
  schema_version = 1, operation = "draft", snapshot_path = snapshot,
  origin_project = root, issue_key = "DEMO-1", destination = destination, instruction = instruction,
})
local message = "Human instruction:\n" .. instruction .. "\n\nReference:\n{\"numeric\":9007199254740993}\n\tExact\rbytes\0tail\n"
local data = {
  draft_path = sandbox .. "/saved-draft.json", draft_id = "local-1",
  destination = destination, status = "saved_local", message = message,
}
answer(request, data, "wrong-source")
contains("handoff response source identity mismatch")
contains("Original\n\ncontext")
local bad_destination = vim.deepcopy(data)
bad_destination.destination = root
answer(submit(), bad_destination)
contains("Draft destination identity mismatch")
contains("Original\n\ncontext")
local bad_status = vim.deepcopy(data)
bad_status.status = "delivered"
answer(submit(), bad_status)
contains("Unsupported draft status")
contains("Original\n\ncontext")
-- Runtime errors retain the already prepared context.
request = submit()
request.callback({ code = 1, stdout = vim.json.encode({
  schema_version = 1, source_id = "draft-work", ok = false,
  error = { kind = "validation", message = "Snapshot validation failed" },
}) })
flush()
contains("Snapshot validation failed")
contains("Original\n\ncontext")
answer(submit(), data)
contains("Saved locally — not sent; compatible delivery adapter required.")
contains("Draft: " .. data.draft_path)
local preview
for row, value in ipairs(lines()) do
  if value:gsub("^  ", "") == "Exact draft preview:" then preview = row + 1 end
end
eq(table.concat(lines(), "\n", assert(preview)), message)
eq(table.concat(vim.fn.readfile(snapshot), "\n"), snapshot_bytes)
absent("[Send]")
absent("[Retry]")
key("b")
contains("Snapshot: " .. snapshot)
contains("[Draft]")
-- Delayed second input is invalidated by Refresh.
control("Draft")
prompts[#prompts].callback(destination)
local pending_instruction = prompts[#prompts].callback
key("r")
request = calls[#calls]
count = #calls
pending_instruction(instruction)
eq(#calls, count)
answer(request, { issue = issue })
absent("[Draft]")
key("p")
answer(calls[#calls], context)
local newer_snapshot = assert(contents():match("Snapshot: ([^\n]+)"))
assert(newer_snapshot ~= snapshot)
-- A superseded input chain cannot accidentally use this newer snapshot.
control("Draft")
local old_destination = prompts[#prompts].callback
key("p")
answer(calls[#calls], context)
count = #calls
local prompt_count = #prompts
old_destination(destination)
eq(#calls, count)
eq(#prompts, prompt_count)
-- A late process result after navigation must not show a draft.
request = submit()
key("b")
eq(request.killed, true)
answer(request, data)
absent("Exact draft preview:")
contains("Draft issue")
-- Closing invalidates destination input and in-flight requests.
for row, value in ipairs(lines()) do
  if value:find("DEMO-1", 1, true) then vim.api.nvim_win_set_cursor(0, { row, 0 }) break end
end
key("p")
answer(calls[#calls], context)
control("Draft")
old_destination = prompts[#prompts].callback
key("q")
count, prompt_count = #calls, #prompts
old_destination(destination)
eq(#calls, count)
eq(#prompts, prompt_count)
-- Newly opened panels use the newly selected source; old callbacks stay inert.
open_prepared()
request = submit()
eq(request.argv, { "second-handoff", "request" })
eq(request.options.env.TESSERA_JIRA_SOURCE_ID, "draft-second")
eq(request.options.env.HANDOFF_ONLY, "second")
eq(request.options.cwd, root)
local panel = vim.api.nvim_get_current_buf()
key("q")
answer(request, data, "draft-second")
eq(vim.api.nvim_buf_is_valid(panel), false)
eq(request.killed, true)
eq(table.concat(vim.fn.readfile(snapshot), "\n"), snapshot_bytes)
for _, call in ipairs(calls) do
  assert(call.request.operation == "search" or call.request.operation == "context"
    or call.request.operation == "issue" or call.request.operation == "draft")
end
print("PASS: optional local draft UI, exact preview, input cancellation and frozen source/project isolation")
vim.cmd("qa!")
