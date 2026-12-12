if not _G.AgentUI then dofile(vim.fn.stdpath('config') .. '/init.lua') end
local api = vim.api
vim.o.lines = 50
vim.v.errmsg = ''
require('neo-tree').setup({ enable_git_status = false, filesystem = { use_libuv_file_watcher = false } })
local ui = require('agent_ui')
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/.config', 'p')
local function write(path, lines) vim.fn.writefile(lines, root .. '/' .. path) end
local function git(...)
  local args = { 'git', '-C', root }
  vim.list_extend(args, { ... })
  local result = vim.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
end
local function current() return require('diffview.lib').get_current_view() end
local function ready()
  local ok = vim.wait(4000, function()
    local v = current()
    return v and v.cur_layout and v.cur_layout.a and v.cur_layout.a.file
      and api.nvim_buf_is_valid(v.cur_layout.a.file.bufnr)
      and v.cur_layout.a.id and vim.wo[v.cur_layout.a.id].winbar:find('sample.txt', 1, true)
  end, 20)
  if not ok then
    local v = current()
    error('diff did not load: ' .. vim.inspect({ initialized = v and v.initialized,
      layout = v and v.cur_layout and v.cur_layout.name,
      winbar = v and v.cur_layout and v.cur_layout.a and v.cur_layout.a.id
        and vim.wo[v.cur_layout.a.id].winbar,
      messages = vim.fn.execute('messages') }))
  end
end

git('init', '-q')
write('sample.txt', { 'base', 'unchanged' })
write('a.txt', { 'original editor file' })
write('z_review.txt', { 'review-only base' })
write('.config/tool.conf', { 'hidden setting' })
write('.gitignore', { 'ignored.txt' })
git('add', '.')
git('-c', 'user.name=UI check', '-c', 'user.email=ui-check@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')
write('sample.txt', { 'staged', 'unchanged' })
git('add', 'sample.txt')
write('sample.txt', { 'working', 'unchanged' })
write('z_review.txt', { 'review-only changed' })
write('ignored.txt', { 'ignored setting' })
vim.cmd.cd(vim.fn.fnameescape(root))

local input = vim.ui.input
local prompts = 0
vim.ui.input = function() prompts = prompts + 1 end
ui.save()
vim.fn.maparg('<D-s>', 'n', false, true).callback()
assert(prompts == 2, 'button and Cmd+S must both ask a filename')
vim.ui.input = input
assert(vim.fn.maparg('<D-v>', 't') ~= '', 'terminal paste mapping missing')
local preview = require('file_preview')
local first = ui.open_file(root .. '/a.txt', false)
local second = ui.open_file(root .. '/sample.txt', false)
assert(not vim.bo[first].buflisted and preview.buf == second, 'preview should replace one temporary tab')
ui.buffer(second, 2)
assert(preview.buf == nil and vim.bo[second].buflisted, 'double-click should pin preview')
ui.open_file(root .. '/a.txt', false)
api.nvim_buf_set_lines(0, 0, 1, false, { 'preview edited' })
vim.cmd.redraw()
assert(preview.current() == nil, 'editing should pin preview')
vim.cmd('edit! a.txt')
vim.o.columns = 50
local bar = api.nvim_eval_statusline(vim.o.statusline, { maxwidth = 50 }).str
for _, label in ipairs({ 'Files', 'Find', 'Search', 'Changes', 'Terminal', 'More' }) do
  assert(not bar:find(label), 'action leaked into status bar: ' .. label)
end
assert(bar:find('Ln') and bar:find('Col'), 'cursor position missing from status bar')
assert(not bar:find('Back'), 'review controls leaked into editor')

local command = require('telescope.config').pickers.find_files.find_command
local files = vim.system(command, { cwd = root, text = true }):wait().stdout
assert(files:find('.config/tool.conf', 1, true), 'hidden config missing from search')
assert(not files:find('.git/', 1, true), '.git leaked into search')
assert(not files:find('ignored.txt', 1, true), 'gitignore not respected')

