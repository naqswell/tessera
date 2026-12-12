local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local stderr = {}
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n" }, {
  rpc = true, on_stderr = function(_, data) vim.list_extend(stderr, data) end,
})
assert(child > 0)
local pid = vim.fn.jobpid(child)
local timer = vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(pid, 15) end)
local ok, err = pcall(function()
  vim.rpcrequest(child, "nvim_ui_attach", 80, 30, { rgb = true })
  assert(vim.rpcrequest(child, "nvim_exec_lua", "return dofile(...)", { plugin .. "/tests/registration_case.lua" }))
end)
pcall(vim.rpcnotify, child, "nvim_command", "qa!")
if vim.fn.jobwait({ child }, 1000)[1] == -1 then pcall(vim.fn.jobstop, child) end
timer:stop(); timer:close()
if not ok then error(tostring(err) .. "\n" .. table.concat(stderr, "\n")) end
print("PASS: module registration, frozen source contexts, cached policy, both load orders and transactional chrome handoff")
vim.cmd("qa!")
