-- Explicit shared presentation selection: missing/incompatible packages fail
-- only the presentation capability; no reader process or tab is created.
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local kit_path = assert(vim.env.TESSERA_TEST_PRESENTATION,
  "Set TESSERA_TEST_PRESENTATION to the selected API 1 presentation checkout")
vim.opt.runtimepath:prepend(plugin)
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_UI_CORE))
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
local root = sandbox .. "/presentation-gate"
vim.fn.mkdir(root, "p", 448)
root = vim.uv.fs_realpath(root)
vim.cmd("edit " .. vim.fn.fnameescape(root .. "/file"))
local notices, calls = {}, 0
vim.notify = function(message) notices[#notices + 1] = message end
vim.system = function() calls = calls + 1; error("presentation gate launched a process") end
local host = dofile(plugin .. "/tests/registration_host.lua")()
AgentLayout = host.api
local real = dofile(kit_path .. "/lua/tessera_nvim_presentation/init.lua")
local function selected(value)
  package.loaded.tessera_nvim_presentation = nil
  package.preload.tessera_nvim_presentation = function()
    if not value then error("fixture presentation absent") end
    return value
  end
end
local function configure()
  require("tessera_jira").setup({ presentation = { enabled = true },
    profiles = { fixture = { source_id = "gate", command = { "fake-access" } } },
    projects = { [root] = "fixture" } })
end
for _, value in ipairs({ false, { api_version = 2, setup = function() end } }) do
  selected(value)
  vim.cmd("runtime plugin/tessera_jira.lua")
  configure()
  local before = #vim.api.nvim_list_tabpages()
  local menu = host.begin(AgentLayout.capture_context(vim.api.nvim_get_current_win()))
  assert(#menu.value.actions == 1 and not menu.value.actions[1].enabled)
  assert(menu.value.actions[1].unavailable_reason:find("presentation", 1, true))
  assert(not host.dispatch(menu))
  vim.cmd("TesseraJira")
  assert(#vim.api.nvim_list_tabpages() == before and calls == 0)
  assert(notices[#notices]:find("presentation", 1, true))
  require("tessera_jira").teardown()
end
selected(real)
configure()
local menu = host.begin(AgentLayout.capture_context(vim.api.nvim_get_current_win()))
assert(menu.value.actions[1].enabled)
assert(calls == 0, "Restoring presentation must not execute a reader")
require("tessera_jira").teardown()
print("PASS: missing/incompatible presentation disables Jira activation without a process or tab; explicit recovery is inert")
vim.cmd("qa!")