local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/folder', 'p')
root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'alpha text', 'second line' }, root .. '/alpha.txt')
vim.fn.writefile({ 'beta text' }, root .. '/beta.txt')
vim.fn.writefile({ 'wide filename' }, root .. '/very_long_filename_for_horizontal_scroll_check_1234567890.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '--cmd',
  "lua vim.api.nvim_create_autocmd('VimEnter', { once = true, callback = function() require('neo-tree').ensure_config().filesystem.use_libuv_file_watcher = false end })",
}, { rpc = true, cwd = root, env = { NVIM_UI = 'desktop' } })
local timeout = vim.uv.new_timer()
timeout:start(15000, 0, vim.schedule_wrap(function() vim.fn.jobstop(child) end))
local function request(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return request('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(3000, function() return lua(code) end, 20), code)
end
local function click(win, line, col, button)
  local pos = request('nvim_win_get_position', win)
  local row = pos[1] + line
  local column = pos[2] + col - 1
  local border = request('nvim_win_get_config', win).border
  if type(border) == 'table' then
    row = row + (border[2] and border[2] ~= '' and 1 or 0)
    column = column + (border[8] and border[8] ~= '' and 1 or 0)
  end
  request('nvim_input_mouse', button or 'left', 'press', '', 0, row, column)
  vim.wait(40, function() return false end, 10)
  request('nvim_input_mouse', button or 'left', 'release', '', 0, row, column)
  vim.wait(40, function() return false end, 10)
end
local function click_screen(row, col, button)
  request('nvim_input_mouse', button or 'left', 'press', '', 0, row, col)
  vim.wait(40, function() return false end, 10)
  request('nvim_input_mouse', button or 'left', 'release', '', 0, row, col)
  vim.wait(40, function() return false end, 10)
end
local ok, err = pcall(function()
  request('nvim_ui_attach', 120, 40, { rgb = true })
  lua('AgentUI.show_tree()')
  wait("local s = require('neo-tree.sources.manager').get_state('filesystem'); return s.tree and s.tree:get_node('" .. root .. "/alpha.txt') ~= nil")
  local state = lua([[
    local s = require('neo-tree.sources.manager').get_state('filesystem')
    local _, line = s.tree:get_node(...)
    return { win = s.winid, line = line }
  ]], root .. '/alpha.txt')
  local rail = lua("for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do if vim.bo[vim.api.nvim_win_get_buf(w)].filetype == 'agent-activity' then return w end end")
  local function rail_line(label)
    return lua([[local win,label=...
      for row,text in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win),0,-1,false)) do
        if text:find(label,1,true) then return row end
      end; error('Missing activity button: '..label)]],rail,label)
  end
  assert(request('nvim_win_get_position', rail)[2] == 0, 'activity bar must be at the left edge')
  assert(request('nvim_win_get_position', state.win)[2] > 0, 'Explorer overlaps activity bar')
  lua([[
    local text = table.concat(vim.api.nvim_buf_get_lines(AgentUI.activity_buf, 0, -1, false), '\n')
    for _, label in ipairs({ 'Files', 'Search', 'Changes', 'Terminal', 'Usage', 'More' }) do
      assert(text:find(label, 1, true), 'activity label missing: ' .. label)
    end
    assert(not text:find('Plannotator',1,true),'Browser review should be hidden outside a Git repository')
  ]])
  click(state.win, state.line, 8)
  wait("return vim.fn.bufnr('" .. root .. "/alpha.txt') > 0 and vim.bo[vim.fn.bufnr('" .. root .. "/alpha.txt')].buflisted")
  local result = lua([[
    vim.cmd.redraw()
    local win, line = ...
    local pos = vim.fn.win_screenpos(win)
    local selected = vim.fn.screenattr(pos[1] + line - 1, pos[2] + 25)
    local other = vim.fn.screenattr(pos[1] + line, pos[2] + 25)
    return { selected = selected, other = other, cursor = vim.api.nvim_win_get_cursor(win),
      highlight = vim.api.nvim_get_hl(0, { name = 'NeoTreeCursorLine', link = false }) }
  ]], state.win, state.line)
  assert(result.cursor[1] == state.line, 'click selected wrong row: ' .. vim.inspect(result))
  assert(result.selected ~= result.other, 'opened file has no visible row selection: ' .. vim.inspect(result))
  local tree_pos = request('nvim_win_get_position', state.win)
  for _, direction in ipairs({ 'right', 'left' }) do
    for _ = 1, 4 do request('nvim_input_mouse', 'wheel', direction, '', 0, tree_pos[1] + state.line, tree_pos[2] + 8) end
    vim.wait(40, function() return false end, 10)
    assert(lua('return vim.api.nvim_win_call(..., function() return vim.fn.winsaveview().leftcol end)', state.win) == 0,
      'Explorer moved horizontally: ' .. direction)
  end
  local tab = lua([[
    local bar = vim.api.nvim_eval_statusline(AgentUI.tabline(), { use_tabline = true, maxwidth = vim.o.columns }).str
    local first = assert(bar:find('alpha.txt', 1, true))
    return vim.fn.strdisplaywidth(bar:sub(1, first - 1)) + 2
  ]])
  click_screen(0, tab)
  click_screen(0, tab)
  wait("return require('file_preview').current() == nil")
  local editor = lua('return AgentUI.edit_win')
  local scroll = lua([[local saved=vim.api.nvim_get_current_buf(); local scratch=vim.api.nvim_create_buf(false,true)
    vim.api.nvim_set_current_buf(scratch)
    local lines={}; for i=1,200 do lines[i]='scroll line '..i end
    vim.api.nvim_buf_set_lines(scratch,0,-1,false,lines)
    vim.fn.winrestview({topline=40,lnum=55,col=0}); vim.cmd.redraw()
    local pos=vim.api.nvim_win_get_position(0)
    return {saved=saved,scratch=scratch,top=vim.fn.line('w0'),row=pos[1]+10,col=pos[2]+10}]])
  request('nvim_input_mouse','wheel','down','',0,scroll.row,scroll.col)
  assert(vim.wait(2000,function() return lua("return vim.fn.line('w0')")==scroll.top+1 end,20),'trackpad event did not scroll by one line')
  request('nvim_input_mouse','wheel','up','',0,scroll.row,scroll.col)
  assert(vim.wait(2000,function() return lua("return vim.fn.line('w0')")==scroll.top end,20),'reverse trackpad event did not scroll by one line')
  lua('local s=...; vim.api.nvim_set_current_buf(s.saved); vim.api.nvim_buf_delete(s.scratch,{force=true})',scroll)
  click(editor, 1, 8)
  wait("return vim.fn.mode() == 'i'")
  request('nvim_input', 'X<Esc>')
  wait("return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(AgentUI.edit_win), 0, 1, false)[1]:find('X', 1, true) ~= nil")
  assert(request('nvim_win_get_cursor', state.win)[1] == state.line, 'selection lost when editing')
  lua([[
    vim.cmd.redraw()
    local bar = vim.api.nvim_eval_statusline(AgentUI.tabline(), { use_tabline = true, maxwidth = vim.o.columns }).str
    local first = assert(bar:find('alpha.txt', 1, true), bar)
    local tree = require('neo-tree.sources.manager').get_state('filesystem')
    assert(first > vim.api.nvim_win_get_width(tree.winid), 'file tabs overlap Explorer: ' .. bar)
  ]])
  local plus = lua([[
    local win = ...
    local bar = vim.api.nvim_eval_statusline(vim.wo[win].winbar,
      { winid = win, use_winbar = true, maxwidth = vim.api.nvim_win_get_width(win) }).str
    return vim.fn.strdisplaywidth(bar:sub(1, assert(bar:find('+', 1, true)) - 1)) + 1
  ]], state.win)
  click(state.win, 0, plus)
  wait("return vim.api.nvim_win_get_config(0).relative ~= '' and vim.fn.mode() == 'i'")
  request('nvim_input', 'created.txt<CR>')
  wait("return vim.fn.filereadable('" .. root .. "/created.txt') == 1")
  local beta = lua("local s = require('neo-tree.sources.manager').get_state('filesystem'); return select(2, s.tree:get_node(...))", root .. '/beta.txt')
  click(state.win, beta, 8, 'right')
  request('nvim_input', '<Esc>')
  wait("return vim.fn.menu_info('TreeMenu').name == 'TreeMenu'")
  assert(lua('return vim.fn.bufnr(...)', root .. '/beta.txt') == -1, 'context menu opened file')
  lua([[
    vim.g.close_prompts = 0
    vim.fn.confirm = function() vim.g.close_prompts = vim.g.close_prompts + 1; return 1 end
    vim.cmd.redraw()
  ]])
  click(editor, 0, request('nvim_win_get_width', editor) - 1)
  wait('return vim.g.close_prompts == 1')
  assert(lua('return vim.bo[vim.fn.bufnr(...)].modified', root .. '/alpha.txt'), 'closing discarded modified file')
  request('nvim_set_current_win', editor)
  local width = request('nvim_win_get_width', state.win)
  local tree_pos = request('nvim_win_get_position', state.win)
  request('nvim_input_mouse', 'left', 'press', '', 0, tree_pos[1] + 8, tree_pos[2] + width)
  vim.wait(40, function() return false end, 10)
  request('nvim_input_mouse', 'left', 'drag', '', 0, tree_pos[1] + 8, tree_pos[2] + width + 6)
  vim.wait(40, function() return false end, 10)
  request('nvim_input_mouse', 'left', 'release', '', 0, tree_pos[1] + 8, tree_pos[2] + width + 6)
  wait('return vim.api.nvim_win_get_width(' .. state.win .. ') > ' .. width)
  click(rail, rail_line('Terminal'), 2)
  wait("return vim.bo.buftype == 'terminal'")
  local terminal = request('nvim_get_current_win')
  local editor_pos = request('nvim_win_get_position', editor)
  local terminal_pos = request('nvim_win_get_position', terminal)
  assert(terminal_pos[2] == editor_pos[2] and terminal_pos[1] > editor_pos[1], 'terminal must dock below editor')
  assert(request('nvim_win_get_height', state.win) > request('nvim_win_get_height', editor), 'Explorer must keep full height')
  wait("return vim.fn.mode() == 't'")
  request('nvim_input', "printf 'NVIM_TERMINAL_OK\\n'<CR>")
  wait("return vim.tbl_contains(vim.api.nvim_buf_get_lines(AgentUI.terminal_buf, 0, -1, false), 'NVIM_TERMINAL_OK')")
  click(editor, 1, 4)
  wait("return vim.fn.mode() == 'i'")
  click(terminal, request('nvim_win_get_height', terminal) - 1, 4)
  wait("return vim.fn.mode() == 't'")
  click(rail, rail_line('Terminal'), 2)
  click(editor, 1, 4)
  wait("return vim.fn.mode() == 'i'")
  click(rail, rail_line('Terminal'), 2)
  wait("return vim.bo.buftype == 'terminal' and vim.fn.mode() == 't'")
  click(state.win, beta, 8)
  wait("return vim.fn.bufnr('" .. root .. "/beta.txt') > 0 and vim.bo[vim.fn.bufnr('" .. root .. "/beta.txt')].buflisted")
  click(rail, rail_line('Terminal'), 2)
  click(rail, rail_line('Search'), 2)
  wait("return vim.bo.filetype == 'TelescopePrompt'")
  request('nvim_input', '<Esc>')
  wait("return vim.bo.filetype ~= 'TelescopePrompt'")
  click(rail, rail_line('Files'), 2)
  wait("local s = require('neo-tree.sources.manager').get_state('filesystem'); return not s.winid or not vim.api.nvim_win_is_valid(s.winid)")
  click(rail, rail_line('Files'), 2)
  wait("local s = require('neo-tree.sources.manager').get_state('filesystem'); return s.winid and vim.api.nvim_win_is_valid(s.winid)")
  assert(request('nvim_win_get_position', rail)[2] == 0, 'Explorer reopened to the left of activity bar')
  lua([[
    local status = vim.api.nvim_eval_statusline(vim.o.statusline, { maxwidth = vim.o.columns }).str
    assert(not status:find('neo-tree', 1, true), 'status bar shows a service buffer: ' .. status)
  ]])
  lua([[
    vim.system = function(_, _, callback) _G.usage_finish = callback; return {} end
    AgentUI.codex_usage()
  ]])
  local usage = lua('return AgentUI.usage_win')
  click(editor, 1, 8)
  wait('return not vim.api.nvim_win_is_valid(' .. usage .. ')')
  lua([[
    _G.usage_finish({ code = 0, stdout = 'late report', stderr = '' })
  ]])
  assert(not lua('return vim.api.nvim_win_is_valid(AgentUI.usage_win)'), 'late result reopened dismissed Usage')
  for _, edge in ipairs({ -4, 0 }) do
    lua('AgentUI.codex_usage()')
    local popup = lua('return AgentUI.usage_win')
    lua([[
      local win = ...
      local label = vim.api.nvim_eval_statusline(vim.wo[win].winbar,
        { winid = win, use_winbar = true, maxwidth = vim.api.nvim_win_get_width(win) }).str
      assert(label:find('[ × ]', 1, true), 'close button has no visible frame: ' .. label)
    ]], popup)
    click(popup, 0, request('nvim_win_get_width', popup) + edge)
    wait('return not vim.api.nvim_win_is_valid(' .. popup .. ')')
  end
  lua('AgentUI.find()')
  wait("return vim.bo.filetype == 'TelescopePrompt' and vim.w.agent_picker ~= nil")
  local picker = lua([[
    local p = require('telescope.actions.state').get_current_picker(vim.api.nvim_get_current_buf())
    return { prompt = p.prompt_win, results = p.results_win, preview = p.preview_win }
  ]])
  click(picker.prompt, 0, 3)
  assert(request('nvim_win_is_valid', picker.prompt), 'click inside input closed the picker')
  click(picker.results, 1, 4)
  assert(request('nvim_win_is_valid', picker.prompt), 'click inside picker closed the group')
  click(editor, 1, 8)
  wait('return not vim.api.nvim_win_is_valid(' .. picker.prompt .. ')')
  assert(not request('nvim_win_is_valid', picker.results), 'picker results remained after dismissal')
  if picker.preview then assert(not request('nvim_win_is_valid', picker.preview), 'picker preview remained after dismissal') end
  lua('AgentUI.search()')
  wait("return vim.bo.filetype == 'TelescopePrompt' and vim.w.agent_picker ~= nil")
  local function search_close()
    return lua([[
    local current = AgentUI.active_picker
    local p, button = current.picker, current.close_win
    assert(button and vim.api.nvim_win_is_valid(button), 'Search close button is missing')
    for _, win in ipairs({ p.results_win, p.preview_win }) do
      if vim.api.nvim_win_is_valid(win) then
        assert(not vim.wo[win].winbar:find('close_window', 1, true), 'internal Search pane has another close button')
      end
    end
    local config = vim.api.nvim_win_get_config(button)
    local anchor = p.preview_win and vim.api.nvim_win_is_valid(p.preview_win) and p.preview_win or p.results_win
    assert(config.win == anchor and config.row == -1, 'Search close button is not at the top-right')
    assert(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(button), 0, 1, false)[1] == '[ × ]')
    return button
    ]])
  end
  wait('return AgentUI.active_picker and AgentUI.active_picker.close_win ~= nil')
  search_close()
  request('nvim_ui_try_resize', 70, 30)
  wait("local c=AgentUI.active_picker; return c and not vim.api.nvim_win_is_valid(c.picker.preview_win or -1) and c.close_win and vim.api.nvim_win_get_config(c.close_win).win == c.picker.results_win")
  local close_win = search_close()
  click(close_win, 0, request('nvim_win_get_width', close_win))
  wait('return not vim.api.nvim_win_is_valid(' .. close_win .. ')')
  request('nvim_ui_try_resize', 120, 40)
  lua("AgentUI.tree_add(require('neo-tree.sources.manager').get_state('filesystem').winid)")
  wait("return vim.bo.filetype == 'neo-tree-popup' and vim.fn.mode() == 'i'")
  request('nvim_input', 'cancelled.txt')
  click(editor, 1, 8)
  wait("return vim.bo.filetype ~= 'neo-tree-popup'")
  assert(lua('return vim.fn.filereadable(...)', root .. '/cancelled.txt') == 0, 'dismissing dialog submitted its input')
  lua([[
    vim.on_key(function()
      if vim.fn.pumvisible() == 1 then vim.g.more_position = vim.fn.pum_getpos() end
    end, vim.api.nvim_create_namespace('PopupCheck'))
  ]])
  local rail_pos = request('nvim_win_get_position', rail)
  local editor_anchor = request('nvim_win_get_position', editor)
  local more_line = rail_line('More')
  click(rail, more_line, 2)
  click_screen(editor_anchor[1] + 1, editor_anchor[2] + 4)
  local menu_pos = lua('return vim.g.more_position')
  assert(menu_pos and math.abs(menu_pos.col - rail_pos[2] - 1) <= 2
    and menu_pos.row >= rail_pos[1] + more_line - 1 and menu_pos.row <= rail_pos[1] + more_line + 2,
    'More menu is not anchored to its button: ' .. vim.inspect(menu_pos))
  assert(lua('return vim.fn.pumvisible()') == 0, 'outside click did not dismiss More')
  lua([[
    vim.cmd.redraw()
    local lines = {}
    for row = 1, vim.o.lines do
      local text = ''
      for col = 1, vim.o.columns do text = text .. vim.fn.screenstring(row, col) end
      lines[#lines + 1] = text
    end
    vim.g.mouse_check_screen = lines
  ]])
  if os.getenv('NVIM_MOUSE_SCREEN') == '1' then print(table.concat(lua('return vim.g.mouse_check_screen'), '\n')) end
  assert(lua('return vim.v.errmsg') == '', 'UI errors: ' .. lua("return vim.fn.execute('messages')"))
print('PASS: one-line trackpad scroll, navigation, typing, dialogs, outside dismissal, framed close buttons, Search and More')
end)
pcall(request, 'nvim_command', 'qa!')
timeout:stop()
timeout:close()
vim.fn.jobstop(child)
vim.fn.delete(root, 'rf')
if not ok then error(err) end
