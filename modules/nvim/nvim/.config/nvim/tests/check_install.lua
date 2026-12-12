assert(vim.fn.has('nvim-0.12') == 1, 'Neovim 0.12+ is required; run brew upgrade neovim')
assert(vim.v.errmsg == '', 'Neovim startup error: ' .. vim.v.errmsg)
assert(_G.AgentUI, 'Neovim config failed to load; check the startup errors above')
local locked = vim.json.decode(table.concat(vim.fn.readfile(assert(arg[1], 'Expected plugin lock snapshot')), '\n')).plugins
for _, plugin in ipairs(vim.pack.get()) do
  if plugin.active then
    local revision = vim.system({ 'git', '-C', plugin.path, 'rev-parse', 'HEAD' }, { text = true }):wait()
    local expected = locked[plugin.spec.name]
    assert(expected and revision.code == 0 and vim.trim(revision.stdout) == expected.rev,
      'Plugin revision differs from lock: ' .. plugin.spec.name)
  end
end
for _, cmd in ipairs({ 'git', 'rg', 'magick', 'gs', 'pdfinfo', 'tree-sitter', 'node', 'ccusage' }) do
  assert(vim.fn.executable(cmd) == 1, 'Missing executable: ' .. cmd)
end
local review = require('browser_review').provider()
local command = ({ plannotator = 'pln' })[review]
if command then assert(vim.fn.executable(command) == 1, 'Missing executable: ' .. command) end
require('nvim-treesitter').install({ 'markdown', 'markdown_inline' }):wait(300000)
for _, lang in ipairs({ 'markdown', 'markdown_inline' }) do
  local ok, loaded, err = pcall(vim.treesitter.language.add, lang)
  assert(ok and loaded, 'Cannot load ' .. lang .. ' parser: ' .. tostring(err or loaded))
  assert(vim.treesitter.query.get(lang, 'highlights'), 'Missing queries: ' .. lang)
end
print('PASS: Neovim config, plugin startup, external tools and Markdown parsers')
