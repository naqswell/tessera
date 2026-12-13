local api = vim.api
local git = require('git_commit')
local M, messages = {}, {}
local ns = api.nvim_create_namespace('AgentCommit')
local labels = { A = 'Added', M = 'Modified', D = 'Deleted', T = 'Type changed', ['?'] = 'New' }
local function text(s) return vim.fn.strtrans(s) end
local function alive(w, b)
  return api.nvim_win_is_valid(w) and api.nvim_win_get_buf(w) == b
end

function M.open(host, root, on_changed)
  root = root and vim.uv.fs_realpath(root)
  if not root then vim.notify('Open a Git project first'); return end
  local origin = { tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf() }
  local buf = api.nvim_create_buf(false, true)
  vim.cmd('tab sbuffer ' .. buf)
  local win, tab = api.nvim_get_current_win(), api.nvim_get_current_tabpage()
  vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'tessera-commit'
  vim.bo[buf].undolevels = -1
  vim.b[buf].tessera_panel = true
  vim.wo[win].wrap, vim.wo[win].linebreak = true, true
  local handle, state, dirty
  local closed, busy, revision, epoch = false, false, 0, 0
  local selected, mode, page, saved_view = {}, nil, 1, nil
  local render, refresh, compose, preview, apply
  local group = api.nvim_create_augroup('CommitPanel' .. buf, {})
  local function valid()
    return not closed and alive(win, buf) and api.nvim_get_current_tabpage() == tab
  end
  local function dispose()
    if closed then return end
    closed = true
    api.nvim_del_augroup_by_id(group)
    if handle then handle:detach() end
  end
  local function close()
    if closed then return end
    if busy then vim.notify('Git is working · wait for the result'); return end
    dispose()
    if api.nvim_get_current_tabpage() == tab and alive(origin.win, origin.buf) then
      api.nvim_set_current_win(origin.win)
    end
    local function retire()
      if alive(win, buf) then pcall(api.nvim_win_close, win, true) end
      if api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
    end
    retire()
    if api.nvim_buf_is_valid(buf) then vim.schedule(retire) end
    if dirty and on_changed then
      vim.schedule(function()
        if alive(origin.win, origin.buf) and api.nvim_get_current_win() == origin.win then on_changed() end
      end)
    end
  end
  handle = host.attach_panel({ version = 1, id = 'git-commit', label = 'Commit', tab = tab, win = win,
    buf = buf, origin = origin, close = close })
  if not handle then close(); vim.notify('Commit panel unavailable'); return end
  api.nvim_create_autocmd('BufWipeout', { buffer = buf, group = group, callback = dispose })
  api.nvim_create_autocmd('TabLeave', { group = group, callback = function()
    if valid() then epoch = epoch + 1 end
  end })
  api.nvim_create_autocmd('TabEnter', { group = group, callback = function()
    if valid() and not busy then vim.schedule(function() if valid() and not busy then refresh() end end) end
  end })
  local function guard()
    local version, visit = revision, epoch
    return function() return valid() and version == revision and visit == epoch end
  end
  local function action(id, label, priority, run)
    return { id = id, label = label, priority = priority, enabled = true, run = run }
  end
  local function paint(lines, actions, back, view, patch_start)
    if not valid() then return end
    revision = revision + 1
    local current = guard()
    local exit = action('back', 'Back', 0, back or close)
    exit.primary = true
    actions[#actions+1] = exit
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modified, vim.bo[buf].modifiable = false, false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    if patch_start then
      for row = patch_start, #lines do
        local line = lines[row]
        local hl = line:match('^diff %-%-git ') and 'Title' or line:match('^@@ ') and 'TesseraUIAction'
          or line:match('^%+') and 'Added' or line:match('^%-') and 'Removed'
        if hl then api.nvim_buf_set_extmark(buf, ns, row - 1, 0, { hl_group = hl, end_row = row }) end
      end
    end
    for _, item in ipairs(actions) do
      local run = item.run
      item.run = function()
        if current() and api.nvim_get_current_win() == win then run() end
      end
      if item.first_row then
        local hl = item.checked and 'TesseraUIActive' or 'TesseraUIAction'
        if not require('presentation').enabled() then hl = item.checked and 'Visual' or 'Title' end
        api.nvim_buf_set_extmark(buf, ns, item.first_row - 1, 0,
          { end_row = item.first_row, hl_group = hl, hl_eol = true })
      end
    end
    if not handle:update({ revision = revision, actions = actions }) then close(); return end
    api.nvim_win_call(win, function() vim.fn.winrestview(view or { lnum = 1, col = 0, topline = 1 }) end)
  end
  local function key() return vim.json.encode({ root, state.dir, state.branch }) end
  local function reset() selected, mode = {}, nil end
  local function reload() refresh() end
  refresh = function(notice)
    if not valid() or busy then return end
    reset()
    paint({ ' Reading Git status…' }, {})
    local current = guard()
    git.read(root, function(result, err)
      if not current() then return end
      state = result
      if not result then
        paint({ notice or ' Git unavailable', err }, { action('refresh', 'Refresh', 10, reload) })
      else render(notice) end
    end)
  end
  apply = function(operation, message)
    if busy then return end
    local k = key()
    busy = true
    paint({ operation == 'commit' and ' Creating local commit…' or ' Updating staging area…' }, {})
    git.apply(state, operation, selected, message, guard(), function(ok, result)
      busy = false
      dirty = dirty or ok
      if ok and operation == 'commit' and messages[k] == message then messages[k] = nil end
      if valid() then refresh(result) else vim.notify(result) end
    end)
  end
  local function return_to_files() render(nil, saved_view) end
  preview = function()
    local message = messages[key()]
    if not message then compose(true); return end
    saved_view = api.nvim_win_call(win, vim.fn.winsaveview)
    paint({ ' Checking staged files…' }, {}, return_to_files)
    local current = guard()
    git.preview(state, current, function(patch, err)
      if not current() then return end
      if not patch then refresh(err); return end
      local lines = { ' Confirm local commit', ' Branch: ' .. text(state.branch), '',
        ' ' .. text(message), '', (' Included · %d staged'):format(#state.staged) }
      for _, item in ipairs(state.staged) do lines[#lines+1] = ' ' .. item.code .. '  ' .. text(item.path) end
      lines[#lines+1] = (' Excluded · %d unstaged'):format(#state.working)
      lines[#lines+1] = ' Project: ' .. text(root)
      lines[#lines+1] = ' Staged patch'
      local patch_start = #lines + 1
      vim.list_extend(lines, vim.split(patch, '\n', { plain = true }))
      local function confirm()
        local still_here = guard()
        local target = ('%d staged · %s'):format(#state.staged, text(state.branch))
        host.touch_select({ 'Cancel', target }, { prompt = 'Commit locally?', confirm = 'Commit', touch = true },
          function(choice)
            if choice == target and still_here() then apply('commit', message) end
          end)
      end
      paint(lines, {
        action('edit', 'Edit', 20, function() compose(true) end),
        action('commit', 'Commit…', 25, confirm),
      }, return_to_files, nil, patch_start)
    end)
  end
  compose = function(next_preview)
    local current, k = guard(), key()
    local suggestion = ''
    if #state.staged == 1 then
      local item = state.staged[1]
      local verb = ({ A = 'Add', D = 'Remove', R = 'Rename' })[item.code:sub(1, 1)] or 'Update'
      suggestion = verb .. ' ' .. text(vim.fs.basename(item.path))
    elseif #state.staged > 1 then
      suggestion = ('Update %d files'):format(#state.staged)
    end
    host.touch_input({ prompt = 'Commit message', default = messages[k] or suggestion, touch = true,
      submit = next_preview and 'Preview' or 'Save' }, function(value)
      if not current() or not value then return end
      if not value:match('%S') or value:find('[\r\n%z]') or #value > 4096 then
        vim.notify('Enter a one-line message up to 4096 bytes'); return
      end
      messages[k] = value
      if next_preview then preview() else render() end
    end)
  end
  render = function(notice, view)
    local lines, actions = {}, {}
    local mobile = vim.g.tessera_task_navigation == true and host.native_panel_mobile and host.native_panel_mobile()
    lines[1] = ' ' .. (notice or (text(vim.fs.basename(root)) .. ' · ' .. text(state.branch)))
    lines[#lines+1] = (' %d staged · %d unstaged'):format(#state.staged, #state.working)
    if state.blocked then
      lines[#lines+1] = ' ' .. state.blocked
      paint(lines, { action('refresh', 'Refresh', 10, reload) }); return
    end
    local function row(item, first, second)
      item.first_row, item.last_row = #lines + 1, #lines + 2
      lines[item.first_row], lines[item.last_row] = first, second
      actions[#actions+1] = item
    end
    if mode then
      local label = mode == 'stage' and 'Stage' or 'Unstage'
      actions[#actions+1] = action(mode, label .. ' ' .. vim.tbl_count(selected), 40, function() apply(mode) end)
      actions[#actions+1] = action('clear', 'Clear', 30, function() reset(); render() end)
      lines[#lines+1] = mode == 'stage' and ' Stage full files from disk' or ' Keep files on disk'
      lines[#lines+1] = '   Tap again to deselect'
    else
      if #state.staged > 0 then actions[#actions+1] = action('preview', 'Preview', 40, preview) end
      if mobile and #state.staged == 0 then
        if #state.working > 0 then lines[#lines+1] = ' Select files below, then tap Stage.' end
        local message = action('message', 'Message', 30, function() compose(false) end)
        message.menu_only = true
        actions[#actions+1] = message
      else
        local message = action('message', 'Message', 30, function() compose(false) end)
        message.row_only = mobile
        row(message, ' › Message', '   ' .. text(messages[key()] or 'Add a commit message'))
        if mobile then lines[#lines+1] = ' Preview checks the staged patch.' end
      end
      actions[#actions+1] = action('refresh', 'Refresh', #state.staged > 0 and 35 or 10, reload)
    end
    local files = {}
    for _, group_files in ipairs({ state.working, state.staged }) do
      for _, file in ipairs(group_files) do
        file.mode = group_files == state.working and 'stage' or 'unstage'
        files[#files+1] = file
      end
    end
    local pages = math.max(1, math.ceil(#files / 10))
    page = math.min(page, pages)
    if #files == 0 then lines[#lines+1] = ' No changes' end
    if pages > 1 then
      lines[#lines+1] = (' Page %d/%d'):format(page, pages)
      if page > 1 then actions[#actions+1] = action('prev', 'Previous', 5, function() page = page - 1; render() end) end
      if page < pages then actions[#actions+1] = action('next', 'Next', 6, function() page = page + 1; render() end) end
    end
    for i = (page - 1) * 10 + 1, math.min(page * 10, #files) do
      local file = files[i]
      local checked = mode == file.mode and selected[file.path] or false
      local prefix = file.mode == 'stage' and 'Unstaged' or 'Staged'
      local label = prefix .. ' · ' .. (labels[file.code] or file.code)
      local name = text(file.path)
      if not mode or file.mode == mode then
        local item = action('file-' .. i, prefix .. ': ' .. name, -10, function()
          local old = api.nvim_win_call(win, vim.fn.winsaveview)
          selected[file.path] = not checked or nil
          mode = next(selected) and file.mode or nil
          render(nil, old)
        end)
        item.checked = checked
        item.row_only = true
        row(item, (checked and ' ✓ ' or ' □ ') .. name, '   ' .. label)
      else
        lines[#lines+1] = '   ' .. name
        lines[#lines+1] = '   ' .. label
      end
    end
    paint(lines, actions, mode and function() reset(); render() end or close, view)
  end
  refresh()
end

return M
