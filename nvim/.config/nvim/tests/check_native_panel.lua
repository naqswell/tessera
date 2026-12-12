local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'first', 'second', 'third' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')" },
  { rpc = true, cwd = root, env = { NVIM_UI = 'auto' } })
local timer = vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function settle() vim.wait(250, function() return false end) end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 40, 30, { rgb = true })
  lua([[assert(vim.g.tessera_test_parser_bootstrap_skipped); AgentUI.open_file(..., true)]], root .. '/file.txt')
  settle()
  lua([[local s = AgentLayout.state(); assert(s); vim.api.nvim_win_set_cursor(s.win, {2, 2})
    _G.saved_file = {tab=vim.api.nvim_get_current_tabpage(), state=s, win=s.win, buf=s.buf}
    vim.api.nvim_create_autocmd('User', {pattern='TesseraPanelLayoutChanged',
      callback=function(event) _G.panel_event=event.data end})]])
  local function check_panel(delayed)
  lua([[
    local delayed = ...
    local b = vim.api.nvim_create_buf(false, true)
    vim.bo[b].bufhidden = 'wipe'
    vim.b[b].tessera_panel = true
    vim.api.nvim_buf_set_name(b, 'Jira')
    vim.bo[b].filetype = 'tessera_jira'
    local rows = {}
    for i = 1, 100 do rows[i] = 'Issue ' .. i end
    vim.api.nvim_buf_set_lines(b, 0, -1, false, rows)
    vim.bo[b].modifiable = false
    vim.cmd.tabnew()
    local w = vim.api.nvim_get_current_win()
    if delayed then
      assert(vim.wait(3000, function()
        local s = AgentLayout.state()
        return s and vim.api.nvim_win_is_valid(s.win)
          and vim.api.nvim_get_current_win() == s.win
      end, 10), 'mobile layout did not precede delayed panel attachment')
    end
    vim.api.nvim_win_set_buf(w, b)
    vim.api.nvim_win_set_cursor(w, {42, 3})
    vim.api.nvim_win_call(w, function() vim.fn.winrestview({lnum=42, col=3, topline=35}) end)
    _G.panel = {win=w, buf=b, tab=vim.api.nvim_get_current_tabpage()}
    vim.keymap.set('n', '<LeftRelease>', function()
      _G.panel_clicked = vim.fn.getmousepos().winid == w
    end, {buffer=b})
  ]], delayed)
  local function check()
    settle()
    lua([[
      assert(vim.api.nvim_get_current_win() == panel.win, 'panel lost original window')
      assert(vim.api.nvim_win_get_buf(panel.win) == panel.buf, 'panel buffer replaced')
      assert(vim.api.nvim_win_get_config(panel.win).relative == '', 'panel rehosted')
      local mobile = AgentLayout.native_panel_mobile()
      assert(panel_event.buf == panel.buf and panel_event.win == panel.win)
      assert(panel_event.mode == (mobile and 'mobile' or 'desktop'), 'panel mode event stale')
      local wins = vim.api.nvim_tabpage_list_wins(0)
      if mobile then
        assert(vim.api.nvim_win_get_width(panel.win) == vim.o.columns, 'sidebar stole mobile panel width')
        assert(#wins == 1, 'unexpected mobile panel chrome')
      else
        assert(#wins == 2, 'desktop panel must retain only the activity rail')
        local rail = wins[1] == panel.win and wins[2] or wins[1]
        assert(vim.bo[vim.api.nvim_win_get_buf(rail)].filetype == 'agent-activity')
        assert(vim.api.nvim_win_get_width(panel.win) + vim.api.nvim_win_get_width(rail) + 1 == vim.o.columns)
      end
      assert(vim.deep_equal(vim.api.nvim_win_get_cursor(panel.win), {42, 3}), 'cursor changed')
      assert(vim.fn.winsaveview().topline == 35, 'panel scroll changed')
      assert(AgentLayout.state() == nil and not AgentLayout.active())
      assert(AgentLayout.states[saved_file.tab] == saved_file.state, 'file state replaced')
      local bar = AgentUI.winbar()
      assert(not bar:find('review') and not bar:find('last_turn'), 'file controls on panel')
      assert(AgentUI.render():find('Jira'), 'missing panel title')
    ]])
  end
  check()
  lua('vim.api.nvim_set_current_tabpage(saved_file.tab)')
  settle()
  lua([[
    assert(AgentLayout.state() == saved_file.state)
    assert(vim.deep_equal(vim.api.nvim_win_get_cursor(saved_file.win), {2, 2}))
    vim.api.nvim_set_current_tabpage(panel.tab)
  ]])
  check()
  for _, mode in ipairs({ 'desktop', 'mobile', 'auto' }) do
    lua('vim.cmd("UIMode " .. ...)', mode)
    rpc('nvim_ui_try_resize', mode == 'desktop' and 160 or 40, 30)
    check()
  end
  lua('vim.cmd.UIMode("desktop")')
  rpc('nvim_ui_try_resize', 160, 30)
  check()
  lua('vim.cmd.UIMode("mobile")')
  check()
  lua('vim.cmd.UIMode("desktop")')
  rpc('nvim_ui_try_resize', 100, 30)
  check()
  lua('vim.cmd.UIMode("auto")')
  check()
  rpc('nvim_ui_try_resize', 35, 30)
  for _, mode in ipairs({ 'mobile', 'auto' }) do
    lua('vim.cmd("UIMode " .. ...)', mode)
    check()
  end
  local pos = lua([[local p=vim.fn.screenpos(panel.win,42,4);return {p.row-1,p.col-1}]])
  rpc('nvim_input_mouse', 'left', 'press', '', 0, pos[1], pos[2])
  rpc('nvim_input_mouse', 'left', 'release', '', 0, pos[1], pos[2])
  settle()
  lua('assert(panel_clicked, "plugin release handler lost window identity")')
  rpc('nvim_input_mouse', 'wheel', 'down', '', 0, pos[1], pos[2])
  settle()
  lua([[
    assert(vim.fn.winsaveview().topline > 35, 'native panel cannot scroll')
    assert(vim.api.nvim_get_current_win() == panel.win)
  ]])
  lua('vim.cmd.tabclose()')
  settle()
  lua([[
    assert(vim.api.nvim_get_current_tabpage() == saved_file.tab)
    assert(AgentLayout.state() == saved_file.state)
    assert(vim.api.nvim_win_get_buf(saved_file.win) == saved_file.buf)
    assert(vim.deep_equal(vim.api.nvim_win_get_cursor(saved_file.win), {2, 2}))
  ]])
  end
  check_panel(false)
  check_panel(true)
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child)
timer:stop(); timer:close()
vim.fn.delete(root, 'rf')
if not ok then error(err) end
print('PASS immediate/delayed native panel identity, mouse, layout roundtrip and file return')
