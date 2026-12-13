-- The host owns navigation. Module summaries are observations, never dispatch tokens.
local M, api = {}, vim.api
local changes = require('mobile_changes')
local registry = require('module_registry')
local notifications = require('task_notifications')
local ns = api.nvim_create_namespace('TaskWorkspace')
local sessions = {}
local event_roles = { blocked = 'Warning', error = 'Error', done = 'Success', resolved = 'Muted' }
local fallback = { Heading = 'Title', Action = 'Normal', Active = 'Visual', Muted = 'Comment',
  Warning = 'DiagnosticWarn', Error = 'DiagnosticError', Success = 'DiagnosticOk', Info = 'DiagnosticInfo' }

local function alive(view)
  return api.nvim_win_is_valid(view.win) and api.nvim_win_get_tabpage(view.win) == view.tab
    and api.nvim_win_get_buf(view.win) == view.buf
end

function M.open(host, repository, desktop_changes, show_notifications)
  local root = repository()
  if not root then vim.notify('Open a file in the intended Git worktree first'); return end
  local origin = { tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(), root = root }
  local previous = sessions[origin.tab]
  if previous then
    if alive(previous) and previous.root == root and previous.source == origin.buf and previous.window == origin.win then
      previous.reset = previous.inbox ~= (show_notifications == true)
      previous.inbox, previous.direct = show_notifications == true, show_notifications == true
      if previous.reset then previous.unread_only = false end
      api.nvim_set_current_win(previous.win)
      return
    end
    previous.close()
  end
  local modules = {}
  for _, entry in ipairs(host.module_actions('activity', origin.win)) do
    if entry.project and entry.enabled then
      modules[#modules+1] = { id = entry.id, label = entry.label, project = entry.project,
        alongside = entry.alongside }
    end
  end
  local buf = api.nvim_create_buf(false, true)
  vim.cmd('tab sbuffer ' .. buf)
  local panel = { win = api.nvim_get_current_win(), tab = api.nvim_get_current_tabpage(), buf = buf,
    root = root, source = origin.buf, window = origin.win, inbox = show_notifications == true,
    direct = show_notifications == true }
  local win = panel.win
  vim.bo[buf].bufhidden, vim.bo[buf].filetype = 'wipe', 'tessera-task'
  vim.bo[buf].undolevels = -1
  vim.b[buf].tessera_panel = true
  vim.wo[win].wrap, vim.wo[win].linebreak = true, true
  local group = api.nvim_create_augroup('TaskWorkspace' .. buf, {})
  local handle, visit, refresh, unsubscribe
  local revision, closed = 0, false
  local function current()
    return not closed and alive(panel) and api.nvim_get_current_tabpage() == panel.tab
  end
  local function source()
    return alive(origin) and repository() == root
  end
  local function dispose()
    if closed then return end
    closed = true
    sessions[origin.tab] = nil
    if unsubscribe then unsubscribe() end
    api.nvim_del_augroup_by_id(group)
    if handle then handle:detach() end
  end
  local function close()
    if closed then return end
    local return_to_source = current() and alive(origin)
    dispose()
    if return_to_source then api.nvim_set_current_win(origin.win) end
    local function retire()
      if alive(panel) then pcall(api.nvim_win_close, win, true) end
      if api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
    end
    retire()
    if api.nvim_buf_is_valid(buf) then vim.schedule(retire) end
  end
  panel.close = close
  sessions[origin.tab] = panel
  handle = host.attach_panel({ version = 1, id = 'task-workspace', label = 'Task', tab = panel.tab,
    win = win, buf = buf, origin = origin, close = close })
  if not handle then close(); vim.notify('Task workspace unavailable'); return end
  local function from_source(fn)
    api.nvim_set_current_win(origin.win)
    if source() and api.nvim_get_current_win() == origin.win then fn() end
  end
  local function jump(item, destination)
    from_source(function()
      if destination then
        for _, entry in ipairs(host.module_actions('task', origin.win)) do
          if entry.task_owner == item.project and entry.task_entry == destination and entry.enabled then
            entry.action()
            return
          end
        end
      end
      for _, entry in ipairs(host.module_actions('activity', origin.win)) do
        if entry.id == item.id and entry.project == item.project and entry.enabled then
          entry.action()
          return
        end
      end
      vim.notify('Action unavailable · reopen Task workspace')
    end)
  end
  local function paint(data, reset)
    if visit ~= data or not current() then return end
    local restart = reset or panel.reset
    local view = restart and { lnum = 1, topline = 1, col = 0 } or api.nvim_win_call(win, vim.fn.winsaveview)
    local previous_rows = not restart and panel.event_rows
    panel.event_rows = panel.inbox and {} or nil
    panel.reset = false
    revision = revision + 1
    local version = revision
    local info = data.git
    local simple = vim.g.tessera_task_navigation == true and host.native_panel_mobile() and not panel.inbox
    local lines = { ' ' .. vim.fn.strtrans(vim.fs.basename(root)),
      info and (' ' .. vim.fn.strtrans(info.branch) .. ' · ' .. info.head:sub(1, 8))
        or (data.read and ' Git status unavailable' or ' Reading Git status…') }
    local actions = { { id = 'back', label = 'Back', enabled = true, primary = true, run = function()
      if panel.inbox and not panel.direct then
        panel.inbox = false
        paint(data, true)
        if panel.saved then api.nvim_win_call(win, function() vim.fn.winrestview(panel.saved) end) end
      else close() end
    end },
      { id = 'refresh', label = 'Refresh', enabled = true, priority = 10, run = function() refresh() end } }
    local roles = { 'Heading', info and 'Muted' or data.read and 'Warning' or 'Info' }
    if simple then
      lines[1] = ' ↻ ' .. vim.fn.strtrans(vim.fs.basename(root))
      actions[2].first_row, actions[2].last_row, actions[2].row_only = 1, 2, true
    end
    local function row(label, detail, priority, run, detail_role)
      local first = #lines + 1
      lines[first], lines[first + 1] = ' › ' .. label, '   ' .. detail
      roles[first], roles[first + 1] = 'Action', detail_role or 'Muted'
      actions[#actions+1] = { id = 'row-' .. first, label = label, enabled = true, priority = priority,
        first_row = first, last_row = first + 1, row_only = simple, run = function()
          if not current() or api.nvim_get_current_win() ~= win or revision ~= version or visit ~= data then return end
          if not source() then vim.notify('Project changed · reopen Task workspace'); return end
          run()
        end }
    end
    local function working()
      if host.can_show_changes(origin) then host.panel_changes(origin, root, 'working')
      else from_source(desktop_changes) end
    end
    local function prepare() host.prepare_commit(root) end
    local function publish() from_source(function() require('git_publish').open(host, repository) end) end
    local function next_step()
      if info and info.conflicts > 0 then return 'Inspect conflicts', working, info.conflicts .. ' conflicts' end
      for _, item in ipairs(modules) do
        local attention = data.attention[item.project]
        if attention then
          return attention, function() jump(item, data.destinations[item.project]) end, item.label
        end
      end
      if not info then return 'Refresh status', refresh, data.read and 'Git unavailable' or 'Reading Git…' end
      if info.working > 0 then return 'Review changes', working, info.working .. ' tracked edits' end
      if info.staged > 0 or info.untracked > 0 then
        return 'Prepare commit', prepare, ('%d staged · %d new'):format(info.staged, info.untracked)
      end
      if (info.ahead or 0) > 0 or (info.behind or 0) > 0 then
        return 'Check branch status', publish, changes.branch_status(info)
      end
      return 'Refresh status', refresh, 'No changes on disk'
    end
    local events, unread = notifications.list(root)
    local function contributions(after_changes)
      for _, item in ipairs(modules) do
        if (item.alongside == 'diff') == after_changes then
          local status = data[item.project]
          row(item.label, status or 'Open for details', after_changes and 25 or 15, function() jump(item) end)
        end
      end
    end
    if panel.inbox then
      lines[2] = (' %s · %d unread'):format(panel.unread_only and 'Unread only' or 'Notifications', unread)
      roles[2] = unread > 0 and 'Info' or 'Muted'
      if panel.unread_only or #events > 0 then
        actions[#actions+1] = { id = 'filter', label = panel.unread_only and 'Show all' or 'Unread',
          enabled = true, priority = 30, run = function()
            if not current() or visit ~= data or revision ~= version or not panel.inbox or not source() then return end
            panel.unread_only = not panel.unread_only
            paint(data, true)
          end }
      end
      if panel.unread_only and unread == 0 then
        lines[3] = ' All caught up. Tap Show all for history.'
      elseif #events == 0 then lines[3] = ' No notifications in this session.' end
      if unread > 0 then
        row('Mark all read', 'Only this worktree', 20, function() notifications.mark(root, events) end)
      end
      if panel.unread_only then
        events = vim.tbl_filter(function(event) return not event.read end, events)
      end
      for _, event in ipairs(events) do
        local target
        for _, item in ipairs(modules) do if item.id == event.target then target = item end end
        local label = target and target.label or event.target == 'publish' and 'Publish' or 'Unavailable'
        panel.event_rows[event] = #lines + 1
        row((event.read and '' or '● ') .. event.time .. ' · ' .. label, event.label, -5, function()
          notifications.mark(root, { event })
          if target then
            local destination = event.state == 'blocked' and data.destinations[target.project]
            jump(target, destination == 'reply' and destination or nil)
          elseif event.target == 'publish' then publish()
          else vim.notify('Module unavailable for this project') end
        end, event_roles[event.state] or (event.read and 'Muted' or 'Info'))
        actions[#actions].row_only = true
      end
      -- Match event identity, including when the last unread marker removes
      -- the two-line "Mark all read" control above the list.
      for _, key in ipairs({ 'lnum', 'topline' }) do
        for event, first in pairs(previous_rows or {}) do
          local offset = view[key] - first
          if panel.event_rows[event] and (offset == 0 or offset == 1) then
            view[key] = panel.event_rows[event] + offset
            break
          end
        end
        view[key] = math.min(view[key], #lines)
      end
      view.topline = math.min(view.topline, view.lnum)
    else
      local hint, next_action, reason = next_step()
      if simple and next_action == refresh then
        lines[#lines+1] = ' ' .. reason
        roles[#lines] = 'Muted'
      else
        row(hint, 'Next · ' .. reason, 40, next_action)
        roles[#lines - 1] = 'Active'
      end
      row('Switch task', 'Open worktrees', 6, function()
        from_source(function() host.switch_tasks(function()
          if source() then api.nvim_set_current_win(win) end
        end) end)
      end)
      row('Notifications', unread .. ' unread', 18, function()
        panel.saved = api.nvim_win_call(win, vim.fn.winsaveview)
        panel.inbox = true
        paint(data, true)
      end, unread > 0 and 'Info' or 'Muted')
      contributions(false)
      if not simple or next_action ~= working then
        row('Changes', info and ('%d tracked edits'):format(info.working) or 'Working tree', 30, working)
      end
      contributions(true)
      local rex = require('rex_workspace')
      if simple then
        row(panel.tools and 'Hide tools' or 'More tools', rex.available() and 'Commit, publish and Rex' or 'Commit and publish',
          4, function()
            panel.tools = not panel.tools
            paint(data)
            if panel.tools then api.nvim_win_set_cursor(win, { api.nvim_buf_line_count(buf), 0 }) end
          end)
      end
      local tools = not simple or panel.tools
      if tools and (not simple or next_action ~= prepare) then
        row('Prepare commit', info and ('%d staged · %d new · %d conflicts'):format(info.staged, info.untracked, info.conflicts)
          or 'Inspect staging', 8, prepare)
      end
      if tools and (not simple or next_action ~= publish) then
        row('Publish', info and changes.branch_status(info) or 'Branch, PR and CI', 5, publish)
      end
      if tools and rex.available() then
        local function switch(role)
          return function()
            rex.open(host, root, role, function()
              return current() and api.nvim_get_current_win() == win and visit == data and not panel.inbox and source()
            end)
          end
        end
        lines[#lines+1] = ' Rex'
        roles[#lines] = 'Heading'
        row('Prepare tabs', 'Keep editor in focus', 4, switch('prepare'))
        row('Agent terminal', 'Open or resume shell', 12, switch('agent'))
        row('Logs', rex.log_detail(root), 11, switch('logs'))
      end
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modified, vim.bo[buf].modifiable = false, false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local themed = require('presentation').enabled()
    for index, role in ipairs(roles) do
      api.nvim_buf_set_extmark(buf, ns, index - 1, 0, { end_col = #lines[index],
        hl_group = themed and 'TesseraUI' .. role or fallback[role] })
    end
    if not handle:update({ revision = revision, actions = actions }) then close(); return end
    api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
  end
  refresh = function()
    if not current() then return end
    if not source() then vim.notify('Project changed · reopen Task workspace'); return end
    local data = { attention = {}, destinations = {}, summary = notifications.summary(root) }
    visit = data
    local function valid() return visit == data and current() and source() end
    local function update()
      if data.pending then return end
      data.pending = true
      vim.schedule(function()
        data.pending = false
        if valid() then paint(data) end
      end)
    end
    registry.project_status(root, true, function(key, label, _, detail, attention, destination)
      if not valid() then return end
      data[key] = detail and (label .. ' · ' .. detail) or label
      data.attention[key] = attention
      data.destinations[key] = destination
      update()
    end, 'task')
    changes.project_summary(root, function(info)
      if valid() then data.git, data.read = info, true; update() end
    end, valid)
    update()
  end
  api.nvim_create_autocmd('BufWipeout', { buffer = buf, group = group, callback = dispose })
  unsubscribe = notifications.watch(function(changed)
    if changed == root and visit and current() and source() then
      if not panel.inbox and notifications.summary(root) ~= visit.summary then refresh()
      else paint(visit) end
    end
  end)
  api.nvim_create_autocmd('TabLeave', { group = group, callback = function()
    if current() then visit = nil end
  end })
  api.nvim_create_autocmd('TabEnter', { group = group, callback = function()
    if current() then vim.schedule(refresh) end
  end })
  refresh()
end

return M
