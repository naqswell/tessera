local M = { calls = {}, observations = {}, details_calls = 0, status_revision = 0 }
local api = vim.api
local function unavailable(reason)
  if vim.env.TESSERA_GALLERY_TARGET_CONTRACT=='1' then error(reason) end
  return {status='SKIP: ' .. reason}
end
local rows = {
  'DEMO — current host component gallery',
  'Synthetic only; no provider, delivery or saved drafts.',
  'Button / Toggle: enabled + unavailable in fixed action band.',
  'NavItem: selected DEMO module is independent of keyboard focus.',
  'ActionBar: current host priority/overflow adapter.',
  'Menu / ListRow: :DemoMenu 0, :DemoMenu 1, :DemoMenu 30',
  'Card: SKIP until a compatible selected Jira renderer is available.',
  'StatusNotice: DEMO Loading items… (static text, not runtime busy)',
  'Warning: DEMO retained content is stale.',
  'Error: DEMO operation failed; no retry is performed.',
  'Dialog / Sheet: current picker shell; notes sheet remains a gap.',
  'Input: :DemoInput uses native editable input.',
  'Diff / Note: DEMO -old / +new; not a persisted annotation.',
  'Unicode: DEMO 漢字 é 👩‍💻 🙂; multiline text follows.',
  'DEMO second line; tab:\tend',
  'Focus / pressed paint: inspect native behavior, not fabricated.',
  'List selection is owned by the real picker.',
}
for i = 18, 100 do rows[i] = ('DEMO reading row %03d'):format(i) end

