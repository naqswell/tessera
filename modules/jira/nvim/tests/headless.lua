-- Run with tests/run.sh: all state and filesystem fixtures stay in its sandbox.
local uv = vim.uv
vim.env.NVIM_UI = "desktop"
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
vim.opt.runtimepath:prepend(plugin)
vim.cmd("runtime plugin/tessera_jira.lua")
local jira = require("tessera_jira")
local calls, notifications = {}, {}
vim.notify = function(message) notifications[#notifications + 1] = message end
vim.system = function(argv, options, callback)
  local call = { argv = argv, options = options, callback = callback, request = vim.json.decode(options.stdin) }
  calls[#calls + 1] = call
  return { kill = function(_, signal) call.killed = signal end }
end
local function eq(actual, expected)
  assert(vim.deep_equal(actual, expected), vim.inspect(actual) .. " ~= " .. vim.inspect(expected))
end
local function flush()
  vim.wait(10, function() return false end)
end
local function answer(call, data, source)
  call.callback({
    code = 0,
    stdout = vim.json.encode({ schema_version = 1, source_id = source or call.options.env.TESSERA_JIRA_SOURCE_ID,
      ok = true, data = data }),
  })
  flush()
end
local function key(lhs)
  local mapping = vim.fn.maparg(lhs, "n", false, true)
  assert(mapping.callback, "Missing mapping: " .. lhs)
  return mapping.callback()
end
local chrome = dofile(plugin .. "/tests/chrome_helper.lua")
local control = chrome.control
local function lines()
  local values = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  for i, value in ipairs(values) do values[i] = value:gsub("^  ", "") end
  return table.concat(values, "\n")
end
local function contains(fragment)
  assert(chrome.has(fragment) or lines():find(fragment, 1, true), "Missing: " .. fragment .. "\n" .. lines())
end
local function row(fragment)
  for n, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(fragment, 1, true) then
      vim.api.nvim_win_set_cursor(0, { n, 0 })
      return n
    end
  end
  error("Missing row: " .. fragment)
end
local function mkdir(path) vim.fn.mkdir(path, "p", 448) end
local root = sandbox .. "/project"
local other = sandbox .. "/other"
mkdir(root .. "/nested")
mkdir(root .. "/disabled")
mkdir(root .. "-sibling")
mkdir(other)
assert(uv.fs_symlink(root, sandbox .. "/alias", { dir = true }))
assert(uv.fs_symlink(sandbox .. "/missing", root .. "/dangling", { dir = true }))
local function file(path)
  vim.cmd("edit " .. vim.fn.fnameescape(path))
end
local options = {
  profiles = {
    work = { source_id = "jira-work", command = { "./tools/fake-access", "--flag" },
      jql = "project = DEMO ORDER BY key ASC",
      env = { TESSERA_JIRA_FIXTURE_DIR = "./fixtures", TESSERA_JIRA_SOURCE_ID = "wrong" } },
    other = { source_id = "jira-other", command = { "other-access" } },
  },
  projects = { [root] = "work", [root .. "/nested"] = "other", [root .. "/disabled"] = false, [other] = "other" },
}
vim.env.TESSERA_JIRA_FIXTURE_DIR = "/ambient-fixture"
vim.env.TESSERA_JIRA_MSKMAC = "/ambient-transport"
vim.env.TESSERA_JIRA_SOURCE_ID = "ambient-source"
local original_mouse = vim.o.mouse
jira.setup(options)
eq(#calls, 0)
eq(vim.o.mouse, original_mouse)
file(root .. "-sibling/file")
vim.cmd("Jira")
eq(#calls, 0)
file(root .. "/disabled/file")
vim.cmd("Jira")
eq(#calls, 0)
eq(#notifications, 2)
file(sandbox .. "/alias/new-file")
local resolved = require("tessera_jira.config").resolve()
eq(resolved.root, uv.fs_realpath(root))
eq(resolved.profile_name, "work")
file(root .. "/dangling/new-file")
eq(require("tessera_jira.config").resolve(), nil)
file(root .. "/nested/new-file")
resolved = require("tessera_jira.config").resolve()
eq(resolved.profile_name, "other")
eq(resolved.environment.TESSERA_JIRA_FIXTURE_DIR, nil)
eq(resolved.environment.TESSERA_JIRA_MSKMAC, nil)
eq(resolved.environment.TESSERA_JIRA_SOURCE_ID, "jira-other")
file(root .. "/file")
local original_tabs = #vim.api.nvim_list_tabpages()
vim.cmd("Jira")
eq(#vim.api.nvim_list_tabpages(), original_tabs + 1)
local panel = vim.api.nvim_get_current_buf()
local panel_win = vim.api.nvim_get_current_win()
local first = calls[#calls]
eq(first.argv, { uv.fs_realpath(root) .. "/tools/fake-access", "--flag", "request" })
eq(first.options.cwd, uv.fs_realpath(root))
eq(first.options.timeout, 135000)
eq(first.options.text, false)
eq(first.options.clear_env, true)
eq(first.options.env.TESSERA_JIRA_MSKMAC, nil)
eq(first.options.env.TESSERA_JIRA_SOURCE_ID, "jira-work")
eq(first.request.jql, "project = DEMO ORDER BY key ASC")
eq(first.request.schema_version, 1)
local function issue_value(key_name, summary)
  return { key = key_name, fields = { summary = summary, description = "Readable description", status = { name = "Open" } } }
end
local demo = issue_value("DEMO-1", "First issue")
local demo2 = issue_value("DEMO-2", "Second issue")
demo2.fields.description = "Readable description\r\n\r\nh2. Details\n* First item\n* Second item\1"
local page = { issues = { demo, demo2 }, start_at = 0, max_results = 2, total = 3, next_start_at = 2 }
answer(first, page)
contains("First issue")
contains("Source: jira-work")
-- Reconfiguration and cwd changes cannot change the open panel's identity.
options.profiles.work.command[1] = "mutated"
options.profiles.work.env.TESSERA_JIRA_FIXTURE_DIR = "mutated"
jira.setup({ profiles = options.profiles, projects = { [root] = "other" } })
vim.cmd("cd " .. vim.fn.fnameescape(other))
key("r")
eq(calls[#calls].argv[1], uv.fs_realpath(root) .. "/tools/fake-access")
eq(calls[#calls].options.cwd, uv.fs_realpath(root))
eq(calls[#calls].options.env.TESSERA_JIRA_FIXTURE_DIR, "./fixtures")
answer(calls[#calls], page, "jira-other")
contains("source identity mismatch")
contains("First issue")
-- Superseded responses, including those already queued, cannot overwrite.
key("r")
local stale = calls[#calls]
key("r")
eq(stale.killed, 15)
answer(calls[#calls], page)
answer(stale, { issues = { issue_value("BAD-1", "STALE") }, start_at = 0 })
assert(not lines():find("STALE"))
-- Failed candidate queries preserve the committed query, offsets and history.
local function failed_search()
  local input = vim.ui.input
  vim.ui.input = function(_, callback) callback("project = DIFFERENT") end
  key("/")
  vim.ui.input = input
  eq(calls[#calls].request.jql, "project = DIFFERENT")
  eq(calls[#calls].request.start_at, 0)
  calls[#calls].callback({
    code = 1,
    stdout = vim.json.encode({ schema_version = 1, source_id = "jira-work",
      ok = false, error = { message = "Search failed" } }),
  })
  flush()
  contains("Search failed")
  key("?")
  contains("JQL: project = DEMO ORDER BY key ASC")
  key("?")
end
failed_search()
-- Pagination goes forward asynchronously and Back restores the saved page.
control("Next")
eq(calls[#calls].request.start_at, 2)
eq(calls[#calls].request.jql, "project = DEMO ORDER BY key ASC")
local last_page = { issues = { issue_value("DEMO-3", "Third issue") }, start_at = 2, next_start_at = vim.NIL }
answer(calls[#calls], last_page)
contains("Third issue")
local function navigation_slot(index)
  local chrome = vim.b.tessera_jira_chrome
  return vim.b[chrome.buf].tessera_jira_controls[index]
end
eq(navigation_slot(1).id, "back")
eq(navigation_slot(1).label, "←")
eq(navigation_slot(2).id, "more")
failed_search()
eq(navigation_slot(1).id, "back")
control("Refresh")
eq(calls[#calls].request.start_at, 2)
eq(calls[#calls].request.jql, "project = DEMO ORDER BY key ASC")
answer(calls[#calls], last_page)
control("Back")
contains("First issue")
eq(navigation_slot(2).id, "workspace")
local list_row = row("DEMO-2")
key("<CR>")
eq(calls[#calls].request.key, "DEMO-2")
answer(calls[#calls], { issue = demo2 })
contains("Readable description")
contains("Description:\nReadable description\n\nh2. Details\n* First item\n* Second item ")
key("r")
answer(calls[#calls], { issue = demo })
contains("Issue response identity mismatch")
contains("Second issue")
key("b")
eq(vim.api.nvim_win_get_cursor(0)[1], list_row)
-- Native mouse event pass-through: stationary single click opens; drag does not.
local native_getmousepos = vim.fn.getmousepos
local mouse = { winid = panel_win, line = list_row, column = 2 }
vim.fn.getmousepos = function() return vim.deepcopy(mouse) end
local count = #calls
eq(key("<LeftMouse>"), "<LeftMouse>")
eq(key("<LeftDrag>"), "<LeftDrag>")
eq(key("<LeftRelease>"), "<LeftRelease>")
flush()
eq(#calls, count)
eq(key("<ScrollWheelDown>"), "<ScrollWheelDown>") -- Content keeps native wheel behavior.
key("<LeftMouse>")
key("<LeftRelease>")
flush()
eq(#calls, count + 1)
answer(calls[#calls], { issue = demo2 })
vim.fn.getmousepos = native_getmousepos
local context = {
  issue = demo2, comments = {
    { author = { displayName = "Reader" }, body = "Full comment\n\nAnother paragraph\r\n* Comment item\7" },
  },
  coverage = { issue = true, comments = "complete", started_at = 10, finished_at = 11 },
}
control("Prepare")
eq(calls[#calls].request.operation, "context")
local incomplete = vim.deepcopy(context)
incomplete.coverage.comments = "partial"
answer(calls[#calls], incomplete)
contains("Context coverage is incomplete")
contains("Readable description")
eq(#vim.fn.glob(vim.fn.stdpath("state") .. "/tessera/jira/contexts/*.json", false, true), 0)
key("p")
answer(calls[#calls], context)
contains("Saved locally — not sent")
contains("Full comment")
local projected = assert(require("tessera_jira").current_issue(uv.fs_realpath(root)))
eq(projected.key, context.issue.key)
assert(not require("tessera_jira").current_issue(other))
assert(lines():find("Full comment", 1, true) < lines():find("Snapshot: ", 1, true))
assert(select(2, lines():gsub("Saved locally — not sent", "")) == 1)
contains("Full comment\n\nAnother paragraph\n* Comment item ")
contains("Description:\nReadable description\n\nh2. Details\n* First item\n* Second item ")
local directory = vim.fn.stdpath("state") .. "/tessera/jira/contexts"
local snapshots = vim.fn.glob(directory .. "/*.json", false, true)
eq(#snapshots, 1)
local first_bytes = table.concat(vim.fn.readfile(snapshots[1]), "\n")
local saved = vim.json.decode(first_bytes)
eq(saved.source_id, "jira-work")
eq(saved.project_root, uv.fs_realpath(root))
eq(saved.context, context)
eq(vim.json.decode(saved.raw_response).data, context)
eq(uv.fs_stat(snapshots[1]).mode % 512, 256)
eq(uv.fs_stat(directory).mode % 512, 448)
key("p")
local precise_response, replacements = vim.json.encode({
  schema_version = 1, source_id = "jira-work", ok = true, data = context,
}):gsub('"issue":{', '"issue":{"unknown_numeric":9007199254740993,', 1)
eq(replacements, 1)
calls[#calls].callback({ code = 0, stdout = precise_response })
flush()
eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
for _, path in ipairs(vim.fn.glob(directory .. "/*.json", false, true)) do
  if path ~= snapshots[1] then
    local precise_saved = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
    eq(precise_saved.raw_response, precise_response)
    assert(precise_saved.raw_response:find("9007199254740993", 1, true))
  end
end
-- State root and ancestors are validated without repairing user permissions.
local native_stdpath = vim.fn.stdpath
local insecure_root = sandbox .. "/insecure-state"
mkdir(insecure_root)
assert(uv.fs_chmod(insecure_root, 493))
local function reject_state(path, expected)
  vim.fn.stdpath = function(kind)
    if kind == "state" then return path end
    return native_stdpath(kind)
  end
  key("p")
  answer(calls[#calls], context)
  vim.fn.stdpath = native_stdpath
  contains(expected)
  contains("Full comment")
  eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
end
reject_state(insecure_root, "private directory")
eq(uv.fs_stat(insecure_root).mode % 512, 493)
local alias_state = sandbox .. "/alias-state"
assert(uv.fs_symlink(native_stdpath("state"), alias_state, { dir = true }))
reject_state(alias_state, "must not be a symlink")
local insecure_parent = sandbox .. "/insecure-parent"
mkdir(insecure_parent .. "/state")
assert(uv.fs_chmod(insecure_parent, 511))
reject_state(insecure_parent .. "/state", "untrusted ancestor")
eq(uv.fs_stat(insecure_parent).mode % 512, 511)
assert(uv.fs_chmod(insecure_parent, 448))
eq(table.concat(vim.fn.readfile(snapshots[1]), "\n"), first_bytes)
-- Publication failure leaves the readable context intact and cleans staging.
local real_link = uv.fs_link
uv.fs_link = function() return nil, "injected publication failure" end
key("p")
answer(calls[#calls], context)
uv.fs_link = real_link
contains("injected publication failure")
contains("Full comment")
eq(#vim.fn.glob(directory .. "/.*.pending", false, true), 0)
-- An existing final name is never replaced, even on a publication collision.
uv.fs_link = function(pending) return real_link(pending, snapshots[1]) end
key("p")
answer(calls[#calls], context)
uv.fs_link = real_link
contains("Error:")
eq(table.concat(vim.fn.readfile(snapshots[1]), "\n"), first_bytes)
eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
eq(#vim.fn.glob(directory .. "/.*.pending", false, true), 0)
-- Existing unsafe directories are rejected without altering their permissions.
assert(uv.fs_chmod(directory, 493))
key("p")
answer(calls[#calls], context)
contains("private directory")
eq(uv.fs_stat(directory).mode % 512, 493)
assert(uv.fs_chmod(directory, 448))
eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
-- Malformed/protocol failures remain visible without losing current context.
key("r")
calls[#calls].callback({ code = 1, stdout = "not json" })
flush()
contains("invalid access response")
contains("Full comment")
-- Narrow windows retain wrapped controls and complete underlying text.
vim.o.columns = 35
for _, label in ipairs({ "Search", "Refresh", "Next", "Back", "Prepare", "Close" }) do
  contains("[" .. label .. "]")
end
eq(vim.wo.wrap, true)
-- Close while a request is pending: no late save, redraw, or reopened tab.
key("p")
local closing = calls[#calls]
key("q")
eq(closing.killed, 15)
eq(#vim.api.nvim_list_tabpages(), original_tabs)
answer(closing, context)
eq(vim.api.nvim_buf_is_valid(panel), false)
eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
-- A pending native input callback also cannot reopen a closed panel.
file(root .. "/file")
jira.open()
answer(calls[#calls], page)
local old_input = vim.ui.input
local pending_input
vim.ui.input = function(_, callback) pending_input = callback end
key("/")
key("q")
count = #calls
pending_input("project = DEMO ORDER BY key ASC")
flush()
eq(#calls, count)
eq(#vim.api.nvim_list_tabpages(), original_tabs)
vim.ui.input = old_input
-- Same issue key under another source gets distinct, bound snapshot metadata.
file(root .. "/file")
jira.open()
eq(calls[#calls].options.env.TESSERA_JIRA_SOURCE_ID, "jira-other")
eq(calls[#calls].options.env.TESSERA_JIRA_FIXTURE_DIR, nil)
eq(calls[#calls].options.env.TESSERA_JIRA_MSKMAC, nil)
answer(calls[#calls], page)
row("DEMO-2")
key("p")
answer(calls[#calls], context, "jira-work")
contains("source identity mismatch")
eq(#vim.fn.glob(directory .. "/*.json", false, true), 2)
key("p")
answer(calls[#calls], context)
snapshots = vim.fn.glob(directory .. "/*.json", false, true)
eq(#snapshots, 3)
local sources = {}
for _, path in ipairs(snapshots) do
  sources[vim.json.decode(table.concat(vim.fn.readfile(path), "\n")).source_id] = true
end
eq(sources, { ["jira-work"] = true, ["jira-other"] = true })
-- External tab close also invalidates callbacks.
key("r")
local external = calls[#calls]
vim.cmd("tabclose")
answer(external, { issue = demo2 })
eq(#vim.api.nvim_list_tabpages(), original_tabs)
eq(external.killed, 15)
eq(vim.o.mouse, original_mouse)
-- Process-spawn and structured access failures surface in the panel.
file(root .. "/file")
local system = vim.system
vim.system = function() error("injected spawn failure") end
jira.open()
contains("injected spawn failure")
vim.system = system
key("r")
calls[#calls].callback({
  code = 1,
  stdout = vim.json.encode({
    schema_version = 1, source_id = "jira-other", ok = false,
    error = { kind = "transport", message = "fixture read failed" },
  }),
})
flush()
contains("fixture read failed")
key("q")
-- Closing remains safe if the user already closed every other tab.
file(root .. "/file")
jira.open()
answer(calls[#calls], page)
local last_panel = vim.api.nvim_get_current_buf()
vim.cmd("tabonly")
control("Close")
eq(vim.api.nvim_buf_is_valid(last_panel), false)
eq(#vim.api.nvim_list_tabpages(), 1)
-- No-file buffers resolve cwd; a named file never falls back to cwd.
jira.setup({ profiles = options.profiles, projects = { [other] = "other" } })
file(root .. "/unconfigured")
eq(require("tessera_jira.config").resolve(), nil)
vim.cmd("enew")
eq(require("tessera_jira.config").resolve().root, uv.fs_realpath(other))
print("PASS: isolated Jira UI, navigation, mouse, cancellation, project/source isolation and snapshots")
vim.cmd("qa!")
