local api = vim.api
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local root = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX) .. "/registration"
local other = root .. "-other"
vim.fn.mkdir(root .. "/disabled", "p", 448)
vim.fn.mkdir(other, "p", 448)
root, other = vim.uv.fs_realpath(root), vim.uv.fs_realpath(other)
vim.opt.runtimepath:prepend(plugin)
local create_host = dofile(plugin .. "/tests/registration_host.lua")
local calls = {}
vim.notify = function() end
vim.ui.input = function(_, callback) callback(nil) end
vim.system = function(argv, options, callback)
  calls[#calls + 1] = { argv = argv, options = options, callback = callback }
  local call = calls[#calls]
  return { kill = function() call.killed = true end }
end
local function settle() vim.wait(30, function() return false end) end
local function answer(call)
  call.callback({ code = 0, stdout = vim.json.encode({
    schema_version = 1, source_id = call.options.env.TESSERA_JIRA_SOURCE_ID, ok = true,
    data = { issues = { { key = "DEMO-1", fields = { summary = "Frozen 原文 title" } } }, start_at = 0 },
  }) })
  settle()
end
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local options = { profiles = {
  work = { source_id = "registered-work", command = { "./access" } },
  other = { source_id = "registered-other", command = { "other-access" } },
}, projects = { [root] = "work", [root .. "/disabled"] = false, [other] = "other" } }
local function ready()
  api.nvim_exec_autocmds("User", { pattern = "TesseraHostReady", data = { version = 1 } })
  settle()
end
local function content() return api.nvim_get_current_win(), api.nvim_get_current_buf() end
local function chrome_count(tab)
  local n = 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if vim.w[win].tessera_panel_role == "chrome" then n = n + 1 end
  end
  return n
end
-- Host first, command collision preservation, one registration and cached policy.
local host = create_host()
AgentLayout = host.api
api.nvim_create_user_command("Jira", function() vim.g.user_jira_calls = (vim.g.user_jira_calls or 0) + 1 end, {})
vim.cmd("runtime plugin/tessera_jira.lua")
local jira = require("tessera_jira")
eq(host.registrations, 1)
eq(#host.live.value.actions, 0)
jira.setup(options)
vim.cmd("Jira")
eq(vim.g.user_jira_calls, 1)
eq(#calls, 0)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
local source_win, source_buf = content()
local context = host.api.capture_context(source_win)
local realpath, stat, lstat, environ = vim.uv.fs_realpath, vim.uv.fs_stat, vim.uv.fs_lstat, vim.fn.environ
local function prohibited() error("refresh probed source/configuration") end
vim.uv.fs_realpath, vim.uv.fs_stat, vim.uv.fs_lstat, vim.fn.environ = prohibited, prohibited, prohibited, prohibited
local menu = host.begin(context)
vim.uv.fs_realpath, vim.uv.fs_stat, vim.uv.fs_lstat, vim.fn.environ = realpath, stat, lstat, environ
eq(#menu.value.entries, 1)
eq(menu.value.entries[1].surfaces, { "activity", "general", "context" })
assert(menu.value.actions[1].enabled)
eq(#calls, 0)
assert(not pcall(function() context.cursor[1] = 40 end))
assert(not host.api.context_valid({ version = 1, win = source_win, buf = source_buf }))
jira.open({ version = 1, win = source_win, buf = source_buf })
eq(#calls, 0)
-- Changing the source after menu capture must reject, never resolve current focus.
api.nvim_buf_set_name(source_buf, root .. "/renamed")
assert(not host.dispatch(menu))
eq(#calls, 0)
context = host.api.capture_context(source_win)
menu = host.begin(context)
vim.cmd("tabnew " .. vim.fn.fnameescape(other .. "/unrelated"))
local unrelated_tab = api.nvim_get_current_tabpage()
-- Exercise the context-taking module callback while focus is still elsewhere;
-- restoring focus must not be the thing that makes source routing correct.
menu.value.actions[1].run(context)
answer(calls[#calls])
eq(calls[#calls].options.cwd, root)
eq(calls[#calls].options.env.TESSERA_JIRA_SOURCE_ID, "registered-work")
eq(calls[#calls].argv[1], root .. "/access")
eq(host.last_spec.origin.win, source_win)
local panel_win, panel_buf = content()
local panel_tab = api.nvim_get_current_tabpage()
eq(chrome_count(panel_tab), 1)
local count = #calls
local panel_context = host.api.capture_context(panel_win)
assert(host.begin(panel_context).value.entries[1].selected)
api.nvim_set_current_win(source_win)
menu = host.begin(host.api.capture_context(source_win))
assert(host.dispatch(menu))
eq(api.nvim_get_current_win(), panel_win)
eq(#calls, count)
ready(); ready()
eq(host.registrations, 1)
eq(host.attaches, 1)
-- Teardown revokes callbacks and pending processes, keeping user aliases intact.
local obsolete_handle, obsolete_callback = host.live, menu.value.actions[1].run
jira.teardown()
assert(obsolete_handle.disposed)
eq(obsolete_handle:update(menu.value), false)
obsolete_callback(menu.context)
eq(#calls, count)
eq(api.nvim_buf_is_valid(panel_buf), false)
jira.start()
assert(host.live ~= obsolete_handle)
local replacement = host.live
obsolete_handle:dispose()
assert(host.live == replacement)
obsolete_callback(menu.context)
eq(#calls, count)
jira.teardown()
vim.cmd("Jira")
eq(vim.g.user_jira_calls, 2)
if api.nvim_tabpage_is_valid(unrelated_tab) then vim.cmd("tabclose " .. api.nvim_tabpage_get_number(unrelated_tab)) end
api.nvim_set_current_win(source_win)
-- Module first with an existing reader: hidden/chrome focus and menus defer.
AgentLayout = nil
options.profiles.work.handoff = { command = { "fake-handoff" } }
jira.setup(options)
vim.cmd("TesseraJira")
answer(calls[#calls])
panel_win, panel_buf = content()
panel_tab = api.nvim_get_current_tabpage()
local function respond(data)
  local call = calls[#calls]
  call.callback({ code = 0, stdout = vim.json.encode({
    schema_version = 1, source_id = "registered-work", ok = true, data = data,
  }) })
  settle()
end
for row, line in ipairs(api.nvim_buf_get_lines(panel_buf, 0, -1, false)) do
  if line:find("DEMO-1", 1, true) then api.nvim_win_set_cursor(panel_win, { row, 0 }); break end
end
vim.fn.maparg("p", "n", false, true).callback()
respond({ issue = { key = "DEMO-1", fields = { summary = "Frozen 原文 title" } }, comments = {},
  coverage = { issue = true, comments = "complete", started_at = 1, finished_at = 2 } })
local inputs = { root, "Exact instruction" }
vim.ui.input = function(_, callback) callback(table.remove(inputs, 1)) end
vim.fn.maparg("d", "n", false, true).callback()
respond({ status = "saved_local", draft_id = "registration-draft", draft_path = root .. "/local-draft.json",
  destination = root, message = "\t Exact 原文\n trailing spaces  \n" })
vim.ui.input = function(_, callback) callback(nil) end
local exact_lines = api.nvim_buf_get_lines(panel_buf, 0, -1, false)
assert(table.concat(exact_lines, "\n"):find("\t Exact 原文\n trailing spaces  \n", 1, true))
local standalone = vim.b[panel_buf].tessera_jira_chrome
eq(standalone.owner, "standalone")
api.nvim_win_set_cursor(panel_win, { 6, 4 })
local cursor = api.nvim_win_get_cursor(panel_win)
local source = calls[#calls].options.cwd
local old_control = vim.b[standalone.buf].tessera_jira_controls[1]
local pending_choice
vim.ui.select = function(items, _, callback)
  for _, item in ipairs(items) do
    if item.id == "search" then pending_choice = function() callback(item) end; return end
  end
  error("Missing Search action")
end
api.nvim_set_current_win(standalone.win)
for _, item in ipairs(vim.b[standalone.buf].tessera_jira_controls) do
  if item.id == "actions" then
    api.nvim_win_set_cursor(standalone.win, { item.row, item.column - 1 })
    vim.fn.maparg("<CR>", "n", false, true).callback()
  end
end
local late = create_host()
AgentLayout = late.api
api.nvim_exec_autocmds("User", { pattern = "TesseraHostReady", data = { version = 2 } })
eq(late.registrations, 0)
ready()
eq(late.registrations, 1)
eq(late.attaches, 0)
api.nvim_set_current_win(panel_win)
settle()
eq(late.attaches, 0) -- Menu is still active even with content focused.
local input_reply
vim.ui.input = function(_, callback) input_reply = callback end
pending_choice()
settle()
eq(late.attaches, 0) -- The selected Search prompt is still active.
assert(input_reply)
input_reply(nil)
vim.ui.input = function(_, callback) callback(nil) end
settle()
eq(late.attaches, 1)
eq(vim.b[panel_buf].tessera_jira_chrome.owner, "host")
eq(api.nvim_win_get_cursor(panel_win), cursor)
eq(api.nvim_get_current_win(), panel_win)
eq(calls[#calls].options.cwd, source)
eq(api.nvim_buf_get_lines(panel_buf, 0, -1, false), exact_lines)
eq(chrome_count(panel_tab), 1)
local after_transfer = #calls
pending_choice() -- Dead standalone callback cannot activate against host chrome.
settle()
eq(#calls, after_transfer)
eq(api.nvim_buf_is_valid(old_control.buf), false)
ready()
eq(late.attaches, 1)
jira.teardown()
-- Inject each transactional host failure; preserve source, content and one owner.
for _, failure in ipairs({ "registration", "decline", "attach", "update" }) do
  AgentLayout = nil
  api.nvim_set_current_win(source_win)
  jira.setup(options)
  vim.cmd("TesseraJira")
  answer(calls[#calls])
  panel_win, panel_buf = content()
  panel_tab = api.nvim_get_current_tabpage()
  api.nvim_win_set_cursor(panel_win, { 6, 3 })
  cursor = api.nvim_win_get_cursor(panel_win)
  local before = #calls
  local failing = create_host()
  failing.fail = failure
  AgentLayout = failing.api
  -- Hidden panel: registration succeeds, transfer does not change focus.
  api.nvim_set_current_win(source_win)
  ready()
  eq(failing.attaches, 0)
  eq(api.nvim_get_current_win(), source_win)
  api.nvim_set_current_win(panel_win)
  settle()
  local attempts = failure == "registration" and 0 or 1
  eq(failing.attaches, attempts)
  api.nvim_exec_autocmds("WinResized", {})
  settle()
  eq(failing.attaches, attempts) -- Rollback resize must not start a retry loop.
  eq(vim.b[panel_buf].tessera_jira_chrome.owner, "standalone")
  eq(chrome_count(panel_tab), 1)
  eq(api.nvim_win_get_cursor(panel_win), cursor)
  eq(#calls, before)
  eq(api.nvim_win_get_buf(panel_win), panel_buf)
  failing.fail = nil
  ready()
  eq(vim.b[panel_buf].tessera_jira_chrome.owner, "host")
  eq(chrome_count(panel_tab), 1)
  eq(api.nvim_win_get_cursor(panel_win), cursor)
  eq(#calls, before)
  jira.teardown()
end
-- Explicit false is absence; unknown uncached selected binding is disabled.
host = create_host(); AgentLayout = host.api
api.nvim_set_current_win(source_win)
jira.setup(options)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/disabled/file"))
eq(#host.begin(host.api.capture_context(source_win)).value.entries, 0)
vim.cmd("noautocmd edit " .. vim.fn.fnameescape(root .. "/uncached"))
local missing = host.begin(host.api.capture_context(source_win)).value
eq(#missing.entries, 1)
eq(missing.actions[1].enabled, false)
assert(missing.actions[1].unavailable_reason)
jira.teardown()
-- Late callbacks after teardown cannot reopen a disposed reader.
AgentLayout = nil
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
jira.setup(options)
vim.cmd("TesseraJira")
local pending = calls[#calls]
local retired_buf = api.nvim_get_current_buf()
jira.teardown()
assert(pending.killed)
answer(pending)
eq(api.nvim_buf_is_valid(retired_buf), false)
return true