function M.panel()
  local function progress(text) vim.fn.writefile({ text }, vim.env.TESSERA_GALLERY_OUTPUT .. '/story-progress.txt', 'a') end
  progress('panel begin')
  if M.handle then M.handle:detach(); M.handle = nil end
  AgentLayout.set_mode('desktop')
  progress('desktop set')
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative == ''
      and vim.bo[api.nvim_win_get_buf(win)].filetype ~= 'agent-activity' then
      api.nvim_set_current_win(win)
      break
    end
  end
  local b = api.nvim_create_buf(false, true)
  vim.b[b].tessera_panel = true
  vim.bo[b].bufhidden = 'wipe'
  api.nvim_buf_set_lines(b, 0, -1, false, rows)
  vim.bo[b].modifiable = false
  local state = AgentLayout.state()
  M.buf, M.win = b, state and state.win or api.nvim_get_current_win()
  api.nvim_win_set_buf(M.win, b)
  api.nvim_set_current_win(M.win)
  progress('content installed')
  local spec = {
    version = 1, id = 'demo', label = 'DEMO', tab = api.nvim_get_current_tabpage(),
    win = M.win, buf = b, close = function() M.handle:detach() end,
  }
  M.handle = assert(AgentLayout.attach_panel(spec), vim.inspect({
    spec = spec, actual_buf = api.nvim_win_get_buf(M.win), config = api.nvim_win_get_config(M.win),
  }))
  progress('attached')
  local actions = {}
  for i, label in ipairs({ 'DEMO Run', 'DEMO 漢字 é 🙂', 'Unavailable', 'Loading items…', 'DEMO extra' }) do
    actions[i] = { id = 'demo-' .. i, label = label, enabled = i ~= 3 and i ~= 4,
      priority = 100 - i, run = function() M.calls[#M.calls + 1] = label end }
  end
  assert(M.handle:update({ revision = 'demo-1', actions = actions }))
  M.actions = actions
  return b
end

function M.publish_status()
  assert(M.handle and type(M.handle.update)=='function', 'required real panel update capability absent')
  M.status_revision = M.status_revision+1
  local actions=vim.deepcopy(M.actions)
  actions[#actions+1]={id='details',label='Details',enabled=true,run=function()
    M.details_calls=M.details_calls+1
    assert(api.nvim_get_current_win()==M.win, 'status details invoked outside owned content')
    api.nvim_win_set_cursor(M.win,{9,0})
    api.nvim_win_call(M.win,function() vim.cmd('normal! zt') end)
  end}
  M.status_actions=actions
  assert(M.handle:update({revision='demo-status-' .. M.status_revision,
    status={kind='warning',label='Warning: demo',action_id='details'},actions=actions}),
    'real host rejected documented status publication')
end

function M.reject_invalid_status()
  assert(M.handle:update({revision='demo-invalid-status',
    status={kind='warning',label='Warning: invalid',action_id='missing-details'},
    actions=M.status_actions})==false, 'host accepted status without an enabled referenced details action')
end

function M.clear_status()
  assert(M.handle:update({revision='demo-clear-' .. M.status_revision,actions=M.actions}),
    'host rejected documented status removal')
end

function M.menu(count)
  local entries = {}
  for i = 1, count do
    entries[i] = {
      label = i == count and count == 30 and 'DEMO Unavailable — offline'
        or ('DEMO %02d 漢字 é 🙂'):format(i),
      enabled = not (count == 30 and i == 30),
      action = function() M.calls[#M.calls + 1] = 'menu-' .. i end,
    }
  end
  AgentLayout.actions(entries, 'DEMO actions')
end

function M.input()
  vim.ui.input({ prompt = 'DEMO value: ', default = 'DEMO 漢字 é 🙂' }, function(value)
    M.input_value = value
  end)
end

function M.review()
  if not vim.env.TESSERA_GALLERY_REVIEW then return unavailable('explicit Review checkout not selected') end
  if #api.nvim_get_runtime_file('lua/tessera_review/panel.lua', false) == 0 then
    return unavailable('selected Review checkout has no panel module')
  end
  local panel = require('tessera_review.panel')
  if type(panel.open) ~= 'function' then return unavailable('Review panel.open capability absent') end
  if #api.nvim_get_runtime_file('lua/tessera_review/ui_core.lua',false)>0 then
    local dependency=require('tessera_review.ui_core')
    assert(type(dependency.setup)=='function' and dependency.setup(),
      'selected Review requires compatible explicitly selected UI Core')
  end
  local reader = panel.open({
    id = 'demo-review', label = 'DEMO Review', filetype = 'diff',
    origin = { tab = api.nvim_get_current_tabpage(), win = M.win, buf = M.buf },
    lines = { 'DEMO synthetic patch; not a saved note', '--- a/demo.txt', '+++ b/demo.txt',
      '@@ -1 +1 @@', '-DEMO old', '+DEMO new 漢字 é 🙂', 'DEMO Code changed — illustrative status' },
    actions = { { id = 'demo-disabled', label = 'DEMO Send unavailable', enabled = false } },
  })
  assert(reader and reader.win, 'selected Review panel did not return a reader')
  M.review_reader = reader
  return { status = 'observed real Review panel', chrome_owner = reader.chrome_owner,
    reading_rows = api.nvim_win_get_height(reader.win), attachment_error = reader.attachment_error }
end

function M.files()
  local origin = api.nvim_get_current_tabpage()
  if type(AgentUI) ~= 'table' or type(AgentUI.open_file) ~= 'function' then
    return unavailable('Files open_file capability absent')
  end
  M.files_origin = origin
  local path = vim.fn.getcwd() .. '/demo.txt'
  vim.fn.writefile({ 'DEMO local file', 'DEMO 漢字 é 🙂', 'DEMO second paragraph' }, path)
  vim.cmd.tabnew()
  M.files_tab = api.nvim_get_current_tabpage()
  local buf = AgentUI.open_file(path, true)
  return { status = 'observed real Files open_file adapter', buffer = buf }
end

function M.capture()
  vim.cmd.redraw()
  local r = require('panel_chrome').current()
  local grid = {}
  for y = 1, vim.o.lines do
    local line = {}
    for x = 1, vim.o.columns do line[#line + 1] = vim.fn.screenstring(y, x) end
    grid[y] = table.concat(line)
  end
  local groups = {}
  for _, name in ipairs({ 'Normal', 'NormalFloat', 'Comment', 'Title', 'FloatBorder',
    'AgentWinBarButton', 'AgentActivityActive', 'AgentKeyboardFocus', 'Visual',
    'DiagnosticInfo', 'DiagnosticWarn', 'DiagnosticError', 'DiagnosticOk' }) do
    groups[name] = api.nvim_get_hl(0, { name = name, link = false })
  end
  local bounds = {}
  local spans = {}
  local targets = {}
  local fixed_grid = {}
  if r then
    local at=api.nvim_win_get_position(r.chrome)
    for row=1,api.nvim_win_get_height(r.chrome) do
      local line={}
      for col=1,api.nvim_win_get_width(r.chrome) do
        line[#line+1]=vim.fn.screenstring(at[1]+row,at[2]+col)
      end
      fixed_grid[#fixed_grid+1]=table.concat(line)
    end
    for _, hit in ipairs(r.targets or {}) do
      bounds[#bounds + 1] = vim.deepcopy(hit)
      local cells = {}
      local position = api.nvim_win_get_position(r.chrome)
      for row = hit.top, hit.bottom do
        local text = api.nvim_buf_get_lines(r.chrome_buf, row-1, row, false)[1] or ''
        for cell = hit.first, hit.last do
          local byte = vim.fn.virtcol2col(r.chrome, row, cell)
          local range = api.nvim_win_call(r.chrome, function() return vim.fn.virtcol({row,byte}, true) end)
          local screen_row, screen_col = position[1]+row, position[2]+cell
          local b = text:byte(byte)
          cells[#cells+1] = { row=row, cell=cell, byte=byte, byte_boundary=byte>0
            and (not b or b<128 or b>=192), mapped_cell_start=range[1], mapped_cell_end=range[2],
            screen_row=screen_row, screen_col=screen_col,
            glyph=vim.fn.screenstring(screen_row,screen_col), attr=vim.fn.screenattr(screen_row,screen_col) }
        end
      end
      targets[hit.id] = { bounds=vim.deepcopy(hit), cells=cells }
    end
    for _, mark in ipairs(api.nvim_buf_get_extmarks(r.chrome_buf, -1, 0, -1, { details = true })) do
      local text = api.nvim_buf_get_lines(r.chrome_buf, mark[2], mark[2] + 1, false)[1] or ''
      local function boundary(col)
        local byte = text:byte(col + 1)
        return col >= 0 and col <= #text and (not byte or byte < 128 or byte >= 192)
      end
      spans[#spans + 1] = { row = mark[2], byte_start = mark[3], byte_end = mark[4].end_col,
        valid_utf8_boundaries = boundary(mark[3]) and boundary(mark[4].end_col or mark[3]) }
    end
  end
  local contrast = {}
  local function luminance(rgb)
    local function linear(n) n = n / 255; return n <= 0.04045 and n / 12.92 or ((n + 0.055) / 1.055) ^ 2.4 end
    return .2126 * linear(math.floor(rgb / 65536) % 256)
      + .7152 * linear(math.floor(rgb / 256) % 256) + .0722 * linear(rgb % 256)
  end
  for name, hl in pairs(groups) do
    if hl.fg and hl.bg then
      local a, b = luminance(hl.fg), luminance(hl.bg)
      contrast[name] = (math.max(a, b) + .05) / (math.min(a, b) + .05)
    else contrast[name] = 'unresolved inherited/indexed RGB; no ratio' end
  end
  return { grid = grid, highlights = groups, reading_rows = r and api.nvim_win_get_height(r.win),
    chrome_rows = r and api.nvim_win_get_height(r.chrome), hits = bounds,
    targets = targets, columns=vim.o.columns, lines=vim.o.lines, layout_mode=AgentLayout.mode,
    chrome_width=r and api.nvim_win_get_width(r.chrome), chrome_window=r and r.chrome,
    content_window=r and r.win, fixed_chrome_lines=r and vim.deepcopy(r.lines),
    fixed_chrome_grid=fixed_grid,
    reader_view=r and api.nvim_win_call(r.win,vim.fn.winsaveview),
    byte_spans = spans, explicit_rgb_contrast = contrast,
    calls = vim.deepcopy(M.calls), current_window = api.nvim_get_current_win(),
    palette = 'terminal defaults unknown; no contrast or WCAG claim',
    background = vim.o.background, termguicolors = vim.o.termguicolors }
end

return M
