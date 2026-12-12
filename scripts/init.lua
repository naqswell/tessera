local root = assert(vim.env.TESSERA_BUNDLE)
local function enabled(name)
  return vim.fn.isdirectory(root .. '/' .. name) == 1
end
for _, name in ipairs({ 'ui-core', 'nvim-presentation', 'jira', 'review', 'agent' }) do
  if enabled(name) then vim.opt.runtimepath:prepend(root .. '/' .. name) end
end
local options = {}
if vim.fn.filereadable(vim.env.TESSERA_USER_CONFIG) == 1 then
  options = assert(dofile(vim.env.TESSERA_USER_CONFIG), 'local.lua must return a table')
end
vim.g.tessera_host_options = { presentation = { enabled = true } }
vim.g.tessera_project_status = true
vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function()
  local runtime = { pln = root .. '/bin/pln', runtime = root .. '/bin/tessera-review' }
  if enabled('jira') then
    require('tessera_jira').setup(vim.tbl_extend('force', {
      presentation = { enabled = true }, profiles = {}, projects = {},
    }, options.jira or {}))
  end
  if enabled('review') then
    require('tessera_review').setup(vim.tbl_extend('force', runtime, {
      notes = true, last_turn = true, presentation = { enabled = true },
      source = require('comparison_source').adapter(),
    }))
  end
  if enabled('agent') then
    require('tessera_agent').setup(vim.tbl_extend('force', runtime, {
      messages = options.messages == true, changes = AgentUI.diff,
      issue = enabled('jira') and require('tessera_jira').current_issue or nil,
      choose_agent = enabled('review') and require('tessera_review').choose_agent or nil,
    }))
  end
end })
dofile(root .. '/config/tessera/host.lua')
