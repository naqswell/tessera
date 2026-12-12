-- Explicit presentation selection: missing/incompatible API 1 fails only the
-- presentation capability; no reader window, process or fallback chrome.
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local kit_path = assert(vim.env.TESSERA_TEST_PRESENTATION,
  'Set TESSERA_TEST_PRESENTATION to the selected API 1 presentation checkout')
dofile(dir .. '/select_core.lua')
local plugin = require('tessera_review')
local panel = require('tessera_review.panel')
local presentation = require('tessera_review.presentation')
vim.opt.runtimepath:prepend(kit_path)
local real = require('tessera_nvim_presentation')
package.loaded.tessera_nvim_presentation = nil
local notifications, processes = {}, 0
vim.notify = function(message) notifications[#notifications + 1] = message end
vim.system = function() processes = processes + 1; error('presentation gate started work') end
local function configure()
  plugin.setup({ presentation = { enabled = true } })
end
for _, candidate in ipairs({ false, { api_version = 2, setup = function() end } }) do
  package.loaded.tessera_nvim_presentation = nil
  package.preload.tessera_nvim_presentation = function()
    if not candidate then error('fixture presentation absent') end
    return candidate
  end
  configure()
  assert(presentation.selected and presentation.kit == nil)
  assert(not presentation.available())
  local wins = #vim.api.nvim_list_wins()
  assert(not panel.open({ id = 'gate', label = 'Gate', lines = { 'content' } }))
  assert(#vim.api.nvim_list_wins() == wins and not next(panel.readers))
  assert(processes == 0)
  assert(notifications[#notifications]:find('presentation', 1, true))
  plugin.teardown()
end
package.loaded.tessera_nvim_presentation = nil
package.preload.tessera_nvim_presentation = nil
configure()
assert(presentation.available() and presentation.kit ~= nil)
local reader = assert(panel.open({ id = 'recovered', label = 'Recovered', lines = { 'content' } }))
assert(reader.kit_chrome ~= nil and reader.chrome_win ~= nil)
reader:close()
plugin.teardown()
print('PASS: missing/incompatible presentation opens no reader or process; explicit recovery uses the shared kit')