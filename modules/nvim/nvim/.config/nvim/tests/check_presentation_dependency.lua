-- Host activation contract; no plugin installation or implicit path discovery.
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local api = vim.api
local before = { wins = api.nvim_list_wins(), bufs = api.nvim_list_bufs(),
  autocmds = api.nvim_get_autocmds({}) }
local host = require('presentation')
assert(vim.deep_equal(before, { wins = api.nvim_list_wins(), bufs = api.nvim_list_bufs(),
  autocmds = api.nvim_get_autocmds({}) }), 'require allocated native resources')
local calls = 0
package.preload.tessera_nvim_presentation = function() calls = calls + 1; error('fixture missing') end
assert(host.configure(nil) and not host.enabled() and calls == 0)
local ok, why = host.configure({ enabled = true })
assert(not ok and why:find('missing or incompatible', 1, true) and not host.enabled())
local function candidate()
  return { api_version = 1, setup = function() error('preflight invoked setup') end,
    fit = function()end, button = function()end, compact = function()end, highlights = function()end,
    native = { byte_span = function()end } }
end
for _, name in ipairs({ 'api_version', 'setup', 'fit', 'button', 'compact', 'highlights', 'native' }) do
  local kit = candidate(); kit[name] = nil
  package.loaded.tessera_nvim_presentation = kit
  ok, why = host.configure({ enabled = true })
  assert(not ok and why:find('missing or incompatible', 1, true) and not host.enabled())
end
local kit = candidate(); kit.native.byte_span = false
package.loaded.tessera_nvim_presentation = kit
assert(not host.configure({ enabled = true }))
assert(vim.deep_equal(before, { wins = api.nvim_list_wins(), bufs = api.nvim_list_bufs(),
  autocmds = api.nvim_get_autocmds({}) }), 'failed preflight allocated native resources')
-- Plain native editing and source/browser module access remain independent.
api.nvim_buf_set_lines(0, 0, -1, false, { 'plain editor remains writable' })
assert(type(require('comparison_source').adapter().snapshot) == 'function')
package.loaded.tessera_nvim_presentation = nil
package.preload.tessera_nvim_presentation = nil
assert(vim.env.TESSERA_TEST_PRESENTATION, 'explicit kit fixture required')
vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_PRESENTATION)
assert(host.configure({ enabled = true }))
kit = require('tessera_nvim_presentation')
api.nvim_set_hl(0, 'TesseraUIAction', { fg = 0xabcdef })
kit.setup() -- another consumer shares the kit
assert(host.configure({ enabled = true }))
assert(#api.nvim_get_autocmds({ group = 'TesseraNvimPresentation', event = 'ColorScheme' }) == 1)
api.nvim_exec_autocmds('ColorScheme', {})
assert(api.nvim_get_hl(0, { name = 'TesseraUIAction', link = false }).fg == 0xabcdef)
assert(vim.deep_equal(host.highlights({ active = true, focused = true }),
  { 'TesseraUIAction', 'TesseraUIActive', 'TesseraUIFocus' }))
assert(vim.deep_equal(host.button('Example', 12), kit.button('Example', 12)))
assert(host.configure({ enabled = false }) and not host.enabled())
assert(not pcall(host.button, 'Example', 12), 'disabled wrapper retained a renderer fallback')
assert(kit.button('Other consumer', 20)[2]:find('Other consumer', 1, true))
print('PASS explicit host kit selection, full preflight/no allocations, delegation, shared setup and user overrides')
