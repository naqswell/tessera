local M = { mode = vim.env.NVIM_UI or 'auto', mobile = false, states = {}, desktop = {}, file_states = {}, file_returns = {}, panel_modes = {} }
local api = vim.api
local panels = require('panel_chrome')
local changes_page = require('mobile_changes')
local toolbar_ns = api.nvim_create_namespace('AgentMobileToolbar')
local nav_ns = api.nvim_create_namespace('AgentNavigationPress')
local tree_ns = api.nvim_create_namespace('AgentMobileTree')
local file_badges = require('file_badges')
local tabs_ns = api.nvim_create_namespace('AgentMobileTabs')
local ui
local draw_buttons, toolbar_action
local icons = {
  Files = '▤', File = '▤', Find = '⌕', ['Find file'] = '⌕', ['Find files'] = '⌕',
  Search = '⌕', ['Search project'] = '⌕', Changes = '⑂', ['Staged changes'] = '⑂',
  Branch = '⑂', ['Compare branches'] = '⑂', Git = '⑂', Staged = '⑂', ['File history'] = '↶', ['Edit file'] = '✎',
  Review = '↗', ['Review scope'] = '▷', ['Changes mode'] = '▷', Unpushed = '⇡', Publish = '⇡', Uncommitted = '●',
  Working = '⑂', Commits = '↶', ['Inbox'] = '✉', Plannotator = '↗', ['Plannotator in browser'] = '↗',
  Terminal = '>_', Term = '>_', More = '⋯', Save = '↓', ['Save as'] = '↓',
  Editor = '←', Code = '←', Back = '←', Up = '↑', ['Parent folder'] = '↑',
  Path = '⧉', ['Copy full path'] = '⧉', ['Copy relative path'] = '⧉', Copy = '⧉',
  Paste = '▣', Cut = '✂', Stop = '■', ['Stop command'] = '■', Enter = '↵',
  Edit = '✎', ['Search text'] = '⌕', Previous = '‹', Next = '›',
  Layout = '▦', ['Switch layout'] = '▦', General = '☷', App = '☷', Usage = '$',
  ['Codex usage'] = '$', ['Claude usage'] = '$',
  ['New file'] = '+', ['New file in folder'] = '+', ['New folder'] = '+',
  ['Reopen closed file'] = '↶', ['Close file'] = '×', Close = '×',
  Rename = '✎', Delete = '×', Refresh = '↻', ['Project root'] = '⌂', Clipboard = '⧉',
  ['Preview hunk'] = '▧', ['Previous change'] = '↑', ['Next change'] = '↓',
  ['Stage hunk at editor cursor'] = '+', ['Blame line'] = '↶',
  ['Show toolbar'] = '▦', ['Hide toolbar'] = '▦', Hide = '▦',
  Auto = '↔', Mobile = '▯', Desktop = '▣',
  Note = '✎', Notes = '▤', Drafts = '▤', ['Add note'] = '✎', ['Last Turn'] = '◷',
  History = '↶', ['Last Turn history'] = '↶', ['Last Turn files'] = '≡',
  Running = '●', ['New changes'] = '!', New = '!', Pending = '!', Completed = '✓',
  Interrupted = '■', Failed = '×', Incomplete = '?',
}
function M.icon(label)
  return icons[label] or (label:match('· web') and '↗') or (label:match('%(web%)') and '↗')
    or (label:match('· editor') and '⑂') or (label:match('^Notes') and '▤')
    or (label:match('^Drafts') and '▤')
    or (label:match('^Open files') and '▤') or (label:match('^Send drafts') and '↗')
    or (label:match('^Last Turn') and '◷')
    or (label:match('^New changes') and '!')
    or (label:match('^Running') and '●')
    or (label:match('^Next %d') and '›')
    or (label:match('^PDF: Previous') and '‹') or (label:match('^PDF: Next') and '›')
    or (label:match('^Markdown:') and '▧') or icons[label:gsub(' ✓$', '')]
end
function M.button_label(label)
  local icon = M.icon(label)
  return icon and (icon .. ' ' .. label) or label
end

local badge_groups = {
  running = 'TesseraRunning',
  pending = 'TesseraPending',
  changed = 'TesseraChanged',
  new_changes = 'TesseraNewChanges',
  completed = 'TesseraCompleted',
  muted = 'TesseraMuted',
}

function M.badge(text, kind)
  local group = badge_groups[kind] or badge_groups.muted
  return '%#' .. group .. '# ' .. text .. ' %*'
end

local function define_highlights()
  for name, link in pairs({
    TesseraRunning = 'DiagnosticInfo',
    TesseraPending = 'DiagnosticWarn',
    TesseraChanged = 'DiagnosticWarn',
    TesseraNewChanges = 'DiagnosticWarn',
    TesseraCompleted = 'DiagnosticOk',
    TesseraMuted = 'Comment',
    AgentWinBarButton = 'Title',
    AgentKeyboardFocus = 'Visual',
    SnacksPickerListCursorLine = 'Visual',
  }) do
    pcall(api.nvim_set_hl, 0, name, { link = link, default = true })
  end
end

local function stop_input()
  if vim.fn.mode():find('^[iRt]') then vim.cmd.stopinsert() end
end
local function valid(win) return win and api.nvim_win_is_valid(win) end
local function resume_input(win)
  vim.schedule(function()
    if valid(win) and api.nvim_get_current_win() == win then
      local buf = api.nvim_win_get_buf(win)
      if vim.bo[buf].buftype ~= 'terminal' and not vim.bo[buf].modifiable then return end
      api.nvim_feedkeys(api.nvim_replace_termcodes('<C-\\><C-n>i', true, false, true), 'ni', false)
    end
  end)
end
local function is_file(buf)
  return api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == '' and not api.nvim_buf_get_name(buf):match('^diffview://')
end
function M.tabs_height() return vim.o.lines < 11 and 2 or 3 end
local function start_visible(state)
  local buf = state.buf
  return state.kind == 'editor' and valid(state.win) and buf and api.nvim_win_get_buf(state.win) == buf
    and is_file(buf) and vim.bo[buf].buflisted and vim.bo[buf].modifiable and not vim.bo[buf].modified
    and api.nvim_buf_get_name(buf) == '' and vim.bo[buf].filetype == '' and not vim.b[buf].agent_started
    and api.nvim_buf_line_count(buf) == 1 and api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ''
    and M.file_count() == 1
end
local panel_titles = { files = 'Files', terminal = 'Terminal', working = 'Working changes',
  staged = 'Staged changes', history = 'File history', compare = 'Compare' }
function M.panel_title(state)
  local page = changes_page.active(state)
  if page and page.index then
    return ('%d/%d %s'):format(page.positions[page.index], #page.visible, vim.fs.basename(page.files[page.index].name))
  end
  if state.start and state.kind == 'editor' then return 'Project' end
  return state.kind == 'compare' and state.compare_title or panel_titles[state.kind]
end
function M.chrome(state)
  state = state or M.state() or { kind = 'editor' }
  local available = math.max(1, vim.o.lines - vim.o.cmdheight - 1)
  local compact = available < 15
  local navigation = (state.kind == 'files' or (compact and state.kind ~= 'editor')) and available >= 6 and 3 or 0
  local tabs = compact and state.kind ~= 'editor' and 0 or M.tabs_height()
  local review = state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history'
  local toolbar = compact and not review and (state.kind ~= 'editor' or not state.show_tools) and 0 or 3
  local reader = review and vim.g.tessera_task_navigation == true and not compact and vim.o.columns >= 30
  if reader then
    local page = changes_page.active(state)
    if not ((page and page.index) or state.single_change or state.change_rows) then toolbar = 0 end
  end
  -- Three bands (project, action, paging) and one real editor line.
  local start = available >= 10 and vim.o.columns >= 20 and start_visible(state)
  local task_bar = vim.g.tessera_task_navigation == true and state.kind == 'editor' and not start
    and not compact and vim.o.columns >= 34
  if task_bar then navigation = 3 end
  local slim = task_bar and not start and state.buf and api.nvim_buf_is_valid(state.buf)
    and is_file(state.buf) and not vim.b[state.buf].media_pdf and not state.show_tools
  if slim then toolbar = 0 end
  if start then tabs, toolbar = 0, available - 1 - navigation end
  if compact and state.kind ~= 'editor' and available - toolbar < (state.kind == 'files' and 6 or 4) then toolbar = 0 end
  if available - tabs - toolbar - navigation < 1 then toolbar = 0 end
  if compact and available - tabs - navigation < 3 then tabs = 0 end
  tabs = math.min(tabs, math.max(0, available - 1))
  local selection_bar = vim.g.tessera_task_navigation == true and state.kind == 'editor'
    and not start and tabs >= 2 and vim.o.columns >= 29 and state.buf and is_file(state.buf)
    and not vim.b[state.buf].media_pdf
  local height = math.max(1, available - tabs - toolbar - navigation)
  local padding = state.kind == 'files' and height >= 3 and height % 3 or 0
  return { compact = compact, start = start, tabs = tabs, toolbar = toolbar, reader = reader,
    top = reader and tabs or tabs + toolbar,
    height = height - padding, padding = padding, navigation = navigation, task_bar = task_bar, slim = slim,
    selection_bar = selection_bar }
end
local function geometry(state)
  local chrome = M.chrome(state)
  return { relative = 'editor', row = chrome.top, col = 0, width = vim.o.columns,
    height = chrome.height,
    border = 'none', focusable = true, mouse = true, zindex = 20 }
end
-- Opt-in native panels own their window identity and input handlers.
-- Set the marker before displaying the buffer (including FileType events).
function M.native_panel()
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative == ''
      and vim.w[win].tessera_panel_role ~= 'chrome'
      and vim.b[api.nvim_win_get_buf(win)].tessera_panel == true then return win end
  end
end
function M.native_panel_mobile()
  local mobile = M.panel_modes[api.nvim_get_current_tabpage()]
  if mobile == nil then mobile = M.mobile end
  return M.mode == 'mobile' or (M.mode == 'auto'
    and (vim.o.columns < (mobile and 112 or 100) or vim.o.lines < (mobile and 26 or 22)))
end
function M.panel_activity()
  -- The desktop rail and separator take 15 cells. Keep at least 20 for
  -- attached panel content and Back, even in explicitly forced desktop mode.
  return not M.native_panel_mobile() and vim.o.columns >= 35
end
local function visible_mobile()
  if M.native_panel() then return M.native_panel_mobile() end
  return M.mobile
end
local function reconcile_native_panel(panel)
  local tab = api.nvim_get_current_tabpage()
  local state = M.states[tab]
  if not state then return end
  -- A plugin may attach its buffer after TabEnter has already built mobile
  -- chrome. Retire only this tab's host-owned floats, never its native window
  -- or the saved layout of another tab.
  local saved = api.nvim_win_call(panel, vim.fn.winsaveview)
  M.states[tab] = nil
  state.token, state.changes, state.change_rows, state.single_change = nil, nil, nil, nil
  local focused = api.nvim_get_current_win()
  local owned_focus = false
  for _, key in ipairs({ 'tabs', 'status', 'toolbar', 'navigation', 'win' }) do
    local win = state[key]
    if valid(win) and win ~= panel and api.nvim_win_get_tabpage(win) == tab
      and api.nvim_win_get_config(win).relative ~= '' then
      if win == focused then owned_focus = true end
      api.nvim_win_close(win, true)
    end
  end
  if owned_focus then api.nvim_set_current_win(panel) end
  api.nvim_win_call(panel, function() vim.fn.winrestview(saved) end)
end
local function layout_native_panel(panel)
  reconcile_native_panel(panel)
  local saved = api.nvim_win_call(panel, vim.fn.winsaveview)
  local compact = M.native_panel_mobile()
  local previous = M.panel_modes[api.nvim_get_current_tabpage()]
  M.panel_modes[api.nvim_get_current_tabpage()] = compact
  if not M.panel_activity() then
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      if win ~= panel and vim.bo[api.nvim_win_get_buf(win)].filetype == 'agent-activity' then
        api.nvim_win_close(win, true)
      end
    end
  else
    ui.show_activity()
  end
  panels.layout()
  api.nvim_win_call(panel, function() vim.fn.winrestview(saved) end)
  M.panel_geometry = M.panel_geometry or {}
  local geometry = { api.nvim_win_get_position(panel), api.nvim_win_get_width(panel), api.nvim_win_get_height(panel) }
  local changed = not vim.deep_equal(M.panel_geometry[panel], geometry)
  M.panel_geometry[panel] = geometry
  if previous ~= compact or changed then
    api.nvim_exec_autocmds('User', { pattern = 'TesseraPanelLayoutChanged', modeline = false,
      data = { buf = api.nvim_win_get_buf(panel), win = panel, mode = compact and 'mobile' or 'desktop' } })
  end
end
function M.attach_panel(spec)
  return panels.attach(spec, reconcile_native_panel)
end
function M.active() return M.mobile and not M.native_panel() end
function M.resume_input(win) resume_input(win) end
function M.state()
  if M.native_panel() then return end
  return M.states[api.nvim_get_current_tabpage()]
end
function M.capture_desktop()
  if M.mobile or M.native_panel() or #api.nvim_list_uis() == 0 or ui.active_picker then return end
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative ~= '' then return end
  end
  local saved = { restore = vim.fn.winrestcmd(), columns = vim.o.columns, lines = vim.o.lines, panels = {} }
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative == '' then
      local buf = api.nvim_win_get_buf(win)
      local ft = vim.bo[buf].filetype
      if ft == 'neo-tree' or ft == 'agent-activity' then saved.panels[win] = { width = api.nvim_win_get_width(win) }
      elseif vim.bo[buf].buftype == 'terminal' then saved.panels[win] = { height = api.nvim_win_get_height(win) } end
    end
  end
  M.desktop[api.nvim_get_current_tabpage()] = saved
end

function M.remember(state)
  local buf = api.nvim_win_get_buf(state.win)
  if is_file(buf) then
    state.buf = buf
    state.view = api.nvim_win_call(state.win, vim.fn.winsaveview)
    state.kind = 'editor'
  end
end
local function files_workspace(dir)
  local real = vim.uv.fs_realpath(dir)
  return real and (vim.fs.root(real, '.git') or real)
end
local function files_for_tab(tab)
  M.file_states[tab] = M.file_states[tab] or {}
  return M.file_states[tab]
end
local function saved_files(workspace, exact)
  if not workspace then return end
  local views = files_for_tab(api.nvim_get_current_tabpage())
  local saved = exact or views[workspace]
  if not saved or saved.workspace ~= workspace then return end
  if vim.fn.isdirectory(saved.path) ~= 1 or files_workspace(saved.path) ~= workspace then
    if views[workspace] == saved then views[workspace] = nil end
    return
  end
  if saved.selected and vim.uv.fs_lstat(saved.selected)
    and (saved.selected == saved.path or vim.fs.relpath(saved.path, saved.selected)) then return saved end
  return { path = saved.path, workspace = workspace }
end
function M.remember_files(state)
  if state.kind ~= 'files' or not valid(state.win) then return end
  local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
  if tree and tree.tree then
    local node = tree.tree:get_node(api.nvim_win_get_cursor(state.win)[1])
    if not node then return end
    local _, first = tree.tree:get_node(node:get_id())
    -- The visible checkout can differ from the editor behind Browse worktrees.
    local workspace = tree.path and files_workspace(tree.path)
    if not workspace then return end
    state.files = { path = tree.path, workspace = workspace,
      selected = node and node:get_id(), view = api.nvim_win_call(state.win, vim.fn.winsaveview),
      top = (tree.tree:get_node(vim.fn.line('w0', state.win)) or node):get_id(),
      row = first and api.nvim_win_get_cursor(state.win)[1] - first or 1 }
    files_for_tab(api.nvim_win_get_tabpage(state.win))[workspace] = state.files
  end
end
function M.restore_files_view(tree, saved, mobile)
  if not tree or not tree.tree or not valid(tree.winid) then return false end
  local _, line = tree.tree:get_node(saved.selected)
  if not line then return false end
  local restored = vim.deepcopy(saved.view or {})
  restored.lnum, restored.col = line + (mobile and (saved.row or 1) or 0), 0
  if saved.top then local _, top = tree.tree:get_node(saved.top); restored.topline = top or line end
  api.nvim_win_call(tree.winid, function() vim.fn.winrestview(restored) end)
  return true
end
function M.decorate(state)
  if not valid(state.win) then return end
  local desired, actual = geometry(state), api.nvim_win_get_config(state.win)
  if desired.width ~= actual.width or desired.height ~= actual.height or desired.row ~= actual.row then api.nvim_win_set_config(state.win, desired) end
  vim.w[state.win].agent_mobile_main = true
  vim.wo[state.win].winbar = ''
  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].signcolumn = 'no'
  vim.wo[state.win].wrap = state.kind ~= 'files'
  vim.wo[state.win].linebreak = true
  vim.wo[state.win].scrolloff = state.kind == 'files' and 0 or 1
  vim.wo[state.win].winhighlight = 'Normal:Normal,NormalNC:Normal'
  M.tabs(state)
  M.toolbar(state)
  M.navigation(state)
  M.status(state)
  M.tree_cards(state)
end
function M.tree_selection(state)
  if not state.tree or not valid(state.winid) then return end
  api.nvim_buf_clear_namespace(state.bufnr, tree_ns, 0, -1)
  local _, first, last = state.tree:get_node(api.nvim_win_get_cursor(state.winid)[1])
  if not first then return end
  -- Keep complete cards at both edges of the viewport, including wheel scrolling.
  local height = api.nvim_win_get_height(state.winid)
  if last - first == 2 and height >= 3 then
    api.nvim_win_call(state.winid, function()
      local view = vim.fn.winsaveview()
      local top = view.topline
      local _, start = state.tree:get_node(top)
      top = start or top
      if first < top then top = first end
      if last >= top + height then top = math.max(1, last - height + 1) end
      if view.topline ~= top then view.topline = top; vim.fn.winrestview(view) end
    end)
  end
  for row = first, last do
    api.nvim_buf_set_extmark(state.bufnr, tree_ns, row - 1, 0, { line_hl_group = 'NeoTreeCursorLine' })
  end
