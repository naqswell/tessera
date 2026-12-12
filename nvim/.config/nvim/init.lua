vim.g.mapleader = ' '
vim.opt.mouse = 'a'
vim.opt.clipboard = 'unnamedplus'
vim.opt.number = true
vim.opt.relativenumber = false
vim.opt.signcolumn = 'yes'
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.undofile = true
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.confirm = true
vim.opt.hidden = true
vim.opt.cmdheight = 1
vim.opt.scrolloff = 4
vim.opt.smoothscroll = true
vim.opt.mousescroll = 'ver:1,hor:2'
vim.opt.splitkeep = 'screen'
vim.opt.cursorline = true
vim.opt.showmode = false
vim.opt.showtabline = 2
vim.opt.fillchars:append({ eob = ' ' })
vim.opt.autoread = true
vim.opt.updatetime = 500
vim.opt.mousemodel = 'popup_setpos'
vim.opt.diffopt:append({ 'algorithm:histogram', 'linematch:60' })
vim.opt.keymodel = 'startsel,stopsel'
vim.opt.selectmode = 'mouse,key'
vim.opt.selection = 'exclusive'

vim.pack.add({
  'https://github.com/nvim-lua/plenary.nvim',
  'https://github.com/MunifTanjim/nui.nvim',
  { src = 'https://github.com/nvim-neo-tree/neo-tree.nvim', version = 'v3.x' },
  'https://github.com/nvim-mini/mini.nvim',
  'https://github.com/akinsho/bufferline.nvim',
  'https://github.com/nvim-telescope/telescope.nvim',
  'https://github.com/lewis6991/gitsigns.nvim',
  'https://github.com/sindrets/diffview.nvim',
  'https://github.com/folke/snacks.nvim',
  'https://github.com/nvim-treesitter/nvim-treesitter',
  'https://github.com/MeanderingProgrammer/render-markdown.nvim',
  { src = 'https://github.com/S1M0N38/ccusage.nvim', version = vim.version.range('1') },
}, { confirm = false })

require('mini.bufremove').setup()
require('ccusage').setup({})
require('media_preview').setup()
require('telescope').setup({
  defaults = {
    mappings = { i = { ['<Esc>'] = 'close' } },
    vimgrep_arguments = { 'rg', '--color=never', '--no-heading', '--with-filename', '--line-number',
      '--column', '--smart-case', '--hidden', '--glob', '!.git/**' },
  },
  pickers = { find_files = { find_command = { 'rg', '--files', '--hidden', '--glob', '!.git/**' } } },
})
-- Neo-tree's open_current setup clears netrw's FileExplorer group. An explicit
-- -u NONE source launch may never have loaded netrw; provide the empty group
-- without clearing any existing hooks so upstream's clear does not set E216.
vim.api.nvim_create_augroup('FileExplorer', { clear = false })
require('neo-tree').setup({
  -- Full paths in success messages can trigger a blocking hit-enter prompt.
  log_level = 'warn',
  close_if_last_window = true,
  popup_border_style = 'single',
  default_component_configs = {
    icon = { folder_closed = '▸', folder_open = '▾', folder_empty = '▸', default = ' ' },
    indent = { with_expanders = false },
  },
  window = {
    width = 32, win_opts = { number = false, relativenumber = false },
    mappings = {
      ['<LeftMouse>'] = 'none', ['<2-LeftMouse>'] = 'none', ['<RightMouse>'] = 'none',
      ['<cr>'] = function(state) AgentUI.tree_open(state, false) end,
    },
  },
  filesystem = {
    components = { name = function(config, node, state)
      local name = require('neo-tree.sources.common.components').name(config, node, state)
      if node:get_depth() == 1 and node.type == 'directory' then name.text = vim.fn.fnamemodify(node.path, ':t') end
      return name
    end },
    use_libuv_file_watcher = true,
    follow_current_file = { enabled = true },
    filtered_items = { hide_dotfiles = false, hide_by_name = { '.git' } },
    hijack_netrw_behavior = 'open_current',
  },
})
vim.cmd.colorscheme('terminal')
local ui = require('agent_ui')
local _, activation_error = ui.setup(vim.g.tessera_host_options)
activation_error = ui.presentation_error or activation_error
-- A rejected optional presentation selection must not disable independent
-- plain-file, native Git, source or browser capabilities.
if activation_error then vim.notify(activation_error, vim.log.levels.ERROR) end

