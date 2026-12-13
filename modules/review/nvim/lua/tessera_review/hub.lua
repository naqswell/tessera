-- Worktree summary. All reads start with an explicit open or Refresh.
-- Existing readers own comments, decisions, iteration history and delivery.
local api = vim.api
local runtime = require('tessera_review.runtime')
local host = require('tessera_review.host')
local M = {}

-- Changes can originate in another tab (for example Changes → Send).
-- Invalidate only matching summaries; a return never repeats a mutation.
function M.changed(root)
  for reader in pairs(require('tessera_review.panel').readers) do
    if reader.kind == 'review-hub' and reader.source.root == root and reader:valid() then
      reader.summary_dirty = true
    end
  end
end

-- A native decision can arrive after navigation. Never reopen a reader or
-- replace a dialog. Inactive hubs pick up the result on their next paint.
function M.browser_completed(root)
  for reader in pairs(require('tessera_review.panel').readers) do
    if reader.kind == 'review-hub' and reader:valid() and reader.source.root == root
      and api.nvim_get_current_win() == reader.win and reader.repaint_result then
      reader.repaint_result()
    end
  end
end

local function object(value) return type(value) == 'table' and value or nil end
local function text(value) return vim.fn.strtrans(tostring(value)) end
local function turn_summary(turn)
  if not turn then return 'No captured iteration' end
  local files, plus, minus = object(turn.files) or {}, 0, 0
  for _, file in ipairs(files) do
    if object(file) then
      plus = plus + (tonumber(file.additions) or 0)
      minus = minus + (tonumber(file.deletions) or 0)
    end
  end
  return ('%s · %d %s  +%d −%d'):format(text(turn.status or 'Unknown'), #files,
    #files == 1 and 'file' or 'files', plus, minus)
end

function M.open(origin)
  local registration = require('tessera_review.registration')
  local notes, turns = registration.notes, registration.turn
  local root = origin.root
  if not root or not (notes or turns) then return end
  local layout = host.api()
  local reader, pending, refresh, cached, return_event
  local checking, hub_view
  local function child()
    return { root = root, tab = reader.tab, win = reader.win, buf = reader.buf,
      name = '', cwd = root, from_hub = true, identity = reader:guard(),
      update_hub = function(key, data)
        if reader:valid() and cached and data.worktree == root and data.version == 1 then cached[key] = data end
      end }
  end
  local function close()
    if not checking then reader:close(); return end
    checking = false
    refresh()
  end
  local function actions()
    return { { id = 'back', label = 'Back', primary = true, run = close },
      { id = 'refresh', label = 'Refresh', run = function() refresh() end } }
  end
  local function paint(data)
    cached = data
    local lines, controls = {}, actions()
    local simple = vim.g.tessera_task_navigation == true and layout and layout.native_panel_mobile
      and layout.native_panel_mobile()
    if checking then
      lines = { '', '' }
      local function changes(mode)
        if not reader:origin_valid() or not layout.panel_changes(origin, root, mode) then
          vim.notify('Open Review from the project to switch Git views')
        end
      end
      local routes = {
        prepare = function() layout.prepare_commit(root) end,
        staged = function() changes('staged') end,
        working = function() changes('working') end,
        checks = function() require('tessera_review.checks').open(reader, child()) end,
        drafts = function()
          local source = child()
          require('tessera_review.review_notes').list(source, nil, source.identity)
        end,
      }
      local unavailable_diff = false
      local function add(id, label, detail, active)
        local first = #lines + 1
        local run = active and routes[id]
        if id == 'working' or id == 'staged' then
          if run and (not layout.panel_changes or not layout.can_panel_diff
            or not reader:origin_valid() or not layout.can_panel_diff(origin, id)) then
            run, unavailable_diff = nil, true
          end
        end
        lines[first] = (run and ' › ' or '   ') .. label
        lines[first + 1] = '   ' .. detail
        if run then
          controls[#controls + 1] = { id = id, label = id == 'prepare' and 'Prepare' or label,
            first_row = first, last_row = first + 1, row_only = simple,
            priority = id == 'prepare' and 25 or id == 'staged' and 20 or -1, run = run }
        end
      end
      local title, detail = require('tessera_review.commit_check').lines(data, turns, add)
      lines[1], lines[2] = ' ' .. title, ' ' .. detail
      if layout.prepare_commit then
        add('prepare', 'Prepare commit', 'Stage files and preview', true)
      end
      if unavailable_diff then lines[#lines + 1] = ' Open Changes from the project to switch views.' end
      lines[#lines + 1] = ' Only staged edits are included.'
      lines[#lines + 1] = ' Snapshot · refresh after edits.'
      lines[#lines + 1] = ' Tests were not run by this check.'
      lines[#lines + 1] = ' Project: ' .. text(root)
      reader:set(lines, controls, false)
      return
    end
    -- Keep touch order independent of the priority used by compact chrome.
    local rows = {}
    local function row(id, label, detail, priority, run)
      rows[id] = { id = id, label = label, detail = detail, priority = priority, run = run }
    end
    local function group(title, ids)
      local first = true
      for _, id in ipairs(ids) do
        local item = rows[id]
        if item then
          if first and title then lines[#lines + 1] = ' ' .. title end
          first = false
          item.first_row = #lines + 1
          item.row_only = simple
          lines[#lines + 1] = ' › ' .. item.label
          lines[#lines + 1] = '   ' .. item.detail
          item.last_row = #lines
          item.detail = nil
          controls[#controls + 1] = item
        end
      end
    end
    local turn_data, drafts = data.turn, data.notes
    local latest = turn_data and (object(turn_data.current) or object(turn_data.latest))
    local recipient = drafts and object(drafts.recipient)
    recipient = recipient and (object(recipient.to) or recipient)
    if recipient and (type(recipient.host) ~= 'string' or type(recipient.session) ~= 'string') then recipient = nil end
    lines[1] = ' Project: ' .. text(vim.fs.basename(root))
    if notes then
      local agent = recipient and (text(recipient.host) .. ' · ' .. text(recipient.session))
        or (drafts and 'No assigned agent' or 'Assignment unavailable')
      local kit = require('tessera_review.presentation').kit
      if kit and recipient then
        agent = kit.fit(agent, math.max(1, api.nvim_win_get_width(reader.win) - 5))
      end
      if runtime.capabilities.agent and drafts and #drafts.pending == 0 then
        row('recipient', recipient and 'Change agent…' or 'Choose agent…', agent, 2, function()
          require('tessera_review').choose_agent(root, reader:guard(), function(ok)
            if ok then refresh() end
          end)
        end)
      else
        lines[#lines + 1] = ' Agent: ' .. agent
      end
    end
    if runtime.capabilities.inbox then
      row('inbox', 'Inbox', 'Open native discussions', 2, function()
        require('tessera_review').open_inbox(child())
      end)
    end
    if registration.browser == 'plannotator' then
      local browser = require('tessera_review.browser_review')
      local exact = origin.comparison or origin.diff_context or origin.browser_error
      row('browser', 'Review in browser', exact and 'Original comparison' or 'Choose comparison', 9, function()
        local plugin = require('tessera_review')
        if not exact then plugin.choose_comparison(child()); return end
        local source = require('tessera_review.source')
        local guard = reader:guard()
        local frozen = vim.deepcopy(origin)
        frozen.identity = function()
          return guard() and reader:origin_valid() and source.live(origin)
            and (not origin.diff_context or origin.comparison ~= nil or source.diff_matches(origin))
        end
        if not frozen.identity() then vim.notify('Comparison expired; reopen Changes'); return end
        plugin.open(frozen)
      end)
      local result = browser.results[root]
      if result then
        row('browser-result', 'Browser result', result.status, 1, function() browser.show_result(child()) end)
      end
    end
    if turns then
      row('turn', 'Last Turn', turn_data and turn_summary(latest) or 'Capture unavailable', 20, function()
        local source = child()
        require('tessera_review.last_turn').open_latest(source, source.identity)
      end)
      if runtime.capabilities.turn_compare then
        local count = 0
        for _, turn in ipairs(turn_data and turn_data.iterations or {}) do
          if type(turn.snapshot) == 'string' and turn.snapshot ~= '' then count = count + 1 end
        end
        row('history', 'Turn history', count >= 2 and (count .. ' completed · Compare…') or 'Browse saved turns', 6,
          function() require('tessera_review.history').open(child(), turn_data) end)
      end
    end
    if layout and layout.panel_changes and layout.can_show_changes and reader:origin_valid()
      and layout.can_show_changes(origin) then
      local index = data.index
      local detail = 'Open tracked edits'
      if index and #index.files == 0 then detail = 'No unstaged edits'
      elseif index then
        local unit = #index.files == 1 and 'file' or 'files'
        local total = notes and ('%d/%d %s viewed'):format(require('tessera_review.viewed').count(index), #index.files, unit)
          or ('%d %s'):format(#index.files, unit)
        detail = ('%s  +%d −%d'):format(total, index.plus, index.minus)
      end
      row('changes', 'Changes', detail, 5, function()
        if not layout.panel_changes(origin, root) then vim.notify('Original workspace unavailable') end
      end)
    end
    if notes then
      local editor = require('tessera_review.review_notes')
      local form = editor.open_form(root)
      if form then
        row('resume-note', 'Resume note', vim.fn.strtrans(vim.fs.basename(form.context.path))
          .. ' · L' .. form.context.line_start, 26, function() editor.resume(form, root) end)
      end
      local count, selected = 0, 0
      for _, draft in ipairs(drafts and drafts.drafts or {}) do
        if object(draft) and draft.status == 'draft' then
          count = count + 1
          if draft.selected then selected = selected + 1 end
        end
      end
      local function open_drafts()
        local source = child()
        require('tessera_review.review_notes').list(source, nil, source.identity)
      end
      local pending_delivery = drafts and #drafts.pending > 0
      local detail = drafts and ('%d saved · %d selected'):format(count, selected) or 'Drafts unavailable'
      if pending_delivery then detail = 'Delivery pending · inspect' end
      row('drafts', 'Drafts', detail, (pending_delivery or count > 0) and 25 or 4, open_drafts)
      local unresolved = 0
      if runtime.capabilities.note_checks then
        local fixed, open, waiting = 0, 0, 0
        for _, item in ipairs(data.checks and data.checks.items or {}) do
          if not object(item) then waiting = waiting + 1
          elseif item.decision == 'fixed' then fixed = fixed + 1
          elseif item.decision == 'open' then open = open + 1
          else waiting = waiting + 1 end
        end
        unresolved = open
        local summary = fixed > 0 and waiting + open == 0 and ('All fixed · %d/%d'):format(fixed, fixed)
          or ('%d to check · %d open · %d fixed'):format(waiting, open, fixed)
        row('checks', 'Check fixes', data.checks and summary
          or 'Checks unavailable', waiting + open > 0 and 22 or 3, function()
          require('tessera_review.checks').open(reader, child())
        end)
      end
      if layout and layout.commit_summary then
        row('commit-check', 'Commit check', 'Staged files and review status', 8, function()
          hub_view = api.nvim_win_call(reader.win, vim.fn.winsaveview)
          checking = true
          refresh()
        end)
      end
      if unresolved > 0 and drafts and #drafts.pending == 0 and runtime.capabilities.note_followup then
        if recipient then
          row('followup', ('Resend %d open…'):format(unresolved), 'Preview before sending', 13, function()
            require('tessera_review.followup').open(child(), function() M.changed(root) end)
          end)
        elseif selected == 0 and not rows.recipient then
          row('assign', 'Choose agent…', 'Assign in Drafts to resend', 13, open_drafts)
        end
      end
      if selected > 0 and #drafts.pending == 0 and (recipient or not rows.recipient) then
        row('send', recipient and ('Review & send %d…'):format(selected) or 'Choose agent…',
          'Confirm in Drafts', 12, open_drafts)
      end
    end
    if turns and not runtime.capabilities.turn_compare then
      row('history', 'Turn history', 'Browse saved turns', 6,
        function() require('tessera_review.last_turn').history(child()) end)
    end
    if simple then
      group(nil, { 'resume-note', 'changes', 'drafts', 'recipient', 'send', 'checks', 'followup', 'assign', 'commit-check' })
      group('Iterations', { 'turn', 'history' })
      group('Plannotator', { 'browser-result', 'browser', 'inbox' })
    else
      group(nil, { 'resume-note', 'recipient', 'changes', 'drafts', 'send', 'checks', 'followup', 'assign' })
      group('Plannotator', { 'browser', 'browser-result', 'inbox' })
      group('Iterations', { 'turn', 'history' })
      group('Git', { 'commit-check' })
    end
    reader:set(lines, controls, false)
    if hub_view and reader:valid() then
      api.nvim_win_call(reader.win, function() vim.fn.winrestview(hub_view) end)
      hub_view = nil
    end
  end
  refresh = function()
    reader.summary_dirty = false
    local ticket, data, queue = {}, {}, {}
    pending = ticket
    if checking or hub_view then
      reader:set({ checking and ' Checking commit readiness…' or ' Reading review status…' }, actions(), false)
    end
    local guard = reader:guard(nil, true)
    local function current() return pending == ticket and guard() end
    local function step()
      if not current() then return end
      local job = table.remove(queue, 1)
      if not job then
        if checking then
          layout.commit_summary(root, runtime.guard(function(info)
            if current() then data.git = info; paint(data) end
          end), current)
          return
        end
        data.index = layout and layout.change_index and layout.change_index(origin.win, origin.buf)
        if not origin.comparison and layout and layout.working_summary and layout.can_show_changes
          and layout.can_show_changes(origin) then
          layout.working_summary(root, runtime.guard(function(index)
            if current() then data.index = index; paint(data) end
          end))
        else paint(data) end
        return
      end
      runtime.call(job[1], job[2], root, nil, function(rc, value)
        if not current() then return end
        if rc == 0 and value and value.version == 1 and value.worktree == root
          and type(value[job[4]]) == 'table' and vim.islist(value[job[4]])
          and vim.iter(value[job[4]]):all(function(item) return type(item) == 'table' end)
          and (job[3] ~= 'notes' or type(value.pending) == 'table') then
          data[job[3]] = value
        end
        step()
      end)
    end
    runtime.probe(function(caps)
      if not current() then return end
      if notes and caps.notes then
        queue[#queue + 1] = { 'notes', { 'note', 'list', '--json' }, 'notes', 'drafts' }
        if caps.note_checks then queue[#queue + 1] = { 'note_checks', { 'note', 'checks' }, 'checks', 'items' } end
      end
      if turns and caps.turn then queue[#queue + 1] = { 'turn', { 'turn', 'current', '--json' }, 'turn', 'iterations' } end
      step()
    end)
  end
  reader = require('tessera_review.panel').open({ id = 'review-hub', label = 'Review',
    source = origin, origin = origin, lines = { 'Reading review status…' }, actions = actions(),
    on_close = function() if return_event then api.nvim_del_autocmd(return_event) end end })
  if not reader then return end
  reader.repaint_result = function()
    if cached and not checking and not reader.menu_pending and not reader.pressed
      and not reader.transferring then
      if reader.summary_dirty then refresh() else paint(cached) end
    end
  end
  return_event = api.nvim_create_autocmd('TabEnter', { callback = function()
    if reader:valid() and api.nvim_get_current_tabpage() == reader.tab then
      vim.schedule(function()
        if reader:valid() and api.nvim_get_current_tabpage() == reader.tab then
          if checking or reader.summary_dirty or not cached then refresh() else paint(cached) end
        end
      end)
    end
  end })
  refresh()
end

return M
