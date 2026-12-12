local M = { closed_files = {} }
local api = vim.api
local preview = require('file_preview')
local responsive = require('layout_ui')
local changes_page = require('mobile_changes')
local panels = require('panel_chrome')
local registry = require('module_registry')
local contexts = require('source_context')
local function view() return require('diffview.lib').get_current_view() end
local function diff_ready(current)
  if not current or not current.cur_entry or current.nulled or not current.cur_layout then return false end
  for _, win in ipairs(current.cur_layout.windows) do
    if not win:is_file_open() then return false end
  end
  return #current.cur_layout.windows > 0
end
local function window_view(win)
  if not win or not api.nvim_win_is_valid(win) then return end
  local saved = api.nvim_win_call(win, vim.fn.winsaveview)
  saved.foldenable, saved.foldlevel = vim.wo[win].foldenable, vim.wo[win].foldlevel
  return saved
end
function M.capture_review()
  local current = view()
  if not current then return end
  local state = current.agent_ui_state or { files = {} }
  current.agent_ui_state = state
  local meta = M.review and M.review.tab == api.nvim_get_current_tabpage() and M.review or {}
  state.root, state.mode, state.revision, state.title = current.adapter.ctx.toplevel, meta.mode, meta.revision, meta.title
  if not state.mode then
    local types = require('diffview.vcs.rev').RevType
    state.mode = not current.left and 'history' or (current.right.type == types.STAGE and 'staged' or 'working')
    if current.left and current.left.commit and current.right.commit then
      state.mode, state.revision = 'compare', current.left.commit .. '..' .. current.right.commit
    end
  end
  state.layout = M.diff_layout
  local entry = current.cur_entry
  if entry then
    state.selected, state.kind = entry.path, entry.kind
    state.commit = entry.layout.b and entry.layout.b.file.rev.commit
    state.parent = entry.layout.a and entry.layout.a.file.rev.commit
    local key = entry.kind .. ':' .. entry.path
    local file = state.files[key] or {}; state.files[key] = file
    if diff_ready(current) then
      file.views = {}
      for _, side in ipairs({ 'a', 'b', 'c', 'd' }) do
        if current.cur_layout[side] then file.views[side] = window_view(current.cur_layout[side].id) end
      end
    end
  end
  local panel = current.panel and current.panel.winid
  if panel and api.nvim_win_is_valid(panel) then
    state.panel_width, state.panel_height, state.panel_view = api.nvim_win_get_width(panel), api.nvim_win_get_height(panel), window_view(panel)
  end
  local picker = M.inline_picker
  state.inline_active = picker ~= nil and not picker.closed
  if state.inline_active and picker:current() then
    state.inline = { file = picker:current().file, preview = window_view(picker.preview.win.win), list = window_view(picker.list.win.win) }
    state.inline_files = state.inline_files or {}
    state.inline_files[state.inline.file] = state.inline.preview
  end
  return state
end
function M.restore_review_views(state)
  local current = view()
  if not current or not state or not diff_ready(current) then return end
  current.agent_ui_state = state
  if state.panel_width and current.panel:is_open() then
    if current.panel.state.form == 'row' then
      api.nvim_win_set_height(current.panel.winid, state.panel_height)
      current.panel.config_producer.height = state.panel_height
    else
      api.nvim_win_set_width(current.panel.winid, math.min(state.panel_width, math.max(20, vim.o.columns - 30)))
      current.panel.config_producer.width = state.panel_width
    end
    if state.panel_view then api.nvim_win_call(current.panel.winid, function() vim.fn.winrestview(state.panel_view) end) end
  end
  local entry = current.cur_entry
  local file = state.files[entry.kind .. ':' .. entry.path]
  for side, saved in pairs(file and file.views or {}) do
    local win = current.cur_layout[side]
    if win and win:is_file_open() then
      vim.wo[win.id].foldenable, vim.wo[win.id].foldlevel = saved.foldenable, saved.foldlevel
      api.nvim_win_call(win.id, function() vim.fn.winrestview(saved) end)
    end
  end
end
local function cycle_diff_layout()
  local current, state = view(), M.capture_review()
  if not diff_ready(current) then return end
  current.emitter:once('file_open_post', function()
    vim.schedule(function() if view() == current then M.restore_review_views(state) end end)
  end)
  require('diffview.actions').cycle_layout()
end
local function stop_input()
  if vim.fn.mode():find('^[iRt]') then vim.cmd.stopinsert() end
end
function M.file_directory()
  local state = responsive.active() and responsive.state()
  local buf = state and state.buf or api.nvim_get_current_buf()
  if (not api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= '') and M.edit_win and api.nvim_win_is_valid(M.edit_win) then buf = api.nvim_win_get_buf(M.edit_win) end
  if api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == '' then
    local path = api.nvim_buf_get_name(buf)
    if path ~= '' and not path:match('^%a[%w+.-]*://') then
      local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
      if dir ~= '/' and vim.fn.isdirectory(dir) == 1 then return dir end
    end
  end
  local cwd = vim.fn.getcwd()
  return cwd ~= '/' and vim.fn.isdirectory(cwd) == 1 and cwd or vim.uv.os_homedir()
end

function M.project_root()
  local fallback
  local buf = api.nvim_get_current_buf()
  if vim.bo[buf].buftype ~= '' or api.nvim_buf_get_name(buf):match('^%a[%w+.-]*://') then
    if M.edit_win and api.nvim_win_is_valid(M.edit_win) then buf = api.nvim_win_get_buf(M.edit_win) end
  end
  local path = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype == '' and path ~= '' and not path:match('^%a[%w+.-]*://') then
    local dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
    if vim.fn.isdirectory(dir) == 1 then
      local root = vim.fs.root(dir, '.git')
      if root then M.workspace_root = root; return root end
      fallback = dir
    end
  end
  if M.workspace_root and vim.fs.root(M.workspace_root, '.git') then return M.workspace_root end
  local cwd = vim.fn.getcwd()
  local root = vim.fs.root(cwd, '.git')
  if root then M.workspace_root = root; return root end
  for _, candidate in ipairs(api.nvim_list_bufs()) do
    if vim.bo[candidate].buftype == '' then
      local name = api.nvim_buf_get_name(candidate)
      if name ~= '' then
        root = vim.fs.root(vim.fs.dirname(name), '.git')
        if root then M.workspace_root = root; return root end
      end
    end
  end
  return fallback or cwd
end
function M.show_tree()
  if responsive.native_panel() then return end
  if responsive.active() then responsive.ensure(); return end
  vim.cmd('Neotree show position=left dir=' .. vim.fn.fnameescape(M.file_directory()))
  M.show_activity()
end

