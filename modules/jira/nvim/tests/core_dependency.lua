local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
vim.opt.runtimepath:prepend(plugin)
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_UI_CORE))
local real = require("tessera_ui_core")
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
local root = sandbox .. "/core-gate"
vim.fn.mkdir(root, "p", 448)
root = vim.uv.fs_realpath(root)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
local notices, calls = {}, 0
vim.notify = function(message) notices[#notices + 1] = message end
vim.system = function() calls = calls + 1; error("dependency gate launched a process") end
local host = dofile(plugin .. "/tests/registration_host.lua")()
AgentLayout = host.api
local function selected_core(value)
  package.loaded.tessera_ui_core = nil
  package.preload.tessera_ui_core = function()
    if not value then error("fixture core absent") end
    return value
  end
end
local function configure()
  require("tessera_jira").setup({ profiles = { fixture = { source_id = "gate", command = { "fake-access" } } },
    projects = { [root] = "fixture" } })
end
for _, value in ipairs({ false, { API_VERSION = 2, new = function() error("wrong core used") end } }) do
  selected_core(value)
  vim.cmd("runtime plugin/tessera_jira.lua")
  configure()
  local before = #vim.api.nvim_list_tabpages()
  local menu = host.begin(AgentLayout.capture_context(vim.api.nvim_get_current_win()))
  assert(#menu.value.actions == 1 and not menu.value.actions[1].enabled)
  assert(menu.value.actions[1].unavailable_reason:find("Tessera UI Core API 1", 1, true))
  assert(not host.dispatch(menu))
  vim.cmd("TesseraJira")
  assert(#vim.api.nvim_list_tabpages() == before and calls == 0)
  assert(notices[#notices]:find("Tessera UI Core API 1", 1, true))
  require("tessera_jira").teardown()
end
selected_core(real)
configure()
local menu = host.begin(AgentLayout.capture_context(vim.api.nvim_get_current_win()))
assert(menu.value.actions[1].enabled)
assert(calls == 0, "Restoring a dependency must not execute a reader")
require("tessera_jira").teardown()
print("PASS: missing/incompatible core disables registry actions and opens no reader/process; explicit core recovery is inert")
vim.cmd("qa!")
