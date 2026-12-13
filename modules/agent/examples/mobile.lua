local root = assert(vim.env.TESSERA_DEMO_ROOT)
for _, path in ipairs({ 'shared/ui-core', 'shared/nvim-presentation',
  'modules/jira/nvim', 'modules/review/nvim', 'modules/agent/nvim' }) do
  vim.opt.runtimepath:prepend(root .. '/' .. path)
end
vim.g.tessera_host_options = { presentation = { enabled = true } }
vim.g.tessera_project_status = true
vim.g.tessera_task_navigation = true
vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function()
  local jira = root .. '/modules/jira'
  local review = root .. '/modules/review'
  local wrapper = review .. '/bin/pln'
  local runtime = review .. '/target/debug/tessera-review'
  require('tessera_jira').setup({
    presentation = { enabled = true },
    profiles = { demo = {
      source_id = 'demo', jql = 'project = DEMO ORDER BY key ASC',
      command = { jira .. '/access/target/debug/tessera-jira-access' },
      env = { TESSERA_JIRA_FIXTURE_DIR = jira .. '/fixtures/demo' },
      project_handoff = true,
      handoff = { command = { jira .. '/handoff/target/debug/tessera-jira-handoff' } },
    } },
    projects = { [vim.uv.cwd()] = 'demo' },
  })
  require('tessera_review').setup({
    notes = true, last_turn = true, presentation = { enabled = true },
    source = require('comparison_source').adapter(), pln = wrapper, runtime = runtime,
  })
  local activity = dofile(root .. '/modules/agent/examples/phone.lua')(vim.uv.cwd())
  require('tessera_agent').setup({
    activity = activity,
    pln = wrapper, runtime = runtime, messages = false,
    issue = require('tessera_jira').current_issue, changes = AgentUI.diff,
  })
end })