vim.cmd('edit sample.txt')
ui.diff()
ready()
local tabs = #api.nvim_list_tabpages()
ui.diff()
assert(#api.nvim_list_tabpages() == tabs, 'repeated Changes created another tab')
local v = current()
assert(v.cur_layout.name == 'diff2_vertical', 'narrow diff should be stacked')
assert(not ui.tabline():find('Tab 2/2', 1, true), 'review header leaked native tabs')
assert(not vim.bo[v.cur_layout.a.file.bufnr].modifiable, 'INDEX must be read-only in review')
assert(vim.wo[v.cur_layout.a.id].winbar:find('INDEX'), 'INDEX label missing')
assert(vim.wo[v.cur_layout.b.id].winbar:find('WORKING TREE'), 'working tree label missing')
ui.back()
vim.cmd('edit a.txt')
ui.diff()
ready()
v = current()
api.nvim_set_current_win(v.cur_layout.b.id)
api.nvim_buf_set_lines(0, 0, 1, false, { 'edited from review' })
ui.save()
assert(current() == v, 'Save left the current review')
ui.next_change()
ui.prev_change()
assert(current() == v, 'hunk navigation left the review')
assert(vim.fn.readfile(root .. '/sample.txt')[1] == 'edited from review', 'Save wrote wrong file')
assert(vim.fn.readfile(root .. '/a.txt')[1] == 'original editor file')
vim.o.columns = 220
ui.adapt()
assert(vim.wait(2000, function() return current().cur_layout.name == 'diff2_horizontal' end, 20))
ui.staged()
ready()
assert(#api.nvim_list_tabpages() == tabs, 'switching to Staged created extra tabs')
assert(current().right.type == require('diffview.vcs.rev').RevType.STAGE, 'wrong staged comparison')
ui.back()
assert(current() == nil, 'Back did not return to editor')
assert(#api.nvim_list_tabpages() == tabs - 1)
ui.diff()
ready()
v = current()
api.nvim_set_current_win(v.cur_layout.b.id)
local sample = api.nvim_get_current_buf()
local expected = api.nvim_buf_get_lines(sample, 0, -1, false)
vim.ui.input = function(_, callback) callback(root .. '/copy.txt') end
ui.save_as()
vim.ui.input = input
assert(vim.deep_equal(vim.fn.readfile(root .. '/copy.txt'), expected), 'Save as copied wrong file')
assert(current() == nil and vim.uv.fs_realpath(api.nvim_buf_get_name(0)) == vim.uv.fs_realpath(root .. '/copy.txt'),
  'Save as did not open the saved copy: ' .. api.nvim_buf_get_name(0))
ui.back()
vim.cmd.vsplit()
vim.cmd.enew()
api.nvim_buf_set_name(0, root .. '/neo-tree filesystem [42]')
local original_tab = api.nvim_get_current_tabpage()
vim.cmd.tabnew()
local other_tab = api.nvim_get_current_tabpage()
vim.cmd.vsplit()
vim.cmd.enew()
api.nvim_buf_set_name(0, root .. '/neo-tree filesystem [43]')
api.nvim_set_current_tabpage(original_tab)
ui.restore_tree()
assert(#api.nvim_tabpage_list_wins(0) == 2, 'restored tree left a ghost column')
assert(#api.nvim_tabpage_list_wins(other_tab) == 1, 'other tab retained ghost column')
api.nvim_set_current_tabpage(other_tab)
vim.cmd.tabclose()
assert(vim.v.errmsg == '', 'tree restore: ' .. vim.v.errmsg)
vim.cmd('Neotree close')
vim.wait(300, function() return false end, 10)
local get_context = require('ccusage.data').get_formatter_context
require('ccusage.data').get_formatter_context = function(opts)
  opts.callback({ stats = { tokens = 123, cost = 0.1, start_time = os.time() } })
end
ui.claude_usage()
assert(vim.wait(1000, function() return ui.usage_win and api.nvim_win_is_valid(ui.usage_win) end))
assert(vim.v.errmsg == '', 'Claude preview: ' .. vim.v.errmsg)
local previous = ui.usage_win
local system = vim.system
vim.system = function(_, _, callback) callback({ code = 0, stdout = 'Codex test report', stderr = '' }) end
ui.build_menu()
vim.cmd('emenu AgentMenu.Codex\\ usage')
assert(vim.wait(1000, function() return ui.usage_win ~= previous and api.nvim_buf_get_lines(api.nvim_win_get_buf(ui.usage_win), 0, 1, false)[1] == 'Codex test report' end))
assert(vim.v.errmsg == '', 'Codex preview: ' .. vim.v.errmsg)
assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(ui.usage_win), 0, 1, false)[1] == 'Codex test report')
assert(not api.nvim_win_is_valid(previous), 'old Usage report still visible')
ui.close_window(ui.usage_win)
vim.system = function() error('spawn unavailable') end
ui.codex_usage()
assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(ui.usage_win), 0, 1, false)[1]:find('spawn unavailable'), 'spawn error must appear in Usage')
ui.close_window(ui.usage_win)
vim.system = system
require('ccusage.data').get_formatter_context = get_context
vim.bo.modified = true
assert(ui.tabline():find('●', 1, true), 'modified marker missing')
vim.bo.modified = false
vim.cmd.cd('/private/tmp')
assert(vim.v.errmsg == '', vim.v.errmsg)
print('PASS: save, hidden search, status bar, reusable diff, labels, read-only INDEX, adaptive layout, modified marker')
