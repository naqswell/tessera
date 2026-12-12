local config = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
vim.opt.runtimepath:prepend(config)
vim.cmd.colorscheme('terminal')
assert(not vim.o.termguicolors)
local function hl(name) return vim.api.nvim_get_hl(0, { name = name, link = false }) end
for _, name in ipairs({ 'Normal', 'NormalFloat', 'NeoTreeNormal', 'WinBar', 'AgentActivity' }) do
  local attrs = hl(name)
  assert(not attrs.fg and not attrs.bg and not attrs.ctermfg and not attrs.ctermbg, name .. ' must inherit terminal defaults')
end
for _, name in ipairs({ 'AgentActivityActive', 'AgentCloseButton', 'NeoTreeCursorLine', 'BufferLineBufferSelected' }) do
  local attrs = hl(name)
  assert(attrs.cterm and attrs.cterm.reverse, name .. ' must remain distinct on light and dark backgrounds')
end
assert(hl('String').ctermfg == 2)
assert(hl('Function').ctermfg == 4)
for _, name in ipairs({ 'Comment', 'String', 'Number', 'Statement', 'Type', 'Search', 'DiagnosticError' }) do
  local attrs = hl(name)
  assert(not attrs.fg and not attrs.bg, name .. ' must use indexed colors')
  for _, key in ipairs({ 'ctermfg', 'ctermbg' }) do
    assert(not attrs[key] or attrs[key] <= 15, name .. ' must use the terminal palette')
  end
end
for _, background in ipairs({ 'light', 'dark' }) do
  vim.o.background = background
  assert(vim.g.colors_name == 'terminal')
  assert(not hl('Normal').ctermbg)
  assert(hl('AgentCloseButton').reverse)
end
print('terminal theme: OK')
