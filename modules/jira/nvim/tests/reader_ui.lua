-- Run the layout assertions after normal editor/UI initialization rather than
-- reentering redraw/teardown from a headless -l main chunk.
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local stderr = {}
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n" }, {
  rpc = true,
  on_stderr = function(_, data) vim.list_extend(stderr, data) end,
})
assert(child > 0)
local pid = vim.fn.jobpid(child)
local timer = vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(pid, 15) end)
local ok, err = pcall(function()
  vim.rpcrequest(child, "nvim_ui_attach", 120, 45, { rgb = true })
  assert(vim.rpcrequest(child, "nvim_exec_lua", "return dofile(...)", { plugin .. "/tests/reader_ui_case.lua" }))
end)
pcall(vim.rpcnotify, child, "nvim_command", "qa!")
if vim.fn.jobwait({ child }, 1000)[1] == -1 then
  pcall(vim.fn.jobstop, child)
  vim.fn.jobwait({ child }, 1000)
end
timer:stop()
timer:close()
if not ok then error(tostring(err) .. "\n" .. table.concat(stderr, "\n")) end
print("PASS: native reader layout, 35-column window reflow, card hit testing, Details, highlights and reading position")
vim.cmd("qa!")
