local root = assert(vim.env.TESSERA_JIRA_DEMO_ROOT)
local project = assert(vim.env.TESSERA_JIRA_DEMO_PROJECT)
vim.opt.runtimepath:prepend(assert(vim.env.TESSERA_UI_CORE))
vim.opt.runtimepath:prepend(root .. "/nvim")
vim.cmd("runtime plugin/tessera_jira.lua")
-- This option belongs only to the explicitly launched clean demo instance.
vim.opt.mouse = "a"
vim.cmd.cd(vim.fn.fnameescape(project))
local options = {
  profiles = {
    demo = {
      source_id = "demo",
      command = { assert(vim.env.TESSERA_JIRA_DEMO_BINARY) },
      env = { TESSERA_JIRA_FIXTURE_DIR = root .. "/fixtures/demo" },
      jql = "project = DEMO ORDER BY key ASC",
    },
  },
  projects = { [project] = "demo" },
}
if vim.env.TESSERA_JIRA_DEMO_HANDOFF then
  options.profiles.demo.project_handoff = true
  options.profiles.demo.handoff = {
    command = { vim.env.TESSERA_JIRA_DEMO_HANDOFF },
    env = {},
  }
end
require("tessera_jira").setup(options)
vim.cmd("Jira")