end
function M.tree_cards(main)
  if main.kind ~= 'files' then return end
  local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
  if not state or not state.tree then return end
  local tree, width = state.tree, api.nvim_win_get_width(main.win)
  if not tree.agent_mobile_prepare then
    -- The pinned NuiTree supports multiline nodes; Neo-tree exposes no row-height option.
    tree.agent_mobile_prepare = tree._.prepare_node
    tree._.prepare_node = function(node, parent)
      local line = tree.agent_mobile_prepare(node, parent)
      local active = valid(state.winid) and M.states[api.nvim_win_get_tabpage(state.winid)]
      if not line or not M.mobile or not active or active.kind ~= 'files' or active.win ~= state.winid then return line end
      if node.type == 'message' then
        -- Keep the card grid aligned without styling informational rows as buttons.
        local Line = require('nui.line')
        return { Line(), line, Line() }
      end
      if node.type ~= 'file' and node.type ~= 'directory' then return line end
      local size = api.nvim_win_get_width(state.winid)
      local card = M.button_lines(line:content(), size, nil, false, 'left')
      local Line = require('nui.line')
      local middle = Line()
      local badge = file_badges.get(active, node.path or node:get_id())
      if badge and size >= 16 and vim.fn.strdisplaywidth(badge.badge) <= size - 6 then
        local room = size - 5 - vim.fn.strdisplaywidth(badge.badge)
        local name = M.short_name(line:content(), room)
        middle:append('│ ', 'NeoTreeIndentMarker')
        middle:append(name, node.type == 'directory' and 'NeoTreeDirectoryName' or 'NeoTreeFileName')
        middle:append(string.rep(' ', room + 1 - vim.fn.strdisplaywidth(name)))
        middle:append(badge.badge, require('presentation').enabled() and 'TesseraUIActive' or 'DiagnosticInfo')
        middle:append(' │', 'NeoTreeIndentMarker')
      elseif line:width() <= size - 4 then
        middle:append('│ ', 'NeoTreeIndentMarker')
        middle:append(line)
        middle:append(string.rep(' ', size - 3 - line:width()))
        middle:append('│', 'NeoTreeIndentMarker')
      else
        middle:append(card[2], node.type == 'directory' and 'NeoTreeDirectoryName' or 'NeoTreeFileName')
      end
      local top, bottom = Line(), Line()
      top:append(card[1], 'NeoTreeIndentMarker')
      bottom:append(card[3], 'NeoTreeIndentMarker')
      return { top, middle, bottom }
    end
    for _, item in ipairs({ { 'j', 1 }, { '<Down>', 1 }, { 'k', -1 }, { '<Up>', -1 } }) do
      local key, direction = item[1], item[2]
      vim.keymap.set('n', key, function()
        local active = M.state()
        if not M.mobile or not active or active.win ~= api.nvim_get_current_win() then
          api.nvim_feedkeys(api.nvim_replace_termcodes(key, true, false, true), 'n', false); return
        end
        for _ = 1, vim.v.count1 do
          local _, first, last = tree:get_node()
          if not first then return end
          local _, next_first, next_last = tree:get_node(direction > 0 and last + 1 or first - 1)
          if not next_first then return end
          api.nvim_win_set_cursor(state.winid, { math.floor((next_first + next_last) / 2), 0 })
        end
      end, { buffer = state.bufnr, desc = 'Move between file cards' })
    end
  end
  local node, first, last = tree:get_node()
  local badges = main.badges and file_badges.get(main, main.badges.root)
  if tree.agent_mobile_width ~= width or tree.agent_badges ~= badges
    or (node and (node.type == 'file' or node.type == 'directory' or node.type == 'message') and first and last - first ~= 2) then
    local id = node and node:get_id()
    tree.agent_mobile_width = width
    tree.agent_badges = badges
    tree:render()
    local _, first, last = tree:get_node(id)
    if first then api.nvim_win_set_cursor(main.win, { math.floor((first + last) / 2), 0 }) end
  end
  if main.parent_target == state.path then
    local _, start = tree:get_node(main.parent_target)
    if start then
      api.nvim_win_set_cursor(main.win, { start, 0 })
      api.nvim_win_call(main.win, function() vim.cmd('normal! zt') end)
      main.parent_target = nil
    end
  end
  if main.restore_files and main.restore_files.path == state.path then
    local saved = main.restore_files
    if M.restore_files_view(state, saved, true) then main.restore_files = nil end
  end
  M.tree_selection(state)
end
function M.ensure()
  local panel = M.native_panel()
  if panel then layout_native_panel(panel); return end
  if not M.mobile then return end
  local tab = api.nvim_get_current_tabpage()
  local state = M.states[tab]
  if state and valid(state.win) then
    -- Neo-tree can finish an asynchronous refresh after the user leaves Files.
    if state.kind ~= 'files' and vim.bo[api.nvim_win_get_buf(state.win)].filetype == 'neo-tree' then
      local buf = state.kind == 'terminal' and ui.terminal_buf
        or (state.kind ~= 'editor' and state.patch or state.buf)
      if buf and api.nvim_buf_is_valid(buf) then api.nvim_win_set_buf(state.win, buf) end
    end
    local desired, actual = geometry(state), api.nvim_win_get_config(state.win)
    if desired.width ~= actual.width or desired.height ~= actual.height or desired.row ~= actual.row or desired.col ~= actual.col then
      api.nvim_win_set_config(state.win, desired)
    end
    M.decorate(state)
    if api.nvim_win_get_config(0).relative == '' then stop_input(); api.nvim_set_current_win(state.win) end
    return state
  end
  local review = require('diffview.lib').get_current_view()
  local review_state = review and vim.deepcopy(ui.capture_review())
  if review then ui.back(); tab = api.nvim_get_current_tabpage() end
  local origin = ui.edit_win
  if not valid(origin) or api.nvim_win_get_tabpage(origin) ~= tab or not is_file(api.nvim_win_get_buf(origin)) then
    origin = nil
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if api.nvim_win_get_config(win).relative == '' and is_file(api.nvim_win_get_buf(win)) then origin = win; break end
    end
  end
  if not origin then
    for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
      if api.nvim_win_get_config(win).relative == '' then origin = win; break end
    end
  end
  if not origin then return end
  local previous = api.nvim_get_current_win()
  local browser = vim.bo[api.nvim_win_get_buf(previous)].filetype == 'neo-tree'
  local buf = api.nvim_win_get_buf(origin)
  if not is_file(buf) then buf = api.nvim_create_buf(true, false) end
  state = { origin = origin, buf = buf, desktop = M.desktop[tab],
    view = api.nvim_win_call(origin, vim.fn.winsaveview), kind = 'editor', review = review_state,
    file_returns = M.file_returns[tab] or {} }
  if browser then
    local tree = require('neo-tree.sources.manager').get_state_for_window(previous)
    if tree and tree.tree then
      local node = tree.tree:get_node()
      local workspace = tree.path and files_workspace(tree.path)
      if node and workspace then
        state.files = { path = tree.path, workspace = workspace,
          selected = node:get_id(), view = api.nvim_win_call(previous, vim.fn.winsaveview),
          top = (tree.tree:get_node(vim.fn.line('w0', previous)) or node):get_id() }
        files_for_tab(tab)[workspace] = state.files
      end
    end
  end
  M.states[tab] = state
  M.file_returns[tab] = state.file_returns
  state.win = api.nvim_open_win(state.buf, false, geometry())
  M.decorate(state)
  api.nvim_win_call(state.win, function() vim.fn.winrestview(state.view) end)
  local terminal = vim.bo[api.nvim_win_get_buf(previous)].buftype == 'terminal' and api.nvim_win_get_buf(previous)
  if terminal then
    ui.terminal_buf = terminal
    api.nvim_win_set_buf(state.win, terminal)
    state.kind = 'terminal'
    M.decorate(state)
  end
  if api.nvim_win_get_config(previous).relative == '' then
    stop_input(); api.nvim_set_current_win(state.win)
  end
  if review_state then M.git(review_state.mode, review_state.revision, review_state.root, review_state.title) end
  if browser then M.files(nil, state.files) end
  return state
end
function M.editor(admitted)
  if type(admitted) ~= 'function' then admitted = function() return true end end
  if not admitted() then return end
  local state = M.ensure()
  if not state or not admitted() then return end
  require('comparison_source').revoke(state.win)
  M.remember_files(state)
  stop_input()
  if not admitted() then return end
  api.nvim_set_current_win(state.win)
  if not admitted() then return end
  if not is_file(api.nvim_win_get_buf(state.win)) then
    if state.kind ~= 'editor' and (not state.buf or not is_file(state.buf) or not vim.bo[state.buf].buflisted) then
      -- Closing the last tab can leave an unlisted origin and a new empty editor.
      state.buf, state.view = nil, nil
      local replacement = valid(state.origin) and api.nvim_win_get_buf(state.origin)
      if replacement and is_file(replacement) and vim.bo[replacement].buflisted then
        state.buf = replacement
      elseif M.file_count() == 1 then
        for _, candidate in ipairs(api.nvim_list_bufs()) do
          if is_file(candidate) and vim.bo[candidate].buflisted then state.buf = candidate; break end
        end
      end
    end
    if not state.buf or not is_file(state.buf) then
      local buf = api.nvim_create_buf(true, false)
      if not admitted() then return end
      state.buf, state.view = buf, nil
    end
    api.nvim_win_set_buf(state.win, state.buf)
    if not admitted() then return end
    if state.view then vim.fn.winrestview(state.view) end
    if not admitted() then return end
  end
  state.token, state.changes, state.change_rows, state.single_change = nil, nil, nil, nil
  M.remember(state)
  if not admitted() then return end
  M.decorate(state)
  if not admitted() then return end
  ui.edit_win = state.win
  return state
end
local function load_file_badges(state, dir)
  file_badges.load(state, dir, function()
    if M.state() == state and valid(state.win) then M.tree_cards(state); M.toolbar(state) end
  end)
end
function M.files(directory, exact, fresh)
  local state = M.ensure()
  if not state then return end
  if state.kind == 'files' and not directory and not exact then M.editor(); return end
  if M.editor() ~= state then return end
  local dir = directory or ui.file_directory()
  state.parent_target, state.files = nil, nil
  if not fresh then
    state.files = saved_files(exact and exact.workspace or files_workspace(dir), exact)
  end
  state.restore_files = state.files and state.files.selected and state.files or nil
  require('neo-tree.command').execute({ action = 'focus', source = 'filesystem', position = 'current',
    dir = state.files and state.files.path or dir, reveal = false, reveal_file = state.files and state.files.selected })
  state.kind = 'files'
  load_file_badges(state, state.files and state.files.path or dir)
  M.decorate(state)
end
function M.project_files()
  local state = M.state()
  if not state then return end
  local tree = state.kind == 'files' and require('neo-tree.sources.manager').get_state_for_window(state.win)
  local root = tree and tree.path and vim.fs.root(tree.path, '.git') or ui.project_root()
  M.files(root, nil, true)
  state.parent_target = root
  M.decorate(state)
end
function M.terminal_control(action)
  local state = M.state()
  if not state or state.kind ~= 'terminal' or not valid(state.win) then return end
  api.nvim_set_current_win(state.win)
  local buf = api.nvim_win_get_buf(state.win)
  if vim.bo[buf].buftype ~= 'terminal' then return end
  if action == 'interrupt' then
    api.nvim_chan_send(vim.b[buf].terminal_job_id, '\003')
  elseif action == 'enter' then
    api.nvim_chan_send(vim.b[buf].terminal_job_id, '\r')
  elseif action == 'paste' then
    api.nvim_paste(vim.fn.getreg('+'), true, -1)
  end
  resume_input(state.win)
end
function M.terminal_interrupt() M.terminal_control('interrupt') end
function M.terminal_paste() M.terminal_control('paste') end
function M.terminal_enter() M.terminal_control('enter') end
function M.edit_text()
  local state = M.state()
  if state and state.kind == 'editor' and valid(state.win) and api.nvim_win_get_buf(state.win) == state.buf
    and vim.bo[state.buf].modifiable then
    api.nvim_set_current_win(state.win)
    vim.cmd.startinsert()
  end
end
function M.toggle_tools()
  local state = M.state()
  if not state then return end
  state.show_tools = not state.show_tools
  M.decorate(state)
end
function M.parent()
  local main = M.state()
  if not main or main.kind ~= 'files' then return end
  local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
  if state then
    main.parent_target = vim.fs.dirname(state.path)
    api.nvim_set_current_win(main.win)
    require('neo-tree.sources.filesystem.commands').navigate_up(state)
  end
end
function M.terminal()
  local state = M.ensure()
  if vim.bo[api.nvim_win_get_buf(state.win)].buftype == 'terminal' then M.editor(); return end
  M.editor()
  if ui.terminal_buf and api.nvim_buf_is_valid(ui.terminal_buf) then
    api.nvim_set_current_buf(ui.terminal_buf)
  else
    vim.cmd.terminal()
    ui.terminal_buf = api.nvim_get_current_buf()
    vim.bo.bufhidden = 'hide'
  end
  vim.bo.buflisted = false
  state.kind = 'terminal'
  M.decorate(state)
  resume_input(state.win)
end
local git_requests = {}
local function repository(state)
  if state.kind == 'files' then
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    if tree and tree.path then return vim.fs.root(tree.path, '.git') end
  end
  local path = state.buf and api.nvim_buf_is_valid(state.buf) and api.nvim_buf_get_name(state.buf)
  local dir = path and path ~= '' and vim.fs.dirname(path) or ui.workspace_root or vim.fn.getcwd()
  return vim.fs.root(dir, '.git')
end
local function changes_back()
  local state = M.state()
  if changes_page.back(state) then return end
  local origin = state and state.git_origin
  if state then state.git_origin = nil end
  if origin and origin.buf == state.buf and api.nvim_win_get_buf(state.win) == state.patch then
    if origin.panel and valid(origin.panel.win) and api.nvim_win_get_buf(origin.panel.win) == origin.panel.buf then
      M.editor()
      if valid(origin.panel.win) and api.nvim_win_get_buf(origin.panel.win) == origin.panel.buf then
        api.nvim_set_current_win(origin.panel.win)
      end
      return
    end
    if origin.files and vim.fn.isdirectory(origin.files.path) == 1 then
      M.files(nil, origin.files)
      return
    elseif origin.shell and origin.shell == ui.terminal_buf and api.nvim_buf_is_valid(origin.shell) then
      M.terminal()
      return
    end
  end
  ui.editor()
end
function M.change_index(win, buf)
  if valid(win) then return changes_page.index(M.states[api.nvim_win_get_tabpage(win)], win, buf) end
end
M.working_summary = changes_page.working_summary
M.commit_summary = changes_page.commit_summary
function M.task_workspace(show_notifications)
  local state = M.state()
  if M.native_panel() or (state and state.kind ~= 'editor') or vim.bo.buftype ~= '' then return end
  local tab = api.nvim_get_current_tabpage()
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  if state and state.win ~= win then return end
  local function root()
    if M.states[tab] ~= state or (state and state.kind ~= 'editor') or not valid(win)
      or api.nvim_win_get_buf(win) ~= buf then return end
    local context = require('source_context').capture_window(win)
    if not context or context.win ~= win or context.name:match('^%a[%w+.-]*://') then return end
    local dir = vim.fs.root(context.name ~= '' and context.name or context.cwd, '.git')
    local canonical = dir and vim.uv.fs_realpath(dir)
    if context.name == '' and ui.workspace_root then
      local project = vim.fs.root(ui.workspace_root, '.git')
      if project and vim.uv.fs_realpath(project) ~= canonical then return end
    end
    return canonical
  end
  require('task_workspace').open(M, root, ui.diff, show_notifications == true)
end
function M.notifications() M.task_workspace(true) end
function M.switch_tasks(back, selected)
  local state = M.state()
  if M.native_panel() or (state and state.kind ~= 'editor') then return end
  if state then api.nvim_set_current_win(state.win) end
  require('task_switcher').open(M, ui, type(back) == 'function' and back or nil,
    type(selected) == 'function' and selected or nil)
end
function M.publish()
  local state = M.state()
  if not state then return end
  local function root()
    if M.state() ~= state then return end
    if state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history' then
      return state.review and state.review.root
    end
    return repository(state)
  end
  require('git_publish').open(M, root)
end
function M.prepare_commit(root)
  local state = M.state()
  if not root and state then
    if state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history' then
      root = state.review and state.review.root
    else root = repository(state) end
  end
  local scope = state and state.kind
  local token = state and state.token
  require('commit_panel').open(M, root, function()
    if (scope == 'working' or scope == 'staged') and M.state() == state and state.token == token
      and state.kind == scope and valid(state.win) and api.nvim_win_get_buf(state.win) == state.patch then
      M.git(scope, nil, root)
    end
  end)
end
function M.can_show_changes(origin)
  local state = M.states[origin.tab]
  return state and state.win == origin.win and valid(state.win) and api.nvim_win_get_buf(state.win) == origin.buf
    and (state.kind == 'editor' or state.patch == origin.buf)
end
function M.can_panel_diff(origin, mode)
  if not M.can_show_changes(origin) then return false end
  local state = M.states[origin.tab]
  return state.kind == 'editor' or (state.kind == mode and state.review and state.review.root == origin.root)
end
function M.panel_changes(origin, root, mode)
  if mode and not M.can_panel_diff(origin, mode) then return false end
  mode = mode or 'working'
  if mode ~= 'working' and mode ~= 'staged' then return false end
  local state = M.states[origin.tab]
  if not M.native_panel() or not M.can_show_changes(origin) then return false end
  local panel = { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf() }
  api.nvim_set_current_win(state.win)
  if M.state() ~= state or api.nvim_get_current_win() ~= state.win or api.nvim_win_get_buf(state.win) ~= origin.buf then return false end
  if state.kind == 'editor' then
    M.git(mode, nil, root)
    if M.state() == state and state.kind == mode then state.git_origin = { panel = panel, buf = state.buf } end
  end
  return true
