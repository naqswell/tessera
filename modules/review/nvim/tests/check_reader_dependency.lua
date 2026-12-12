local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local plugin = require('tessera_review')
local core = require('tessera_review.ui_core')
local panel = require('tessera_review.panel')
local notifications, processes = 0, 0
vim.notify = function() notifications = notifications + 1 end
vim.system = function() processes = processes + 1; error('missing dependency started work') end
local presentation
_G.AgentLayout = {
  capture_context = function() return nil end,
  context_valid = function() return false end,
  register_module = function()
    return { update = function(_, value) presentation = value; return true end, dispose = function() end }
  end,
}
for _, candidate in ipairs({ false, { API_VERSION = 2, new = function() end },
  { API_VERSION = 1, new = function() return {} end } }) do
  package.loaded.tessera_ui_core = nil
  package.preload.tessera_ui_core = function()
    if not candidate then error('explicitly unavailable') end
    return candidate
  end
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  plugin.setup({ notes = true, last_turn = true, source = {
    snapshot = function() processes = processes + 1; error('missing core captured comparison') end,
  } })
  assert(not core.available())
  assert(#presentation.actions == 6)
  assert(vim.iter(presentation.actions):any(function(a) return a.id == 'hub' end))
  for _, action in ipairs(presentation.actions) do
    assert(not action.enabled)
    if action.id == 'inbox' then assert(action.unavailable_reason ~= core.diagnostic)
    else assert(action.unavailable_reason == core.diagnostic) end
  end
  local wins = #vim.api.nvim_list_wins()
  assert(not panel.open({ id = 'test', label = 'test' }))
  plugin.open()
  plugin.choose_comparison()
  require('tessera_review.review_notes').compose()
  require('tessera_review.review_notes').list()
  require('tessera_review.last_turn').open_latest()
  require('tessera_review.last_turn').history()
  assert(#vim.api.nvim_list_wins() == wins and not next(panel.readers))
  assert(processes == 0)
  plugin.teardown()
end
assert(notifications > 0)
print('PASS: missing/incompatible core disables dependent contributions/readers before native work')
