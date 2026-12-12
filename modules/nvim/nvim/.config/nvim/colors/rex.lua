require('mini.base16').setup({
  palette = {
    base00 = '#10151c', base01 = '#1a2129', base02 = '#1f3a5c', base03 = '#56626f',
    base04 = '#a2b0be', base05 = '#c2cedb', base06 = '#e2eaf2', base07 = '#e2eaf2',
    base08 = '#e57373', base09 = '#e5c07e', base0A = '#d4a95f', base0B = '#81b366',
    base0C = '#56b3c4', base0D = '#4f95e0', base0E = '#9d85cf', base0F = '#ef8f8f',
  },
})
vim.g.colors_name = 'rex'
local hi = vim.api.nvim_set_hl
for _, group in ipairs({ 'Normal', 'NormalNC', 'SignColumn', 'EndOfBuffer', 'NeoTreeNormal', 'NeoTreeNormalNC' }) do
  hi(0, group, { fg = '#c2cedb', bg = 'NONE' })
end
hi(0, 'LineNr', { fg = '#56626f', bg = 'NONE' })
hi(0, 'WinSeparator', { fg = '#56626f', bg = 'NONE' })
hi(0, 'Visual', { fg = '#e2eaf2', bg = '#1f3a5c' })
hi(0, 'StatusLine', { fg = '#a2b0be', bg = '#1a2129' })
hi(0, 'AgentUIActive', { fg = '#74aeec', bg = '#1f3a5c', bold = true })
hi(0, 'AgentPreview', { fg = '#74aeec', bg = '#1f3a5c', italic = true })
hi(0, 'DiffAdd', { bg = '#203b2c' })
hi(0, 'DiffDelete', { fg = '#e57373', bg = '#3b232b' })
hi(0, 'DiffChange', { bg = '#26364a' })
hi(0, 'DiffText', { fg = '#e2eaf2', bg = '#36557b', bold = true })
for group, target in pairs({ DiffviewDiffAdd = 'DiffAdd', DiffviewDiffAddAsDelete = 'DiffDelete',
  DiffviewDiffDelete = 'DiffDelete', DiffviewDiffDeleteDim = 'DiffDelete',
  DiffviewDiffChange = 'DiffChange', DiffviewDiffText = 'DiffText' }) do hi(0, group, { link = target }) end
hi(0, 'MiniTablineCurrent', { fg = '#74aeec', bg = '#1f3a5c', bold = true })
hi(0, 'MiniTablineVisible', { fg = '#c2cedb', bg = 'NONE' })
hi(0, 'MiniTablineHidden', { fg = '#a2b0be', bg = 'NONE' })
hi(0, 'MiniTablineFill', { bg = 'NONE' })
hi(0, 'MiniTablineModifiedCurrent', { fg = '#e5c07e', bg = '#1f3a5c', bold = true })
hi(0, 'MiniTablineModifiedHidden', { fg = '#d4a95f', bg = 'NONE' })
hi(0, 'NeoTreeCursorLine', { bg = '#1f3a5c' })
hi(0, 'NeoTreeDirectoryName', { fg = '#74aeec' })
hi(0, 'NeoTreeDirectoryIcon', { fg = '#74aeec' })