end
function M.git(mode, revision, root, title, history_entry)
  local previous = M.state()
  local origin
  if previous then
    if previous.kind == 'files' or previous.kind == 'terminal' then
      root = root or repository(previous)
      origin = { buf = previous.buf, kind = previous.kind }
      if previous.kind == 'terminal' then origin.shell = api.nvim_win_get_buf(previous.win) end
    elseif previous.kind ~= 'editor' then
      origin = previous.git_origin
      if previous.review then root = root or previous.review.root end
    end
  end
  local tab, token = api.nvim_get_current_tabpage(), {}
  git_requests[tab] = token
  local function owned()
    return git_requests[tab] == token and api.nvim_tabpage_is_valid(tab)
  end
  local function admitted() return owned() and api.nvim_get_current_tabpage() == tab end
  local state = M.editor(admitted)
  if not state or not admitted() then return end
  -- M.editor snapshots the tree before replacing it. Keep that exact view
  -- through Working ↔ Staged, rather than returning to the hidden buffer.
  if origin and origin.kind == 'files' and not origin.files then origin.files = state.files end
  local win = state.win
  state.token = token
  local function current()
    return owned() and M.states[tab] == state and state.token == token and valid(win)
      and api.nvim_win_get_tabpage(win) == tab
  end
  root = root or ui.project_root()
  if not current() then return end
  if not vim.fs.root(root, '.git') then vim.notify('No Git repository for the current file'); return end
  local saved = state.review
  if not saved or saved.mode ~= mode or saved.root ~= root or saved.revision ~= revision then
    saved = { files = {}, layout = ui.diff_layout }; state.review = saved
  end
  saved.mode, saved.root, saved.revision, saved.title = mode, root, revision, title
  if mode == 'history' and history_entry then
    saved.commit, saved.parent, saved.selected = history_entry.commit, history_entry.parent, history_entry.path
  end
  if mode == 'history' and not (saved.commit and saved.selected) then
    local path = vim.fs.relpath(root, api.nvim_buf_get_name(state.buf))
    if not path or path:match('^%.%.') then vim.notify('Select a file inside the history worktree'); return end
    local context = require('source_context').capture_window(win)
    local function source_valid()
      return current() and context and require('source_context').validate(context) == true
    end
    vim.system({ 'git', '--no-replace-objects', '-C', root, 'log', '--no-show-signature', '--format=%H%x09%P%x09%s',
      '-n', '50', '--', path }, { text = true, timeout = 10000 }, vim.schedule_wrap(function(result)
      if not source_valid() then return end
      if result.code ~= 0 then vim.notify('File history is unavailable'); return end
      local entries = {}
      for line in (result.stdout or ''):gmatch('[^\n]+') do
        local oid, parents, subject = line:match('^(%x+)\t([^\t]*)\t(.*)$')
        if oid then
          entries[#entries + 1] = { label = oid:sub(1, 8) .. ' ' .. subject, action = function()
            if not source_valid() then return end
            local function open(parent)
              if source_valid() then
                M.git('history', nil, root, 'History ' .. oid:sub(1, 8),
                  { commit = oid, parent = parent, path = path })
              end
            end
            local choices = {}
            for parent in parents:gmatch('%x+') do
              choices[#choices + 1] = { label = 'Parent ' .. parent:sub(1, 8), action = function() open(parent) end }
            end
            if #choices > 1 then M.actions(choices, 'Choose history parent', nil, false, nil, nil,
              { valid = source_valid, escape = function() end })
            else open(parents:match('%x+')) end
          end }
        end
      end
      M.actions(entries, 'File history: select entry', nil, false, nil, nil,
        { valid = source_valid, escape = function() end })
    end))
    return
  end
  local cmd = { 'git', '-C', root, '-c', 'core.quotepath=false' }
  if mode == 'history' then
    cmd = nil -- no concatenated-log fallback for an uncertified entry
  else
    vim.list_extend(cmd, { 'diff', '--no-ext-diff', '--no-textconv', '--no-color' })
    if mode == 'staged' then cmd[#cmd + 1] = '--cached' end
    if revision then cmd[#cmd + 1] = revision; cmd[#cmd + 1] = '--' end
  end
  if not state.patch or not api.nvim_buf_is_valid(state.patch) then
    local patch = api.nvim_create_buf(false, true)
    if not current() then return end
    state.patch = patch
    vim.bo[patch].filetype = 'diff'
    if not current() then return end
  end
  local patch = state.patch
  state.changes, state.change_rows, state.single_change = nil, nil, nil
  local function alive()
    return current() and state.patch == patch and api.nvim_buf_is_valid(patch)
  end
  local source = require('comparison_source')
  local ticket = source.begin(win, patch)
  local metadata
  local function commit(ref)
    if not alive() then return end
    local result = vim.system({ 'git', '-C', root, 'rev-parse', '--verify', '--end-of-options', ref .. '^{commit}' },
      { text = true, timeout = 5000 }):wait()
    if not alive() then return end
    if result.code == 0 then return { source = 'commit', commit = vim.trim(result.stdout) } end
  end
  if mode == 'working' then
    metadata = source.metadata(root, mode, { source = 'index', stage = 0 }, { source = 'working' }, title)
  elseif mode == 'staged' then
    metadata = source.metadata(root, mode, commit('HEAD'), { source = 'index', stage = 0 }, title)
    if metadata then cmd[#cmd + 1] = metadata.left.commit end
  elseif mode == 'compare' and revision then
    local a, b = revision:match('^(.+)%.%.(.+)$')
    if a and b and not a:find('..', 1, true) and not b:find('..', 1, true)
      and a:sub(-1) ~= '.' and b:sub(1, 1) ~= '.' then
      metadata = source.metadata(root, mode, commit(a), commit(b), title)
      if metadata then
        cmd = { 'git', '-C', root, '-c', 'core.quotepath=false', 'diff', '--no-ext-diff', '--no-textconv',
          '--no-color', metadata.left.commit, metadata.right.commit, '--' }
      end
    end
  elseif mode == 'history' and saved.commit and saved.selected then
    metadata = source.history_metadata(root, saved.parent and { source = 'commit', commit = saved.parent },
      saved.commit, title or 'File history', alive)
    if metadata then
      cmd = { 'git', '--no-replace-objects', '-C', root, '-c', 'core.quotepath=false' }
      if metadata.root_commit then
        vim.list_extend(cmd, { 'show', '--format=', '--root', '--no-ext-diff', '--no-textconv', '--no-color',
          metadata.right.commit, '--', saved.selected })
      else
        vim.list_extend(cmd, { 'diff', '--no-ext-diff', '--no-textconv', '--no-color',
          metadata.left.commit, metadata.right.commit, '--', saved.selected })
      end
    end
  end
  if not alive() then return end
  local function contents(lines)
    if not alive() then return false end
    vim.bo[patch].modifiable = true
    if not alive() then return false end
    api.nvim_buf_set_lines(patch, 0, -1, false, lines)
    if not alive() then return false end
    vim.bo[patch].modifiable = false
    if not alive() then return false end
    vim.bo[patch].modified = false
    return alive()
  end
  if not contents({ cmd and ('Loading ' .. mode .. '…') or 'Selected history entry is unsupported' }) then return end
  api.nvim_win_set_buf(win, patch)
  if not alive() or api.nvim_win_get_buf(win) ~= patch then return end
  state.kind = mode
  state.git_origin = origin
  state.compare_title = title
  M.decorate(state)
  if not alive() or api.nvim_win_get_buf(win) ~= patch then return end
  if not cmd then source.unsupported(ticket, 'Selected history entry is unsupported'); return end
  vim.system(cmd, { text = false, timeout = 10000 }, vim.schedule_wrap(function(result)
    if not alive() or api.nvim_win_get_buf(win) ~= patch then return end
    local text = result.code == 0 and result.stdout or ('Git ' .. mode .. ' failed (' .. result.code .. ')\n' .. (result.stderr or ''))
    if result.code == 0 and mode ~= 'history' and text and #text <= 500000
      and changes_page.open(state, text, metadata, contents) then return end
    if not text or text == '' then
      text = 'No ' .. mode .. ' changes'
      if mode == 'working' then text = text .. '\n\nTracked files match the staging area.\nMore → Compare changes → Staged'
      elseif mode == 'staged' then text = text .. '\n\nNothing queued for the next commit.\nMore → Compare changes → Working' end
    end
    if #text > 500000 then text = text:sub(1, 500000) .. '\nPreview truncated.' end
    if not contents(vim.split(text, '\n', { plain = true })) then return end
    if state.single_change then state.single_change.tick = api.nvim_buf_get_changedtick(patch) end
    local saved_view = state.review.inline_active and state.review.inline and state.review.inline.preview or state.review.mobile_view
    if saved_view then
      api.nvim_win_call(state.win, function() vim.fn.winrestview(saved_view) end)
    elseif M.chrome(state).reader and state.single_change and state.single_change.changes[1] then
      local first = state.single_change.changes[1]
      api.nvim_win_call(win, function()
        vim.fn.winrestview({ lnum = first, col = 0, topline = math.max(1, first - 3) })
      end)
    elseif state.review.commit and state.review.mode == 'history' then
      for row, line in ipairs(api.nvim_buf_get_lines(state.patch, 0, -1, false)) do
        if line == 'commit ' .. state.review.commit then
          api.nvim_win_call(state.win, function() vim.fn.winrestview({ lnum = row, col = 0, topline = row }) end)
          break
        end
      end
    elseif state.review.selected then
      local target = 'b/' .. state.review.selected
      for row, line in ipairs(api.nvim_buf_get_lines(state.patch, 0, -1, false)) do
        if line:match('^diff %-%-git ') and line:find(target, 1, true) then
          api.nvim_win_call(state.win, function() vim.fn.winrestview({ lnum = row, col = 0, topline = row }) end)
          break
        end
      end
    end
    if not alive() or api.nvim_win_get_buf(win) ~= patch then return end
    if result.code == 0 and metadata then
      if source.publish(ticket, metadata, result.stdout) and api.nvim_get_current_win() == win then
        -- The loading buffer had no comparison identity. Resolve contextual
        -- badges now, so a first press cannot move the buttons under a finger.
        require('module_registry').begin(win)
      end
    else source.unsupported(ticket, mode == 'history' and 'History comparison encoding is unsupported'
      or 'Comparison metadata or complete rendered patch is unavailable') end
    if alive() and (state.change_rows or M.chrome(state).reader) then M.decorate(state) end
  end))
end
function M.picker_options(title)
  if not M.mobile then return {} end
  return { previewer = false, layout_strategy = 'vertical', prompt_title = title,
    layout_config = { width = 0.98, height = function(_, _, lines) return math.max(5, lines - 4) end,
      anchor = 'S', prompt_position = 'top', mirror = true }, border = true }
end
function M.path_menu()
  M.actions({ { label = 'Copy full path', action = ui.copy_full_path },
    { label = 'Copy relative path', action = ui.copy_relative_path } }, 'Copy path', M.menu)
end
local function command_menu(items, title, back)
  local result = {}
  for _, item in ipairs(items) do
    result[#result + 1] = { label = item[1], action = ui[item[2]], description = ui.git_descriptions[item[2]] }
  end
  M.actions(result, title, back)
end
local function git_menu(file, back)
  local git = { { 'Changes', 'diff' }, { 'Staged changes', 'staged' },
    { 'Prepare commit', 'prepare_commit' },
    { 'Publish', 'publish' },
    { 'Compare branches', 'compare_branches' }, { 'Commits', 'commits' } }
  if file then
    vim.list_extend(git, { { 'File history', 'history' }, { 'Preview hunk', 'preview' },
      { 'Previous change', 'prev_change' }, { 'Next change', 'next_change' },
      { 'Stage hunk at editor cursor', 'stage' }, { 'Blame line', 'blame' } })
  end
  command_menu(git, 'Git', back)
end
local function usage_menu(back)
  command_menu({ { 'Codex usage', 'codex_usage' }, { 'Claude usage', 'claude_usage' } }, 'Usage', back)
end
function M.menu(section)
  local state, entries = M.state(), {}
  if not state or state.start then return end
  section = section or 'file'
  api.nvim_set_current_win(state.win)
  local registry = require('module_registry')
  local module_batch = registry.begin(state.win)
  local reader = section == 'file' and M.chrome(state).reader
  local function add(label, action)
    entries[#entries + 1] = { label = label, action = action,
      display = action == ui.change_mode and 'Compare changes' or nil }
  end
  local function back() M.menu(section) end
  local title
  if section == 'general' then
    title = 'General actions'
    if state.kind == 'editor' then add('Switch task', function() M.switch_tasks(back) end) end
    if state.kind == 'editor' and repository(state) then
      add('Task workspace', M.task_workspace)
      add('Notifications', M.notifications)
    end
    if state.kind ~= 'editor' and not state.tabs and not state.navigation then add('← Back', changes_back) end
    add('Open files (' .. M.file_count() .. ')', function() M.buffers(back) end)
    for _, panel in ipairs(panels.navigation()) do
      local id = panel.id
      if id ~= 'task-workspace' and not registry.owns(id) then
        add(panel.label, panel.navigate)
      end
    end
    add('Changes · editor', ui.diff)
    add('Git scope', ui.change_mode)
    add('Find file', ui.find)
    add('Files', ui.files)
    add('Search project', ui.search)
    if state.kind ~= 'terminal' then add('Terminal', ui.terminal) end
    add('Git', function() git_menu(state.kind == 'editor' and api.nvim_buf_get_name(state.buf) ~= '', back) end)
    add('Layout', M.layout_menu)
    if state.kind == 'editor' and not state.start and (M.chrome(state).compact
      or (M.chrome(state).task_bar and not vim.b[state.buf].media_pdf))
      and (state.show_tools or vim.o.lines - vim.o.cmdheight - 1 >= M.tabs_height() + 7) then
      add(state.show_tools and 'Hide toolbar' or 'Show toolbar', M.toggle_tools)
    end
    add('Usage', function() usage_menu(back) end)
  elseif state.kind == 'files' then
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    local node = tree and tree.tree and tree.tree:get_node(api.nvim_win_get_cursor(state.win)[1])
    local selected = node and (node.type == 'file' or node.type == 'directory')
    local child = selected and node:get_id() ~= tree.path
    title = selected and ((node.type == 'directory' and 'Folder: ' or 'File: ') .. node.name) or 'Files'
    local commands_for_node = selected and { { 'New file in folder', 'a' }, { 'New folder', 'A' } } or {}
    if child then commands_for_node[#commands_for_node + 1] = { 'Rename', 'r' } end
    commands_for_node[#commands_for_node + 1] = { 'Refresh', 'R' }
    for _, item in ipairs(commands_for_node) do
      local key = item[2]; add(item[1], function()
        ui.tree_action(key, state.win)
        if key == 'R' and tree and tree.path and M.state() == state and state.kind == 'files' then
          load_file_badges(state, tree.path)
        end
      end)
    end
    if M.chrome(state).navigation == 0 then add('Parent folder', M.parent) end
    add('Project root', M.project_files)
    if selected then
      add('Copy full path', ui.copy_full_path)
      add('Copy relative path', ui.copy_relative_path)
    end
    if selected then add('Clipboard', function()
      local items = {}
      local choices = child and { { 'Copy', 'y' }, { 'Cut', 'x' }, { 'Paste', 'p' } } or { { 'Paste', 'p' } }
      for _, item in ipairs(choices) do
        local key = item[2]; items[#items + 1] = { label = item[1], action = function() ui.tree_action(key, state.win) end }
      end
      M.actions(items, 'File clipboard', M.menu)
    end) end
    if child then add('Delete', function() ui.tree_action('d', state.win) end) end
  elseif state.kind == 'terminal' then
    title = 'Terminal actions'
    add('Paste', M.terminal_paste)
    add('Enter', M.terminal_enter)
    add('Stop command', M.terminal_interrupt)
  elseif state.kind ~= 'editor' then
    title = M.panel_title(state)
    if not reader then add('← Back', changes_back) end
    local count, open = changes_page.map(state)
    if count then add(('Jump to edit · %d'):format(count), open) end
    add('Git scope', ui.change_mode)
    if not reader then
      add('Changes', ui.diff)
      add('Staged changes', ui.staged)
      add('Prepare commit', ui.prepare_commit)
    end
    add('Publish', ui.publish)
    if not reader then
      add('Compare branches', ui.compare_branches)
      add('Commits', ui.commits)
    end
  else
    local name = vim.fn.fnamemodify(api.nvim_buf_get_name(state.buf), ':t')
    title = 'File: ' .. (name ~= '' and name or 'Untitled')
    if vim.bo[state.buf].modifiable then add('Save', ui.save) end
    if M.chrome(state).selection_bar then
      local buf = state.buf
      add('Select lines', function()
        if M.state() ~= state or api.nvim_get_current_win() ~= state.win or state.buf ~= buf
          or api.nvim_get_current_buf() ~= buf or not M.chrome(state).selection_bar or vim.fn.mode() ~= 'n' then return end
        vim.cmd('normal! V')
        state.line_pick = 'pending'
        M.status(state)
      end)
    end
    if name ~= '' then
      add('Copy full path', ui.copy_full_path)
      add('Copy relative path', ui.copy_relative_path)
    end
    if #ui.closed_files > 0 then add('Reopen closed file', ui.reopen_closed) end
    local pdf = vim.b[state.buf].media_pdf
    if state.kind == 'editor' and pdf then
      if pdf.page > 1 then add(('PDF: Previous page (%d/%d)'):format(pdf.page, pdf.pages), function() AgentMedia.previous(state.win) end) end
      if pdf.page < pdf.pages then add(('PDF: Next page (%d/%d)'):format(pdf.page, pdf.pages), function() AgentMedia.next(state.win) end) end
    elseif state.kind == 'editor' and vim.bo[state.buf].filetype == 'markdown' then add('Markdown: Preview / Source', function() AgentMedia.markdown(state.win) end) end
    if state.kind == 'editor' and vim.bo[state.buf].modifiable then
      add('Edit', M.edit_text)
      add('Save as', ui.save_as)
      add('New file', ui.new_file)
    end
    local buf = state.buf
    add('Close file', function()
      if M.state() == state and state.kind == 'editor' and state.buf == buf
        and valid(state.win) and api.nvim_win_get_buf(state.win) == buf then ui.close() end
    end)
  end
  local visible = {}
  if reader then
    for _, control in ipairs(state.controls or {}) do
      if control.module then visible[control.key] = true end
    end
  end
  for _, entry in ipairs(module_batch and registry.entries(section == 'general' and 'general' or 'context', module_batch) or {}) do
    if not visible[entry.id] and not (reader and entry.id == 'review:note' and not entry.enabled) then
      entries[#entries + 1] = entry
    end
  end
  local popup = M.actions(entries, title, nil, false, section)
  return popup
end
function M.panel_menu(surface)
  surface = surface or 'general'
  local attached = panels.current()
  if attached then return panels.menu(attached, true, nil, surface) end
  local panel = M.native_panel()
  if not panel then return end
  local entries = {}
  local registry = require('module_registry')
  local batch = registry.begin(panel)
  for _, entry in ipairs(batch and registry.entries(surface, batch) or {}) do entries[#entries + 1] = entry end
  entries[#entries + 1] = { label = 'Layout', action = M.layout_menu }
  entries[#entries + 1] = { label = 'Close panel', action = function() ui.close_window(panel) end }
  return M.actions(entries, surface == 'context' and 'Context actions' or 'General actions')
end
function M.module_actions(surface, win)
  local registry = require('module_registry')
  local batch = registry.begin(win)
  return batch and registry.entries(surface, batch) or {}
end
function M.file_count()
  local count = 0
  for _, buf in ipairs(api.nvim_list_bufs()) do if vim.bo[buf].buflisted and is_file(buf) then count = count + 1 end end
  return count
end
function M.draw_menu_header()
  local popup = M.popup
  if not popup or popup.picker.closed or not valid(popup.header_win) then return end
  local list, controls = popup.picker.list, {}
  if popup.layout_menu then
    local width = api.nvim_win_get_width(popup.header_win)
    local text = width < 24 and (visible_mobile() and 'Mobile' or 'Desktop') or ('Layout · ' .. (visible_mobile() and 'Mobile' or 'Desktop'))
    local line = text .. string.rep(' ', math.max(0, width - vim.fn.strdisplaywidth(text) - 5)) .. '[ × ]'
    local buf = api.nvim_win_get_buf(popup.header_win)
    if popup.drawn_win ~= popup.header_win or not popup.header_lines or popup.header_lines[1] ~= line then
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_lines(buf, 0, -1, false, { line })
      vim.bo[buf].modifiable = false
      vim.bo[buf].modified = false
      popup.drawn_win, popup.header_lines = popup.header_win, { line }
    end
    popup.controls = { { key = 'dismiss', first = width - 4, last = width } }
    return
  end
  local width = api.nvim_win_get_width(popup.header_win)
  if popup.reason_available then
    controls[#controls + 1] = { key = 'menu_reason', label = popup.reason_open and 'Back' or 'Reason' }
  end
  if popup.back and not popup.reason_open then
    table.insert(controls, 1, { key = 'menu_back', label = width < 22 and '←' or 'Back' })
  end
  if popup.section then
    local state = M.state()
    local context = 'File'
    if state and state.kind == 'files' then context = 'Files'
    elseif state and state.kind == 'terminal' then context = width >= 34 and 'Terminal' or 'Term'
    elseif state and state.kind ~= 'editor' and state.kind ~= 'files' then context = 'Git' end
    controls[#controls + 1] = { key = 'section_file', label = width < 17 and 'F' or context }
    controls[#controls + 1] = { key = 'section_general', label = width < 20 and 'A' or (width < 34 and 'App' or 'General') }
  end
  if list:count() > list:height() then
    local page_size = math.max(popup.card_height, math.floor(list:height() / popup.card_height) * popup.card_height)
    local page, pages = math.floor((list.top - 1) / page_size) + 1, math.ceil(list:count() / page_size)
    -- Snacks clamps the last page to a full viewport, overlapping its predecessor.
    if list.top + list:height() - 1 == list:count() then page = pages end
    local label = (width < 34 and '%d/%d' or 'Next %d/%d'):format(page, pages)
    controls[#controls + 1] = { key = 'menu_next', label = width < 17 and '›' or label }
  end
  local dismiss = popup.return_label and (width < 20 and '←' or 'Back') or (width < 20 and '×' or 'Close')
  table.insert(controls, popup.return_label and 1 or #controls + 1, { key = 'dismiss', label = dismiss })
  local lines
  if #controls == 1 and width >= 20 then
    -- A title isn't a full-width dismiss button. Match the picker close target.
    lines = M.button_lines(M.short_name(popup.title, width - 11), width - 9)
    local close = M.button_lines(dismiss, 9, M.icon(dismiss))
    for row = 1, 3 do
      lines[row] = popup.return_label and close[row] .. lines[row] or lines[row] .. close[row]
    end
    controls[1].first = popup.return_label and 1 or width - 8
    controls[1].last = controls[1].first + 8
  else
    lines = draw_buttons(controls, width)
    local title = M.short_name(popup.title, math.max(1, width - 4))
    lines[1] = '┌ ' .. title .. ' ' .. string.rep('─', math.max(0, width - vim.fn.strdisplaywidth(title) - 4)) .. '┐'
  end
  if popup.drawn_win ~= popup.header_win or not vim.deep_equal(popup.header_lines, lines) then
    local buf = api.nvim_win_get_buf(popup.header_win)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    popup.drawn_win, popup.header_lines = popup.header_win, lines
  end
  if popup.section then
    local buf = api.nvim_win_get_buf(popup.header_win)
    api.nvim_buf_clear_namespace(buf, toolbar_ns, 0, -1)
    local label
    local selected_key = popup.section == 'file' and 'section_file' or 'section_general'
    for _, control in ipairs(controls) do if control.key == selected_key then label = control.label end end
    local first = lines[2]:find(label, 1, true)
    if first then api.nvim_buf_set_extmark(buf, toolbar_ns, 1, first - 1, { end_col = first - 1 + #label, hl_group = 'AgentActivityActive' }) end
  end
  popup.controls = controls
end
function M.menu_control_click(column, line)
  local popup = M.popup
  if not popup or (popup.layout_menu and line ~= 1) or (not popup.layout_menu and (line < 1 or line > popup.header_height)) then return end
  for _, control in ipairs(popup.controls or {}) do
    local row = control.row or 1
    if line >= row and line < row + 3 and column >= control.first and column <= control.last then M[control.key](); return end
  end
end
function M.section_file() M.menu('file') end
function M.section_general() M.menu('general') end
function M.dismiss(restore_input)
  local popup = M.popup
  if not popup then return end
  popup.restore_input = restore_input ~= false
  popup.picker:close()
end
function M.menu_back()
  local back = M.popup and M.popup.back
  M.dismiss(false)
  if back then back() end
end
function M.menu_reason()
  local popup = M.popup
  if popup and popup.toggle_reason then popup.toggle_reason() end
end
function M.menu_next()
  local popup = M.popup
  if not popup then return end
  local list = popup.picker.list
  local next_item = list.top + list:height()
  if next_item > list:count() then next_item = 1 end
  list:view(next_item, next_item)
  M.draw_menu_header()
end
function M.layout_card_height()
  return math.max(1, math.min(3, math.floor((vim.o.lines - vim.o.cmdheight - 2) / 3)))
end
-- Terminal clients without true color skip Snacks' blended backdrop. Keep
-- clipped labels from the underlying screen out of the menu's margins.
local function menu_background(popup)
  if popup.layout_menu or not visible_mobile() then
    if valid(popup.background) then api.nvim_win_close(popup.background, true) end
    popup.background = nil
    return
  end
  local config = { relative = 'editor', row = 0, col = 0, width = vim.o.columns,
    height = math.max(1, vim.o.lines - vim.o.cmdheight - 1), style = 'minimal',
    border = 'none', zindex = 79, focusable = false, mouse = false }
  if valid(popup.background) then
    local actual = api.nvim_win_get_config(popup.background)
    if actual.width ~= config.width or actual.height ~= config.height then
      api.nvim_win_set_config(popup.background, config)
    end
    return
  end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  popup.background = api.nvim_open_win(buf, false, vim.tbl_extend('force', config, { noautocmd = true }))
  vim.w[popup.background].agent_mobile_menu = true
  vim.wo[popup.background].fillchars = 'eob: '
  vim.wo[popup.background].winhighlight = 'Normal:Normal,NormalNC:Normal'
end
function M.actions(entries, title, back, layout_menu, section, on_close, guard)
  local module_entries = false
  for _, entry in ipairs(entries) do if entry.token then module_entries = true end end
  if module_entries and not guard then
    guard = { valid = function() return true end, escape = function() end }
  end
  M.dismiss(false)
  local popup = { title = title, entries = entries, back = back, origin = api.nvim_get_current_win(), terminal = vim.bo.buftype == 'terminal', layout_menu = layout_menu, section = section }
  popup.return_label = guard and guard.return_label == 'Back'
  stop_input()
  local header_height = layout_menu and 1 or 3
  local card_height = layout_menu and M.layout_card_height()
    or math.max(1, math.min(3, vim.o.lines - vim.o.cmdheight - 1 - header_height))
  local described = #entries > 0 and entries[1].description and card_height == 3
  -- Keep the label, hint and separator when one extra border would force paging.
  local room = vim.o.lines - vim.o.cmdheight - 1 - header_height
  if described and vim.o.columns >= 30 and vim.o.lines - vim.o.cmdheight >= 8
    and not (#entries * 3 <= room and #entries * 4 > room) then card_height = 4 end
  popup.card_height = card_height
  popup.header_height = header_height
  local items, keys = {}, {}
  popup.reason_available = false
  for index, entry in ipairs(entries) do
    if entry.enabled == false then popup.reason_available = true end
    for row = 1, card_height do
      local part = card_height == 1 and 2 or 3 - card_height + row
      local detail = described and row == card_height - 1
      if described then part = row == card_height and 3 or row == 1 and card_height == 4 and 1 or 2 end
      items[#items + 1] = { text = entry.display or entry.label, detail = detail, icon = entry.icon
        or (title:match('^Open files') and icons.File) or M.icon(entry.label), menu_index = index, part = part }
    end
  end
  if #items == 0 then
    local text = title:match('^Open files') and 'No open files' or 'No actions available'
    for row = 1, card_height do
      local part = card_height == 1 and 2 or 3 - card_height + row
      items[#items + 1] = { text = text, part = part, empty = true }
    end
  end
  popup.toggle_reason = function()
    if guard and not guard.valid() then M.dismiss(false); return end
    local picker = popup.picker
    if popup.reason_open then
      popup.reason_open, popup.card_height = false, card_height
      picker.opts.items = items
    else
      local selected = picker.list:get(picker.list.cursor)
      local entry = selected and entries[selected.menu_index]
      if not entry or entry.enabled ~= false then return end
      local text = entry.unavailable_reason or (entry.busy and 'Operation in progress' or 'Action unavailable')
      local width = math.max(1, api.nvim_win_get_width(picker.list.win.win) - 2)
      local detail, line = {}, ''
      local function push() detail[#detail + 1] = { text = line, reason = true }; line = '' end
      for i = 0, vim.fn.strchars(text) - 1 do
        local char = vim.fn.strcharpart(text, i, 1)
        if char == '\n' then push()
        else
          if vim.fn.strdisplaywidth(line .. char) > width and line ~= '' then push() end
          line = line .. char
        end
      end
      push()
      popup.reason_open, popup.card_height = true, 1
      picker.opts.items = detail
    end
    picker:find()
    M.draw_menu_header()
  end
  keys['?'] = function() M.menu_reason() end
  local function mouse()
    local picker = popup.picker
    local pos = vim.fn.getmousepos()
    if pos.winid ~= picker.list.win.win or pos.line == 0 then return ui.mouse('left', false) end
    local item = picker.list:get(picker.list:row2idx(pos.line))
    if item and item.empty then
      popup.pressed = nil
      if not guard then M.ignore_release = true end
      return '<Ignore>'
    end
    if guard then
      popup.pressed = { index = picker.list:row2idx(pos.line), row = pos.screenrow, col = pos.screencol,
        width = vim.o.columns, height = vim.o.lines }
      return '<Ignore>'
    end
    M.ignore_release = true
    return '<Cmd>lua AgentLayout.select_menu(' .. picker.list:row2idx(pos.line) .. ')<CR>'
  end
  if guard then
    keys['<LeftRelease>'] = { function()
      local pressed, pos = popup.pressed, vim.fn.getmousepos()
      popup.pressed = nil
      if pressed and not guard.valid() then
        vim.schedule(function() if M.popup == popup then M.dismiss(false) end end)
        return '<Ignore>'
      end
      if pressed and pressed.width == vim.o.columns and pressed.height == vim.o.lines
        and pos.winid == popup.picker.list.win.win
        and pos.screenrow == pressed.row and pos.screencol == pressed.col
        and popup.picker.list:row2idx(pos.line) == pressed.index then
        return '<Cmd>lua AgentLayout.select_menu(' .. pressed.index .. ')<CR>'
      end
      return '<Ignore>'
    end, expr = true }
    keys['<LeftDrag>'] = { function() popup.pressed = nil; return '<Ignore>' end, expr = true }
    keys['<Esc>'] = function() M.dismiss(false); guard.escape() end
  end
  for _, key in ipairs({ '<LeftMouse>', '<2-LeftMouse>', '<3-LeftMouse>', '<4-LeftMouse>' }) do
    keys[key] = { mouse, expr = true }
  end
  keys['j'] = function() popup.picker.list:move(popup.card_height) end
  keys['k'] = function() popup.picker.list:move(-popup.card_height) end
  keys['<Down>'], keys['<Up>'] = keys.j, keys.k
  keys['<Left>'] = function() M.focus_cycle(-1) end
  keys['<Right>'] = function() M.focus_cycle(1) end
  popup.picker = Snacks.picker({ title = title, items = items, focus = 'list', main = { current = true },
    icons = { ui = { selected = '', unselected = '' } },
    formatters = { selected = { show_always = true, unselected = false } },
    format = function(item, picker)
       if item.reason then return { { ' ' .. item.text, require('presentation').enabled() and 'TesseraUIText' or 'Normal' } } end
       if item.empty then
         local line = M.button_lines(item.text, api.nvim_win_get_width(picker.list.win.win), item.icon, false, 'left')[item.part]
         return { { line, require('presentation').enabled() and 'TesseraUIMuted' or 'Comment' } }
       end
      local selected = picker.list and picker.list.cursor
      local start = (item.menu_index - 1) * card_height + 1
      local entry = entries[item.menu_index]
      local focused = selected and selected >= start and selected < start + card_height
      local text = item.text
      if entry and entry.enabled == false then
        text = (entry.busy and '' or 'Unavailable: ') .. text
          .. ' · ' .. (entry.unavailable_reason or 'Action unavailable')
      end
      local visual = { enabled = not entry or entry.enabled ~= false, focused = focused,
        busy = entry and entry.busy, checked = entry and entry.checked }
      if entry and entry.busy then text = 'Loading: ' .. text end
      local renderer = require('presentation')
      local width = api.nvim_win_get_width(picker.list.win.win)
      -- Keep a fixed marker column so focus, icons and checkboxes never
      -- change the starting cell of a menu label or its description.
      if vim.g.tessera_task_navigation == true and width >= 20 then
        local marker = focused and '›' or item.icon or ''
        if visual.checked ~= nil then marker = visual.checked and '[x]' or '[ ]'
        elseif visual.busy then marker = '…'
        elseif not visual.enabled then marker = '!' end
        if item.detail or vim.fn.strdisplaywidth(marker) > 3 then marker = '' end
        local prefix = marker .. string.rep(' ', 4 - vim.fn.strdisplaywidth(marker))
        local label = prefix .. M.short_name(item.detail and (entry.description or '') or text, width - 8)
        local line = M.button_lines(label, width, nil, false, 'left')[item.part]
        local group = item.detail and (renderer.enabled() and 'TesseraUIMuted' or 'Comment')
          or focused and (renderer.enabled() and 'TesseraUIFocus' or 'Visual')
          or not visual.enabled and (renderer.enabled() and 'TesseraUIDisabled' or 'Comment')
          or (renderer.enabled() and 'TesseraUIAction' or 'Normal')
        return { { line, group } }
      end
      if item.detail then
        local hint = M.button_lines(entry.description or '', width, nil, false, 'left')[2]
        return { { hint, renderer.enabled() and 'TesseraUIMuted' or 'Comment' } }
      end
      local line = (renderer.enabled() and renderer.button or M.button_lines)(text,
        api.nvim_win_get_width(picker.list.win.win), item.icon, false, 'left', visual)[item.part]
      return { { line, renderer.enabled() and (focused and 'TesseraUIFocus'
        or (visual.enabled and 'TesseraUIAction' or 'TesseraUIDisabled'))
        or (not visual.enabled and 'Comment' or (focused and 'Visual' or 'Normal')) } }
    end,
    sort = { fields = { 'idx' } },
    layout = { hidden = { 'input', 'preview' }, layout = {
      box = 'vertical', width = layout_menu and math.min(vim.o.columns, 40) or 0,
      max_width = layout_menu and 40 or 64, min_width = math.min(48, vim.o.columns),
      row = layout_menu and math.max(0, vim.o.lines - vim.o.cmdheight - 1 - header_height - #items) or 0,
      col = layout_menu and math.max(0, vim.o.columns - 40) or nil, border = 'none',
      height = function() return header_height + math.min(#items, math.max(card_height,
        math.floor((vim.o.lines - vim.o.cmdheight - 1 - header_height) / card_height) * card_height)) end,
      backdrop = false, zindex = 80, w = { agent_mobile_menu = true },
      wo = { winbar = '' }, { box = 'vertical', height = header_height }, { win = 'list', border = 'none' },
    } },
    win = { list = { keys = keys, w = { agent_mobile_menu = true }, wo = { wrap = false, scrolloff = 0 } } },
    confirm = function(_, item)
      if item and (item.empty or item.reason) then return end
      if guard and not guard.valid() then M.dismiss(false); return end
      local entry = item and entries[item.menu_index]
      if not entry or entry.enabled == false then return end
      if entry.token and not require('module_registry').valid(entry.token) then M.dismiss(false); return end
      if guard and guard.viewport then
        guard.viewport.index = item.menu_index
        guard.viewport.top = math.floor((popup.picker.list.top - 1) / card_height) + 1
      end
      popup.confirmed = true
      M.dismiss(false)
      vim.schedule(function()
        entry.action()
        vim.schedule(function()
          if vim.bo.buftype == 'prompt' then resume_input(api.nvim_get_current_win()) end
        end)
      end)
    end,
    on_show = function(picker)
      popup.picker = picker
      M.popup = popup
      popup.win, popup.header_win = picker.list.win.win, picker.layout.root.win
      menu_background(popup)
      api.nvim_win_set_config(popup.header_win, { mouse = true })
      M.draw_menu_header()
    end,
    on_close = function()
      if valid(popup.background) then api.nvim_win_close(popup.background, true) end
      if on_close then on_close(popup.confirmed == true) end
      if M.popup ~= popup then return end
      M.popup = nil
      vim.schedule(function()
        if popup.restore_input ~= false and popup.terminal and valid(popup.origin) and api.nvim_get_current_win() == popup.origin then resume_input(popup.origin) end
        M.update()
      end)
    end,
  })
  -- The picker cursorline covers one line; menu cards span several. Render
  -- the selected card ourselves and suppress the single-line cursorline.
  if popup.picker and popup.picker.list then
    local update = popup.picker.list.update_cursorline
    popup.picker.list.update_cursorline = function(self)
      update(self)
      if self.win and self.win:win_valid() then
        pcall(api.nvim_set_option_value, 'cursorline', false, { win = self.win.win })
      end
    end
    popup.picker.list:update_cursorline()
    -- Center the cursor inside the first card instead of leaving it on the
    -- card's top border, which looked like a different item was selected.
    local list = popup.picker.list
    local center = math.floor(card_height / 2) + 1
    local view = guard and guard.viewport
    if view and entries[view.index] then
      local offset = (view.index - 1) * card_height
      local size = math.max(card_height, math.floor(list:height() / card_height) * card_height)
      local top = offset - offset % size + 1
      if view.top and view.top <= view.index and (view.index - view.top) * card_height < size then
        top = (view.top - 1) * card_height + 1
      end
      list:view(offset + center, top, true)
      M.draw_menu_header()
    else list:move(center, true) end
  end
  return popup
end
function M.select_menu(index)
  local item = M.popup and M.popup.picker.list:get(index)
  if not item or item.empty then return end
  M.popup.picker.list:move(index, true, true)
  M.popup.picker:action('confirm')
end
function M.buffers(back)
  local entries = {}
  local state = M.state()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted and is_file(buf) then
      local name = api.nvim_buf_get_name(buf)
      entries[#entries + 1] = { label = (state and buf == state.buf and '• ' or '')
        .. (name == '' and 'Untitled' or (vim.fs.relpath(ui.project_root(), name) or vim.fn.fnamemodify(name, ':~')))
        .. (vim.bo[buf].modified and ' ●' or ''), action = function() ui.buffer(buf) end }
    end
  end
  M.actions(entries, 'Open files (' .. #entries .. ')', back)
end
function M.short_name(text, width)
  if vim.fn.strdisplaywidth(text) <= width then return text end
  if width <= 1 then return '…' end
  local left, right = '', ''
  local chars = vim.fn.strchars(text)
  local tail = math.ceil((width - 1) / 2)
  while chars > 0 do
    local char = vim.fn.strcharpart(text, chars - 1, 1)
    if vim.fn.strdisplaywidth(char .. right) > tail then break end
    right, chars = char .. right, chars - 1
  end
  for index = 0, chars - 1 do
    local char = vim.fn.strcharpart(text, index, 1)
    if vim.fn.strdisplaywidth(left .. char .. '…' .. right) > width then break end
    left = left .. char
  end
  return left .. '…' .. right
end
function M.button_lines(text, width, icon, icon_on_top, align, visual)
  local renderer = require('presentation')
  if renderer.enabled() then return renderer.button(text, width, icon, icon_on_top, align, visual) end
  -- Unselected legacy UI preserves the pre-migration host buttons exactly.
  local inner = math.max(1, width - 2)
  if icon and not icon_on_top and vim.fn.strdisplaywidth(icon .. ' ' .. text) <= inner then text, icon = icon .. ' ' .. text, nil end
  if vim.fn.strdisplaywidth(text) > inner then
    while vim.fn.strdisplaywidth(text) > inner - 1 do text = vim.fn.strcharpart(text, 0, vim.fn.strchars(text) - 1) end
    text = text .. '…'
  end
  local padding = inner - vim.fn.strdisplaywidth(text)
  local top = string.rep('─', inner)
  if icon and vim.fn.strdisplaywidth(icon) <= inner then
    local space = inner - vim.fn.strdisplaywidth(icon)
    top = string.rep('─', math.floor(space / 2)) .. icon .. string.rep('─', math.ceil(space / 2))
  end
  local left, right
  if align == 'left' then left, right = math.min(1, padding), math.max(0, padding - 1)
  else left, right = math.floor(padding / 2), math.ceil(padding / 2) end
  return { '┌' .. top .. '┐',
    '│' .. string.rep(' ', left) .. text .. string.rep(' ', right) .. '│',
    '└' .. string.rep('─', inner) .. '┘' }
end
function M.button_byte_span(win, row, first_cell, last_cell)
  local renderer = require('presentation')
  if renderer.enabled() then return renderer.byte_span(win, row, first_cell, last_cell) end
  local line = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), row - 1, row, false)[1] or ''
  local first = math.max(0, vim.fn.virtcol2col(win, row, first_cell) - 1)
  return first, last_cell >= vim.fn.strdisplaywidth(line) and #line
    or math.max(first, vim.fn.virtcol2col(win, row, last_cell + 1) - 1)
end
draw_buttons = function(controls, width, project)
  local required, icons_width, minimum = 0, 0, {}
  for index, control in ipairs(controls) do
    minimum[index] = math.max(vim.fn.strdisplaywidth(control.label) + 2, control.min_width or 0)
    required = required + minimum[index]
    local icon = M.icon(control.label)
    if icon then icons_width = icons_width + vim.fn.strdisplaywidth(icon) + 1 end
  end
  local icon_on_top = required + icons_width > width
  if not icon_on_top then
    for index, control in ipairs(controls) do
      local icon = M.icon(control.label)
      if icon then minimum[index] = minimum[index] + vim.fn.strdisplaywidth(icon) + 1 end
    end
    required = required + icons_width
  end
  local equal = vim.g.tessera_task_navigation == true and #controls > 0
  for _, control in ipairs(controls) do
    if math.max(vim.fn.strdisplaywidth(control.label) + 2, control.min_width or 0) > math.floor(width / #controls) then
      equal = false
    end
  end
  local lines, first = { '', '', '' }, 1
  for index, control in ipairs(controls) do
    local size = required <= width and minimum[index] + math.floor((width - required) / #controls)
      or math.floor(width / #controls)
    if equal then size = math.floor(index * width / #controls) - first + 1 end
    if index == #controls then size = width - first + 1 end
    control.first, control.last = first, first + size - 1
    local label = control.label
    local column = project and #controls == 1 and size >= 32 and vim.fn.strdisplaywidth(label) <= 14
    if control.summary then
      for _, detail in ipairs(control.summary) do
        if column then
          local value = label .. string.rep(' ', 15 - vim.fn.strdisplaywidth(label)) .. '│ ' .. detail
          if vim.fn.strdisplaywidth(value) <= size - 4 then label = value; break end
        else
          local candidate = label .. (control.project and ' · ' or ' ') .. detail
          local limit = size - (project and 4 or 2)
          if vim.fn.strdisplaywidth(candidate) > limit then candidate = label .. ' ' .. detail end
          if vim.fn.strdisplaywidth(candidate) <= limit then label = candidate; break end
        end
      end
    end
    local icon = not project and label == control.label and M.icon(label) or nil
    local card = M.button_lines(label, size, icon, icon_on_top, column and 'left' or 'center')
    for row = 1, 3 do lines[row] = lines[row] .. card[row] end
    first = first + size
  end
  return lines
end
local focus_ns = api.nvim_create_namespace('AgentKeyboardFocus')
function M.focus_draw(state, kind)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or not valid(info.win) then return end
  local buf = api.nvim_win_get_buf(info.win)
  api.nvim_buf_clear_namespace(buf, focus_ns, 0, -1)
  if api.nvim_get_current_win() ~= info.win or #info.controls == 0 then return end
  local index = math.max(1, math.min(state.chrome_focus and state.chrome_focus[kind] or 1, #info.controls))
  state.chrome_focus = state.chrome_focus or {}
  state.chrome_focus[kind] = index
  local control = info.controls[index]
  if not control or not control.first then return end
  local top = control.top or info.row_start + 1
  for line = top, math.min(top + 2, api.nvim_buf_line_count(buf)) do
    local first, last = M.button_byte_span(info.win, line, control.first, control.last)
    api.nvim_buf_set_extmark(buf, focus_ns, line - 1, first,
      { end_col = last, hl_group = require('presentation').enabled() and 'TesseraUIFocus' or 'AgentKeyboardFocus', priority = 300 })
  end
end
function M.refresh_focus()
  local state = M.state()
  if not state or not state.focus_windows then return end
  for kind in pairs(state.focus_windows) do M.focus_draw(state, kind) end
end
function M.focus_targets()
  local state = M.state()
  if not state then return {} end
  local targets = {}
  local function add(win) if valid(win) then targets[#targets + 1] = win end end
  if M.popup and M.popup.picker and M.popup.picker.list then add(M.popup.picker.list.win.win) end
  add(state.toolbar)
  add(state.tabs)
  add(state.navigation)
  add(state.status)
  add(state.win)
  return targets
end
function M.focus_cycle(delta)
  local targets = M.focus_targets()
  if #targets == 0 then return end
  local current = api.nvim_get_current_win()
  local index
  for i, win in ipairs(targets) do if win == current then index = i; break end end
  index = index and ((index - 1 + delta) % #targets + 1) or (delta > 0 and 1 or #targets)
  api.nvim_set_current_win(targets[index])
  M.refresh_focus()
end
function M.focus_move(state, kind, delta)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or #info.controls == 0 then return end
  local index = state.chrome_focus and state.chrome_focus[kind] or 1
  state.chrome_focus = state.chrome_focus or {}
  state.chrome_focus[kind] = (index - 1 + delta) % #info.controls + 1
  M.focus_draw(state, kind)
end
function M.focus_activate(state, kind)
  local info = state.focus_windows and state.focus_windows[kind]
  if not info or #info.controls == 0 then return end
  local index = state.chrome_focus and state.chrome_focus[kind] or 1
  local control = info.controls[index]
  if control then info.activate(control) end
end
local function bind_focus(state, kind, win, controls, activate, row_start)
  state.focus_windows = state.focus_windows or {}
  state.focus_bound = state.focus_bound or {}
  state.focus_windows[kind] = { win = win, controls = controls, activate = activate, row_start = row_start or 0 }
  local buf = api.nvim_win_get_buf(win)
  if state.focus_bound[kind] ~= buf then
    state.focus_bound[kind] = buf
    vim.keymap.set('n', '<Left>', function() M.focus_move(state, kind, -1) end, { buffer = buf, desc = 'Previous control' })
    vim.keymap.set('n', '<Right>', function() M.focus_move(state, kind, 1) end, { buffer = buf, desc = 'Next control' })
    vim.keymap.set('n', 'h', function() M.focus_move(state, kind, -1) end, { buffer = buf, desc = 'Previous control' })
    vim.keymap.set('n', 'l', function() M.focus_move(state, kind, 1) end, { buffer = buf, desc = 'Next control' })
    vim.keymap.set('n', '<CR>', function() M.focus_activate(state, kind) end, { buffer = buf, desc = 'Activate control' })
    vim.keymap.set('n', '<Up>', function() M.focus_cycle(-1) end, { buffer = buf, desc = 'Previous interface element' })
    vim.keymap.set('n', '<Down>', function() M.focus_cycle(1) end, { buffer = buf, desc = 'Next interface element' })
  end
  M.focus_draw(state, kind)
end
-- Back, when present, precedes this group.
local function navigation_prefix(width)
  local roomy = width >= 43 and vim.g.tessera_task_navigation == true
  local corner = roomy and 8 or math.max(4, math.min(6, math.floor((width - 6) / 4)))
  return {
    { key = 'more', label = roomy and 'Menu' or '≡', top = 1, first = 1, last = corner },
    { key = 'files', label = 'Files', top = 1, first = corner + 1, last = corner + (roomy and 9 or 7) },
  }
end
local function selection_buttons(state, width)
  local controls = { { key = 'copy_selection', label = 'Copy' } }
  if state.line_pick and state.line_pick ~= 'pending' then
    controls[#controls+1] = { key = 'swap_end', label = state.line_pick == 'end' and 'Start' or 'End' }
  end
  for _, entry in ipairs(require('module_registry').entries('context')) do
    if entry.id == 'review:note' and entry.enabled and not vim.bo[state.buf].modified then
      controls[#controls+1] = { key = entry.id, label = entry.label, module = entry.module, surface = 'context' }
    end
  end
  controls[#controls+1] = { key = 'end_selection', label = 'Done' }
  for _, control in ipairs(controls) do control.selection_only = true end
  return controls, draw_buttons(controls, width)
end
function M.tabs(state)
  local chrome = M.chrome(state)
  state.selection_header = nil
  if chrome.tabs == 0 then
    if valid(state.tabs) then api.nvim_win_close(state.tabs, true) end
    state.tabs, state.tab_controls = nil, {}
    return
  end
  local buffers, active_index = {}, 1
  local names = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buflisted and is_file(buf) then
      buffers[#buffers + 1] = buf
      local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
      names[name] = (names[name] or 0) + 1
      if buf == state.buf then active_index = #buffers end
    end
  end
  local width, height = vim.o.columns, chrome.tabs
  local prefix = not chrome.reader and not chrome.task_bar and not chrome.compact and width >= 26 and navigation_prefix(width) or {}
  local remaining = width - (prefix[2] and prefix[2].last or 0)
  state.header_entry = nil
  if #prefix > 0 and state.kind ~= 'files' and state.kind ~= 'terminal' then
    for _, e in ipairs(require('module_registry').entries('context')) do
      if e.enabled and e.shortcut and e.badge then
        local label = remaining >= vim.fn.strdisplaywidth(e.shortcut) + 22 and e.shortcut or e.badge
        local size = math.max(6, vim.fn.strdisplaywidth(label) + 2)
        if remaining - size >= 16 then
          prefix[#prefix + 1] = { key = e.id, module = e.module, surface = 'context', label = label,
            shortcut = e.shortcut, first = width - remaining + 1, last = width - remaining + size }
          state.header_entry, remaining = e.id, remaining - size
          break
        end
      end
    end
  end
  local compact = chrome.compact and chrome.toolbar == 0 and state.kind == 'editor'
  local more_width = (chrome.reader or chrome.slim or compact) and width >= 24 and 8 or 0
  local compact_save = compact and chrome.selection_bar and width >= 31 and vim.bo[state.buf].modifiable
  local changes_width = compact and width >= 35 and repository(state)
    and (compact_save and width < 41 and 6 or 10) or 0
  local save_width = (chrome.slim or compact_save) and vim.bo[state.buf].modifiable and 6 or 0
  local nav = width < 20 and 3 or 4
  local browsing = state.kind ~= 'editor'
  local origin = not browsing and state.file_returns[state.buf]
  if origin and vim.fn.isdirectory(origin.path) ~= 1 then origin = nil end
  local back = vim.g.tessera_task_navigation == true and width >= 43 and 9 or math.min(6, math.floor(width / 2))
  -- The mobile header closes the active file, not the tab next to More.
  local edge_close = not browsing and (chrome.task_bar or more_width > 0)
  local free = remaining - more_width - save_width - changes_width - (origin and back or 0)
  local close_width = edge_close and math.min(6, math.max(0, free - 9)) or 0
  if close_width < 4 then close_width = 0 end
  local reserved = more_width + save_width + close_width
  local tab_space = remaining - reserved - (origin and back or 0)
  local switcher = compact or (edge_close and #buffers > 1 and #buffers * 20 > tab_space)
    or (tab_space < 24 and #buffers > 1)
  local paged = not switcher and #buffers > math.max(1, math.floor(tab_space / 20))
  local capacity = switcher and 1 or math.max(1, math.floor((tab_space - (paged and 2 * nav or 0)) / 20))
  local first = math.max(1, math.min(state.tabs_first or 1, #buffers - capacity + 1))
  if state.tabs_current ~= state.buf or state.tabs_width ~= width or state.tabs_capacity ~= capacity or not state.tabs_first then
    if active_index < first then first = active_index end
    if active_index >= first + capacity then first = active_index - capacity + 1 end
  end
  if switcher then first = active_index end
  state.tabs_first, state.tabs_capacity, state.tabs_current, state.tabs_width = first, capacity, state.buf, width
  local controls, lines, column = {}, { '', '', '' }, 1
  local function add(label, size, control)
    local card = M.button_lines(label, size, control.menu and icons.More, false, 'center',
      control.title and not chrome.reader and { active = true } or nil)
    control.first, control.last, control.ranges = column, column + size - 1, {}
    for row = 1, 3 do
      control.ranges[row] = { #lines[row], #lines[row] + #card[row] }
      lines[row] = lines[row] .. card[row]
    end
    controls[#controls + 1], column = control, column + size
  end
  local back_label = back >= 8 and '← Back' or '←'
  if browsing then add(back_label, back, { editor = state.kind })
  elseif origin then add(back_label, back, { buf = state.buf, back = origin }) end
  for _, item in ipairs(prefix) do add(item.label, item.last - item.first + 1, item) end
  if browsing then
    local title = M.panel_title(state)
    if chrome.reader then
      remaining = remaining - more_width
      if state.single_change then title = vim.fs.basename(state.single_change.name)
      elseif state.kind == 'working' and not (state.changes and state.changes.index) then title = 'Changes' end
      title = M.short_name(title, remaining - back - 2)
    end
    if state.kind == 'files' then
      local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
      local folder = vim.fn.fnamemodify(tree and tree.path or vim.fn.getcwd(), ':t')
      if folder ~= '' then title = folder end
    end
    local count, _, tick = changes_page.map(state)
    if count then
      local name = state.single_change and vim.fs.basename(state.single_change.name) or title
      local room = remaining - back - 4
      local full = chrome.reader and name or ('%d edits · %s'):format(count, name)
      if vim.fn.strdisplaywidth(full) <= room then name = full
      elseif vim.fn.strdisplaywidth(name) > room and not state.single_change then
        name = vim.fs.basename(state.changes.files[state.changes.index].name)
      end
      title = '▾ ' .. M.short_name(name, room)
    end
    add(vim.fn.strtrans(title), remaining - back, { title = true, disabled = not count,
      map_tick = tick, map_buf = count and state.patch })
  elseif paged then add('‹', nav, { step = -1, disabled = first == 1 }) end
  local count = browsing and 0 or math.min(capacity, #buffers)
  local available = tab_space - (paged and 2 * nav or 0)
  for index = first, first + count - 1 do
    local buf = buffers[index]
    local size = index == first + count - 1 and width - column + 1 - (paged and nav or 0) - reserved - changes_width or math.floor(available / count)
    local close = (edge_close or (origin and buf == state.buf)) and 0 or math.min(6, math.max(4, math.floor(size / 3)))
    local name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':t')
    if names[name] > 1 and name ~= '' then name = vim.fn.fnamemodify(api.nvim_buf_get_name(buf), ':h:t') .. '/' .. name end
    if name == '' then name = 'Untitled' end
    local prefix = vim.bo[buf].modified and '● ' or ''
    local suffix = switcher and (' ▾ ' .. #buffers) or (require('file_preview').current() == buf and ' ◦' or '')
    local budget = size - close - 2 - vim.fn.strdisplaywidth(prefix .. suffix)
    name = prefix .. M.short_name(name, math.max(1, budget)) .. suffix
    add(name, size - close, { buf = buf, switcher = switcher })
    if close > 0 then add('×', close, { buf = buf, close = true }) end
  end
  if not browsing and paged then add('›', nav, { step = 1, disabled = first + count > #buffers }) end
  if changes_width > 0 then add(changes_width < 10 and 'Diff' or 'Changes', changes_width, { key = 'diff' }) end
  if save_width > 0 then add('Save', save_width, { key = 'save' }) end
  if more_width > 0 then add('More', more_width, { menu = true }) end
  if close_width > 0 then add('×', close_width, { buf = state.buf, close = true }) end
  if not chrome.task_bar and M.selecting(state) then
    controls, lines = selection_buttons(state, width)
    state.selection_header = true
  end
  local config = { relative = 'editor', row = 0, col = 0, width = width, height = height,
    border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.tabs) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-tabs'
    state.tabs = api.nvim_open_win(buf, false, config)
    state.tabs_lines = nil
    vim.w[state.tabs].agent_mobile_tabs = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity' }) do vim.wo[state.tabs][option] = value end
  else
    local actual = api.nvim_win_get_config(state.tabs)
    if actual.width ~= width or actual.height ~= height then api.nvim_win_set_config(state.tabs, config) end
  end
  local visible = height == 1 and { lines[2] } or (height == 2 and { lines[2], lines[3] } or lines)
  if not vim.deep_equal(state.tabs_lines, visible) or state.tabs_active ~= state.buf
    or state.tabs_drawn_first ~= first or not vim.deep_equal(state.tabs_buffers, buffers) then
    local buf = api.nvim_win_get_buf(state.tabs)
    if not vim.deep_equal(state.tabs_lines, visible) then
      vim.bo[buf].modifiable = true
      api.nvim_buf_set_lines(buf, 0, -1, false, visible)
      vim.bo[buf].modifiable = false
      vim.bo[buf].modified = false
    end
    api.nvim_buf_clear_namespace(buf, tabs_ns, 0, -1)
    for _, control in ipairs(state.selection_header and {} or controls) do
      for row = 1, height do
        local range = control.ranges[row + (height < 3 and 1 or 0)]
        api.nvim_buf_set_extmark(buf, tabs_ns, row - 1, range[1], { end_col = range[2],
          hl_group = (control.title or (control.key == 'files' and state.kind == 'files'))
            and (require('presentation').enabled() and 'TesseraUIActive' or 'AgentActivityActive')
            or control.close and 'AgentTabClose' or (control.disabled and 'Comment'
            or (control.buf == state.buf and 'AgentActivityActive' or 'AgentActivity')) })
      end
    end
    state.tabs_lines, state.tabs_active = visible, state.buf
    state.tabs_buffers = buffers
    state.tabs_drawn_first = first
  end
  state.tab_controls = controls
  local focus = browsing and { controls[1] } or controls
  if chrome.reader then focus = controls
  elseif browsing then vim.list_extend(focus, prefix) end
  bind_focus(state, 'tabs', state.tabs, focus,
    function(control)
      if control.selection_only then M.navigation_click(control.first, 1)
      else M.tab_click(control.first, false) end
    end)
end
function M.tab_pointer(phase, double)
  local state, pos, old = M.state(), vim.fn.getmousepos(), M.tab_press
  M.tab_press = nil
  if phase == 'cancel' or not state or state.selection_header or not state.tabs or state.tabs ~= pos.winid then return end
  for _, c in ipairs(state.tab_controls) do
    if not c.disabled and pos.wincol >= c.first and pos.wincol <= c.last then
      if phase == 'press' then
        M.tab_press = { state = state, win = state.tabs, kind = state.kind, buf = state.buf,
          row = pos.screenrow, col = pos.screencol, control = c, double = double,
          action = c.module and not double and toolbar_action(state, c) }
      elseif old and old.state == state and old.win == state.tabs and old.kind == state.kind
        and old.buf == state.buf and old.row == pos.screenrow and old.col == pos.screencol
        and old.control.back == c.back and vim.deep_equal(old.control, c) then
        if c.module then
          if old.action then old.action() end
        else M.tab_click(pos.wincol, old.double) end
      end
      return
    end
  end
end
function M.tab_click(column, double)
  local state = M.state()
  if not state then return end
  for _, control in ipairs(state.tab_controls or {}) do
    if column >= control.first and column <= control.last then
      if control.disabled or (double and (control.close or control.editor or control.back)) then return end
      if control.module then
        local action = toolbar_action(state, control)
        if action then action() end
      elseif control.map_tick then
        local _, open, tick = changes_page.map(state)
        if open and control.map_buf == state.patch and tick == control.map_tick then open() end
      elseif control.key == 'more' then M.menu('general')
      elseif control.key == 'save' then
        if double or not M.chrome(state).selection_bar or api.nvim_win_get_buf(state.win) ~= state.buf then return end
        api.nvim_set_current_win(state.win)
        if api.nvim_get_current_win() == state.win and api.nvim_get_current_buf() == state.buf then ui.save() end
      elseif control.key == 'files' then ui.files()
      elseif control.key == 'diff' then ui.diff()
      elseif control.editor then
        if state.kind == control.editor then changes_back() end
      elseif control.menu then M.menu()
      elseif control.switcher then M.buffers()
      elseif control.step then
        state.tabs_first = math.max(1, state.tabs_first + control.step * state.tabs_capacity)
        M.tabs(state)
      elseif control.back then
        if state.kind == 'editor' and api.nvim_win_get_buf(state.win) == control.buf
          and state.file_returns[control.buf] == control.back and vim.fn.isdirectory(control.back.path) == 1 then
          M.files(nil, control.back)
        end
      elseif control.close then ui.close_buffer(control.buf)
      else ui.buffer(control.buf, double and 2 or 1) end
      if state.kind == 'terminal' then resume_input(state.win) end
      vim.schedule(M.update)
      return
    end
  end
end
function M.task_strip(state, text, targets)
  local room = vim.o.columns - (M.mode == 'desktop' and 12 or 11)
  local modified = vim.bo[state.buf].modified
  local marker = modified and '●' or ''
  local marker_width = vim.fn.strdisplaywidth(marker)
  local strip = ''
  local function button(key, label, tight)
    local first = vim.fn.strdisplaywidth(strip) + 1
    strip = strip .. (tight and '[' .. label .. '] ' or '[ ' .. label .. ' ] ')
    if targets then
      targets[#targets+1] = { key = key, first = first, last = vim.fn.strdisplaywidth(strip) - 1 }
    end
  end
  if not state.nav_switch then
    local needed = state.task_short and vim.fn.strdisplaywidth(state.task_short) + 5 or 0
    button('switch', 'Switch', 11 + needed + marker_width > room)
  end
  if state.task_status then
    local long = vim.fn.strdisplaywidth(strip .. state.task_status) + 5 + marker_width <= room
    button(state.task_unread > 0 and 'notifications' or 'task', long and state.task_status or state.task_short)
  end
  local space = room - vim.fn.strdisplaywidth(strip)
  local position = not state.start and (' Ln %d '):format(api.nvim_win_get_cursor(state.win)[1]) or ''
  if vim.o.columns < 60 or vim.fn.strdisplaywidth(position) + marker_width > space then position = '' end
  space = space - vim.fn.strdisplaywidth(position)
  if vim.fn.strdisplaywidth(text) > space then
    if modified then text = space >= vim.fn.strdisplaywidth('● Unsaved') and '● Unsaved' or marker
    elseif space >= 5 and vim.bo[state.buf].modifiable and api.nvim_buf_get_name(state.buf) ~= '' then text = 'Saved'
    else text = '' end
  end
  return '%#StatusLine#' .. strip .. text:gsub('%%', '%%%%') .. '%=' .. position .. M.layout_control(true)
end
local function status_target(state, pos)
  if not state or pos.winid ~= state.status or pos.line ~= state.status_height then return end
  for _, item in ipairs(state.status_targets or {}) do
    if pos.wincol >= item.first and pos.wincol <= item.last then return item.key end
  end
end
function M.status_pointer(phase)
  local state, pos, old = M.state(), vim.fn.getmousepos(), M.status_press
  M.status_press = nil
  local key = status_target(state, pos)
  if phase == 'cancel' or not key or M.popup or not valid(state.win) or state.kind ~= 'editor'
    or api.nvim_get_current_win() ~= state.win or api.nvim_win_get_buf(state.win) ~= state.buf then return end
  if phase == 'press' then
    M.status_press = { state = state, buf = state.buf, win = pos.winid, key = key, root = state.task_root,
      row = pos.screenrow, col = pos.screencol, lines = state.status_lines }
  elseif old and old.state == state and old.win == pos.winid and old.buf == state.buf and old.key == key
    and old.root == state.task_root and old.lines == state.status_lines
    and old.row == pos.screenrow and old.col == pos.screencol then
    local dir = repository(state)
    if not dir or vim.uv.fs_realpath(dir) ~= old.root then return end
    if key == 'switch' then M.switch_tasks()
    elseif key == 'notifications' then M.notifications()
    else M.task_workspace() end
  end
end
function M.status(state)
  state.status_targets = {}
  local line = api.nvim_eval_statusline(ui.render(state.status_targets), { maxwidth = vim.o.columns }).str
  local chrome = M.chrome(state)
  local padding = chrome.navigation > 0 and 0 or chrome.padding
  local lines = {}
  for row = 1, padding do
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    lines[row] = row == 1 and (' ' .. M.short_name(tree and tree.path or 'Files', math.max(1, vim.o.columns - 2))) or ''
  end
  lines[#lines + 1] = line
  state.status_height = #lines
  local config = { relative = 'editor', row = vim.o.lines - vim.o.cmdheight - #lines, col = 0,
    width = vim.o.columns, height = #lines, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.status) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-status'
    state.status = api.nvim_open_win(buf, false, config)
    state.status_lines = nil
    vim.w[state.status].agent_mobile_status = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:StatusLine,NormalNC:StatusLine' }) do vim.wo[state.status][option] = value end
  else
    local actual = api.nvim_win_get_config(state.status)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then api.nvim_win_set_config(state.status, config) end
  end
  if not vim.deep_equal(state.status_lines, lines) then
    local buf = api.nvim_win_get_buf(state.status)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.status_lines = lines
  end
  local first = line:match('()(%[ [^%]]+ %])%s*$')
  state.layout_first = first and vim.fn.strdisplaywidth(line:sub(1, first - 1)) + 1
  first = line:find('[ More ]', 1, true)
  state.more_first = first and vim.fn.strdisplaywidth(line:sub(1, first - 1)) + 1
end
local selection_modes = { v = true, V = true, ['\22'] = true, s = true, S = true, ['\19'] = true }
function M.selecting(state)
  return M.mobile and state and state.kind == 'editor' and state.win == api.nvim_get_current_win()
    and state.buf == api.nvim_get_current_buf() and selection_modes[vim.fn.mode()] and M.chrome(state).selection_bar
end
local function refresh_selection(state)
  if M.chrome(state).task_bar then M.navigation(state) else M.tabs(state) end
  M.status(state)
end
function M.pick_line()
  local state, pos = M.state(), vim.fn.getmousepos()
  if not M.selecting(state) or vim.fn.mode() ~= 'V' or pos.winid ~= state.win
    or pos.line < 1 or pos.line > api.nvim_buf_line_count(state.buf) then return end
  if state.line_pick == 'pending' then
    api.nvim_win_set_cursor(state.win, { pos.line, 0 })
    vim.cmd('normal! o')
  end
  api.nvim_win_set_cursor(state.win, { pos.line, 0 })
  state.line_pick = pos.line < vim.fn.getpos('v')[2] and 'start' or 'end'
  refresh_selection(state)
end
local function selection_stamp(state)
  if M.selecting(state) then
    return { vim.fn.mode(), vim.fn.getpos('v'), api.nvim_win_get_cursor(state.win),
      api.nvim_buf_get_changedtick(state.buf), state.line_pick }
  end
end
local function clear_nav_press()
  local press = M.nav_press
  M.nav_press = nil
  if press and press.surface and api.nvim_buf_is_valid(press.surface) then
    api.nvim_buf_clear_namespace(press.surface, nav_ns, 0, -1)
  end
  return press
end
function M.navigation(state)
  local chrome = M.chrome(state)
  state.task_root, state.task_status, state.task_short, state.task_unread, state.nav_switch = nil, nil, nil, nil, nil
  if chrome.navigation == 0 then
    if M.nav_press and M.nav_press.state == state then clear_nav_press() end
    if valid(state.navigation) then api.nvim_win_close(state.navigation, true) end
    state.navigation, state.nav_controls, state.navigation_lines = nil, {}, nil
    return
  end
  local width = vim.o.columns
  local back_width = math.min(8, math.floor(width / 2))
  local up_width = math.min(6, width - back_width - 1)
  local files_toggle = state.kind == 'files' and chrome.tabs == 0
  local label = back_width >= 8 and '← Back' or '←'
  local back = (state.kind ~= 'files' or files_toggle) and M.button_lines(label, back_width, M.icon(label))
  local up = state.kind == 'files' and M.button_lines('Up', up_width, M.icon('Up'))
  local controls = {}
  if back then controls[#controls + 1] = { key = files_toggle and 'files' or 'editor', label = label, first = 1, last = back_width } end
  if up then controls[#controls + 1] = { key = 'parent', label = 'Up', first = back_width + 2, last = back_width + 1 + up_width } end
  local changes
  if chrome.compact and (files_toggle or state.kind == 'terminal') and width >= 27 and repository(state) then
    changes = M.button_lines('Changes', 11, M.icon('Changes'))
    controls[#controls + 1] = { key = 'diff', label = 'Changes', first = width - 10, last = width }
  end
  local lines = {}
  for row = 1, chrome.padding do
    local tree = require('neo-tree.sources.manager').get_state_for_window(state.win)
    lines[row] = row == 1 and (' ' .. M.short_name(tree and tree.path or 'Files', math.max(1, width - 2))) or ''
  end
  for row = 1, chrome.navigation do
    local text = (back and back[row] or string.rep(' ', back_width)) .. ' ' .. (up and up[row] or string.rep(' ', up_width))
    local tail = changes and changes[row] or ''
    lines[#lines + 1] = text .. string.rep(' ', math.max(0, width - vim.fn.strdisplaywidth(text .. tail))) .. tail
  end
  if chrome.task_bar then
    controls = { { key = 'files', label = 'Files' } }
    local registry, rex = require('module_registry'), require('rex_workspace')
    local function module_button(id, label)
      for _, entry in ipairs(registry.entries('activity')) do
        if entry.id == id and entry.enabled then
          return { key = id, label = label, module = entry.module, surface = 'activity' }
        end
      end
    end
    local root = repository(state)
    root = root and vim.uv.fs_realpath(root)
    if M.selecting(state) then
      controls, lines = selection_buttons(state, width)
    elseif root then
      state.task_root = root
      state.task_status, state.task_short, state.task_unread = require('task_notifications').summary(root)
      controls[#controls+1] = { key = 'task_workspace', label = 'Task' }
      local agent = rex.available() and { key = 'rex-agent', label = 'Shell', root = root }
        or module_button('agent:main', 'Agent')
      if agent then controls[#controls+1] = agent end
      controls[#controls+1] = { key = 'diff', label = width >= 37 and 'Changes' or 'Diff' }
      local review = module_button('review:hub', 'Review')
      if review then controls[#controls+1] = review end
      if not review or not agent then
        state.nav_switch = true
        controls[#controls+1] = { key = 'switch_tasks', label = 'Switch' }
      end
    else
      controls[#controls+1] = { key = 'switch_tasks', label = 'Switch task' }
      controls[#controls+1] = { key = 'find', label = 'Find file' }
    end
    if not controls[1].selection_only then lines = draw_buttons(controls, width) end
  end
  state.nav_padding, state.nav_controls = chrome.padding, controls
  local config = { relative = 'editor', row = vim.o.lines - vim.o.cmdheight - 1 - #lines, col = 0,
    width = width, height = #lines, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.navigation) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'agent-mobile-navigation'
    state.navigation = api.nvim_open_win(buf, false, config)
    state.navigation_lines = nil
    vim.w[state.navigation].agent_mobile_navigation = true
    for option, value in pairs({ winbar = '', wrap = false, number = false, relativenumber = false,
      signcolumn = 'no', foldcolumn = '0', statuscolumn = '', cursorline = false,
      winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity' }) do vim.wo[state.navigation][option] = value end
  else
    local actual = api.nvim_win_get_config(state.navigation)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then
      api.nvim_win_set_config(state.navigation, config)
    end
  end
  if not vim.deep_equal(state.navigation_lines, lines) then
    if M.nav_press and M.nav_press.state == state then clear_nav_press() end
    local buf = api.nvim_win_get_buf(state.navigation)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.navigation_lines = lines
  end
  bind_focus(state, 'navigation', state.navigation, controls,
    function(control) M.navigation_click(control.first, (state.nav_padding or 0) + 2) end, state.nav_padding or 0)
end
local function nav_target(state, column, row)
  if not state or row <= (state.nav_padding or 0) then return end
  for _, item in ipairs(state.selection_header and state.tab_controls or state.nav_controls or {}) do
    if column >= item.first and column <= item.last then return item end
  end
end
function M.navigation_pointer(phase)
  local state, pos, old = M.state(), vim.fn.getmousepos(), clear_nav_press()
  if not state or (state.selection_header and state.tabs or state.navigation) ~= pos.winid or phase == 'cancel' then return end
  local item = nav_target(state, pos.wincol, pos.line)
  if not item then return end
  if (item.selection_only == true) ~= (M.selecting(state) == true) then return end
  if phase == 'press' then
    M.nav_press = { state = state, win = pos.winid, buf = api.nvim_win_get_buf(state.win),
      row = pos.screenrow, column = pos.screencol, key = item.key, root = item.root,
      width = vim.o.columns, height = vim.o.lines, kind = state.kind,
      selection = selection_stamp(state),
      action = item.module and toolbar_action(state, item) }
    local surface = api.nvim_win_get_buf(pos.winid)
    M.nav_press.surface = surface
    local group = require('presentation').enabled() and 'TesseraUIPressed' or 'IncSearch'
    for row = (state.nav_padding or 0) + 1, api.nvim_buf_line_count(surface) do
      local first, last = M.button_byte_span(pos.winid, row, item.first, item.last)
      api.nvim_buf_set_extmark(surface, nav_ns, row - 1, first, { end_col = last, hl_group = group })
    end
  elseif old and old.state == state and old.win == pos.winid and old.buf == api.nvim_win_get_buf(state.win)
    and old.row == pos.screenrow and old.column == pos.screencol and old.key == item.key
    and old.root == item.root and old.kind == state.kind and old.width == vim.o.columns and old.height == vim.o.lines
    and vim.deep_equal(old.selection, selection_stamp(state)) then
    if item.module then
      if old.action then old.action() end
    else M.navigation_click(pos.wincol, pos.line) end
  end
end
function M.navigation_click(column, row)
  local state = M.state()
  if not state or row <= (state.nav_padding or 0) then return end
  for _, control in ipairs(state.selection_header and state.tab_controls or state.nav_controls or {}) do
    if column >= control.first and column <= control.last then
      if control.selection_only and not M.selecting(state) then return end
      if control.module then
        local run = toolbar_action(state, control)
        if run then run() end
      elseif control.key == 'copy_selection' or control.key == 'swap_end' or control.key == 'end_selection' then
        if not M.selecting(state) then return end
        if control.key == 'end_selection' then vim.cmd('normal! \27')
        elseif control.key == 'swap_end' then
          state.line_pick = state.line_pick == 'end' and 'start' or 'end'
          vim.cmd('normal! o')
          refresh_selection(state)
        else
          local view, picking = vim.fn.winsaveview(), state.line_pick
          vim.cmd('normal! "+ygv')
          if M.selecting(state) then
            state.line_pick = picking
            vim.fn.winrestview(view)
          end
        end
      elseif control.key == 'task_workspace' then
        api.nvim_set_current_win(state.win)
        M.task_workspace()
      elseif control.key == 'switch_tasks' then M.switch_tasks()
      elseif control.key == 'find' then ui.find()
      elseif control.key == 'rex-agent' then
        local buf = state.buf
        api.nvim_set_current_win(state.win)
        require('rex_workspace').open(M, control.root, 'agent', function()
          local dir = repository(state)
          return M.state() == state and api.nvim_get_current_win() == state.win and state.kind == 'editor'
            and api.nvim_win_get_buf(state.win) == buf and dir and vim.uv.fs_realpath(dir) == control.root
        end)
      elseif control.key == 'parent' then M.parent()
      elseif control.key == 'files' then ui.files()
      elseif control.key == 'diff' then ui.diff()
      else changes_back() end
      return
    end
  end
end
local function project_root()
  local dir = ui.workspace_root or vim.fn.getcwd()
  local git = vim.fs.root(dir, '.git')
  return git and vim.uv.fs_realpath(git), dir
end

local function refresh_project(state, explicit)
  if not M.mobile or M.state() ~= state or not state.start or not start_visible(state) then return end
  local root = project_root()
  if not root then state.project = nil; return end
  local visit = { root = root, summaries = {} }
  state.project = visit
  local function current()
    return state.project == visit and M.mobile and M.state() == state and state.start
      and start_visible(state) and project_root() == root
  end
  local pending = false
  local function publish(key, label, short)
    if not current() then return end
    visit.summaries[key] = { label, short }
    if pending then return end
    pending = true
    vim.schedule(function()
      pending = false
      if current() then M.toolbar(state) end
    end)
  end
  publish('diff', '…')
  changes_page.project_summary(root, function(info)
    if not info then publish('diff', '?'); publish('publish', '?'); return end
    visit.branch = vim.fn.strtrans(info.branch == '(detached)' and info.head:sub(1, 8) or info.branch)
    publish('publish', changes_page.branch_status(info))
    local n = info.working
    publish('diff', n .. (n == 1 and ' file' or ' files'), tostring(n))
    local parts = {}
    if info.conflicts > 0 then parts[#parts+1] = info.conflicts .. (info.conflicts == 1 and ' conflict' or ' conflicts') end
    if info.staged > 0 then parts[#parts+1] = info.staged .. ' staged' end
    if info.untracked > 0 then parts[#parts+1] = info.untracked .. ' new' end
    if #parts > 0 then
      local short = info.conflicts > 0 and ('!' .. info.conflicts)
        or info.staged > 0 and (info.staged .. ' staged') or (info.untracked .. ' new')
      publish('git', table.concat(parts, ' · '), short)
    end
  end, current)
  local registry = require('module_registry')
  registry.observe(state.win)
  if current() then registry.project_status(root, explicit or vim.g.tessera_project_status == true, publish) end
end

local function queue_project(state)
  if not state or state.refresh_pending then return end
  state.refresh_pending = true
  vim.schedule(function()
    state.refresh_pending = nil
    refresh_project(state, false)
  end)
end

local function start_lines(state, height)
  local width, lines, controls = vim.o.columns, {}, {}
  local git, root = project_root()
  local summaries = state.project and state.project.root == git and state.project.summaries or {}
  local function band(items)
    for _, item in ipairs(items) do
      item.summary = summaries[item.project or item.key] or item.hint
      item.top = #lines + 1
      controls[#controls + 1] = item
    end
    vim.list_extend(lines, draw_buttons(items, width, vim.g.tessera_task_navigation == true))
  end
  local name = vim.fn.strtrans(vim.fn.fnamemodify(root, ':t'))
  local edge = navigation_prefix(width)[2].last
  controls[1] = { key = 'files', label = 'Files', first = 1, last = edge, top = 1 }
  local files = M.button_lines('Files', edge, icons.Files)
  local caption = (git and '↻ ' or '') .. (name ~= '' and name or 'Project')
  local branch = git and state.project and state.project.root == git and state.project.branch
  if branch and vim.fn.strdisplaywidth(caption) + 9 <= width - edge then
    caption = caption .. ' · ' .. vim.fn.strcharpart(branch, 0, 256)
  end
  local title = M.button_lines(caption, width - edge, nil, false, 'center')
  for row = 1, 3 do lines[row] = files[row] .. title[row] end
  local items, tools = {}, { { key = 'find', label = 'Find file' }, { key = 'search', label = 'Search text' },
    { key = 'write', label = '+ New file' } }
  if git then table.insert(items, 1, { key = 'diff', label = 'Changes' }) end
  if #ui.closed_files > 0 then tools[#tools + 1] = { key = 'reopen_closed', label = 'Reopen closed file' } end
  -- Paint cached contributions only. Capture authority for an actual gesture.
  local registry, seen = require('module_registry'), {}
  for _, surface in ipairs({ 'activity', 'general' }) do
    for _, entry in ipairs(registry.entries(surface)) do
      if entry.enabled and not seen[entry.id] then
        seen[entry.id] = true
        local item = { key = entry.id, label = entry.label, module = entry.module, surface = surface, project = entry.project }
        local group = git and entry.project and items or tools
        if git and entry.alongside == 'diff' and not items[1].peer
          and vim.fn.strdisplaywidth(item.label) + 11 <= width then items[1].peer = item
        elseif entry.alongside == 'activity' and width >= 30 and group[#group].surface == 'activity'
          and not group[#group].peer and group[#group].module ~= item.module
          and vim.fn.strdisplaywidth(group[#group].label) + vim.fn.strdisplaywidth(item.label) <= width - 10 then
          group[#group].peer = item
        else group[#group + 1] = item end
      end
    end
  end
  local git_card = git and { key = 'git', label = 'Git', action = git_menu }
  if git_card and width >= 30 then
    git_card.peer = { key = 'publish', label = 'Publish', action = function()
      if project_root() == git then M.publish() end
    end }
  end
  local dashboard = git and (#items > 1 or items[1].peer)
  if git then
    local _, unread = require('task_notifications').list(git)
    local task = { key = 'task', label = width >= 30 and 'Task' or 'Task workspace', action = function()
      if project_root() == git then M.task_workspace() end
    end }
    if width >= 30 then
      task.peer = { key = 'notifications', label = 'Notifications', action = function()
        if project_root() == git then M.notifications() end
      end }
      summaries.notifications = unread > 0 and { tostring(unread) } or nil
    else
      summaries.task = unread > 0 and { '●' .. unread } or nil
    end
    items[#items+1] = task
  end
  if dashboard then items[#items+1] = git_card end
  vim.list_extend(items, tools)
  for _, panel in ipairs(panels.navigation()) do
    if panel.id ~= 'task-workspace' and not registry.owns(panel.id) then
      items[#items + 1] = { key = 'panel:' .. panel.id, label = panel.label, action = panel.navigate }
    end
  end
  if git and not dashboard then items[#items+1] = git_card end
  items[#items + 1] = { key = 'usage', label = 'Usage', action = usage_menu }
  if git and vim.g.tessera_task_navigation == true then
    -- Project already has Files and the module cards. Keep one route per
    -- destination and put occasional commands behind a single menu.
    local main, extra, task = {}, {}, nil
    for _, item in ipairs(items) do
      if item.key == 'task' then
        task = item
        if item.peer then extra[#extra+1] = item.peer end
        item.peer = nil
      elseif item.key == 'diff' or item.project then
        main[#main+1] = item
      else
        extra[#extra+1] = item
        if item.peer then extra[#extra+1] = item.peer end
      end
    end
    local _, unread = require('task_notifications').list(git)
    summaries.task = unread > 0 and { unread .. ' unread', '●' .. unread } or nil
    local switch = { key = 'switch_tasks', label = 'Switch task', action = function() M.switch_tasks() end }
    local cards = {}
    for _, item in ipairs(main) do
      cards[#cards+1] = item
      if item.peer then cards[#cards+1] = item.peer end
    end
    if width >= 30 and height >= 3 * (#cards + 4) then
      local hints = { ['jira:main'] = 'Browse issues', ['agent:main'] = 'Read and reply',
        ['review:hub'] = 'Notes and fixes', diff = 'Inspect files' }
      for _, card in ipairs(cards) do
        card.peer = nil
        if hints[card.key] then card.hint = { hints[card.key] } end
      end
      main = cards
      task.label, switch.label = 'Current task', 'Switch task'
      task.hint, switch.hint = { 'Next step' }, { 'Open another worktree', 'Open task' }
      table.insert(main, 1, switch)
    elseif width >= 30 then task.peer = switch
    else table.insert(main, 1, switch) end
    table.insert(main, 1, task)
    main[#main+1] = { key = 'project_more', label = 'More tools', hint = { 'Search, Git and more', 'Search, Git' }, action = function()
      if project_root() ~= git then return end
      local entries = {}
      for _, item in ipairs(extra) do
        local run = toolbar_action(state, item)
        if run then
          entries[#entries+1] = { label = item.label, action = function()
            if M.state() == state and start_visible(state) and project_root() == git then run() end
          end }
        end
      end
      M.actions(entries, 'Project tools')
    end }
    items = main
  end
  local capacity = math.floor((height - 3) / 3)
  if #items > capacity then capacity = capacity - 1 end
  state.start_limit = math.max(0, #items - capacity)
  state.start_offset = math.min(state.start_offset or 0, state.start_limit)
  for index = state.start_offset + 1, math.min(#items, state.start_offset + capacity) do
    band({ items[index], items[index].peer })
  end
  if state.start_limit > 0 then
    local arrows = {}
    if state.start_offset > 0 then arrows[#arrows + 1] = { key = 'prev',
      label = width < 22 and '↑ Prev' or '↑ Previous', delta = -capacity } end
    if state.start_offset < state.start_limit then arrows[#arrows + 1] = { key = 'next', label = '↓ Next', delta = capacity } end
    band(arrows)
  end
  while #lines < height do lines[#lines + 1] = '' end
  if git then controls[#controls+1] = { key = 'project_refresh', label = 'Refresh', top = 1,
    first = edge + 1, last = width, action = function() refresh_project(state, true) end } end
  return lines, controls
end
function M.scroll_start(delta)
  local state = M.state()
  if not state or not state.start or M.popup or ui.active_picker then return end
  M.toolbar_press = nil
  state.start_offset = math.max(0, math.min(state.start_limit, state.start_offset + delta))
  M.toolbar(state)
end

local function toolbar_target(state, pos)
  if not state or pos.winid ~= state.toolbar or (state.start and not start_visible(state)) then return end
  for _, c in ipairs(state.controls) do
    local top = c.top or 1
    if pos.line >= top and pos.line < top + 3 and pos.wincol >= c.first and pos.wincol <= c.last then return c end
  end
end

toolbar_action = function(state, control)
  if control.module then
    for _, entry in ipairs(M.module_actions(control.surface, state.win)) do
      if entry.id == control.key and (control.shortcut and entry.shortcut == control.shortcut
        or not control.shortcut and entry.label == control.label) then
        if entry.enabled then return entry.action end
        return function() vim.notify(entry.unavailable_reason or 'Action unavailable', vim.log.levels.WARN) end
      end
    end
    return
  end
  if control.key == 'write' then return function() vim.cmd.startinsert() end end
  if control.delta then return function() M.scroll_start(control.delta) end end
  return control.action or ui[control.key]
end

local function activate_start(state, action)
  if not action or M.state() ~= state or not start_visible(state) then return end
  api.nvim_set_current_win(state.win)
  if api.nvim_get_current_win() == state.win and start_visible(state) then action() end
end

-- Match only visible trailing decorations. Multiple modules may share a row;
-- Neovim lays out inline chunks in increasing priority order.
M.inline_actions = 1
function M.touch_feedback(text)
  if not M.active() or not M.state() then return false end
  ui.feedback(vim.fn.strtrans(text))
  return true
end
function M.inline_target(pos)
  local state = M.mobile and M.state()
  if not state or state.win ~= pos.winid or pos.winid ~= api.nvim_get_current_win()
    or pos.line < 1 or not vim.fn.mode():match('^[ni]') then return end
  local buf = api.nvim_win_get_buf(pos.winid)
  local entries = require('module_registry').entries('inline')
  if #entries == 0 or pos.line > api.nvim_buf_line_count(buf) then return end
  local row = pos.line - 1
  local col = #api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
  local first = vim.fn.screenpos(pos.winid, pos.line, col + 1)
  if first.row == 0 or pos.screenrow < first.row then return end
  local hit = pos.screencol
  if pos.screenrow > first.row then
    local wo = vim.wo[pos.winid]
    if not wo.wrap or wo.breakindent or wo.showbreak ~= '' then return end
    local info = vim.fn.getwininfo(pos.winid)[1]
    if not info or pos.wincol <= info.textoff then return end
    hit = hit + (pos.screenrow - first.row) * (info.width - info.textoff)
  end
  if hit < first.col then return end
  local at = { row, col }
  local marks = api.nvim_buf_get_extmarks(buf, -1, at, at, { details = true, type = 'virt_text' })
  table.sort(marks, function(a,b) return a[4].priority < b[4].priority end)
  local x = first.col
  for _, mark in ipairs(marks) do
    local detail = mark[4]
    if detail.virt_text_pos == 'inline' then
      local text = ''
      for _, chunk in ipairs(detail.virt_text) do text = text .. chunk[1] end
      local width = vim.fn.strdisplaywidth(text)
      if hit < x + width then
        if hit < x + math.max(0, #text:match('^ *') - 1) then return end
        for _, entry in ipairs(entries) do
          if entry.inline_ns == detail.ns_id then return entry end
        end
        return
      end
      x = x + width
    end
  end
end
function M.inline_pointer(phase)
  local old, pos = M.inline_press, vim.fn.getmousepos()
  M.inline_press = nil
  if phase == 'cancel' then return end
  local target = M.inline_target(pos)
  if not target then return end
  if phase == 'press' then
    if api.nvim_win_get_cursor(pos.winid)[1] ~= pos.line then
      api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    end
    for _, entry in ipairs(M.module_actions('inline', pos.winid)) do
      if entry.id == target.id and entry.enabled and entry.inline_ns == target.inline_ns then
        M.inline_press = { pos = pos, entry = entry }
      end
    end
  elseif old and old.entry.id == target.id and old.pos.winid == pos.winid and old.pos.line == pos.line
    and old.pos.screenrow == pos.screenrow and old.pos.screencol == pos.screencol
    and api.nvim_win_get_cursor(pos.winid)[1] == pos.line then old.entry.action() end
end

function M.toolbar_pointer(phase)
  local state, pos, old = M.state(), vim.fn.getmousepos(), M.toolbar_press
  M.toolbar_press = nil
  local c = toolbar_target(state, pos)
  if phase == 'press' and c then
    M.toolbar_press = { state = state, buf = state.buf, win = state.toolbar, key = c.key,
      kind = state.kind, start = state.start, content = api.nvim_win_get_buf(state.win),
      page_tick = state.changes and state.changes.tick,
      row = pos.screenrow, col = pos.screencol, width = vim.o.columns, height = vim.o.lines,
      action = (state.start or c.module) and toolbar_action(state, c) }
  elseif phase == 'release' and c and old and old.state == state and old.buf == state.buf
    and old.kind == state.kind and old.start == state.start and old.content == api.nvim_win_get_buf(state.win)
    and old.page_tick == (state.changes and state.changes.tick)
    and old.win == state.toolbar and old.key == c.key and old.row == pos.screenrow and old.col == pos.screencol
    and old.width == vim.o.columns and old.height == vim.o.lines then
    if state.start then activate_start(state, old.action)
    elseif c.module then
      if old.action then old.action() end
    else M.toolbar_click(pos.wincol) end
  end
  if state and M.state() == state and valid(state.toolbar) then M.toolbar(state) end
end

function M.toolbar(state)
  local chrome = M.chrome(state)
  if chrome.start and not state.start then queue_project(state)
  elseif not chrome.start then state.project = nil end
  state.start = chrome.start
  if chrome.toolbar == 0 then
    if valid(state.toolbar) then api.nvim_win_close(state.toolbar, true) end
    state.toolbar, state.controls = nil, {}
    return
  end
  local columns = vim.o.columns
  local review_state = state.kind == 'compare' or state.kind == 'working'
    or state.kind == 'staged' or state.kind == 'history'
  local page = changes_page.active(state)
  local include_files = chrome.compact and (state.kind == 'editor' or review_state) and columns >= 32
    and not (page and page.index)
  local controls = {}
  local compact_actions = false
  if not chrome.reader and ((page and page.index) or (state.kind == 'staged' and state.single_change)) and columns < 51 then
    for _, e in ipairs(require('module_registry').entries('context')) do
      if e.enabled and e.shortcut and e.priority > 100 then compact_actions = true; break end
    end
  end
  local more_width = columns >= 26 and not compact_actions and not (page and not page.index and columns < 39) and 10 or 6
  local touch_diff = vim.g.tessera_task_navigation == true and review_state and columns >= 30
    and ((page and page.index) or state.change_rows)
  if touch_diff then more_width = columns >= 46 and 8 or 6 end
  if chrome.reader then more_width = 0 end
  local used = more_width
  local function add(key, label, action)
    local size = math.max(touch_diff and 6 or 0, vim.fn.strdisplaywidth(label) + 2)
    if used + size <= columns then
      controls[#controls + 1] = { key = key, label = label, action = action, min_width = size }
      used = used + size
    end
  end
  if include_files then
    controls[#controls + 1] = { key = 'files', label = 'Files' }
    used = used + 7
  end
  local changes = not chrome.start and not chrome.task_bar and not review_state and repository(state) and columns >= 26
  if changes then used = used + 11 end
  local function shortcuts()
    local entries = require('module_registry').entries('context')
    if touch_diff then
      for index, entry in ipairs(entries) do
        if entry.id == 'review:note' and entry.enabled then
          table.insert(entries, 1, table.remove(entries, index))
          break
        end
      end
    end
    for _, entry in ipairs(entries) do
      if entry.shortcut and entry.id ~= state.header_entry and (not page or page.index or entry.enabled) then
        local label = entry.shortcut
        if entry.compact and (compact_actions or columns - used < vim.fn.strdisplaywidth(label) + 2) then label = entry.compact end
        local before = #controls
        add(entry.id, label)
        if #controls > before then
          local c = controls[#controls]
          c.module, c.surface, c.shortcut = entry.module, 'context', entry.shortcut
        end
      end
    end
  end
  if state.kind == 'files' then
    if state.badges and file_badges.get(state, state.badges.root) then
      add('attention', 'Attention', function() file_badges.choose(state, M, ui.open_file) end)
    end
    add('create', 'New file', function() ui.tree_add(state.win) end)
    add('folder', 'New folder', function() ui.tree_action('A', state.win) end)
    add('find', 'Find file')
  elseif state.kind == 'editor' and not chrome.start and not chrome.compact then
    local pdf = vim.b[state.buf].media_pdf
    if pdf then
      if pdf.page > 1 then add('previous', 'Previous', function() AgentMedia.previous(state.win) end) end
      if pdf.page < pdf.pages then add('next', 'Next', function() AgentMedia.next(state.win) end) end
    else
      if vim.bo[state.buf].modifiable then add('edit_text', 'Edit') end
      if not vim.bo[state.buf].modified and api.nvim_buf_get_name(state.buf) ~= '' then shortcuts() end
      if vim.bo[state.buf].modifiable then add('save', 'Save') end
    end
    if not changes or columns >= 46 then add('search', columns >= 51 and 'Search text' or 'Search') end
    if #controls < 3 and not changes then add('find', 'Find file') end
  elseif chrome.reader then
    local entries = require('module_registry').entries('context')
    local function review_button(id)
      for _, entry in ipairs(entries) do
        if entry.id == id and entry.shortcut then
          local label = id == 'review:note' and columns >= 36 and entry.shortcut or entry.compact or entry.shortcut
          local before = #controls
          add(id, label)
          if #controls > before then
            local c = controls[#controls]
            c.module, c.surface, c.shortcut = entry.module, 'context', entry.shortcut
          end
          return
        end
      end
    end
    local forward
    changes_page.controls(state, function(key, label, action)
      if key == 'next_file' or key == 'file_list' then
        forward = { key, label, action }
      elseif not page or (key == 'prev_file' and page.positions[page.index] > 1) then add(key, label, action) end
    end, columns)
    if forward then used = used + 8 end
    review_button('review:note')
    review_button('review:viewed')
    if forward then
      used = used - 8
      add(unpack(forward))
    end
    if #controls == 0 then add('change_mode', 'Compare changes') end
  elseif review_state then
    local function navigation(key, label, action)
      if touch_diff and page and page.index and columns < 42
        and (key == 'prev_change' or key == 'next_change') then return end
      add(key, label, action)
    end
    if not changes_page.controls(state, navigation, compact_actions and 29 or columns) then
      if state.kind == 'working' then add('staged', 'Staged') else add('diff', 'Working') end
      add('change_mode', 'Compare')
    end
    shortcuts()
    add('commits', 'Commits')
  elseif state.kind == 'terminal' then
    add('terminal_paste', 'Paste'); add('terminal_enter', 'Enter'); add('terminal_interrupt', 'Stop')
  end
  local lines
  if chrome.start then lines, controls = start_lines(state, chrome.toolbar)
  elseif chrome.reader then lines = draw_buttons(controls, columns)
  else
    -- Keep the overflow target at the same edge across workspace transitions.
    local left = changes and 11 or 0
    if #controls == 0 then more_width = columns - left end
    lines = draw_buttons(controls, columns - more_width - left)
    if changes then
      for _, c in ipairs(controls) do c.first, c.last = c.first + left, c.last + left end
      table.insert(controls, 1, { key = 'diff', label = 'Changes', first = 1, last = left })
      local card = M.button_lines('Changes', left, M.icon('Changes'))
      for row = 1, 3 do lines[row] = card[row] .. lines[row] end
    end
    local more = M.button_lines('More', more_width, M.icon('More'))
    for row = 1, 3 do lines[row] = lines[row] .. more[row] end
    controls[#controls + 1] = { key = 'more', label = 'More', first = columns - more_width + 1, last = columns }
  end
  local config = { relative = 'editor', row = chrome.reader and chrome.top + chrome.height or chrome.tabs, col = 0,
    width = vim.o.columns, height = chrome.toolbar, border = 'none', style = 'minimal', focusable = true, mouse = true, zindex = 25 }
  if not valid(state.toolbar) then
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = 'wipe'
    vim.bo[buf].filetype = 'agent-mobile-toolbar'
    state.toolbar = api.nvim_open_win(buf, false, config)
    state.toolbar_lines = nil
    vim.w[state.toolbar].agent_mobile_toolbar = true
    vim.wo[state.toolbar].winbar = ''
    vim.wo[state.toolbar].wrap = false
    vim.wo[state.toolbar].number = false
    vim.wo[state.toolbar].relativenumber = false
    vim.wo[state.toolbar].signcolumn = 'no'
    vim.wo[state.toolbar].cursorline = false
    vim.wo[state.toolbar].winhighlight = 'Normal:AgentActivity,NormalNC:AgentActivity'
  else
    local actual = api.nvim_win_get_config(state.toolbar)
    if actual.width ~= config.width or actual.row ~= config.row or actual.height ~= config.height then api.nvim_win_set_config(state.toolbar, config) end
  end
  local changed = not vim.deep_equal(state.toolbar_lines, lines)
  if changed then
    local buf = api.nvim_win_get_buf(state.toolbar)
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    state.toolbar_lines = lines
  end
  local active = state.kind == 'files' and 'files' or (state.kind == 'terminal' and 'terminal' or nil)
  local pressed = M.toolbar_press and M.toolbar_press.state == state and M.toolbar_press.key or nil
  if changed or state.toolbar_active ~= active or state.toolbar_pressed ~= pressed then
    local buf = api.nvim_win_get_buf(state.toolbar)
    api.nvim_buf_clear_namespace(buf, toolbar_ns, 0, -1)
    if chrome.start then
      local group = require('presentation').enabled() and 'TesseraUIActive' or 'AgentActivityActive'
      for row = 1, 3 do
        local first, last = M.button_byte_span(state.toolbar, row, controls[1].last + 1, columns)
        api.nvim_buf_set_extmark(buf, toolbar_ns, row - 1, first, { end_col = last, hl_group = group })
      end
    end
    for _, control in ipairs(controls) do
      if control.key == active or control.key == pressed then
        local group = control.key == pressed and require('presentation').enabled() and 'TesseraUIPressed' or 'AgentActivityActive'
        for row = control.top or 1, (control.top or 1) + 2 do
          local first, last = M.button_byte_span(state.toolbar, row, control.first, control.last)
          api.nvim_buf_set_extmark(buf, toolbar_ns, row - 1, first, { end_col = last, hl_group = group })
        end
      end
    end
    state.toolbar_active, state.toolbar_pressed = active, pressed
  end
  state.controls = controls
  bind_focus(state, 'toolbar', state.toolbar, controls, function(control)
    if state.start then activate_start(state, toolbar_action(state, control))
    else M.toolbar_click(control.first) end
  end)
end
function M.toolbar_click(column)
  local state = M.state()
  if not state then return end
  for _, control in ipairs(state.controls or {}) do
    if column >= control.first and column <= control.last then
      if control.module then
        local action = toolbar_action(state, control)
        if action then action() end
      elseif control.action then control.action()
      elseif M[control.key] then M[control.key]() else ui[control.key]() end
      return
    end
  end
end
function M.leave()
  local current = api.nvim_get_current_tabpage()
  local terminal, initial, review, files
  for tab, state in pairs(M.states) do
    git_requests[tab] = nil
    require('comparison_source').revoke(state.win)
    if valid(state.tabs) then api.nvim_win_close(state.tabs, true) end
    if valid(state.status) then api.nvim_win_close(state.status, true) end
    if valid(state.toolbar) then api.nvim_win_close(state.toolbar, true) end
    if valid(state.navigation) then api.nvim_win_close(state.navigation, true) end
    if valid(state.win) then
      if state.kind == 'files' then M.remember_files(state); if tab == current then files = state.files end end
      if tab == current and state.review and (state.kind == 'working' or state.kind == 'staged' or state.kind == 'compare' or state.kind == 'history') then
        state.review.mobile_view = api.nvim_win_call(state.win, vim.fn.winsaveview)
        if state.review.inline_active and state.review.inline then
          state.review.inline.preview = state.review.mobile_view
          state.review.inline_files = state.review.inline_files or {}
          state.review.inline_files[state.review.inline.file] = state.review.mobile_view
        end
        review = state.review
      end
      M.remember(state)
      if tab == current and state.kind == 'terminal' then terminal = ui.terminal_buf end
      if tab == current and not state.desktop then initial = true end
      state.token = nil
      api.nvim_win_close(state.win, false)
      if valid(state.origin) then
        api.nvim_win_call(state.origin, function()
          if state.buf and is_file(state.buf) then api.nvim_set_current_buf(state.buf) end
          if state.view then vim.fn.winrestview(state.view) end
          local saved = state.desktop
          if saved then
            if saved.columns == vim.o.columns and saved.lines == vim.o.lines then pcall(vim.cmd, saved.restore) end
            for win, size in pairs(saved.panels) do
              if valid(win) then
                if size.width then api.nvim_win_set_width(win, size.width) end
                if size.height then api.nvim_win_set_height(win, size.height) end
              end
            end
          end
        end)
        if tab == current then ui.edit_win = state.origin; api.nvim_set_current_win(state.origin) end
      end
    end
    if state.patch and api.nvim_buf_is_valid(state.patch) then api.nvim_buf_delete(state.patch, { force = true }) end
  end
  M.states = {}
  vim.o.showtabline = M.saved_tabline or 2
  if M.saved_cmdheight then vim.o.cmdheight = M.saved_cmdheight end
  M.saved_tabline = nil
  M.saved_cmdheight = nil
  if initial then ui.show_tree() end
  if terminal and api.nvim_buf_is_valid(terminal) then
    local win = vim.fn.bufwinid(terminal)
    if win > 0 then api.nvim_set_current_win(win); vim.cmd.startinsert() else ui.terminal() end
  end
  if review then ui.restore_review(review) end
  if files then
    require('neo-tree.command').execute({ action = 'focus', source = 'filesystem', position = 'left', dir = files.path,
      reveal_file = files.selected, reveal = false })
    local tree = require('neo-tree.sources.manager').get_state('filesystem')
    tree.agent_restore_files = files
    if M.restore_files_view(tree, files, false) then tree.agent_restore_files = nil end
  end
end
function M.update()
  if #api.nvim_list_uis() == 0 then return end
  -- Leave the other tab's mobile state intact. Apply any requested mode
  -- transition when returning to an editor tab, never rehost a native panel.
  local panel = M.native_panel()
  if panel then layout_native_panel(panel); return end
  local compact = M.mode == 'mobile' or (M.mode == 'auto'
    and (vim.o.columns < (M.mobile and 112 or 100) or vim.o.lines < (M.mobile and 26 or 22)))
  local input = vim.fn.mode()
  local previous_win = api.nvim_get_current_win()
  local transition = M.mobile ~= compact
  if M.popup and M.popup.picker.shown and not M.popup.picker.closed then
    menu_background(M.popup)
    M.popup.win, M.popup.header_win = M.popup.picker.list.win.win, M.popup.picker.layout.root.win
    -- The pinned Snacks version does not pass Neovim's mouse window option.
    if valid(M.popup.header_win) and not api.nvim_win_get_config(M.popup.header_win).mouse then
      api.nvim_win_set_config(M.popup.header_win, { mouse = true })
    end
    M.draw_menu_header()
  end
  if M.mobile and not compact and api.nvim_win_get_config(0).relative ~= '' and not vim.w.agent_mobile_main then
    M.ensure(); ui.picker_headers(); return
  end
  if M.mobile and not compact then
    stop_input(); M.mobile = false; M.leave()
  else
    if compact and not M.mobile then
      M.saved_tabline, M.saved_cmdheight = vim.o.showtabline, vim.o.cmdheight
      vim.o.showtabline = 0
    end
    M.mobile = compact
    if compact then M.ensure() end
  end
  if not M.mobile then M.capture_desktop() end
  if (input:find('^i') or input == 't') and (transition or previous_win ~= api.nvim_get_current_win() or vim.fn.mode() == 'n') then
    local win = api.nvim_get_current_win()
    if is_file(api.nvim_win_get_buf(win)) or vim.bo[api.nvim_win_get_buf(win)].buftype == 'terminal' then resume_input(win) end
  end
  ui.picker_headers()
  vim.cmd.redrawtabline()
end
function M.set_mode(mode)
  assert(mode == 'auto' or mode == 'mobile' or mode == 'desktop', 'Use auto, mobile or desktop')
  M.mode = mode
  M.update()
end
function M.layout_control(compact)
  local label = M.mode:sub(1, 1):upper() .. M.mode:sub(2)
  local brief = compact or vim.o.columns < 40 or (M.mobile and M.state() and M.state().notice)
  if M.mode == 'auto' then label = not brief and ('Auto · ' .. (visible_mobile() and 'Mobile' or 'Desktop')) or ('Auto:' .. (visible_mobile() and 'M' or 'D')) end
  return '%@v:lua.AgentLayout.layout_menu@[ ' .. (not brief and '▦ Layout: ' or '') .. label .. ' ]%X '
end
function M.layout_menu()
  M.ignore_release = true
  local state = M.state()
  if M.mobile and state and valid(state.win) then api.nvim_set_current_win(state.win) end
  local origin = api.nvim_get_current_buf()
  local restore_input = vim.fn.mode():find('^i') or vim.bo[origin].buftype == 'terminal'
  local entries = {}
  for _, mode in ipairs({ 'auto', 'mobile', 'desktop' }) do
    local label = mode:sub(1, 1):upper() .. mode:sub(2)
    entries[#entries + 1] = { label = label .. (M.mode == mode and ' ✓' or ''),
      action = function()
        M.set_mode(mode)
        vim.schedule(function()
          if restore_input and api.nvim_get_current_buf() == origin then resume_input(api.nvim_get_current_win()) end
        end)
      end }
  end
  M.actions(entries, 'Layout', nil, true)
end
function M.setup(agent_ui)
  if M.unwatch_notifications then M.unwatch_notifications() end
  M.unwatch_notifications = require('task_notifications').watch(function(root)
    local state = M.state()
    if state and state.start and start_visible(state) and project_root() == root then M.toolbar(state) end
    if state and state.task_root == root and valid(state.win) then
      state.task_status, state.task_short, state.task_unread = require('task_notifications').summary(root)
      M.status(state)
    end
  end)
  ui = agent_ui
  panels.setup(M)
  _G.AgentLayout = M
  local registry = require('module_registry')
  local registry_pending = false
  registry.setup(M, function()
    if registry_pending then return end
    registry_pending = true
    vim.schedule(function()
      registry_pending = false
      if ui.activity_buf and api.nvim_buf_is_valid(ui.activity_buf) then ui.render_activity() end
      local state = M.active() and M.state()
      if state and valid(state.win) then
        -- A late capability probe may publish against the pre-layout source.
        -- Re-observe only if the native association actually expired.
        if state.start and not M.toolbar_press then registry.observe(state.win) end
        if state.kind == 'files' and state.badges then M.tree_cards(state) end
        M.tabs(state); M.toolbar(state); M.navigation(state); M.status(state)
      end
      vim.cmd.redrawstatus()
    end)
  end)
  define_highlights()
  if M.mode ~= 'auto' and M.mode ~= 'mobile' and M.mode ~= 'desktop' then M.mode = 'auto' end
  api.nvim_create_user_command('UIMode', function(args)
    if args.args == '' then vim.notify(M.mode .. ' (' .. (visible_mobile() and 'mobile' or 'desktop') .. ')')
    else M.set_mode(args.args) end
  end, { nargs = '?', complete = function() return { 'auto', 'mobile', 'desktop' } end })
  api.nvim_create_autocmd({ 'UIEnter', 'VimResized', 'WinResized', 'TabEnter' }, {
    group = api.nvim_create_augroup('ResponsiveLayout', { clear = true }), callback = function() vim.schedule(M.update) end,
  })
  api.nvim_create_autocmd('WinEnter', { group = 'ResponsiveLayout', callback = function() vim.schedule(M.refresh_focus) end })
  require('task_switcher').setup('ResponsiveLayout')
  api.nvim_create_autocmd('ModeChanged', { group = 'ResponsiveLayout', callback = function()
    local state = M.state()
    if not M.mobile or not state or not (selection_modes[vim.v.event.old_mode] or selection_modes[vim.v.event.new_mode]) then return end
    if vim.v.event.new_mode ~= 'V' then state.line_pick = nil end
    if M.nav_press and M.nav_press.state == state then clear_nav_press() end
    vim.schedule(function()
      if M.mobile and M.state() == state and valid(state.win) and M.chrome(state).selection_bar then
        refresh_selection(state)
      end
    end)
  end })
  api.nvim_create_autocmd({ 'TabEnter', 'DirChanged', 'FocusGained', 'User' }, {
    group = 'ResponsiveLayout', callback = function(ev)
      if ev.event == 'User' and ev.match ~= 'TesseraModuleReady' then return end
      local state = M.state()
      if state and state.start then queue_project(state) end
    end,
  })

  api.nvim_create_autocmd({ 'BufAdd', 'BufDelete', 'BufFilePost', 'BufModifiedSet', 'BufWritePost' }, {
    group = 'ResponsiveLayout', callback = function(event)
      if event.event == 'BufDelete' then
        for _, origins in pairs(M.file_returns) do origins[event.buf] = nil end
      end
      vim.schedule(M.update)
    end,
  })
  api.nvim_create_autocmd('InsertEnter', { group = 'ResponsiveLayout', callback = function()
    local state = M.state()
    if state and state.start and api.nvim_get_current_win() == state.win then
      vim.b[state.buf].agent_started = true
      vim.schedule(M.update)
    end
    if M.mobile and state and state.kind == 'editor' and M.chrome(state).compact and state.show_tools then
      state.show_tools = false; vim.schedule(M.update)
    end
  end })
  api.nvim_create_autocmd({ 'TabLeave', 'VimResized', 'WinLeave', 'BufLeave' }, {
    group = 'ResponsiveLayout', callback = function()
      M.toolbar_press, M.tab_press, M.status_press = nil, nil, nil
      clear_nav_press()
    end,
  })
  api.nvim_create_autocmd({ 'BufWinEnter', 'WinEnter', 'FileType' }, {
    group = 'ResponsiveLayout', callback = function()
      vim.schedule(function()
        local state = M.state()
        if M.mobile and state and valid(state.win) then
          local buf = api.nvim_win_get_buf(state.win)
          if state.kind == 'editor' or (is_file(buf) and buf ~= state.buf) then M.remember(state) end
          M.decorate(state)
        end
        M.update()
      end)
    end,
  })
  require('neo-tree.events').subscribe({ event = 'after_render', id = 'agent-mobile-cards', handler = function(state)
    local main = M.state()
    if M.mobile and main and main.kind == 'files' and main.win == state.winid then M.tree_cards(main) end
    if not M.mobile and state.agent_restore_files and M.restore_files_view(state, state.agent_restore_files, false) then
      state.agent_restore_files = nil
    end
  end })
  api.nvim_create_autocmd({ 'CursorMoved', 'WinScrolled' }, { group = 'ResponsiveLayout', callback = function()
    vim.schedule(function()
    if M.popup then M.draw_menu_header() end
    local main = M.state()
    if M.mobile and main and main.kind == 'files' and api.nvim_get_current_win() == main.win then
      local state = require('neo-tree.sources.manager').get_state_for_window(main.win)
      if state then M.tree_selection(state) end
    end
    end)
  end })
  api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI', 'TextChanged', 'TextChangedI' }, {
    group = 'ResponsiveLayout', callback = function()
      vim.schedule(function()
        local state = M.state()
        if M.mobile and state and valid(state.win) then M.status(state) end
      end)
    end,
  })
  api.nvim_create_autocmd('TabClosed', { group = 'ResponsiveLayout', callback = function()
    for tab in pairs(git_requests) do if not api.nvim_tabpage_is_valid(tab) then git_requests[tab] = nil end end
    vim.schedule(function()
      for tab in pairs(M.file_states) do if not api.nvim_tabpage_is_valid(tab) then M.file_states[tab] = nil end end
      for tab in pairs(M.file_returns) do if not api.nvim_tabpage_is_valid(tab) then M.file_returns[tab] = nil end end
      for tab in pairs(M.desktop) do if not api.nvim_tabpage_is_valid(tab) then M.desktop[tab] = nil end end
      for tab, state in pairs(M.states) do
        if not api.nvim_tabpage_is_valid(tab) then
          state.token = nil
          if state.patch and api.nvim_buf_is_valid(state.patch) then api.nvim_buf_delete(state.patch, { force = true }) end
          M.states[tab], M.desktop[tab] = nil, nil
        end
      end
    end)
  end })
  M.update()
  vim.schedule(registry.ready)
end
return M
