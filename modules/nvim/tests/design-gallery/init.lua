-- Fixture bootstrap only: real components, copied assets, no package bootstrap.
vim.env.NVIM_UI = 'desktop'
_G.GalleryErrors = dofile(vim.env.TESSERA_GALLERY_HARNESS .. '/errors.lua')
GalleryErrors.install()
-- ext_messages observation defaults cmdheight to zero; preserve the host's
-- explicit one-row command-line reservation rather than changing its budget.
vim.opt.cmdheight = 1
vim.opt.runtimepath:prepend(vim.fn.stdpath('config'))
vim.opt.packpath:prepend(vim.fn.stdpath('data') .. '/site')
if vim.env.TESSERA_GALLERY_UI_CORE then
  vim.opt.runtimepath:prepend(vim.env.TESSERA_GALLERY_UI_CORE)
end
if vim.env.TESSERA_GALLERY_REVIEW then
  vim.opt.runtimepath:prepend(vim.env.TESSERA_GALLERY_REVIEW)
end
for _, path in ipairs(vim.fn.glob(vim.fn.stdpath('data') .. '/site/pack/core/opt/*', false, true)) do
  vim.opt.runtimepath:append(path)
end
dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')
local function blocked() error('DEMO offline fixture: external process/network operation blocked') end
vim.system = blocked
vim.fn.system = blocked
vim.fn.systemlist = blocked
vim.fn.jobstart = blocked
vim.fn.termopen = blocked
vim.uv.spawn = blocked
vim.uv.tcp_connect = blocked
vim.ui.open = blocked
vim.pack.add = blocked
vim.opt.swapfile = false
vim.opt.undofile = false
vim.opt.shadafile = 'NONE'
vim.opt.clipboard = ''
vim.opt.mouse = 'a'
vim.opt.mousetime = 0
vim.opt.showtabline = 2
vim.opt.laststatus = 3
vim.opt.termguicolors = false
vim.cmd.colorscheme('terminal')
-- The fixture deliberately skips the production entry point because that would
-- install packages and initialize providers. panel_test_init has already
-- applied the explicitly selected kit and the host's presentation={enabled=true}
-- option; configure the real host adapter here so migrated components, not a
-- fallback renderer, are what this gallery observes.
if vim.g.tessera_host_options and vim.g.tessera_host_options.presentation then
  local configured, reason = require('presentation').configure(
    vim.g.tessera_host_options.presentation)
  assert(configured, reason)
end
-- Full host entry point would install packages and initialize providers. These
-- existing presentation adapters have independent setup and require neither.
_G.AgentUI = require('agent_ui')
require('bufferline').setup({ options = {
  show_buffer_icons = false, show_close_icon = false, show_tab_indicators = false,
  custom_filter = function(buf) return vim.bo[buf].buftype == '' end,
} })
require('layout_ui').setup(AgentUI)
vim.opt.statusline = '%!v:lua.AgentUI.render()'
vim.opt.tabline = '%!v:lua.AgentUI.tabline()'
vim.keymap.set('n', '<LeftMouse>', function() return AgentUI.mouse('left', false) end, { expr = true })
vim.keymap.set('n', '<LeftRelease>', function()
  if require('panel_chrome').owns_pointer(vim.fn.getmousepos().winid) then
    return require('panel_chrome').capture_pointer('release')
  end
  return '<LeftRelease>'
end, { expr = true })
_G.Gallery = dofile(vim.env.TESSERA_GALLERY_HARNESS .. '/stories.lua')
vim.api.nvim_create_user_command('DemoPanel', function() Gallery.panel() end, {})
vim.api.nvim_create_user_command('DemoMenu', function(o) Gallery.menu(tonumber(o.args) or 30) end, { nargs = '?' })
vim.api.nvim_create_user_command('DemoInput', function() Gallery.input() end, {})
vim.api.nvim_create_user_command('DemoReview', function() print(vim.inspect(Gallery.review())) end, {})
vim.api.nvim_create_user_command('DemoFiles', function() print(vim.inspect(Gallery.files())) end, {})
if vim.env.TESSERA_GALLERY_LAUNCH == '1' then
  vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function()
    vim.schedule(function() Gallery.panel() end)
  end })
end
