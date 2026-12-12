local root = assert(vim.env.TESSERA_DEMO_ROOT)
for _, path in ipairs({ 'tessera-ui-core', 'tessera-nvim-presentation',
  'tessera-jira/nvim', 'tessera-review/nvim', 'tessera-agent/nvim' }) do
  vim.opt.runtimepath:prepend(root .. '/' .. path)
end
vim.g.tessera_host_options = { presentation = { enabled = true } }
vim.g.tessera_project_status = true
vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function()
  local jira = root .. '/tessera-jira'
  local review = root .. '/tessera-review'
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
  require('tessera_agent').setup({
    pln = wrapper, runtime = runtime, messages = false,
    issue = require('tessera_jira').current_issue, changes = AgentUI.diff,
  })
end })
