vim.opt.termguicolors = false
vim.cmd('highlight clear')
vim.g.colors_name = 'terminal'

local groups = {
  Normal = {}, NormalNC = {}, NormalFloat = {}, EndOfBuffer = {},
  CursorLine = { underline = true }, CursorColumn = { underline = true },
  CursorLineNr = { bold = true }, LineNr = { ctermfg = 8 },
  SignColumn = {}, FoldColumn = { ctermfg = 8 }, Folded = { ctermfg = 8 },
  ColorColumn = { reverse = true }, WinSeparator = { ctermfg = 8 }, DiffviewWinSeparator = { reverse = true },
  AgentChangesItem = { underline = true },
  FloatBorder = { ctermfg = 8 }, FloatTitle = { bold = true },
  StatusLine = { reverse = true, bold = true }, StatusLineNC = { reverse = true },
  WinBar = {}, WinBarNC = {}, TabLine = {}, TabLineFill = {},
  TabLineSel = { reverse = true, bold = true },
  Visual = { reverse = true }, Search = { ctermfg = 0, ctermbg = 3 },
  IncSearch = { reverse = true, bold = true }, CurSearch = { reverse = true, bold = true },
  MatchParen = { reverse = true }, Pmenu = {}, PmenuSel = { reverse = true },
  PmenuSbar = { ctermfg = 8 }, PmenuThumb = { reverse = true },
  NonText = { ctermfg = 8 }, Whitespace = { ctermfg = 8 }, SpecialKey = { ctermfg = 8 },
  Comment = { ctermfg = 8, italic = true }, Constant = { ctermfg = 3 },
  String = { ctermfg = 2 }, Character = { ctermfg = 10 }, Number = { ctermfg = 11 },
  Boolean = { ctermfg = 9 }, Float = { ctermfg = 11 }, Identifier = { ctermfg = 6 },
  Function = { ctermfg = 4 }, Statement = { ctermfg = 5 }, PreProc = { ctermfg = 13 },
  Type = { ctermfg = 14 }, Special = { ctermfg = 12 },
  Underlined = { ctermfg = 6, underline = true }, Ignore = {},
  Error = { ctermfg = 1, underline = true }, Todo = { ctermfg = 3, bold = true },
  Directory = { ctermfg = 4 }, Title = { ctermfg = 5, bold = true },
  ErrorMsg = { ctermfg = 1 }, WarningMsg = { ctermfg = 3 },
  MoreMsg = { ctermfg = 2 }, ModeMsg = { bold = true }, Question = { ctermfg = 2 },
  DiffAdd = { ctermfg = 2 }, DiffDelete = { ctermfg = 1 },
  DiffChange = { ctermfg = 3 }, DiffText = { reverse = true, bold = true },
  Added = { ctermfg = 2 }, Changed = { ctermfg = 3 }, Removed = { ctermfg = 1 },
  DiagnosticError = { ctermfg = 1 }, DiagnosticWarn = { ctermfg = 3 },
  DiagnosticInfo = { ctermfg = 4 }, DiagnosticHint = { ctermfg = 6 },
  DiagnosticOk = { ctermfg = 2 },
  SpellBad = { underline = true }, SpellCap = { underline = true },
  SpellLocal = { underline = true }, SpellRare = { underline = true },
  AgentActivity = {}, AgentActivityActive = { reverse = true, bold = true },
  AgentCloseButton = { reverse = true, bold = true },
  AgentWinBarButton = { bold = true },
  AgentTabClose = { bold = true },
  NeoTreeCursorLine = { reverse = true },
}
local links = {
  NeoTreeNormal = 'Normal', NeoTreeNormalNC = 'NormalNC', NeoTreeEndOfBuffer = 'EndOfBuffer',
  NeoTreeDirectoryName = 'Directory', NeoTreeDirectoryIcon = 'Directory',
  NeoTreeRootName = 'Title', NeoTreeFileName = 'Normal', NeoTreeFileIcon = 'Normal',
  NeoTreeIndentMarker = 'NonText', NeoTreeExpander = 'Directory',
  NeoTreeGitAdded = 'Added', NeoTreeGitDeleted = 'Removed', NeoTreeGitModified = 'Changed',
  TelescopeNormal = 'NormalFloat', TelescopeBorder = 'FloatBorder',
  TelescopeTitle = 'Title', TelescopeSelection = 'PmenuSel', TelescopeMatching = 'Search',
}
for name, attrs in pairs(groups) do vim.api.nvim_set_hl(0, name, attrs) end
for name, target in pairs(links) do vim.api.nvim_set_hl(0, name, { link = target }) end

for _, name in ipairs({ 'Fill', 'Background', 'TruncMarker', 'Tab', 'TabClose', 'GroupSeparator', 'GroupLabel' }) do
  vim.api.nvim_set_hl(0, 'BufferLine' .. name, { link = 'Normal' })
end
for _, name in ipairs({ 'Buffer', 'CloseButton', 'Numbers', 'Duplicate', 'Separator', 'Indicator',
  'Modified', 'Diagnostic', 'Error', 'ErrorDiagnostic', 'Warning', 'WarningDiagnostic',
  'Info', 'InfoDiagnostic', 'Hint', 'HintDiagnostic', 'Pick' }) do
  local target = name:match('^Error') and 'DiagnosticError' or name:match('^Warning') and 'DiagnosticWarn'
    or name:match('^Info') and 'DiagnosticInfo' or name:match('^Hint') and 'DiagnosticHint'
    or name == 'Modified' and 'Added' or 'Normal'
  for _, suffix in ipairs({ '', 'Visible', 'Selected' }) do
    local attrs = vim.api.nvim_get_hl(0, { name = target, link = false })
    if suffix == 'Selected' then attrs.reverse = true; attrs.bold = true end
    if suffix == 'Visible' then attrs.reverse = true end
    vim.api.nvim_set_hl(0, 'BufferLine' .. name .. suffix, attrs)
  end
end
vim.api.nvim_set_hl(0, 'BufferLineTabSelected', { link = 'TabLineSel' })