local map = vim.keymap.set
local actions = { 'n', 'i', 'x', 's', 't' }
local modes = { 'n', 'i', 'x', 's' }
map(actions, '<D-s>', ui.save, { desc = 'Save file' })
map(actions, '<D-S-s>', ui.save_as, { desc = 'Save as' })
map(actions, '<D-w>', ui.close, { desc = 'Close file' })
map(actions, '<D-n>', ui.new_file, { desc = 'New file' })
map(actions, '<D-t>', ui.new_file, { desc = 'New file tab' })
map(actions, '<D-p>', ui.find, { desc = 'Find file' })
map(actions, '<D-o>', ui.find, { desc = 'Open file' })
map(actions, '<D-S-f>', ui.search, { desc = 'Search project' })
map(actions, '<D-b>', ui.files, { desc = 'Toggle file panel' })
map('n', '<leader>e', ui.files)
map('n', '<leader>f', ui.find)
map('n', '<leader>/', ui.search)
map('n', '<D-f>', '/')
map({ 'i', 'x', 's' }, '<D-f>', '<Esc>/')
map(modes, '<D-g>', '<Cmd>normal! nzz<CR>')
map(modes, '<D-S-g>', '<Cmd>normal! Nzz<CR>')
map(modes, '<D-z>', '<Cmd>undo<CR>')
map(modes, '<D-S-z>', '<Cmd>redo<CR>')
map('n', '<D-a>', 'gg0vG$')
map({ 'i', 'x', 's' }, '<D-a>', '<Esc>gg0vG$')
map('x', '<D-c>', '"+ygv')
map('s', '<D-c>', '<C-g>"+ygv')
map('x', '<C-c>', '"+y')
map('s', '<C-c>', '<C-g>"+y')
map('x', '<D-x>', '"+d')
map('s', '<D-x>', '<C-g>"+d')
map('n', '<D-v>', '"+p')
map('x', '<D-v>', '"+P')
map('s', '<D-v>', '<C-g>"+P')
map('i', '<D-v>', '<C-r>+')
map('c', '<D-v>', '<C-r>+')
map(modes, '<D-]>', '<Cmd>bnext<CR>')
map(modes, '<D-[>', '<Cmd>bprevious<CR>')
map(modes, '<D-S-]>', '<Cmd>bnext<CR>')
map(modes, '<D-S-[>', '<Cmd>bprevious<CR>')
map('n', '<D-Left>', '0')
map('n', '<D-Right>', '$')
map('n', '<D-Up>', 'gg')
map('n', '<D-Down>', 'G')
map('i', '<D-Left>', '<Home>')
map('i', '<D-Right>', '<End>')
map('i', '<D-Up>', '<C-Home>')
map('i', '<D-Down>', '<C-End>')
map('i', '<M-Left>', '<C-Left>')
map('i', '<M-Right>', '<C-Right>')
map('n', '<M-Left>', 'b')
map('n', '<M-Right>', 'w')
map(modes, '<D-S-Left>', '<S-Home>')
map(modes, '<D-S-Right>', '<S-End>')
map(modes, '<D-S-Up>', '<C-S-Home>')
map(modes, '<D-S-Down>', '<C-S-End>')
map(modes, '<M-S-Left>', '<C-S-Left>')
map(modes, '<M-S-Right>', '<C-S-Right>')
map('i', '<M-BS>', '<C-w>')
map('i', '<D-BS>', '<C-u>')
map('n', '<Esc>', '<Cmd>nohlsearch<CR>')

vim.api.nvim_create_autocmd('VimEnter', {
  callback = function()
    if #vim.api.nvim_list_uis() > 0 and vim.v.startreason ~= 'restart' then AgentUI.show_tree() end
  end,
})
vim.api.nvim_create_autocmd('SessionLoadPost', {
  callback = function()
    require('agent_ui').restore_tree()
  end,
})
