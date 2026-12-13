-- Run inside the temporary full installation with two tracked, unstaged edits.
local api = vim.api
local function check()
  vim.o.columns, vim.o.lines = 49, 27
  AgentLayout.git('working', nil, vim.fn.getcwd())
  assert(vim.wait(5000, function()
    local s = AgentLayout.state()
    return s and s.changes and #s.changes.visible == 2
  end), 'Changes did not open the file list')
  local s = AgentLayout.state()
  local height = api.nvim_win_get_height(s.win)
  assert(not s.toolbar and s.tab_controls[1].editor and s.tab_controls[#s.tab_controls].menu)
  local function tap(key)
    for _, c in ipairs(s.controls) do
      if c.key == key then AgentLayout.toolbar_click(c.first); return end
    end
    error('Missing action: ' .. key)
  end
  require('mobile_changes').select(s, 1)
  assert(api.nvim_win_get_height(s.win) == height - 3)
  assert(api.nvim_win_get_position(s.toolbar)[1] == api.nvim_win_get_position(s.win)[1] + height - 3)
  tap('next_file')
  assert(s.changes.index == 2 and #s.controls <= 4)
  tap('file_list')
  assert(not s.changes.index and not s.toolbar and api.nvim_win_get_height(s.win) == height)
  assert(api.nvim_win_get_cursor(s.win)[1] == 4, 'Lost file position on return')
end
local ok, err = xpcall(check, debug.traceback)
if not ok then print(err); vim.cmd('cquit 1') end
vim.cmd('qa!')
