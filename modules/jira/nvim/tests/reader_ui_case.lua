local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
vim.env.NVIM_UI = "desktop"
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_JIRA_TEST_PLUGIN))
vim.cmd("runtime plugin/tessera_jira.lua")
local jira = require("tessera_jira")
local root = sandbox .. "/reader/team"
local other = sandbox .. "/reader-other/team"
vim.fn.mkdir(root, "p", 448)
vim.fn.mkdir(other, "p", 448)
root = vim.uv.fs_realpath(root)
other = vim.uv.fs_realpath(other)
local calls = {}
vim.system = function(argv, options, callback)
  local call = { argv = argv, request = vim.json.decode(options.stdin), options = options, callback = callback }
  calls[#calls + 1] = call
  return { kill = function() call.killed = true end }
end
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local function flush() vim.wait(20, function() return false end) end
local function lines() return vim.api.nvim_buf_get_lines(0, 0, -1, false) end
local function contents() return table.concat(lines(), "\n") end
local function key(value)
  -- Avoid synchronous feedkeys reentry from a -l driver while rendering marks.
  -- Actual input is exercised through a separate attached-UI RPC client.
  assert(vim.fn.maparg(value, "n", false, true).callback)()
end
local function locate(value)
  for row, line in ipairs(lines()) do
    local col = line:find(value, 1, true)
    if col then return row, col end
  end
  error("Not rendered: " .. value .. "\n" .. contents())
end
local chrome = dofile(vim.env.TESSERA_JIRA_TEST_PLUGIN .. "/tests/chrome_helper.lua")
local control = chrome.control
local function answer(data)
  local call = calls[#calls]
  call.callback({ code = 0, stdout = vim.json.encode({
    schema_version = 1, source_id = call.options.env.TESSERA_JIRA_SOURCE_ID, ok = true, data = data,
  }) })
  flush()
end
local filetype_seen = false
vim.api.nvim_create_autocmd("FileType", {
  pattern = "tessera_jira",
  callback = function(event)
    assert(vim.b[event.buf].tessera_panel == true, "Panel flag must precede FileType")
    assert(vim.api.nvim_buf_get_name(event.buf):match("/Jira$"))
    filetype_seen = true
  end,
})
jira.setup({
  profiles = { work = {
    command = { "fake-access" }, source_id = "jira-source-east",
    jql = "project = DEMO ORDER BY key ASC",
  }, other = { command = { "other-access" }, source_id = "jira-source-west" } },
  projects = { [root] = "work", [other] = "other" },
})
vim.o.columns = 120
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
local tabs = #vim.api.nvim_list_tabpages()
vim.cmd("Jira")
assert(filetype_seen)
local panel, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
eq(vim.b[panel].tessera_panel, true)
eq(vim.bo[panel].buftype, "nofile")
eq(vim.bo[panel].filetype, "tessera_jira")
eq(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(panel), ":t"), "Jira")
eq(vim.api.nvim_win_get_config(win).relative, "")
local summary = "Investigate 日本語 Ελληνικά 🙂 — " .. string.rep("LongUnbrokenTitle", 8)
local first = { key = "DEMO-1", fields = {
  summary = summary, status = { name = "In progress" }, issuetype = { name = "Story" },
  description = "First paragraph\n\nSecond paragraph with 原文 preserved.\n\n"
    .. "JQL: project = DEMO ORDER BY key ASC\nOriginal body remains here.",
  created = "2026-01-01T10:00:00Z", updated = "2026-02-01T11:00:00Z",
} }
local second = { key = "DEMO-2", fields = {
  summary = "Second independent card", status = { name = "Open" }, issuetype = { name = "Task" },
} }
answer({ issues = { first, second }, start_at = 0, total = 2, next_start_at = vim.NIL })
assert(contents():find("Jira · team", 1, true))
assert(contents():find("Source: jira-source-east", 1, true))
assert(contents():find("Page 1 · Issues 1–2 of 2", 1, true))
assert(not contents():find(root, 1, true))
assert(not contents():find("JQL:", 1, true))
assert(not contents():find("Keys:", 1, true))
assert(not contents():find("[Details]", 1, true))
assert(chrome.has("[Details]") and chrome.has("[Next]"))
local count = #calls
control("Next")
key("n")
eq(#calls, count)
local key_row = locate("DEMO-1")
local title_row = locate(summary)
local second_row = locate("DEMO-2")
assert(title_row > key_row and second_row > title_row + 1, "Cards need whitespace separation")
eq(lines()[title_row], "  " .. summary)
eq(vim.wo[win].wrap, true)
eq(vim.wo[win].breakindent, true)
eq(vim.wo[win].linebreak, true)
eq(vim.wo[win].cursorline, false)
local namespace = vim.api.nvim_get_namespaces().tessera_jira
local marks = vim.api.nvim_buf_get_extmarks(panel, namespace, 0, -1, { details = true })
local highlighted = {}
for _, mark in ipairs(marks) do highlighted[mark[4].hl_group] = true end
assert(highlighted.TesseraJiraKey and highlighted.TesseraJiraStatus and highlighted.TesseraJiraType)
eq(vim.api.nvim_get_hl(0, { name = "TesseraJiraKey", link = true }).link, "Identifier")
-- A genuine split narrower than the editor verifies window-width reflow.
vim.cmd("vsplit")
local sibling = vim.api.nvim_get_current_win()
vim.api.nvim_win_set_buf(sibling, vim.api.nvim_create_buf(false, true))
vim.api.nvim_set_current_win(win)
local function resize(width)
  vim.api.nvim_win_set_width(win, width)
  vim.api.nvim_exec_autocmds("WinResized", {})
  vim.cmd("redraw")
  flush()
  eq(vim.api.nvim_win_get_width(win), width)
  eq(vim.api.nvim_get_current_win(), win)
  eq(vim.api.nvim_win_get_buf(win), panel)
end
resize(35)
assert(vim.o.columns > 35)
local fixed = vim.b[panel].tessera_jira_chrome
assert(fixed.buf ~= panel and fixed.win ~= win)
assert(vim.api.nvim_win_get_height(fixed.win) <= 2)
for _, label in ipairs({ "Search", "Refresh", "Next", "Back", "Prepare", "Close", "Details" }) do
  assert(chrome.has("[" .. label .. "]"))
end
count = #calls
control("Next") -- A disabled control on a later row remains inert.
eq(#calls, count)
control("Details")
assert(contents():find("Panel details", 1, true))
assert(contents():find("Project: " .. root, 1, true))
assert(contents():find("JQL: project = DEMO ORDER BY key ASC", 1, true))
assert(contents():find("Keys:", 1, true))
control("Details")
-- Keep the exact reading byte position in a multilingual wrapped title.
title_row = locate(summary)
local column = #"  Investigate 日本語 "
vim.api.nvim_win_set_cursor(win, { title_row, column })
resize(45)
eq(lines()[vim.api.nvim_win_get_cursor(win)[1]], "  " .. summary)
eq(vim.api.nvim_win_get_cursor(win)[2], column)
key("?")
eq(lines()[vim.api.nvim_win_get_cursor(win)[1]], "  " .. summary)
eq(vim.api.nvim_win_get_cursor(win)[2], column)
key("?")
eq(lines()[vim.api.nvim_win_get_cursor(win)[1]], "  " .. summary)
resize(35)
eq(lines()[vim.api.nvim_win_get_cursor(win)[1]], "  " .. summary)
eq(#calls, count)
-- Native mouse mappings receive byte columns on any wrapped card row.
local native_mouse = vim.fn.getmousepos
local mouse = { winid = win, line = locate(summary), column = column + 1 }
vim.fn.getmousepos = function() return vim.deepcopy(mouse) end
local function mapped(lhs) return assert(vim.fn.maparg(lhs, "n", false, true).callback)() end
control("Details")
assert(contents():find("Panel details", 1, true))
control("Details")
assert(not contents():find("Panel details", 1, true))
mouse = { winid = win, line = locate(summary), column = column + 1 }
mapped("<LeftMouse>")
mapped("<LeftDrag>")
mapped("<LeftRelease>")
flush()
eq(#calls, count)
mapped("<LeftMouse>")
mapped("<LeftRelease>")
flush()
eq(#calls, count + 1)
eq(calls[#calls].request.key, "DEMO-1")
answer({ issue = first })
assert(contents():find("Description:", 1, true))
assert(contents():find("Created: 2026-01-01T10:00:00Z", 1, true))
assert(contents():find("  First paragraph\n\n  Second paragraph with 原文 preserved.", 1, true))
local repeated_row = locate("JQL: project = DEMO ORDER BY key ASC")
vim.api.nvim_win_set_cursor(win, { repeated_row, 4 })
key("?")
eq(lines()[vim.api.nvim_win_get_cursor(win)[1] + 1], "  Original body remains here.")
key("?")
eq(lines()[vim.api.nvim_win_get_cursor(win)[1] + 1], "  Original body remains here.")
resize(70)
key("?")
key("b")
eq(lines()[vim.api.nvim_win_get_cursor(win)[1]], "  " .. summary)
eq(vim.api.nvim_win_get_cursor(win)[2], column)
-- A press begun before layout changes must not activate the new row occupant.
count = #calls
mouse = { winid = win, line = locate(summary), column = column + 1 }
mapped("<LeftMouse>")
resize(35)
mapped("<LeftRelease>")
flush()
eq(#calls, count)
vim.fn.getmousepos = native_mouse
-- The Refresh control can live on any row; normal Enter mapping still works.
control("Refresh")
eq(calls[#calls].request.operation, "search")
eq(calls[#calls].request.jql, "project = DEMO ORDER BY key ASC")
answer({ issues = { first, second }, start_at = 0, total = 2, next_start_at = vim.NIL })
key("q")
eq(vim.api.nvim_buf_is_valid(panel), false)
eq(#vim.api.nvim_list_tabpages(), tabs)
-- Same basename remains disambiguated by a complete, visible source identity.
vim.cmd("edit " .. vim.fn.fnameescape(other .. "/file"))
vim.cmd("Jira")
answer({ issues = {}, start_at = 0, total = 0, next_start_at = vim.NIL })
assert(contents():find("Jira · team", 1, true))
assert(contents():find("Source: jira-source-west", 1, true))
assert(not contents():find("jira-source-east", 1, true))
key("q")
-- Repeated panels share one resize listener; closing never mutates its event list.
local listeners = #vim.api.nvim_get_autocmds({ event = "WinResized" })
for _ = 1, 8 do
  vim.cmd("Jira")
  answer({ issues = {}, start_at = 0, total = 0, next_start_at = vim.NIL })
  local reopened = vim.api.nvim_get_current_win()
  vim.cmd("vsplit")
  vim.api.nvim_win_set_buf(0, vim.api.nvim_create_buf(false, true))
  vim.api.nvim_set_current_win(reopened)
  vim.api.nvim_win_set_width(reopened, 35)
  vim.api.nvim_exec_autocmds("WinResized", {})
  flush()
  key("?")
  key("q")
  flush()
  eq(#vim.api.nvim_list_tabpages(), tabs)
  eq(#vim.api.nvim_get_autocmds({ event = "WinResized" }), listeners)
end
-- Comments are a transient view. Leaving during refresh must not replace
-- the retained issue, move its cursor or create a local snapshot.
vim.g.tessera_task_navigation = true
vim.env.NVIM_UI = "mobile"
vim.cmd("Jira")
answer({ issues = { first }, start_at = 0, total = 1 })
vim.api.nvim_win_set_cursor(0, { locate("DEMO-1"), 2 })
key("<CR>")
answer({ issue = first })
assert(not contents():find("Created:", 1, true))
local anchor = locate("First paragraph")
vim.api.nvim_win_set_cursor(0, { anchor, 3 })
local function snapshots()
  return vim.fn.glob(vim.fn.stdpath("state") .. "/tessera/jira/contexts/**/*", false, true)
end
local before = snapshots()
control("Comments")
eq(calls[#calls].request.operation, "context")
local context = { issue = first, comments = { { body = "Read only comment" } },
  coverage = { issue = true, comments = "complete", started_at = 1, finished_at = 2 } }
answer(context)
assert(contents():find("Read only comment", 1, true))
key("r")
key("b")
assert(calls[#calls].killed)
answer(context)
eq(vim.api.nvim_win_get_cursor(0), { anchor, 3 })
assert(not contents():find("Read only comment", 1, true))
eq(snapshots(), before)
key("q")
return true