local activity = {
  { '▤', 'files', 'Files' }, { '⌕', 'search', 'Search' }, { '⑂', 'diff', 'Changes' },
  { '>_', 'terminal', 'Terminal' }, { '$', 'usage', 'Usage' }, { '⋯', 'more', 'More' },
}
local activity_width = 14
local activity_ns = api.nvim_create_namespace('AgentActivity')
local changes_ns = api.nvim_create_namespace('AgentChangesSeparators')
function M.decorate_changes(current)
  current = current or view()
  if not current or view() ~= current or not current.panel then return end
  local panel = current.panel
  if not panel.winid or not api.nvim_win_is_valid(panel.winid) or not panel.bufid or not api.nvim_buf_is_valid(panel.bufid)
    or vim.bo[panel.bufid].filetype ~= 'DiffviewFiles' then return end
  vim.wo[panel.winid].signcolumn = 'no'
  vim.wo[panel.winid].conceallevel = 2
  vim.wo[panel.winid].concealcursor = 'nvic'
  if current.agent_changes_buffer ~= panel.bufid then
    current.agent_changes_buffer = panel.bufid
    api.nvim_buf_attach(panel.bufid, false, { on_lines = function()
      vim.schedule(function() M.decorate_changes(current) end)
    end })
  end
  api.nvim_buf_clear_namespace(panel.bufid, changes_ns, 0, -1)
  if not panel.components then return end
  local rows, indents, max_indent = {}, {}, 0
  panel.components.comp:deep_some(function(comp)
    if comp.name == 'file' and comp.lstart >= 0 and comp.lend > comp.lstart then rows[#rows + 1] = comp.lend - 1 end
    if (comp.name == 'file' or comp.name == 'dir_name') and comp.lstart >= 0 and comp.lend > comp.lstart then
      local line = api.nvim_buf_get_lines(panel.bufid, comp.lstart, comp.lstart + 1, false)[1] or ''
      local indent = #(line:match('^..( +)') or '')
      indents[#indents + 1] = { row = comp.lstart, width = indent }
      max_indent = math.max(max_indent, indent)
    end
  end)
  -- Use one uniform step so deeper children always stay to the right of their parents.
  if max_indent > math.max(4, math.floor(api.nvim_win_get_width(panel.winid) / 4)) then
    for _, indent in ipairs(indents) do
      for offset = 1, indent.width - 1, 2 do
        api.nvim_buf_set_extmark(panel.bufid, changes_ns, indent.row, 2 + offset,
          { end_col = 3 + offset, conceal = '' })
      end
    end
  end
  table.sort(rows)
  local rule = string.rep('─', api.nvim_win_get_width(panel.winid))
  for index = 1, #rows - 1 do
    api.nvim_buf_set_extmark(panel.bufid, changes_ns, rows[index], 0,
      { virt_lines = { { { rule, 'Comment' } } }, virt_lines_leftcol = true })
  end
end
function M.show_activity()
  if responsive.native_panel() and not responsive.panel_activity() then return end
  if #api.nvim_list_uis() == 0 or responsive.active() then return end
  if M.activity_buf and api.nvim_buf_is_valid(M.activity_buf) then M.render_activity() end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if vim.bo[api.nvim_win_get_buf(win)].filetype == 'agent-activity' then
      if api.nvim_win_get_position(win)[2] ~= 0 then
        api.nvim_win_call(win, function() vim.cmd('wincmd H'); api.nvim_win_set_width(win, activity_width) end)
      end
      return
    end
  end
  if not M.activity_buf or not api.nvim_buf_is_valid(M.activity_buf) then
    M.activity_buf = api.nvim_create_buf(false, true)
    M.activity_items = nil
    vim.bo[M.activity_buf].filetype = 'agent-activity'
    vim.bo[M.activity_buf].bufhidden = 'hide'
    M.render_activity()
    vim.keymap.set('n', '<CR>', function() M.activity_select(api.nvim_win_get_cursor(0)[1]) end, { buffer = M.activity_buf })
    local function activity_move(delta)
      local items = M.activity_items or activity
      if #items == 0 then return end
      local line = api.nvim_win_get_cursor(0)[1]
      local index = math.max(1, math.min(#items, math.floor((line + 1) / 2) + delta))
      api.nvim_win_set_cursor(0, { (index - 1) * 2 + 1, 0 })
    end
    for key, delta in pairs({ ['j'] = 1, ['<Down>'] = 1, ['k'] = -1, ['<Up>'] = -1 }) do
      vim.keymap.set('n', key, function() activity_move(delta) end, { buffer = M.activity_buf, desc = 'Move activity selection' })
    end
  end
  local win = api.nvim_open_win(M.activity_buf, false, { split = 'left', win = -1, width = activity_width })
  contexts.mark_chrome(win)
  for name, value in pairs({ number = false, relativenumber = false, signcolumn = 'no', foldcolumn = '0',
    statuscolumn = '', wrap = false, cursorline = false, winfixwidth = true, winbar = ' ' }) do
    vim.wo[win][name] = value
  end
  vim.wo[win].winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity,EndOfBuffer:AgentActivity,'
    .. 'WinSeparator:AgentActivity,WinBar:AgentActivity,WinBarNC:AgentActivity'
  M.highlight_activity()
  responsive.capture_desktop()
end
function M.render_activity()
  local items, lines = {}, {}
  for _, item in ipairs(activity) do
    items[#items + 1] = item
    lines[#lines + 1] = ' ' .. item[1] .. ' ' .. item[3]; lines[#lines + 1] = ''
  end
  for _, panel in ipairs(panels.navigation()) do
    if not registry.owns(panel.id) then
      local item = { '▤', 'panel:' .. panel.id, panel.label, panel.navigate }
      items[#items + 1] = item
      lines[#lines + 1] = ' ' .. item[1] .. ' ' .. item[3]; lines[#lines + 1] = ''
    end
  end
  for _, entry in ipairs(registry.entries('activity')) do
    items[#items + 1] = { '▤', 'module:' .. entry.id, entry.label, false, entry }
    lines[#lines + 1] = ' ▤ ' .. entry.label .. (entry.enabled and '' or ' · unavailable')
    lines[#lines + 1] = ''
  end
  if not vim.deep_equal(items, M.activity_items) then
    vim.bo[M.activity_buf].modifiable = true
    api.nvim_buf_set_lines(M.activity_buf, 0, -1, false, lines)
    vim.bo[M.activity_buf].modifiable = false
    M.activity_items = items
  end
  M.highlight_activity()
end
function M.highlight_activity()
  if not M.activity_buf or not api.nvim_buf_is_valid(M.activity_buf) then return end
  api.nvim_buf_clear_namespace(M.activity_buf, activity_ns, 0, -1)
  local active = M.active_tool or 'files'
  local attached = panels.current()
  if attached then active = 'panel:' .. attached.id
  elseif active:match('^panel:') then active = 'files' end
  for index, item in ipairs(M.activity_items or activity) do
    if (item[5] and item[5].selected) or (not item[5] and item[2] == active) then
      api.nvim_buf_set_extmark(M.activity_buf, activity_ns, (index - 1) * 2, 0, { line_hl_group = 'AgentActivityActive' })
    end
  end
end
function M.activity_select(line)
  if line % 2 == 0 then return end
  local item = (M.activity_items or activity)[(line + 1) / 2]
  if not item then return end
  if item[5] then
    local source = M.module_activity_source
    local batch = source and registry.begin(source)
    if not batch then return end
    for _, entry in ipairs(registry.entries('activity', batch)) do
      if entry.id == item[5].id then return entry.action() end
    end
    return
  end
  M.active_tool = item[2]
  M.highlight_activity()
  if item[4] then item[4]() else M[item[2]]() end
end
function M.module_activity_pointer(phase)
  local pos = vim.fn.getmousepos()
  if phase ~= 'release' then M.module_press = nil end
  if phase == 'cancel' then return end
  local item = (M.activity_items or {})[(pos.line + 1) / 2]
  if phase == 'press' then
    if not item or not item[5] then return end
    local source = api.nvim_get_current_win()
    if contexts.is_chrome(source) then source = M.module_activity_source end
    local batch = source and registry.begin(source)
    if not batch then return end
    for _, entry in ipairs(registry.entries('activity', batch)) do
      if entry.id == item[5].id then
        M.module_press = { entry = entry, win = pos.winid, row = pos.screenrow, col = pos.screencol }
      end
    end
  elseif phase == 'release' then
    local press = M.module_press; M.module_press = nil
    if press and item and item[5] and press.entry.id == item[5].id and press.win == pos.winid
      and press.row == pos.screenrow and press.col == pos.screencol then press.entry.action() end
  end
end

function M.back()
  M.close_inline()
  local current = view()
  if current then
    local entry = current.cur_entry
    if entry then M.review_path = vim.fs.joinpath(current.adapter.ctx.toplevel, entry.path) end
    vim.cmd.DiffviewClose()
  end
end

function M.editor()
  M.back()
  if responsive.active() then responsive.editor(); return end
  if vim.bo.buftype == '' and not api.nvim_buf_get_name(0):match('^diffview://') then return end
  if M.edit_win and api.nvim_win_is_valid(M.edit_win)
    and api.nvim_win_get_tabpage(M.edit_win) == api.nvim_get_current_tabpage()
    and vim.bo[api.nvim_win_get_buf(M.edit_win)].buftype == '' then
    api.nvim_set_current_win(M.edit_win)
    stop_input()
    return
  end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if vim.bo[api.nvim_win_get_buf(win)].buftype == '' then
      api.nvim_set_current_win(win)
      stop_input()
      return
    end
  end
  if vim.bo.filetype == 'neo-tree' then
    local tree = api.nvim_get_current_win()
    vim.cmd('rightbelow vnew')
    api.nvim_win_set_width(tree, 32)
  else
    if vim.bo.buftype == 'terminal' then M.terminal_buf = api.nvim_get_current_buf() end
    vim.cmd.enew()
  end
  M.edit_win = api.nvim_get_current_win()
end

local function working_file()
  local current = view()
  if current then
    if vim.bo.buftype ~= '' then
      local main = current.cur_layout and current.cur_layout:get_main_win()
      if main and api.nvim_win_is_valid(main.id) then api.nvim_set_current_win(main.id) end
    end
    if api.nvim_buf_get_name(0):match('^diffview://') or vim.bo.buftype ~= '' then
      vim.notify('Select a WORKING TREE file. Git review versions are read-only.', vim.log.levels.INFO)
      return false
    end
  else M.editor() end
  return true
end

local function pin_file(buf)
  preview.pin(buf)
  vim.bo[buf].buflisted = true
  M.workspace_buffers = M.workspace_buffers or {}
  M.workspace_buffers[buf] = true
end

function M.save_as()
  if not working_file() then return end
  local buf = api.nvim_get_current_buf()
  pin_file(buf)
  responsive.touch_input({ prompt = 'Save as: ', completion = 'file', submit = 'Save' }, function(path)
    if path and path ~= '' and api.nvim_buf_is_valid(buf) then
      M.back()
      api.nvim_buf_call(buf, function() vim.cmd.saveas(vim.fn.fnameescape(path)) end)
      M.editor()
      api.nvim_set_current_buf(buf)
    end
  end)
end

function M.save()
  if not working_file() then return end
  pin_file(api.nvim_get_current_buf())
  if api.nvim_buf_get_name(0) == '' then M.save_as() else vim.cmd.write() end
end

function M.buffer(id, clicks)
  M.editor(); api.nvim_set_current_buf(id)
  if responsive.active() then responsive.remember(responsive.state()); responsive.decorate(responsive.state()) end
  if clicks and clicks >= 2 then preview.pin(id) end
end
function M.open_file(path, pinned)
  local origin = responsive.active() and responsive.state()
  local from_files = origin and origin.kind == 'files'
  M.editor()
  local old = api.nvim_get_current_buf()
  local empty = api.nvim_buf_get_name(old) == '' and not vim.bo[old].modified
  local buf = preview.open(path, pinned)
  if responsive.active() then
    local state = responsive.state()
    state.file_returns = state.file_returns or {}
    state.file_returns[buf] = from_files and vim.deepcopy(state.files) or nil
    responsive.remember(state); responsive.decorate(state)
  end
  if empty and old ~= buf then vim.bo[old].buflisted = false end
  return buf
end
function M.tree_open(state, pinned)
  local node = state.tree:get_node()
  if node.type == 'directory' then
    if not pinned then require('neo-tree.sources.filesystem.commands').toggle_node(state) end
  elseif node.type == 'file' then M.open_file(node.path or node:get_id(), pinned) end
end
function M.tree_mouse(state, pinned, context)
  local pos = vim.fn.getmousepos()
  if pos.winid ~= state.winid or pos.line == 0 then return end
  api.nvim_set_current_win(state.winid)
  api.nvim_win_set_cursor(state.winid, { pos.line, math.max(0, pos.column - 1) })
  require('neo-tree.ui.renderer').position.save(state, true)
  if context then M.tree_menu(state); return end
  M.tree_open(state, pinned)
  if not responsive.active() and not pinned and api.nvim_win_is_valid(state.winid) then api.nvim_set_current_win(state.winid) end
end
function M.mouse(button, double)
  local pos = vim.fn.getmousepos()
  if #M.outside_popups(pos.winid) > 0 then
    return '<Cmd>lua AgentUI.popup_mouse(' .. string.format('%q, %s', button, tostring(double)) .. ')<CR>'
  end
  if button == 'left' and (panels.is_chrome(pos.winid) or panels.content_target(pos)) then
    return panels.capture_pointer(double and 'cancel' or 'press')
  end
  if button == 'left' and changes_page.target(pos) then
    return '<Cmd>lua require("mobile_changes").pointer("' .. (double and 'cancel' or 'press') .. '")<CR>'
  end
  if button == 'left' and responsive.inline_target(pos) then
    return '<Cmd>lua AgentLayout.inline_pointer("' .. (double and 'cancel' or 'press') .. '")<CR>'
  end
  local current = not responsive.active() and not M.inline_picker and view()
  local panel = current and current.panel and current.panel.winid
  if button == 'left' and not double and panel and api.nvim_win_is_valid(panel) then
    local at = api.nvim_win_get_position(panel)
    if pos.screencol == at[2] + api.nvim_win_get_width(panel) + 1
      and pos.screenrow > at[1] and pos.screenrow <= at[1] + api.nvim_win_get_height(panel) + 1 then
      M.panel_drag = current
    end
  end
  if api.nvim_win_is_valid(pos.winid) and vim.w[pos.winid].agent_popup_button then
    if responsive.active() then responsive.ignore_release = true end
    return '<Cmd>lua AgentUI.close_window(' .. pos.winid .. ')<CR>'
  end
  local key = button == 'right' and '<RightMouse>' or (double and '<2-LeftMouse>' or '<LeftMouse>')
  if api.nvim_win_is_valid(pos.winid) and vim.w[pos.winid].agent_mobile_status then
    local state = responsive.state()
    responsive.ignore_release = true
    if not state or pos.line ~= state.status_height then return '<Ignore>' end
    if state.layout_first and pos.wincol >= state.layout_first then
      return '<Cmd>lua AgentLayout.layout_menu()<CR>'
    end
    if state.more_first and pos.wincol >= state.more_first and pos.wincol < state.more_first + 8 then return '<Cmd>lua AgentLayout.menu()<CR>' end
    if button == 'left' and not double and state.status_targets and #state.status_targets > 0 then
      responsive.ignore_release = nil
      return '<Cmd>lua AgentLayout.status_pointer("press")<CR>'
    end
    return '<Ignore>'
  end
  if vim.o.laststatus == 3 and pos.screenrow == vim.o.lines - vim.o.cmdheight then return key end
  if api.nvim_win_is_valid(pos.winid) and pos.line > 0 and pos.wincol <= api.nvim_win_get_width(pos.winid) then
    if vim.w[pos.winid].agent_mobile_tabs then
      if button ~= 'left' then return '<Ignore>' end
      return '<Cmd>lua AgentLayout.tab_pointer("press",' .. tostring(double) .. ')<CR>'
    end
    if vim.w[pos.winid].agent_mobile_toolbar then
      if button ~= 'left' or double then return '<Cmd>lua AgentLayout.toolbar_pointer("cancel")<CR>' end
      return '<Cmd>lua AgentLayout.toolbar_pointer("press")<CR>'
    end
    if vim.w[pos.winid].agent_mobile_navigation then
      if double or button ~= 'left' then return '<Cmd>lua AgentLayout.navigation_pointer("cancel")<CR>' end
      return (vim.fn.mode() == 't' and '<C-\\><C-n>' or '')
        .. '<Cmd>lua AgentLayout.navigation_pointer("press")<CR>'
    end
    if responsive.popup and pos.winid == responsive.popup.header_win then
      responsive.ignore_release = true
      return '<Cmd>lua AgentLayout.menu_control_click(' .. pos.wincol .. ',' .. pos.line .. ')<CR>'
    end
    local buf = api.nvim_win_get_buf(pos.winid)
    if vim.bo[buf].filetype == 'agent-activity' then
      local item = (M.activity_items or {})[(pos.line + 1) / 2]
      if item and item[5] then
        return '<Cmd>lua AgentUI.module_activity_pointer("' .. (double and 'cancel' or 'press') .. '")<CR>'
      end
      return button == 'left' and ((vim.fn.mode() == 't' and '<C-\\><C-n>' or '')
        .. '<Cmd>lua AgentUI.activity_select(vim.fn.getmousepos().line)<CR>') or '<Ignore>'
    end
    if vim.bo[buf].filetype == 'neo-tree' then
      return (vim.fn.mode() == 't' and '<C-\\><C-n>' or '')
        .. '<Cmd>lua AgentUI.mouse_tree(' .. tostring(double) .. ', ' .. tostring(button == 'right') .. ')<CR>'
    end
    if button == 'left' and (vim.bo[buf].filetype == 'DiffviewFiles' or vim.bo[buf].filetype == 'DiffviewFileHistory') then
      if double then return '<Ignore>' end
      return key .. '<Cmd>lua require("diffview.actions").select_entry()<CR>'
    end
    local image_link = vim.bo[buf].filetype == 'markdown'
      and (api.nvim_buf_get_lines(buf, pos.line - 1, pos.line, false)[1] or ''):find('!%[.-%]%(')
    if button == 'left' and not double and vim.bo[buf].buftype == '' and vim.bo[buf].modifiable
      and not image_link and not view() then
      return key .. '<Cmd>startinsert<CR>'
    end
  end
  if double and pos.screenrow == 1 then
    return key .. '<Cmd>lua require("file_preview").pin(vim.api.nvim_get_current_buf())<CR>'
  end
  return key
end
function M.outside_popups(target)
  local config = target ~= 0 and api.nvim_win_is_valid(target) and api.nvim_win_get_config(target) or nil
  local inside = config and config.relative ~= ''
  if inside and config.focusable == false then return {} end
  local prompt = config and vim.w[target].agent_picker
  local menu = config and vim.w[target].agent_mobile_menu
  local wins = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local options = api.nvim_win_get_config(win)
    if options.relative ~= '' and not vim.w[win].agent_inline_diff and not vim.w[win].agent_mobile_main and not vim.w[win].agent_mobile_toolbar and not vim.w[win].agent_mobile_navigation
      and not vim.w[win].agent_mobile_tabs and not vim.w[win].agent_mobile_status
      and win ~= target and (not prompt or vim.w[win].agent_picker ~= prompt)
      and (not menu or not vim.w[win].agent_mobile_menu)
      and (options.focusable ~= false or not inside) then wins[#wins + 1] = win end
  end
  table.sort(wins, function(a, b)
    return (api.nvim_win_get_config(a).focusable ~= false and 1 or 0)
      > (api.nvim_win_get_config(b).focusable ~= false and 1 or 0)
  end)
  return wins
end
function M.popup_mouse(button, double)
  for _, win in ipairs(M.outside_popups(vim.fn.getmousepos().winid)) do
    if api.nvim_win_is_valid(win) then M.close_window(win) end
  end
  if responsive.active() then responsive.ignore_release = true; return end
  -- Some popup providers finish closing their windows on the next event loop.
  vim.schedule(function()
    api.nvim_feedkeys(api.nvim_replace_termcodes(M.mouse(button, double), true, false, true), 'n', false)
  end)
end
function M.mouse_tree(double, context)
  stop_input()
  local state = require('neo-tree.sources.manager').get_state_for_window(vim.fn.getmousepos().winid)
  if state then M.tree_mouse(state, double, context) end
end
function M.scroll_tree(win, down)
  if not api.nvim_win_is_valid(win) then return end
  api.nvim_win_call(win, function() vim.cmd('normal! 3' .. string.char(down and 5 or 25)) end)
end
function M.tree_action(key, win)
  win = win or M.tree_context_win
  if not win or not api.nvim_win_is_valid(win) then return end
  local state = require('neo-tree.sources.manager').get_state_for_window(win)
  if not state then return end
  api.nvim_set_current_win(win)
  local mapping = state.resolved_mappings[key]
  if mapping then mapping.handler() end
end
function M.tree_add(win) M.tree_action('a', win) end
function M.tree_refresh(win) M.tree_action('R', win) end
function M.tree_menu(state)
  M.tree_context_win = state.winid
  if next(vim.fn.menu_info('TreeMenu')) then vim.cmd('aunmenu TreeMenu') end
  for _, item in ipairs({ { 'New file', 'a' }, { 'New folder', 'A' }, { 'Rename', 'r' },
    { 'Copy', 'y' }, { 'Cut', 'x' }, { 'Paste', 'p' }, { 'Delete', 'd' }, { 'Refresh', 'R' } }) do
    vim.cmd('amenu TreeMenu.' .. item[1]:gsub(' ', '\\ ')
      .. " <Cmd>lua AgentUI.tree_action('" .. item[2] .. "')<CR>")
  end
  vim.cmd('amenu TreeMenu.Copy\\ path <Cmd>lua AgentUI.copy_path(false,AgentUI.tree_context_win)<CR>')
  vim.cmd('amenu TreeMenu.Copy\\ relative\\ path <Cmd>lua AgentUI.copy_path(true,AgentUI.tree_context_win)<CR>')
  require('media_preview').popup('TreeMenu')
end
function M.copy_path(relative, win)
  local state = responsive.active() and responsive.state()
  win = win or (state and state.win) or api.nvim_get_current_win()
  local path
  if api.nvim_win_is_valid(win) and vim.bo[api.nvim_win_get_buf(win)].filetype == 'neo-tree' then
    local tree = require('neo-tree.sources.manager').get_state_for_window(win)
    local node = tree and tree.tree and tree.tree:get_node(api.nvim_win_get_cursor(win)[1])
    path = node and (node.type == 'file' or node.type == 'directory') and (node.path or node:get_id())
  else
    local buf = state and state.buf or (api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win))
    if buf and api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == '' then path = api.nvim_buf_get_name(buf) end
  end
  if not path or path == '' or path:match('^%a[%w+.-]*://') then M.feedback('No file path'); return end
  local text = path
  if relative then
    local base, prefix = M.project_root(), ''
    local suffix = vim.fs.relpath(base, path)
    while suffix == nil and vim.fs.dirname(base) ~= base do
      base, prefix = vim.fs.dirname(base), prefix .. '../'
      suffix = vim.fs.relpath(base, path)
    end
    if suffix == '' or suffix == '.' then text = prefix == '' and '.' or prefix:sub(1, -2)
    else text = suffix and (prefix .. suffix) or path end
  end
  vim.fn.setreg('+', text)
  vim.fn.setreg('"', text)
  -- Also address the viewing terminal's clipboard when Neovim runs on another Mac.
  if vim.env.REX_SERVER or vim.env.SSH_CONNECTION then require('vim.ui.clipboard.osc52').copy('+')({ text }) end
  M.feedback(relative and 'Relative path copied' or 'Full path copied')
  -- Repaint after the out-of-band clipboard sequence and picker teardown.
  vim.schedule(function() vim.cmd('redraw!') end)
  return text
end
function M.notice(text)
  local state = responsive.active() and responsive.state()
  if not state then return false end
  state.notice = text
  responsive.status(state)
  return true
end
function M.clear_notice()
  local state = responsive.active() and responsive.state()
  if not state then return end
  state.notice = nil
  responsive.status(state)
end
function M.feedback(text)
  local state = responsive.active() and responsive.state()
  if not state then vim.notify(text); return end
  state.notice = text
  responsive.status(state)
  vim.defer_fn(function()
    if state.notice == text then
      state.notice = nil
      if responsive.active() and responsive.state() == state and api.nvim_win_is_valid(state.win) then responsive.status(state) end
    end
  end, 1800)
end
function M.copy_full_path() return M.copy_path(false) end
function M.copy_relative_path() return M.copy_path(true) end
function M.reopen_closed()
  while #M.closed_files > 0 do
    local file = table.remove(M.closed_files)
    if vim.fn.filereadable(file.path) == 1 then
      M.open_file(file.path, true)
      if file.view then vim.fn.winrestview(file.view) end
      return
    end
  end
  M.feedback('No closed file to reopen')
end
local function close_buffer(id, discard)
  local state = responsive.active() and responsive.state()
  local files = state and state.kind == 'editor' and api.nvim_win_get_buf(state.win) == id
    and state.file_returns and state.file_returns[id]
  local height = vim.o.cmdheight
  local listed = api.nvim_buf_is_valid(id) and vim.bo[id].buflisted
  local path = listed and vim.bo[id].buftype == '' and api.nvim_buf_get_name(id)
  local win = listed and vim.fn.bufwinid(id) or -1
  local view = win > 0 and api.nvim_win_call(win, vim.fn.winsaveview) or nil
  M.back()
  require('mini.bufremove').delete(id, discard)
  if path and path ~= '' and not path:match('^%a[%w+.-]*://') and (not api.nvim_buf_is_valid(id) or not vim.bo[id].buflisted) then
    M.closed_files[#M.closed_files + 1] = { path = path, view = view }
    if #M.closed_files > 20 then table.remove(M.closed_files, 1) end
    if state and state.file_returns then state.file_returns[id] = nil end
    if files and responsive.active() and responsive.state() == state then
      responsive.files(nil, files)
    end
  end
  vim.o.cmdheight = height
  vim.schedule(function() vim.o.cmdheight = height end)
end
function M.close_buffer(id)
  local state = responsive.active() and responsive.state()
  if not state or not api.nvim_buf_is_valid(id) or not vim.bo[id].modified then
    return close_buffer(id, false)
  end
  local tick, name = api.nvim_buf_get_changedtick(id), api.nvim_buf_get_name(id)
  local origin, kind = state.buf, state.kind
  local function current()
    return responsive.active() and responsive.state() == state and state.buf == origin and state.kind == kind
      and api.nvim_win_is_valid(state.win) and api.nvim_win_get_buf(state.win) == origin
      and api.nvim_buf_is_valid(id) and vim.bo[id].buflisted and vim.bo[id].modified
      and api.nvim_buf_get_changedtick(id) == tick and api.nvim_buf_get_name(id) == name
  end
  responsive.actions({
    { label = 'Keep editing', action = function() end },
    { label = 'Discard changes and close', action = function()
      if current() then close_buffer(id, true) end
    end },
  }, 'Unsaved: ' .. (name == '' and 'Untitled' or vim.fn.fnamemodify(name, ':t')),
    nil, false, nil, nil, { valid = current, escape = function() end })
end
function M.close_window(id)
  if not api.nvim_win_is_valid(id) then return end
  if vim.w[id].agent_inline_diff then M.close_inline(); return end
  if vim.w[id].agent_mobile_menu then responsive.dismiss(); return end
  if vim.w[id].agent_mobile_main then M.close(); return end
  local prompt = vim.w[id].agent_picker
  if prompt and api.nvim_buf_is_valid(prompt) then require('telescope.actions').close(prompt); return end
  if api.nvim_win_get_config(id).relative ~= '' then
    if vim.bo[api.nvim_win_get_buf(id)].filetype == 'neo-tree-popup' then
      api.nvim_win_call(id, function()
        local cancel = vim.fn.maparg('<Esc>', 'i', false, true)
        if cancel.callback then cancel.callback() else api.nvim_win_close(id, false) end
      end)
    else api.nvim_win_close(id, false) end
    return
  end
  api.nvim_set_current_win(id)
  if view() then
    if vim.bo.filetype == 'DiffviewFiles' then M.files() else M.back() end
    return
  end
  local buf = api.nvim_win_get_buf(id)
  if vim.b[buf].tessera_panel == true then
    local attached = panels.current()
    if attached and attached.win == id then panels.close(); return end
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      if win ~= id and vim.bo[api.nvim_win_get_buf(win)].filetype == 'agent-activity' then
        api.nvim_win_close(win, true)
      end
    end
    api.nvim_win_close(id, false)
    return
  end
  if vim.bo[buf].buftype == 'terminal' then M.terminal_buf = buf end
  local editors = 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if vim.bo[api.nvim_win_get_buf(win)].buftype == '' then editors = editors + 1 end
  end
  if vim.bo[buf].buftype == '' and editors == 1 then M.close_buffer(buf)
  else api.nvim_win_close(id, false) end
end
function M.tabline()
  local panel = responsive.native_panel()
  if panel then return ' %<%t' end
  if view() then
    local current = view().cur_layout
    local toggle = diff_ready(view()) and (current.name == 'diff2_horizontal' or current.name == 'diff2_vertical')
      and ('%@v:lua.AgentUI.layout@[ ' .. (current.name == 'diff2_horizontal' and '↕ Stack' or '↔ Columns') .. ' ]%X '
        .. '%@v:lua.AgentUI.inline_diff@[ ≡ Inline ]%X ') or ''
    local title = M.review and M.review.tab == api.nvim_get_current_tabpage() and M.review.title
      or ('Changes · ' .. vim.fn.fnamemodify(vim.fn.getcwd(), ':t'))
    return '%#BufferLineFill#%@v:lua.AgentUI.back@ ' .. responsive.button_label('Back') .. ' %X'
      .. '%#BufferLineBufferSelected# %<' .. title:gsub('%%', '%%%%')
      .. '%#BufferLineFill#%=' .. toggle .. '%@v:lua.AgentUI.change_mode@ ' .. responsive.button_label('Compare') .. ' %X'
      .. '%@v:lua.AgentUI.staged@ ' .. responsive.button_label('Staged') .. ' %X'
      .. (vim.o.columns > 90 and '%@v:lua.AgentUI.compare_branches@[ ' .. responsive.button_label('Branch') .. ' ]%X ' or '')
      .. (vim.o.columns > 90 and '%@v:lua.AgentUI.edit_file@ ' .. responsive.button_label('Edit file') .. ' %X' or '')
  end
  return _G.nvim_bufferline()
end
function M.tab_offset()
  if responsive.active() then return {} end
  local areas = {}
  local wins = api.nvim_tabpage_list_wins(0)
  table.sort(wins, function(a, b) return api.nvim_win_get_position(a)[2] < api.nvim_win_get_position(b)[2] end)
  for _, win in ipairs(wins) do
    local ft = vim.bo[api.nvim_win_get_buf(win)].filetype
    if api.nvim_win_get_config(win).relative == '' and (ft == 'agent-activity' or ft == 'neo-tree') then
      local width = api.nvim_win_get_width(win) + 1
      local label = ft == 'neo-tree' and ' ' .. vim.fn.fnamemodify(M.project_root(), ':t') or ''
      label = api.nvim_eval_statusline(label:gsub('%%', '%%%%'), { maxwidth = width }).str
      areas[#areas + 1] = { text = label:gsub('%%', '%%%%') .. string.rep(' ', width - vim.fn.strdisplaywidth(label)),
        link = ft == 'neo-tree' and 'NeoTreeNormal' or 'AgentActivity' }
    end
  end
  return areas
end
local function close_label(win)
  local button = api.nvim_win_get_config(win).relative ~= '' and '%#AgentCloseButton#[ × ]%*'
    or '%#AgentWinBarButton#[ × ]%*'
  return '%=' .. '%' .. win .. '@v:lua.AgentUI.close_window@' .. button .. '%X'
end
function M.winbar()
  local win = vim.g.statusline_winid or api.nvim_get_current_win()
  if vim.w[win].tessera_panel_role == 'chrome' or vim.w[win].tessera_panel_role == 'content' then return '' end
  if vim.w[win].agent_mobile_main then return '' end
  if api.nvim_win_get_config(win).relative ~= '' then return '' end
  local buf = api.nvim_win_get_buf(win)
  if vim.b[buf].tessera_panel == true then return ' %<%t' .. close_label(win) end
  if vim.bo[buf].filetype == 'neo-tree' then
    local function tree_button(action, label)
      return '%#AgentWinBarButton#%' .. win .. '@v:lua.AgentUI.' .. action .. '@[ ' .. label .. ' ]%X%*'
    end
    return ' EXPLORER%=' .. tree_button('find', '⌕') .. ' ' .. tree_button('tree_add', '+')
      .. ' ' .. tree_button('tree_refresh', '↻') .. close_label(win)
  end
  local label = vim.bo[buf].filetype == 'DiffviewFiles' and ' Changes'
    or (vim.bo[buf].buftype == 'terminal' and ' TERMINAL' or ' %<%t %m')
  if vim.bo[buf].buftype == '' then
    local name = api.nvim_buf_get_name(buf)
    local path = name == '' and 'Untitled' or (vim.fs.relpath(M.workspace_root or vim.fn.getcwd(), name) or vim.fn.fnamemodify(name, ':~'))
    label = ' %<' .. path:gsub('/', ' › '):gsub('%%', '%%%%') .. ' %m'
  end
  return label .. require('media_preview').controls(buf, win)
    .. (vim.bo[buf].filetype == 'image' and '' or close_label(win))
end
local file_winbar = '%!v:lua.AgentUI.winbar()'
function M.sync_winbars()
  for _, win in ipairs(api.nvim_list_wins()) do
    local value = vim.wo[win].winbar
    local role = vim.w[win].tessera_panel_role
    if role == 'chrome' or role == 'content' then
      if value ~= '' then vim.wo[win].winbar = '' end
    elseif api.nvim_win_get_config(win).relative == '' then
      if value == '' then vim.wo[win].winbar = file_winbar end
    elseif value == file_winbar then
      vim.wo[win].winbar = ''
    end
  end
end
function M.restore_tree()
  for _, tab in ipairs(api.nvim_list_tabpages()) do
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      local buf = api.nvim_win_get_buf(win)
      if api.nvim_buf_get_name(buf):match('neo%-tree [^ ]+ %[%d+%]')
        and not pcall(api.nvim_buf_get_var, buf, 'neo_tree_source')
        and #api.nvim_tabpage_list_wins(tab) > 1 then
        api.nvim_win_close(win, false)
      end
    end
  end
  require('neo-tree.ui.renderer').clean_invalid_neotree_buffers(true)
  M.show_tree()
end
function M.new_file() M.editor(); vim.cmd.enew() end
function M.close()
  if responsive.active() then
    local state = responsive.state()
    if not state or state.start then return end
    if state.kind ~= 'editor' then M.editor(); return end
    if api.nvim_win_get_buf(state.win) == state.buf then M.close_buffer(state.buf) end
    return
  end
  if view() then M.back() else M.editor(); require('mini.bufremove').delete() end
end
function M.find()
  if not responsive.active() then M.editor() end
  require('telescope.builtin').find_files(vim.tbl_extend('force', responsive.picker_options('Find files'),
    { cwd = M.project_root(), attach_mappings = M.picker_controls }))
end
function M.search()
  if not responsive.active() then M.editor() end
  require('telescope.builtin').live_grep(vim.tbl_extend('force', responsive.picker_options('Search'),
    { cwd = M.project_root(), attach_mappings = M.picker_controls }))
end
function M.buffers() responsive.buffers() end
function M.ui_mode(mode) responsive.set_mode(mode) end
function M.picker_headers()
  local current = M.active_picker
  if not current or not api.nvim_buf_is_valid(current.prompt) then M.active_picker = nil; return end
  local anchor, top, right
  for _, key in ipairs({ 'prompt_win', 'results_win', 'preview_win' }) do
    local win = current.picker[key]
    local border = current.picker[key:gsub('_win$', '_border')]
    if border and border.winid and api.nvim_win_is_valid(border.winid) then
      vim.w[border.winid].agent_picker = current.prompt
      vim.wo[border.winid].winbar = ''
    end
    if win and api.nvim_win_is_valid(win) then
      if api.nvim_win_get_config(win).mouse == false then api.nvim_win_set_config(win, { focusable = true, mouse = true }) end
      vim.w[win].agent_picker = current.prompt
      vim.wo[win].winbar = ''
      local pos = api.nvim_win_get_position(win)
      local edge = pos[2] + api.nvim_win_get_width(win)
      if not anchor or pos[1] < top or (pos[1] == top and edge > right) then
        anchor, top, right = win, pos[1], edge
      end
    end
  end
  if not anchor then return end
  local close_lines = responsive.active() and responsive.button_lines('Close', math.min(9, vim.o.columns), responsive.icon('Close')) or { '[ × ]' }
  local close_width = vim.fn.strdisplaywidth(close_lines[1])
  local config = { relative = 'win', win = anchor, row = -#close_lines, col = math.max(0, api.nvim_win_get_width(anchor) - close_width),
    width = close_width, height = #close_lines, border = 'none', style = 'minimal', focusable = true, mouse = true,
    zindex = (api.nvim_win_get_config(anchor).zindex or 50) + 1 }
  if responsive.active() then
    config.relative, config.win = 'editor', nil
    config.row, config.col = 0, math.max(0, vim.o.columns - close_width)
  end
  -- Mask the underlying tab strip as a single picker header, so that the
  -- visible return and close targets never belong to different layers.
  if responsive.active() and config.col >= 3 then
    local title = current.picker.prompt_title == 'Search' and 'Search text' or 'Find file'
    local header = vim.tbl_extend('force', config, { col = 0, width = config.col, focusable = false })
    if current.title_win and api.nvim_win_is_valid(current.title_win) then
      api.nvim_win_set_config(current.title_win, header)
    else
      local buf = api.nvim_create_buf(false, true)
      vim.bo[buf].bufhidden = 'wipe'
      current.title_win = api.nvim_open_win(buf, false, header)
      vim.w[current.title_win].agent_picker = current.prompt
      vim.wo[current.title_win].winhighlight = 'Normal:AgentActivityActive,NormalNC:AgentActivityActive'
    end
    local buf = api.nvim_win_get_buf(current.title_win)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, responsive.button_lines(title, config.col))
    vim.bo[buf].modifiable = false
  elseif current.title_win and api.nvim_win_is_valid(current.title_win) then
    api.nvim_win_close(current.title_win, true)
  end
  if current.close_win and api.nvim_win_is_valid(current.close_win) then
    api.nvim_win_set_config(current.close_win, config)
  else
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'agent-popup-close'
    api.nvim_buf_set_lines(buf, 0, -1, false, close_lines)
    vim.bo[buf].modifiable = false
    current.close_win = api.nvim_open_win(buf, false, config)
    vim.w[current.close_win].agent_picker = current.prompt
    vim.w[current.close_win].agent_popup_button = true
    vim.wo[current.close_win].winbar = ''
    vim.wo[current.close_win].winhighlight = 'Normal:AgentCloseButton,NormalNC:AgentCloseButton'
  end
  local buf = api.nvim_win_get_buf(current.close_win)
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, close_lines)
  vim.bo[buf].modifiable = false
end
function M.picker_controls(prompt, map)
  local picker = require('telescope.actions.state').get_current_picker(prompt)
  local origin = picker.original_win_id
  local current = { prompt = prompt, picker = picker,
    terminal = responsive.active() and api.nvim_win_is_valid(origin) and vim.bo[api.nvim_win_get_buf(origin)].buftype == 'terminal' and origin }
  M.active_picker = current
  api.nvim_create_autocmd('BufWipeout', { buffer = prompt, once = true, callback = function()
    if current.title_win and api.nvim_win_is_valid(current.title_win) then api.nvim_win_close(current.title_win, true) end
    if current.close_win and api.nvim_win_is_valid(current.close_win) then api.nvim_win_close(current.close_win, false) end
    if M.active_picker == current then M.active_picker = nil end
    vim.schedule(function()
      responsive.update()
      if current.terminal and api.nvim_win_is_valid(current.terminal)
        and api.nvim_get_current_win() == current.terminal and vim.bo.buftype == 'terminal' then
        responsive.resume_input(current.terminal)
      end
    end)
  end })
  local pinned = false
  local actions = require('telescope.actions')
  actions.select_default:replace(function()
    local entry = require('telescope.actions.state').get_selected_entry()
    local path = entry and require('telescope.from_entry').path(entry)
    if not path then return end
    actions.close(prompt)
    vim.schedule(function()
      local buf = M.open_file(path, pinned)
      if entry.lnum then
        api.nvim_win_set_cursor(0, { math.min(entry.lnum, api.nvim_buf_line_count(buf)), math.max(0, (entry.col or 1) - 1) })
      end
    end)
  end)
  local function mouse(double)
    local pos = vim.fn.getmousepos()
    if pos.winid == current.title_win then return end
    if #M.outside_popups(pos.winid) > 0 then M.popup_mouse('left', double); return end
    if api.nvim_win_is_valid(pos.winid) and vim.w[pos.winid].agent_popup_button then
      if responsive.active() then responsive.ignore_release = true end
      actions.close(prompt)
    elseif double then pinned = true; actions.double_mouse_click(prompt)
    else
      if responsive.active() and pos.winid == picker.results_win and pos.line > 0 then
        responsive.ignore_release = true
        actions.double_mouse_click(prompt)
      else actions.mouse_click(prompt) end
    end
  end
  map({ 'i', 'n' }, '<2-LeftMouse>', function() mouse(true) end)
  map({ 'i', 'n' }, '<LeftMouse>', function() mouse(false) end)
  vim.schedule(M.picker_headers)
  return true
end
function M.files()
  if panels.files() then return end
  if responsive.active() then responsive.files(); return end
  if view() then require('diffview.actions').toggle_files(); vim.schedule(M.adapt)
  else vim.cmd('Neotree toggle position=left dir=' .. vim.fn.fnameescape(M.file_directory())) end
  vim.schedule(M.show_activity)
end

local function layout()
  if M.diff_layout then return M.diff_layout end
  local current = view()
  local available = vim.o.columns - 34 - activity_width
  local cur = current and current.cur_layout
  if cur and cur.a and cur.b and cur.a.id and cur.b.id and api.nvim_win_is_valid(cur.a.id) and api.nvim_win_is_valid(cur.b.id) then
    local a, b = api.nvim_win_get_width(cur.a.id), api.nvim_win_get_width(cur.b.id)
    available = cur.name == 'diff2_horizontal' and a + b + 1 or math.max(a, b)
  end
  return available / 2 - 8 < 72 and 'diff2_vertical' or 'diff2_horizontal'
end
function M.adapt()
  local current = view()
  if not diff_ready(current) then return end
  local name = current.cur_layout and current.cur_layout.name
  if (name == 'diff2_horizontal' or name == 'diff2_vertical') and name ~= layout() then
    cycle_diff_layout()
  end
end

local function review(mode, revision, root, title)
  root = root or M.project_root()
  if not vim.fs.root(root, '.git') then vim.notify('No Git repository for the current file', vim.log.levels.INFO); return end
  M.workspace_buffers = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted then M.workspace_buffers[buf] = true end
  end
  local origin = api.nvim_get_current_tabpage()
  if M.review and api.nvim_tabpage_is_valid(M.review.tab) then
    api.nvim_set_current_tabpage(M.review.tab)
    if M.review.mode == mode and M.review.root == root and M.review.revision == revision then return end
    M.back()
    if api.nvim_tabpage_is_valid(origin) then api.nvim_set_current_tabpage(origin) end
  else
    M.back()
  end
  local config = require('diffview.config').get_config()
  config.view.default.layout = layout()
  if M.diff_panel_width then config.file_panel.win_config.width = math.min(M.diff_panel_width, math.max(20, vim.o.columns - 40)) end
  local args = { '-C=' .. root }
  if revision then args[#args + 1] = revision end
  if mode == 'staged' then args[#args + 1] = '--cached' end
  if M.review_path then args[#args + 1] = '--selected-file=' .. M.review_path end
  require('diffview').open(args)
  if view() then
    M.review = { tab = api.nvim_get_current_tabpage(), mode = mode, root = root, revision = revision, title = title }
  end
end
function M.restore_review(state)
  M.diff_layout = state.layout
  M.review_path = state.selected and vim.fs.joinpath(state.root, state.selected) or nil
  if state.mode == 'history' then
    M.editor()
    require('diffview').file_history(nil, { '-C=' .. state.root, '--', M.review_path or api.nvim_buf_get_name(0) })
  else review(state.mode, state.revision, state.root, state.title) end
  local current = view()
  if not current then return end
  current.agent_ui_state = state
  local function restore()
    vim.schedule(function()
      if view() ~= current then return end
      if state.mode == 'history' and state.commit and current.cur_entry.layout.b.file.rev.commit ~= state.commit then
        for _, file in ipairs(current.panel:list_files()) do
          if file.path == state.selected and file.layout.b.file.rev.commit == state.commit then
            current.emitter:once('file_open_post', restore)
            current:set_file(file, false)
            return
          end
        end
      end
      M.restore_review_views(state)
      if state.inline_active then M.inline_diff() end
    end)
  end
  current.emitter:once('file_open_post', restore)
end
function M.diff() if responsive.active() then responsive.git('working') else review('working') end end
function M.staged() if responsive.active() then responsive.git('staged') else review('staged') end end
function M.prepare_commit() responsive.prepare_commit() end
function M.task_workspace() responsive.task_workspace() end
function M.notifications() responsive.notifications() end
function M.switch_tasks() responsive.switch_tasks() end
function M.publish() responsive.publish() end
-- Native Git scopes are independent of optional review plugins.
M.git_descriptions = {
  diff = 'Tracked edits not yet staged',
  staged = 'What the next commit includes',
  prepare_commit = 'Stage, preview and commit locally',
  publish = 'Push, pull request and GitHub Actions',
  compare_branches = 'Compare two committed versions',
  commits = 'Changes made by one commit',
  history = 'Past versions of this file',
  preview = 'Inspect this block of edits',
  prev_change = 'Jump to the previous edit',
  next_change = 'Jump to the next edit',
  stage = 'Include this block in the commit',
  blame = 'Who last changed this line',
}
function M.change_mode()
  if view() and not view().nulled and not diff_ready(view()) then M.feedback('Changes are still loading; try again in a moment'); return end
  local entries = {}
  local state = responsive.active() and responsive.state()
  local current = state and state.kind
  if current == 'compare' and (state.compare_title or ''):match('^Commit ') then current = 'commit' end
  local function option(label, key, kind)
    entries[#entries + 1] = { label = label .. ' · editor', action = M[key],
      display = label .. (current == kind and ' · current' or ''),
      description = M.git_descriptions[key] }
  end
  option('Working', 'diff', 'working')
  option('Staged', 'staged', 'staged')
  option('Branch', 'compare_branches', 'compare')
  option('Commits', 'commits', 'commit')
  responsive.actions(entries, 'Compare changes')
end
function M.commits(offset, root, tip)
  if view() and not view().nulled and not diff_ready(view()) then M.feedback('Changes are still loading; try again in a moment'); return end
  offset, root = offset or 0, root or M.project_root()
  local origin = api.nvim_get_current_win()
  local command = { 'git', '-C', root, 'log', '--no-color', '--no-show-signature', '--format=%H%x09%P%x09%h%x09%s',
    '-n', '51', '--skip=' .. offset }
  if tip then command[#command + 1] = tip end
  command[#command + 1] = '--'
  vim.system(command, { text = true, timeout = 10000 }, vim.schedule_wrap(function(result)
    if not api.nvim_win_is_valid(origin) or api.nvim_get_current_win() ~= origin then return end
    if result.code ~= 0 then M.feedback('Cannot list commits: ' .. vim.trim(result.stderr or 'Git failed')); return end
    local entries, count = {}, 0
    for line in (result.stdout or ''):gmatch('[^\n]+') do
      local hash, parents, short, subject = line:match('^([^\t]+)\t([^\t]*)\t([^\t]+)\t(.*)$')
      if hash then
        tip = tip or hash
        count = count + 1
        if count <= 50 then
          entries[#entries + 1] = { label = short .. ' ' .. subject, action = function()
            local function open(parent)
              local revision, title = parent .. '..' .. hash, 'Commit ' .. short
              if responsive.active() then responsive.git('compare', revision, root, title)
              else review('compare', revision, root, title) end
            end
            local parent = parents:match('^(%S+)')
            if parent then open(parent) else
              -- Compute this repository's empty-tree id without writing an object.
              vim.system({ 'git', '-C', root, 'hash-object', '-t', 'tree', '--stdin' },
                { text = true, stdin = '', timeout = 5000 }, vim.schedule_wrap(function(empty)
                  if not api.nvim_win_is_valid(origin) or api.nvim_get_current_win() ~= origin then return end
                  if empty.code == 0 then open(vim.trim(empty.stdout))
                  else M.feedback('Cannot resolve the initial commit comparison') end
                end))
            end
          end }
        end
      end
    end
    if #entries == 0 then M.feedback('No commits in this repository'); return end
    if offset > 0 then entries[#entries + 1] = { label = 'Newer commits', action = function() M.commits(math.max(0, offset - 50), root, tip) end } end
    if count > 50 then entries[#entries + 1] = { label = 'Older commits', action = function() M.commits(offset + 50, root, tip) end } end
    responsive.actions(entries, 'Commits', M.change_mode)
  end))
end
function M.compare_branches()
  local root = M.project_root()
  if not vim.fs.root(root, '.git') then M.feedback('No Git repository for the current file'); return end
  local origin = api.nvim_get_current_win()
  vim.system({ 'git', '-C', root, 'for-each-ref', '--sort=-committerdate',
    '--format=%(refname)%09%(refname:short)%09%(HEAD)%09%(symref)', 'refs/heads', 'refs/remotes' },
    { text = true, timeout = 10000 }, vim.schedule_wrap(function(result)
      if not api.nvim_win_is_valid(origin) or api.nvim_get_current_win() ~= origin then return end
      if result.code ~= 0 then M.feedback('Cannot list branches: ' .. vim.trim(result.stderr or 'Git failed')); return end
      local entries, current = {}, 'HEAD'
      for line in (result.stdout or ''):gmatch('[^\n]+') do
        local ref, name, head, symbolic = line:match('^([^\t]+)\t([^\t]+)\t([^\t]*)\t(.*)$')
        if head == '*' then current = name end
        if ref and head ~= '*' and symbolic == '' then
          entries[#entries + 1] = { label = name .. (ref:match('^refs/remotes/') and ' · remote' or ' · local'), icon = responsive.icon('Branch'),
            action = function()
              local revision = ref .. '..HEAD'
              if responsive.active() then responsive.git('compare', revision, root, name .. ' ↔ ' .. current)
              else review('compare', revision, root, name .. ' ↔ ' .. current) end
            end }
        end
      end
      if #entries == 0 then M.feedback('No other branches to compare'); return end
      responsive.actions(entries, 'Compare ' .. current .. ' with branch', M.change_mode)
    end))
end
function M.edit_file()
  local current = view()
  local file = current and (current.cur_entry or current.cur_file and current:cur_file())
  local path = file and file.path
  if not path then return end
  local root = current.adapter.ctx.toplevel
  local fullpath = vim.fs.joinpath(root, path)
  if vim.fn.filereadable(fullpath) ~= 1 then vim.notify('No working-tree file to edit', vim.log.levels.INFO); return end
  local buf = M.open_file(fullpath, true)
  M.workspace_buffers[buf] = true
end
function M.history()
  if responsive.active() then responsive.git('history'); return end
  M.editor()
  if api.nvim_buf_get_name(0) == '' then return end
  require('diffview.config').get_config().view.file_history.layout = layout()
  require('diffview').file_history(nil, { '-C=' .. M.project_root(), '--', api.nvim_buf_get_name(0) })
end
function M.prev() require('diffview.actions').select_prev_entry() end
function M.next() require('diffview.actions').select_next_entry() end
function M.preview() if working_file() then require('gitsigns').preview_hunk() end end
local function navigate_change(direction)
  local current = view()
  if current then
    local main = current.cur_layout:get_main_win()
    api.nvim_set_current_win(main.id)
    vim.cmd('normal! ' .. (direction == 'next' and ']c' or '[c'))
  elseif working_file() then require('gitsigns').nav_hunk(direction) end
end
function M.next_change() navigate_change('next') end
function M.prev_change() navigate_change('prev') end
function M.stage() if working_file() then require('gitsigns').stage_hunk() end end
function M.blame() if working_file() then require('gitsigns').blame_line() end end
function M.layout()
  local current = view()
  if not diff_ready(current) then return end
  local name = current.cur_layout and current.cur_layout.name
  if name == 'diff2_horizontal' or name == 'diff2_vertical' then
    M.diff_layout = name == 'diff2_horizontal' and 'diff2_vertical' or 'diff2_horizontal'
  end
  cycle_diff_layout()
  vim.cmd.redrawtabline()
end

function M.close_inline()
  local picker = M.inline_picker
  if picker and picker.preview then require('comparison_source').revoke(picker.preview.win.win) end
  if picker and picker.list then require('comparison_source').revoke(picker.list.win.win) end
  if picker and not picker.closed then M.capture_review() end
  M.inline_picker = nil
  if picker and not picker.closed then picker:close() end
end
local function split_diff(name)
  local picker, current = M.inline_picker, view()
  local selected = picker and picker:current()
  M.close_inline()
  M.diff_layout = name
  if selected and current and current.files then
    for _, file in current.files:iter() do
      if file.path == selected.file and current.cur_entry and file.kind == current.cur_entry.kind and file ~= current.cur_entry then
        current.emitter:once('file_open_post', function()
          vim.schedule(function()
            if view() == current then M.restore_review_views(current.agent_ui_state); M.adapt() end
          end)
        end)
        current:set_file(file, false)
        return
      end
    end
  end
  M.adapt(); vim.cmd.redrawtabline()
end
function M.diff_columns() split_diff('diff2_horizontal') end
function M.diff_stack() split_diff('diff2_vertical') end
function M.inline_winbar()
  local win = vim.g.statusline_winid or api.nvim_get_current_win()
  local wide = api.nvim_win_get_width(win) >= 55
  return ' %<Inline%=%@v:lua.AgentUI.diff_columns@[ ' .. (wide and '↔ ' or '') .. 'Columns ]%X '
    .. '%@v:lua.AgentUI.diff_stack@[ ' .. (wide and '↕ ' or '') .. 'Stack ]%X '
    .. '%@v:lua.AgentUI.close_inline@%#AgentCloseButton#[ × ]%*%X'
end
function M.inline_select(index)
  if M.inline_picker and not M.inline_picker.closed then M.inline_picker.list:move(index, true, true) end
end
function M.decorate_inline_list(picker)
  if picker.closed or not picker.list.win:valid() then return end
  local buf = picker.list.win.buf
  api.nvim_buf_clear_namespace(buf, changes_ns, 0, -1)
  for row = 1, api.nvim_buf_line_count(buf) do
    local index = picker.list:row2idx(row)
    if picker.list:get(index) and picker.list:get(index + 1) then
      api.nvim_buf_set_extmark(buf, changes_ns, row - 1, 0, { line_hl_group = 'AgentChangesItem' })
    end
  end
end
function M.inline_diff()
  local current = view()
  if not diff_ready(current) then return end
  local state = M.capture_review()
  local entry = current.cur_entry
  local left, right = entry.layout.a and entry.layout.a.file.rev, entry.layout.b and entry.layout.b.file.rev
  if not left or not right then return end
  local types = require('diffview.vcs.rev').RevType
  local source = require('comparison_source')
  local function endpoint(rev)
    if rev.type == types.COMMIT then return { source = 'commit', commit = rev.commit } end
    if rev.type == types.LOCAL then return { source = 'working' } end
    if rev.type == types.STAGE and (not rev.stage or rev.stage == 0) then return { source = 'index', stage = 0 } end
  end
  local metadata = source.metadata(current.adapter.ctx.toplevel, state.mode,
    endpoint(left), endpoint(right), state.title)
  local args = { '-C', current.adapter.ctx.toplevel, '-c', 'core.quotepath=false',
    'diff', '--no-color', '--no-ext-diff', '--no-textconv' }
  if left.type == types.COMMIT then args[#args + 1] = left.commit end
  if right.type == types.COMMIT then args[#args + 1] = right.commit
  elseif right.type == types.STAGE then args[#args + 1] = '--cached' end
  args[#args + 1] = '--'
  if current.left then vim.list_extend(args, current.path_args or {}) else args[#args + 1] = entry.path end
  M.close_inline()
  local picker, selected_current
  state.inline_files = state.inline_files or {}
  picker = Snacks.picker({ title = 'Inline diff', finder = 'diff', cmd = 'git', args = args,
    cwd = current.adapter.ctx.toplevel, group = true, format = 'file', focus = 'list',
    preview = function(ctx)
      local ticket = source.begin(ctx.win, api.nvim_win_get_buf(ctx.win))
      local displayed = metadata
      if state.mode == 'history' then
        displayed = source.history_metadata(current.adapter.ctx.toplevel, endpoint(left),
          right.commit, state.title or 'File history', function() return source.current(ticket) end)
      end
      if not source.current(ticket) then return end
      if not displayed then source.unsupported(ticket, 'Inline comparison metadata is unavailable'); return end
      local command = { 'git', '--no-replace-objects', '-C', displayed.root, '-c', 'core.quotepath=false' }
      if displayed.root_commit then
        vim.list_extend(command, { 'show', '--format=', '--root', '--no-ext-diff', '--no-textconv',
          '--no-color', displayed.right.commit })
      else
        vim.list_extend(command, { 'diff', '--no-ext-diff', '--no-textconv', '--no-color' })
        if displayed.left.source == 'commit' then command[#command + 1] = displayed.left.commit end
        if displayed.right.source == 'commit' then command[#command + 1] = displayed.right.commit
        elseif displayed.right.source == 'index' then command[#command + 1] = '--cached' end
      end
      vim.list_extend(command, { '--', ctx.item.file })
      local result = vim.system(command, { text = false, timeout = 10000 }):wait()
      if not source.current(ticket) then return end
      if result.code ~= 0 then source.unsupported(ticket, 'Complete inline patch is unavailable'); return end
      -- Render the very bytes retained for this selected file comparison, not
      -- the picker's earlier discovery output or a reconstructed hunk.
      ctx.item.diff = result.stdout
      if ctx.prev and ctx.prev.file ~= ctx.item.file then state.inline_files[ctx.prev.file] = window_view(ctx.win) end
      require('snacks.picker.preview').diff(ctx)
      if not source.current(ticket) then return end
      local saved = state.inline_files[ctx.item.file]
      if saved then api.nvim_win_call(ctx.win, function() vim.fn.winrestview(saved) end) end
      source.publish(ticket, displayed, result.stdout)
    end,
    icons = { files = { enabled = false } },
    previewers = { diff = { style = 'syntax' } },
    layout = { hidden = { 'input' }, layout = { box = 'horizontal', width = 0,
      height = function() return math.max(3, vim.o.lines - vim.o.cmdheight - 2) end,
      row = 1, col = 0, border = 'none', backdrop = false, zindex = 60,
      { win = 'list', width = 0.3, border = 'right' }, { win = 'preview', border = 'none' },
    } },
    win = {
      list = { wo = { winbar = ' Changed files', wrap = false }, keys = {
        ['<LeftMouse>'] = { function()
          local p = M.inline_picker
          local pos = vim.fn.getmousepos()
          if not p or pos.winid ~= p.list.win.win or pos.line == 0 then return M.mouse('left', false) end
          return '<Cmd>lua AgentUI.inline_select(' .. p.list:row2idx(pos.line) .. ')<CR>'
        end, expr = true },
      } },
      preview = { wo = { winbar = '%!v:lua.AgentUI.inline_winbar()', wrap = false },
        keys = { ['q'] = 'cancel', ['<Esc>'] = 'cancel' } },
    },
    confirm = function(p) p:focus('preview') end,
    on_change = function(p)
      if selected_current then return end
      for index = 1, p.list:count() do
        if p.list:get(index).file == entry.path then
          selected_current = true
          p.list:move(index, true, true)
          local saved = state.inline
          if saved and saved.file == entry.path then
            vim.schedule(function()
              if not p.closed and p:current() and p:current().file == saved.file then
                if saved.list then api.nvim_win_call(p.list.win.win, function() vim.fn.winrestview(saved.list) end) end
              end
            end)
          end
          break
        end
      end
    end,
    on_show = function(p)
      M.inline_picker = p
      local list_ticket = source.begin(p.list.win.win, p.list.win.buf)
      source.unsupported(list_ticket, 'Select the inline comparison preview')
      api.nvim_buf_attach(p.list.win.buf, false, { on_lines = function()
        vim.schedule(function() M.decorate_inline_list(p) end)
      end })
      M.decorate_inline_list(p)
      local group = p.preview.win.buf
      for _, win in ipairs({ p.list.win.win, p.preview.win.win, p.layout.root.win }) do
        if win and api.nvim_win_is_valid(win) then
          vim.w[win].agent_picker, vim.w[win].agent_inline_diff = group, true
          api.nvim_win_set_config(win, { mouse = true })
        end
      end
    end,
    on_close = function()
      if picker and picker.preview then source.revoke(picker.preview.win.win) end
      if picker and picker.list then source.revoke(picker.list.win.win) end
      if M.inline_picker == picker then M.inline_picker = nil end
    end,
  })
end

local function usage_preview(text, title, existing)
  local lines = vim.split(text, '\n')
  local width = 40
  for _, line in ipairs(lines) do width = math.max(width, vim.fn.strdisplaywidth(line)) end
  width = math.min(width + 2, vim.o.columns - 6)
  local height = math.max(3, math.min(#lines + 1, vim.o.lines - 8))
  local config = { relative = 'editor', border = 'single', title = title, style = 'minimal',
    width = width, height = height, row = math.max(1, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(1, math.floor((vim.o.columns - width) / 2)) }
  local win = existing
  if not win then
    if M.usage_win and api.nvim_win_is_valid(M.usage_win) then api.nvim_win_close(M.usage_win, true) end
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    stop_input()
    win = api.nvim_open_win(buf, true, config)
  elseif not api.nvim_win_is_valid(win) then return
  else api.nvim_win_set_config(win, config) end
  local buf = api.nvim_win_get_buf(win)
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.wo[win].wrap = false
  M.usage_win = win
  vim.wo[win].winbar = ' ' .. title .. close_label(win)
  for _, key in ipairs({ 'q', '<Esc>', '<D-w>' }) do
    vim.keymap.set('n', key, '<Cmd>close<CR>', { buffer = buf })
  end
  return win
end
function M.claude_usage()
  local win = usage_preview('Loading Claude Code usage…', 'Claude Code usage')
  if vim.fn.executable(require('ccusage.config').options.ccusage_cmd) ~= 1 then
    usage_preview('ccusage CLI is unavailable. Install it with: npm install -g ccusage', 'Claude usage · error', win)
    return
  end
  require('ccusage.data').get_formatter_context({ callback = function(context)
    vim.schedule(function()
      local stats = context.stats
      local blocks = context.data and context.data.blocks or {}
      local start = blocks[#blocks] and blocks[#blocks].startTime or 'unavailable'
      local text = stats and string.format('Claude Code · latest block\nTokens: %s\nEstimated cost: $%.4f\nStart: %s\nSubscription quota is not available from usage logs.',
        stats.tokens, stats.cost, start)
        or 'No Claude Code usage data found.\nFor Codex, use the Usage button or More → Codex usage.'
      usage_preview(text, 'Claude Code usage', win)
    end)
  end })
end
function M.codex_usage()
  local win = usage_preview('Loading Codex usage…', 'Codex usage')
  local ok, err = pcall(vim.system, { 'ccusage', 'codex', 'daily', '--offline', '--last', '7', '--compact' }, {
    text = true, timeout = 30000, env = { NO_COLOR = '1', FORCE_COLOR = '0' },
  }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        usage_preview(result.stderr ~= '' and result.stderr or 'Unable to read Codex usage', 'Codex usage · error', win)
        return
      end
      usage_preview(result.stdout, 'Codex usage · last 7 days', win)
    end)
  end)
  if not ok then usage_preview(tostring(err), 'Codex usage · error', win) end
end
function M.usage() M.codex_usage() end

function M.terminal()
  if responsive.active() then responsive.terminal(); return end
  M.back()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if vim.bo[api.nvim_win_get_buf(win)].buftype == 'terminal' then
      M.terminal_buf = api.nvim_win_get_buf(win)
      api.nvim_win_hide(win)
      return
    end
  end
  M.editor()
  vim.cmd('belowright 12split')
  if M.terminal_buf and api.nvim_buf_is_valid(M.terminal_buf) then
    api.nvim_set_current_buf(M.terminal_buf)
  else
    vim.cmd.terminal()
    M.terminal_buf = api.nvim_get_current_buf()
    vim.bo.bufhidden = 'hide'
  end
  vim.bo.buflisted = false
  vim.cmd.startinsert()
end

local labels = {
  files = 'Files', find = 'Find', search = 'Search', diff = 'Changes', staged = 'Staged',
  history = 'File history', terminal = 'Terminal', save = 'Save', save_as = 'Save as',
  new_file = 'New file', close = 'Close file', back = 'Back', prev = 'Prev file', next = 'Next file',
  preview = 'Preview hunk', next_change = 'Next hunk', stage = 'Stage hunk', blame = 'Blame line',
  layout = 'Switch layout', more = 'More', editor = 'Editor', usage = 'Usage', edit_file = 'Edit file',
}
function M.build_menu()
  if next(vim.fn.menu_info('AgentMenu')) then vim.cmd('aunmenu AgentMenu') end
  local previous, entries = nil, {}
  local function add(section, label, action)
    local method = action:match('^AgentUI%.([%w_]+)%(')
    entries[#entries + 1] = { label = label, action = function()
      if method then M[method]() else responsive.layout_menu() end
    end }
    -- Terminal popup menus cannot open nested submenus.
    if previous and previous ~= section then vim.cmd('amenu AgentMenu.-' .. section .. '- :') end
    previous = section
    vim.cmd('amenu AgentMenu.' .. label:gsub(' ', '\\ ') .. '<Tab>' .. section .. ' <Cmd>lua ' .. action .. '<CR>')
  end
  for _, item in ipairs({ { 'Save', 'save' }, { 'Copy full path', 'copy_full_path' },
    { 'Copy relative path', 'copy_relative_path' }, { 'Reopen closed file', 'reopen_closed' },
    { 'Save as', 'save_as' }, { 'New file', 'new_file' }, { 'Close file', 'close' } }) do
    add('File', item[1], 'AgentUI.' .. item[2] .. '()')
  end
  for _, key in ipairs({ 'files', 'find', 'search', 'terminal' }) do
    add('General', labels[key], 'AgentUI.' .. key .. '()')
  end
  add('General', 'Task workspace', 'AgentUI.task_workspace()')
  add('General', 'Switch task', 'AgentUI.switch_tasks()')
  add('General', 'Notifications', 'AgentUI.notifications()')
  add('General', 'Layout', 'AgentLayout.layout_menu()')
  add('General', 'Codex usage', 'AgentUI.codex_usage()')
  add('General', 'Claude usage', 'AgentUI.claude_usage()')
  for _, key in ipairs({ 'diff', 'staged', 'history' }) do add('Git', labels[key], 'AgentUI.' .. key .. '()') end
  if view() then
    for _, key in ipairs({ 'prev', 'next', 'edit_file', 'layout', 'back' }) do add('Review', labels[key], 'AgentUI.' .. key .. '()') end
    add('Review', 'Inline diff', 'AgentUI.inline_diff()')
  end
  return entries
end
function M.more(surface)
  if responsive.native_panel() then responsive.panel_menu(surface); return end
  if responsive.active() then responsive.menu(surface == 'context' and 'file' or nil)
  elseif #registry.snapshot() > 0 then
    local batch = registry.begin(api.nvim_get_current_win())
    local entries = M.build_menu()
    for _, entry in ipairs(batch and registry.entries(surface or 'general', batch) or {}) do
      entries[#entries + 1] = entry
    end
    responsive.actions(entries, surface == 'context' and 'Context actions' or 'General actions')
  else M.build_menu(); require('media_preview').popup('AgentMenu') end
end

function M.render(targets)
  local panel = responsive.native_panel()
  if panel then
    local attached = panels.current()
    if attached then
      return '%#StatusLine# %<' .. attached.label:gsub('%%', '%%%%') .. '%=' .. responsive.layout_control()
    end
    local name = vim.fn.fnamemodify(api.nvim_buf_get_name(api.nvim_win_get_buf(panel)), ':t')
    return '%#StatusLine# %<' .. (name ~= '' and name or 'Panel'):gsub('%%', '%%%%')
      .. '%=%@v:lua.AgentUI.more@[ More ]%X ' .. responsive.layout_control()
  end
  if responsive.active() and responsive.state() and api.nvim_win_is_valid(responsive.state().win) then
    local state = responsive.state()
    local cursor = api.nvim_win_get_cursor(state.win)
    local pdf = vim.b[api.nvim_win_get_buf(state.win)].media_pdf
    local buf = api.nvim_win_get_buf(state.win)
    local text = state.kind == 'compare' and state.compare_title or responsive.panel_title(state)
    if state.kind == 'working' then text = vim.o.columns >= 64 and 'Not staged · files vs staging area' or 'Not staged'
    elseif state.kind == 'staged' then text = vim.o.columns >= 64 and 'Next commit · staged vs last commit' or 'For next commit' end
    if not text then
      text = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
      if text == '' then text = 'Untitled' .. (vim.bo[buf].modified and ' ● Unsaved' or '')
      else text = text .. (vim.bo[buf].modified and ' ● Unsaved' or (vim.bo[buf].modifiable and ' · Saved' or '')) end
    end
    if state.notice then text = state.notice end
    local chrome = responsive.chrome(state)
    if chrome.task_bar and state.task_root and not state.notice and not pdf and not responsive.selecting(state) then
      return responsive.task_strip(state, text, targets)
    end
    if responsive.selecting(state) then
      local anchor, line = vim.fn.getpos('v')[2], cursor[1]
      text = state.line_pick == 'pending' and 'Tap first line'
        or ('%s %d–%d'):format(state.line_pick == 'start' and 'Set start' or state.line_pick and 'Set end' or 'Lines',
          math.min(anchor, line), math.max(anchor, line))
    end
    local emergency = chrome.top == 0 or (chrome.compact and chrome.toolbar == 0 and vim.o.columns < 24)
    return '%#StatusLine# %<' .. text:gsub('%%', '%%%%') .. (pdf and (' PDF %d/%d'):format(pdf.page, pdf.pages) or '')
      .. '%=' .. (vim.o.columns >= 60 and state.kind == 'editor' and not state.start and (' Ln ' .. cursor[1] .. ' ') or '')
      .. (emergency and '[ More ] ' or '') .. (emergency and vim.o.columns < 24 and '' or responsive.layout_control())
  end
  local win = M.edit_win and api.nvim_win_is_valid(M.edit_win) and M.edit_win or api.nvim_get_current_win()
  if api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() or vim.bo[api.nvim_win_get_buf(win)].buftype ~= '' then
    for _, candidate in ipairs(api.nvim_tabpage_list_wins(0)) do
      if vim.bo[api.nvim_win_get_buf(candidate)].buftype == '' then win = candidate; break end
    end
  end
  local buf, cursor = api.nvim_win_get_buf(win), api.nvim_win_get_cursor(win)
  local branch = vim.b[buf].gitsigns_head or vim.fn.fnamemodify(M.workspace_root or vim.fn.getcwd(), ':t')
  local ft = vim.bo[buf].filetype
  local info = string.format(' Ln %d, Col %d ', cursor[1], cursor[2] + 1)
  if vim.o.columns > 80 then info = info .. ' UTF-8  ' .. (ft ~= '' and ft or 'Text') .. ' ' end
  return '%#StatusLine# %<⑂ ' .. branch:gsub('%%', '%%%%') .. '%=' .. info .. responsive.layout_control()
end

function M.setup(options)
  local ok, reason = require('presentation').configure(options and options.presentation)
  M.presentation_error = ok and nil or reason
  _G.AgentUI = M
  require('comparison_source').setup()
  preview.setup()
  require('gitsigns').setup({
    signs = { add = { text = '│' }, change = { text = '│' }, delete = { text = '_' } },
    current_line_blame = false,
  })
  local panel_mouse = {
    { 'n', '<LeftMouse>', function() return M.mouse('left', false) end, { expr = true, desc = 'Open file or toggle folder' } },
    { 'n', '<2-LeftMouse>', function() return M.mouse('left', true) end, { expr = true, desc = 'Keep the first click action' } },
  }
  require('diffview').setup({
    use_icons = false,
    signs = { fold_closed = '▸', fold_open = '▾' },
    enhanced_diff_hl = true,
    view = {
      default = { layout = layout(), winbar_info = true },
      file_history = { layout = layout(), winbar_info = true },
    },
    file_panel = { win_config = { width = 32 } },
    hooks = {
      view_opened = function(current)
        local function reflow()
          vim.schedule(function()
            if view() == current then M.show_activity(); M.decorate_changes(current) end
          end)
        end
        current.emitter:on('file_open_post', reflow)
        current.emitter:on('files_updated', function()
          if current.nulled then reflow() end
        end)
      end,
      diff_buf_win_enter = function(buf, win, ctx)
        vim.wo[win].wrap = false
        if not api.nvim_buf_get_name(buf):match('^diffview://') and M.workspace_buffers
          and not M.workspace_buffers[buf] and not vim.bo[buf].modified then
          vim.bo[buf].buflisted = false
          M.review_buffers = M.review_buffers or {}
          M.review_buffers[buf] = true
        end
        if api.nvim_buf_get_name(buf):match('^diffview://') then
          vim.bo[buf].modifiable = false
          vim.bo[buf].readonly = true
        end
        local current = view()
        local side = current and current.cur_layout and current.cur_layout[ctx.symbol]
        local rev = side and side.file and side.file.rev
        if ctx.symbol == 'a' and rev and rev.track_head then
          vim.wo[win].winbar = ' HEAD ·' .. vim.wo[win].winbar
        end
      end,
    },
    keymaps = {
      view = { { 'n', 'q', M.back, { desc = 'Back to editor' } } },
      file_panel = vim.list_extend({ { 'n', 'q', M.back, { desc = 'Back to editor' } } }, panel_mouse),
      file_history_panel = vim.list_extend({ { 'n', 'q', M.back, { desc = 'Back to editor' } } }, panel_mouse),
    },
  })
  require('bufferline').setup({
    options = {
      show_buffer_icons = false, show_close_icon = false, show_tab_indicators = false,
      separator_style = { '', '' }, indicator = { style = 'icon', icon = '▎' },
      buffer_close_icon = '×', modified_icon = '●',
      left_trunc_marker = '‹', right_trunc_marker = '›',
      close_command = M.close_buffer,
      right_mouse_command = function(id) M.buffer(id); M.more() end,
      left_mouse_command = M.buffer,
      custom_areas = { left = M.tab_offset },
      custom_filter = function(buf) return vim.bo[buf].buftype == '' end,
      name_formatter = function(buf) return buf.name .. (preview.current() == buf.bufnr and ' ◦' or '') end,
    },
  })
  vim.opt.laststatus = 3
  vim.opt.statusline = '%!v:lua.AgentUI.render()'
  vim.opt.tabline = '%!v:lua.AgentUI.tabline()'
  -- An empty local winbar inherits a nonempty global value. Keep the default
  -- empty so native panel chrome can truly have zero header rows; opt ordinary
  -- windows into the file renderer instead.
  vim.go.winbar = ''
  M.sync_winbars()
  vim.cmd('amenu PopUp.Actions <Cmd>lua AgentUI.more("context")<CR>')
  local map = vim.keymap.set
  map({ 'n', 'i', 't' }, '<D-S-m>', responsive.layout_menu, { desc = 'Choose UI layout' })
  map('n', '<leader>ul', responsive.layout_menu, { desc = 'Choose UI layout' })
  map('n', '<leader>yp', M.copy_full_path, { desc = 'Copy full file path' })
  map('n', '<leader>yr', M.copy_relative_path, { desc = 'Copy project-relative file path' })
  map({ 'n', 'i', 't' }, '<D-S-t>', M.reopen_closed, { desc = 'Reopen closed file' })
  for _, event in ipairs({ '<ScrollWheelLeft>', '<ScrollWheelRight>', '<ScrollWheelUp>', '<ScrollWheelDown>' }) do
    local horizontal = event == '<ScrollWheelLeft>' or event == '<ScrollWheelRight>'
    map({ 'n', 'i', 'x', 's', 't' }, event, function()
      local win = vim.fn.getmousepos().winid
      if panels.is_chrome(win) then
        return panels.capture_wheel(event)
      end
      if api.nvim_win_is_valid(win) then
        local state = responsive.state()
        if not horizontal and state and state.start and win == state.toolbar then
          return '<Cmd>lua AgentLayout.scroll_start(' .. (event == '<ScrollWheelDown>' and '1' or '-1') .. ')<CR>'
        end
        if vim.w[win].agent_mobile_toolbar or vim.w[win].agent_mobile_navigation or vim.w[win].agent_mobile_tabs or vim.w[win].agent_mobile_status
          or (responsive.popup and win == responsive.popup.header_win) then return '<Ignore>' end
        if not horizontal and responsive.active() and vim.bo[api.nvim_win_get_buf(win)].filetype == 'neo-tree' then
          return '<Cmd>lua AgentUI.scroll_tree(' .. win .. ',' .. tostring(event == '<ScrollWheelDown>') .. ')<CR>'
        end
        if horizontal and (vim.bo[api.nvim_win_get_buf(win)].filetype == 'neo-tree' or vim.w[win].agent_mobile_menu) then return '<Ignore>' end
      end
      return event
    end, { expr = true })
  end
  map({ 'n', 'i', 't' }, '<LeftMouse>', function() return M.mouse('left', false) end, { expr = true })
  map({ 'x', 's' }, '<LeftMouse>', function()
    local state, pos = responsive.state(), vim.fn.getmousepos()
    if not responsive.selecting(state) then return '<LeftMouse>' end
    if pos.winid == state.navigation or (state.selection_header and pos.winid == state.tabs) then
      local visual = vim.fn.mode():match('^[sS\19]') and '<C-g>' or ''
      return visual .. '<Cmd>lua AgentLayout.navigation_pointer("press")<CR>'
    end
    if pos.winid == state.win and state.line_pick and vim.fn.mode() == 'V' then
      return '<Cmd>lua AgentLayout.pick_line()<CR>'
    end
    return '<LeftMouse>'
  end, { expr = true })
  map({ 'x', 's' }, '<LeftRelease>', function()
    if responsive.nav_press then return '<Cmd>lua AgentLayout.navigation_pointer("release")<CR>' end
    return '<LeftRelease>'
  end, { expr = true })
  map({ 'x', 's' }, '<LeftDrag>', function()
    if responsive.nav_press then return '<Cmd>lua AgentLayout.navigation_pointer("cancel")<CR>' end
    return '<LeftDrag>'
  end, { expr = true })
  map({ 'n', 'i', 't' }, '<LeftRelease>', function()
    if responsive.status_press then return '<Cmd>lua AgentLayout.status_pointer("release")<CR>' end
    if responsive.nav_press then return '<Cmd>lua AgentLayout.navigation_pointer("release")<CR>' end
    if changes_page.press then return '<Cmd>lua require("mobile_changes").pointer("release")<CR>' end
    if responsive.inline_press then return '<Cmd>lua AgentLayout.inline_pointer("release")<CR>' end
    if responsive.tab_press then
      return (vim.fn.mode() == 't' and '<C-\\><C-n>' or '') .. '<Cmd>lua AgentLayout.tab_pointer("release")<CR>'
    end
    if responsive.toolbar_press then
      return (vim.fn.mode() == 't' and '<C-\\><C-n>' or '') .. '<Cmd>lua AgentLayout.toolbar_pointer("release")<CR>'
    end
    if M.module_press then return '<Cmd>lua AgentUI.module_activity_pointer("release")<CR>' end
    if panels.owns_pointer(vim.fn.getmousepos().winid) then
      return panels.capture_pointer('release')
    end
    local current = M.panel_drag
    M.panel_drag = nil
    if current and current.panel and api.nvim_win_is_valid(current.panel.winid) then
      M.diff_panel_width = api.nvim_win_get_width(current.panel.winid)
      current.panel.config_producer.width = M.diff_panel_width
    end
    if responsive.ignore_release then responsive.ignore_release = nil; return '<Ignore>' end
    local pos = vim.fn.getmousepos()
    if api.nvim_win_is_valid(pos.winid) and pos.line > 0 and pos.wincol <= api.nvim_win_get_width(pos.winid)
      and vim.bo[api.nvim_win_get_buf(pos.winid)].filetype == 'agent-activity' then return '<Ignore>' end
    return '<LeftRelease>'
  end, { expr = true })
  map({ 'n', 'i', 't' }, '<LeftDrag>', function()
    if responsive.status_press then return '<Cmd>lua AgentLayout.status_pointer("cancel")<CR>' end
    if changes_page.press then return '<Cmd>lua require("mobile_changes").pointer("cancel")<CR>' end
    if responsive.inline_press then return '<Cmd>lua AgentLayout.inline_pointer("cancel")<CR>' end
    if responsive.tab_press then return '<Cmd>lua AgentLayout.tab_pointer("cancel")<CR>' end
    if responsive.toolbar_press then return '<Cmd>lua AgentLayout.toolbar_pointer("cancel")<CR>' end
    if responsive.nav_press then return '<Cmd>lua AgentLayout.navigation_pointer("cancel")<CR>' end
    if M.module_press then return '<Cmd>lua AgentUI.module_activity_pointer("cancel")<CR>' end
    if panels.owns_pointer(vim.fn.getmousepos().winid) then return panels.capture_pointer('cancel') end
    return '<LeftDrag>'
  end, { expr = true })
  map({ 'n', 'i', 't' }, '<2-LeftMouse>', function() return M.mouse('left', true) end, { expr = true })
  map({ 'n', 'i', 't' }, '<RightMouse>', function() return M.mouse('right', false) end, { expr = true })
  if vim.fn.exists(':Changes') ~= 2 then
    api.nvim_create_user_command('Changes', M.diff, { desc = 'Open working changes' })
  end
  if vim.fn.exists(':TaskWorkspace') ~= 2 then
    api.nvim_create_user_command('TaskWorkspace', responsive.task_workspace, { desc = 'Open the current task workspace' })
  end
  if vim.fn.exists(':Tasks') ~= 2 then
    api.nvim_create_user_command('Tasks', responsive.switch_tasks, { desc = 'Switch between open worktrees' })
  end
  if vim.fn.exists(':TaskNotifications') ~= 2 then
    api.nvim_create_user_command('TaskNotifications', responsive.notifications, { desc = 'Open worktree notifications' })
  end
  -- Historical native-Git alias; never replace a user/plugin-owned command.
  if vim.fn.exists(':ReviewScope') ~= 2 then
    api.nvim_create_user_command('ReviewScope', M.change_mode, { desc = 'Choose a native Git scope' })
  end
  map('n', '<leader>gd', M.diff, { desc = 'Working diff' })
  map('n', '<leader>gs', M.staged, { desc = 'Staged diff' })
  map('n', '<leader>gh', M.history, { desc = 'File history' })
  map('n', ']c', M.next_change, { desc = 'Next change' })
  map('n', '[c', M.prev_change)
  map('n', '<leader>gp', M.preview, { desc = 'Preview change' })
  map('t', '<Esc><Esc>', '<C-\\><C-n>', { desc = 'Leave terminal input' })
  map('t', '<D-v>', function() api.nvim_paste(vim.fn.getreg('+'), true, -1) end, { desc = 'Paste into terminal' })
  local group = api.nvim_create_augroup('AgentUI', { clear = true })
  api.nvim_create_autocmd('WinLeave', { group = group, callback = function()
    local win = api.nvim_get_current_win()
    if not contexts.is_chrome(win) then M.module_activity_source = win end
  end })
  local winbars_pending = false
  local function sync_winbars_later()
    if winbars_pending then return end
    winbars_pending = true
    vim.schedule(function() winbars_pending = false; M.sync_winbars() end)
  end
  api.nvim_create_autocmd({ 'WinNew', 'WinEnter', 'BufWinEnter' }, { group = group, callback = sync_winbars_later })
  api.nvim_create_autocmd('OptionSet', { group = group, pattern = 'winbar', callback = sync_winbars_later })
  api.nvim_create_autocmd('BufModifiedSet', { group = group, callback = function(args)
    if M.review_buffers and M.review_buffers[args.buf] and vim.bo[args.buf].modified then
      vim.bo[args.buf].buflisted = true
      M.workspace_buffers[args.buf] = true
      M.review_buffers[args.buf] = nil
    end
  end })
  api.nvim_create_autocmd('TermOpen', { group = group, callback = function(args) vim.bo[args.buf].buflisted = false end })
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buftype == 'terminal' then vim.bo[buf].buflisted = false end
  end
  api.nvim_create_autocmd({ 'WinEnter', 'BufEnter' }, { group = group, callback = function()
    if vim.bo.buftype == '' and not view() then M.edit_win = api.nvim_get_current_win() end
  end })
  api.nvim_create_autocmd('VimResized', { group = group, callback = function()
    vim.schedule(M.adapt)
    vim.schedule(M.picker_headers)
  end })
  api.nvim_create_autocmd('TabEnter', { group = group, callback = function() vim.schedule(M.show_activity) end })
  api.nvim_create_autocmd('WinResized', { group = group, callback = function()
    vim.schedule(M.picker_headers)
    vim.schedule(M.decorate_changes)
  end })
  api.nvim_create_autocmd({ 'FocusGained', 'BufEnter', 'CursorHold' }, {
    group = group,
    callback = function()
      if vim.bo.buftype == '' and vim.fn.mode() == 'n' then vim.cmd.checktime() end
    end,
  })
  responsive.setup(M)
  require('mobile_dialog').setup(responsive)
  return true
end

return M
