-- Optional host module. The host owns chrome, pointer admission and dialogs.
local M, api = {}, vim.api
local owner, plugin, current = {}, nil, nil
local ns = api.nvim_create_namespace('TesseraAgent')
local states = { running = 'Working', stopping = 'Finishing', completed = 'Turn completed',
  failed = 'Turn failed', incomplete = 'Incomplete turn', interrupted = 'Interrupted' }
local function text(v) return type(v) == 'string' and vim.fn.strtrans(v) or '' end
local function target(t)
  return type(t) == 'table' and type(t.host) == 'string' and t.host ~= '' and not t.host:find('%c')
    and type(t.session) == 'string' and t.session ~= '' and not t.session:find('%c')
end
local function matches(t, to)
  return to and type(t) == 'table' and (t.host or t.harness) == to.host and t.session == to.session
end
local function file_count(n)
  return n .. (n == 1 and ' file' or ' files')
end
local function turn_detail(turn)
  if not turn or type(turn.files) ~= 'table' then return end
  local plus, minus = 0, 0
  for _, file in ipairs(turn.files) do
    if type(file) ~= 'table' or type(file.additions) ~= 'number' or type(file.deletions) ~= 'number' then
      return file_count(#turn.files)
    end
    plus, minus = plus + file.additions, minus + file.deletions
  end
  return file_count(#turn.files) .. '  +' .. plus .. ' −' .. minus
end

-- Fit the teaser only. The reader and outgoing packet keep the original text.
local function teaser(value, cells)
  local flat = text(value:gsub('%s+', ' '))
  local ok, kit = pcall(require, 'tessera_nvim_presentation')
  if ok and kit.api_version == 1 and type(kit.fit) == 'function' then
    local fitted, result = pcall(kit.fit, vim.fn.strcharpart(flat, 0, 512), math.max(1, cells))
    if fitted then return result end
  end
  return flat
end
local function alive(s)
  return s and api.nvim_win_is_valid(s.win) and api.nvim_win_get_tabpage(s.win) == s.tab
    and api.nvim_win_get_buf(s.win) == s.buf
end
local function focused(s)
  return current == s and alive(s) and api.nvim_get_current_tabpage() == s.tab
end
local function close(s)
  if current ~= s then return end
  current = nil
  if s.handle then s.handle:detach() end
  if alive(s.origin) and api.nvim_get_current_tabpage() == s.tab then api.nvim_set_current_win(s.origin.win) end
  local function retire()
    if alive(s) then pcall(api.nvim_win_close, s.win, true) end
    if api.nvim_buf_is_valid(s.buf) then pcall(api.nvim_buf_delete, s.buf, { force = true }) end
  end
  retire()
  if api.nvim_buf_is_valid(s.buf) then vim.schedule(retire) end
end
local function project(c)
  if c.buftype ~= '' and c.buftype ~= 'terminal' then return end
  if c.buftype == '' and c.name:match('^%a[%w+.-]*://') then return end
  local path = c.buftype == '' and c.name ~= '' and c.name or c.cwd
  local root = vim.fs.root(path, '.git')
  return root and vim.uv.fs_realpath(root)
end

local function stop_observing(p, root)
  if p.observed[root] and p.on_event then pcall(p.on_event, root, '', 'idle') end
  if p.waiting[root] and p.on_event then pcall(p.on_event, root, '', 'clear') end
  p.waiting[root], p.observed[root] = nil, nil
end

local function assignment(p, root, data)
  if not data then return 'Status unavailable', nil, nil, '?' end
  local to = target(data.assigned) and data.assigned or nil
  if not to then
    stop_observing(p, root)
    return 'No assigned agent', nil, nil, 'None'
  end
  local status, short, turn = 'No captured turn', 'Assigned', nil
  for _, t in ipairs(type(data.iterations) == 'table' and data.iterations or {}) do
    if matches(t, to) then
      turn = t
      status = states[t.status] or status
      short = ({ completed = 'Done', failed = 'Failed', running = 'Working', stopping = 'Stopping',
        interrupted = 'Stopped', incomplete = 'Partial' })[t.status] or short
      break
    end
  end
  local message = matches(data.last_message, to) and data.last_message.body
  local earlier = turn and turn.id and message and data.last_message.turn ~= turn.id
  if p.activity then
    local ok, live = pcall(p.activity, root, vim.deepcopy(to))
    if ok and matches(live, to) and live.worktree == root then
      if live.status == 'waiting' then status, short = 'Waiting for reply', 'Waiting' end
      if type(live.message) == 'string' then message, earlier = live.message, false end
    end
  end
  local key = vim.json.encode({ root, to.host, to.session })
  if p.waiting[root] and (short ~= 'Waiting' or p.waiting[root] ~= key) then
    if p.on_event then pcall(p.on_event, root, '', 'clear') end
    p.waiting[root] = nil
  end
  if short == 'Waiting' and p.waiting[root] ~= key then
    if p.on_event then pcall(p.on_event, root, 'Waiting for reply', 'blocked') end
    p.waiting[root] = key
  end
  local watching = p.observed[root]
  if watching and (watching.key ~= key or not turn or watching.id ~= turn.id) then
    if p.on_event then pcall(p.on_event, root, '', 'idle') end
    p.observed[root], watching = nil, nil
  end
  if watching and turn.status ~= 'running' and turn.status ~= 'stopping' then
    p.observed[root] = nil
    if p.on_event then
      pcall(p.on_event, root, states[turn.status] or 'Turn ended',
        turn.status == 'completed' and 'done' or 'error', key .. ':' .. turn.id)
      pcall(p.on_event, root, '', 'idle')
    end
    vim.notify(text(vim.fs.basename(root)) .. ' · ' .. (states[turn.status] or 'Turn ended'))
  elseif not watching and turn and turn.id and (turn.status == 'running' or turn.status == 'stopping') then
    local watch = { key = key, id = turn.id }
    p.observed[root] = watch
    if p.on_event then pcall(p.on_event, root, '', 'working') end
    local function check()
      if plugin ~= p or p.observed[root] ~= watch then return end
      p.runtime.read(root, function(next_data)
        if plugin ~= p or p.observed[root] ~= watch then return end
        if not next_data or not matches(next_data.assigned, to) then stop_observing(p, root); return end
        assignment(p, root, next_data)
        if p.observed[root] == watch then vim.defer_fn(check, 10000) end
      end)
    end
    vim.defer_fn(check, 10000)
  end
  return status, to, message, short, turn, earlier
end

local function open(p, origin, intent)
  local root = project(origin)
  if not root then vim.notify('Agent needs a Git worktree'); return end
  if current then
    if alive(current) and current.root == root then
      local retained = current
      api.nvim_set_current_win(retained.win)
      if intent and retained.route then retained.route(intent) end
      return
    end
    close(current)
  end
  if plugin ~= p or not p.host.context_valid(origin) then return end
  local host = p.host
  local s = { buf = api.nvim_create_buf(false, true), origin = origin, root = root, revision = 0, epoch = 0 }
  vim.cmd('tab sbuffer ' .. s.buf)
  s.tab, s.win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
  current = s
  vim.bo[s.buf].bufhidden = 'wipe'
  vim.bo[s.buf].filetype = 'tessera-agent'
  vim.b[s.buf].tessera_panel = true
  vim.wo[s.win].wrap = true
  -- Word wrapping changes strdisplaywidth() for long strings, including
  -- the kit's leading-combining-mark check. Measure cards in plain cells.
  vim.wo[s.win].linebreak = false
  local function quit() close(s) end
  s.handle = host.attach_panel({ version = 1, id = 'agent', label = 'Agent', tab = s.tab,
    win = s.win, buf = s.buf, origin = { tab = origin.tab, win = origin.win, buf = origin.buf }, close = quit })
  if not s.handle then quit(); return end
  api.nvim_create_autocmd('BufWipeout', { buffer = s.buf, once = true, callback = function()
    if current == s then current = nil; s.handle:detach() end
    if s.leave then api.nvim_del_autocmd(s.leave) end
  end })
  s.leave = api.nvim_create_autocmd('TabLeave', { callback = function()
    if focused(s) then s.epoch = s.epoch + 1 end
  end })
  local function workspace()
    if not alive(origin) then return false end
    local context = host.capture_context(origin.win)
    return context and context.win == origin.win and context.buf == origin.buf and project(context) == root
  end
  local function jump(id)
    if not workspace() then return end
    quit()
    if not alive(origin) or api.nvim_get_current_win() ~= origin.win or not workspace() then return end
    if id == 'terminal' then
      if vim.bo[origin.buf].buftype ~= 'terminal' then p.terminal() end
      return
    end
    for _, entry in ipairs(host.module_actions('activity', origin.win)) do
      if entry.id == id and entry.enabled then entry.action(); return end
    end
    vim.notify('Action unavailable for this source')
  end
  local status_roles = { Waiting = 'Warning', Working = 'Busy', Stopping = 'Busy', Done = 'Success',
    Failed = 'Error', Partial = 'Warning', Stopped = 'Warning', ['?'] = 'Error' }
  local function paint(lines, actions, back, view, status_key)
    if not focused(s) then return end
    s.route, s.refit = nil, nil
    s.revision = s.revision + 1
    local revision = s.revision
    actions[#actions+1] = { id = 'back', label = 'Back', primary = true, run = back or quit }
    vim.bo[s.buf].modifiable = true
    api.nvim_buf_set_lines(s.buf, 0, -1, false, lines)
    vim.bo[s.buf].modifiable = false
    api.nvim_buf_clear_namespace(s.buf, ns, 0, -1)
    local function highlight(row, role)
      api.nvim_buf_set_extmark(s.buf, ns, row - 1, 0, {
        end_col = #lines[row], hl_group = 'TesseraUI' .. role })
    end
    for _, a in ipairs(actions) do
      local fn = a.run
      a.enabled = true
      a.run = function()
        if focused(s) and revision == s.revision and api.nvim_get_current_win() == s.win then fn() end
      end
      if a.first_row then
        a.row_only = vim.g.tessera_task_navigation == true and host.native_panel_mobile
          and host.native_panel_mobile() or false
        local role = 'Action'
        if a.id == 'refresh' then role = status_roles[status_key] or 'Heading'
        elseif (a.id == 'message' and status_key == 'Waiting') or (a.id == 'assign' and status_key == 'None')
          or (a.id == 'review' and status_key == 'Done') then role = 'Active' end
        highlight(a.first_row, role)
        for line = a.first_row + 1, a.last_row do highlight(line, 'Muted') end
      end
    end
    if view then vim.fn.winrestview(view) else api.nvim_win_set_cursor(s.win, { 1, 0 }) end
    if not s.handle:update({ revision = revision, actions = actions }) then quit() end
  end
  local refresh, dashboard, preview, write
  local function draft_key(to) return vim.json.encode({root, to.host, to.session}) end
  local function compose(to, return_to)
    local key, revision, epoch = draft_key(to), s.revision, s.epoch
    local draft = p.drafts[key]
    if draft and (draft.sent or draft.plan) then preview(draft, return_to); return end
    host.touch_input({ prompt = 'Message · ' .. to.host, default = draft and draft.body or '', submit = 'Preview' },
      function(body)
        if not focused(s) or revision ~= s.revision or epoch ~= s.epoch or not body or not body:find('%S') then return end
        if #body > 16384 or body:find('%c') then vim.notify('Use one line up to 16 KiB'); return end
        local item = { body = body, to = to, worktree = root,
          key = vim.fn.sha256(tostring(vim.uv.hrtime()) .. ':' .. vim.fn.getpid() .. ':' .. key) }
        p.drafts[key] = item
        preview(item, return_to)
      end)
  end
  write = function(item)
    if item.busy or not workspace() or p.drafts[draft_key(item.to)] ~= item then return end
    if item.plan and not item.sent then
      local saved = require('tessera_agent.plan').read(root)
      if not saved or saved.digest ~= item.plan or p.plans[root] ~= item.result then
        vim.notify('Plan changed · discard this preview and review again')
        return
      end
    end
    local retry = item.sent
    item.busy, item.sent = true, true
    paint({ 'Sending to ' .. item.to.host .. '…', text(item.to.session) }, {
      { id = 'refresh', label = 'Refresh', run = function() refresh() end } })
    local revision, epoch = s.revision, s.epoch
    p.runtime.send({ worktree = root, to = item.to, key = item.key, body = item.body }, function(ok, conflict)
      item.busy = false
      if conflict then item.sent = retry end
      if ok then p.drafts[draft_key(item.to)] = nil end
      if not focused(s) or revision ~= s.revision or epoch ~= s.epoch then return end
      if ok then refresh('Accepted by Inbox')
      elseif conflict then
        refresh(conflict == 'recipient_changed' and 'Agent changed · send blocked' or 'Resolve earlier receipt first')
      else preview(item) end
    end)
  end
  preview = function(item, return_to)
    vim.wo[s.win].linebreak = true
    local lines = { item.busy and 'Sending…' or item.sent and 'Delivery not confirmed' or 'Preview · not sent',
      'To: ' .. item.to.host, text(item.to.session), 'Project: ' .. text(root), '', text(item.body) }
    local actions = {}
    if not item.busy then
      local submit = item.sent and 'Retry' or 'Send'
      local function confirm()
        local height = api.nvim_win_get_height(s.win)
        if api.nvim_win_text_height(s.win, {}).all <= height and vim.fn.line('w0') == 1 then
          write(item)
          return
        end
        local revision, epoch = s.revision, s.epoch
        host.touch_select({ 'Cancel', submit }, { touch = true, confirm = submit,
          prompt = table.concat(lines, ' · ') }, function(_, index)
          if index == 2 and focused(s) and revision == s.revision and epoch == s.epoch then write(item) end
        end)
      end
      if p.runtime.send then
        actions[1] = { id = 'send', label = submit, priority = 30, run = confirm }
      else
        lines[1] = 'Demo preview · delivery disabled'
      end
      if item.plan and not item.sent then
        actions[#actions+1] = { id = 'cancel', label = 'Discard preview', priority = 20, run = function()
          if p.drafts[draft_key(item.to)] == item then p.drafts[draft_key(item.to)] = nil end
          refresh()
        end }
      elseif not item.sent then
        actions[#actions+1] = { id = 'edit', label = 'Edit', priority = 20, run = function() compose(item.to, return_to) end }
        actions[#actions+1] = { id = 'discard', label = 'Discard', run = function()
          local revision, epoch = s.revision, s.epoch
          host.touch_select({ 'Keep', 'Discard' }, { prompt = 'Discard unsent message?', confirm = 'Discard', touch = true },
            function(_, index)
              local key = draft_key(item.to)
              if index ~= 2 or not focused(s) or revision ~= s.revision or epoch ~= s.epoch
                or not workspace() or p.drafts[key] ~= item or item.sent or item.busy then return end
              p.drafts[key] = nil
              if return_to then return_to() else refresh() end
            end)
        end }
      else lines[#lines+1] = 'Retry uses the same request.' end
    end
    paint(lines, actions, return_to or function() refresh() end)
  end
  local function show_plan(to, saved)
    local plans = require('tessera_agent.plan')
    local plan = plans.read(root)
    if not plan then vim.notify('Save a regular PLAN.md at the project root (up to 256 KiB)'); return end
    local result = p.plans[root]
    local same = result and result.digest == plan.digest and vim.deep_equal(result.to, to)
    local mobile = vim.g.tessera_task_navigation == true and host.native_panel_mobile and host.native_panel_mobile()
    local draft = to and p.drafts[draft_key(to)]
    local lines = { 'PLAN.md · saved file', same and result.label or 'Not reviewed for this assignment' }
    if mobile then
      lines[#lines+1] = same and result.decision and 'Local decision · Actions to change'
        or 'A decision does not send a message.'
      if draft then lines[#lines+1] = 'Return to Agent to finish the existing draft.' end
    end
    if same and result.feedback then
      for _, line in ipairs(vim.split(result.feedback, '\n', { plain = true })) do lines[#lines+1] = text(line) end
    end
    lines[#lines+1] = ''
    for _, line in ipairs(plan.lines) do lines[#lines+1] = text(line) end
    local actions = { { id = 'refresh', label = 'Refresh', run = function() show_plan(to, saved) end } }
    if mobile and not (result and result.busy) and not (draft and draft.plan) then
      local function decide(approve)
        local revision, epoch = s.revision, s.epoch
        local function record(feedback)
          if not focused(s) or api.nvim_get_current_win() ~= s.win or not workspace()
            or s.revision ~= revision or s.epoch ~= epoch or p.plans[root] ~= result then return end
          local latest = plans.read(root)
          if not latest or latest.digest ~= plan.digest then vim.notify('Plan changed · refresh before deciding'); return end
          if not approve and (not feedback or not feedback:find('%S')) then return end
          if #feedback > 15000 or feedback:find('%c') then vim.notify('Use one line up to 15000 bytes'); return end
          local label = approve and 'Approved' or 'Changes requested'
          p.plans[root] = { digest = plan.digest, to = to, label = label,
            decision = approve and 'approve' or 'revise', feedback = feedback }
          if p.on_event then pcall(p.on_event, root, 'Plan · ' .. label, 'done') end
          show_plan(to, saved)
        end
        if approve then
          host.touch_select({ 'Back', 'Approve' }, { prompt = 'Approve saved PLAN.md locally? Nothing will be sent.',
            touch = true, confirm = 'Approve' }, function(_, index) if index == 2 then record('') end end)
        else
          host.touch_input({ prompt = 'What should change?', submit = 'Save', touch = true,
            default = same and result.decision == 'revise' and result.feedback:gsub('%c', ' ') or '' }, record)
        end
      end
      actions[#actions+1] = { id = 'approve', label = 'Approve', priority = 33,
        menu_only = same and result.decision ~= nil, run = function() decide(true) end }
      actions[#actions+1] = { id = 'revise', label = 'Request edits', priority = 32,
        menu_only = same and result.decision ~= nil, run = function() decide(false) end }
    end
    if p.browser and not (result and result.busy) and not (draft and draft.plan) then
      actions[#actions+1] = { id = 'gate', label = 'Review plan', priority = 30, menu_only = mobile, run = function()
        if not workspace() or (p.plans[root] or {}).busy then return end
        local pending = { busy = true, digest = plan.digest, to = to, label = 'Waiting for browser' }
        p.plans[root] = pending
        show_plan(to, saved)
        local revision, epoch = s.revision, s.epoch
        plans.review(p.browser, root, plan, function(outcome)
          if plugin ~= p or p.plans[root] ~= pending then return end
          outcome.digest, outcome.to = plan.digest, to
          p.plans[root] = outcome
          if p.on_event then
            pcall(p.on_event, root, 'Plan · ' .. outcome.label,
              (outcome.label:find('failed') or outcome.label:find('Cannot')) and 'error' or 'done')
          end
          if focused(s) and api.nvim_get_current_win() == s.win and revision == s.revision
            and epoch == s.epoch and workspace() then show_plan(to, saved)
          else vim.notify('Plan result · ' .. text(vim.fs.basename(root))) end
        end)
      end }
    end
    if same and result.decision and to and s.messages and not p.drafts[draft_key(to)] then
      actions[#actions+1] = { id = 'decision', label = 'Preview message', priority = 35, run = function()
        local key = draft_key(to)
        if p.drafts[key] or p.plans[root] ~= result or not workspace() then return end
        local latest = plans.read(root)
        if not latest or latest.digest ~= plan.digest then vim.notify('Plan changed · review again'); return end
        local body = ('Verify PLAN.md SHA-256 %s before acting. If different, stop. '):format(plan.digest)
          .. (result.decision == 'approve' and 'Implement the approved plan.' or 'Revise the plan only. Do not implement yet.')
          .. ' ' .. result.feedback:gsub('%c', ' ')
        if #body > 16384 then vim.notify('Feedback too long · use Message'); return end
        local item = { body = body, to = to, worktree = root, plan = plan.digest, result = result,
          key = vim.fn.sha256(tostring(vim.uv.hrtime()) .. ':' .. vim.fn.getpid() .. ':' .. key) }
        p.drafts[key] = item
        preview(item, function() show_plan(to, saved) end)
      end }
    end
    vim.wo[s.win].linebreak = true
    paint(lines, actions, function() dashboard(nil, saved) end)
  end
  dashboard = function(notice, view, cached)
    vim.wo[s.win].linebreak = false
    local data = s.data or {}
    local status, to, message, short, turn, earlier
    if cached then
      status, to, message, short, turn, earlier = unpack(cached, 1, 6)
    else
      status, to, message, short, turn, earlier = assignment(p, root, s.data)
    end
    p.summary = { root = root, status = status, short = short }
    local width = api.nvim_win_get_width(s.win)
    local simple = vim.g.tessera_task_navigation == true and host.native_panel_mobile and host.native_panel_mobile()
    local lines = { ' ↻ ' .. status .. (to and ' · ' .. text(to.host) or ''),
      '   ' .. (to and text(to.session) or text(vim.fs.basename(root))) }
    if notice then table.insert(lines, 1, notice) end
    local actions = { { id = 'refresh', label = 'Refresh', priority = 25,
      first_row = notice and 2 or 1, last_row = #lines, run = function() refresh() end } }
    local function row(id, label, detail, priority, fn, action_label)
      local first = #lines+1
      lines[first], lines[first+1] = ' › ' .. label, '   ' .. detail
      actions[#actions+1] = { id = id, label = action_label or label, first_row = first, last_row = first+1,
        priority = priority, run = fn }
    end
    local modules, snapshot = {}, host.module_snapshot()
    for i = 1, #snapshot do modules[snapshot[i].id] = true end
    local has_reply = type(message) == 'string' and message:find('%S')
    local reply_label = earlier and 'Earlier reply' or 'Last reply'
    local function message_action()
      local d = p.drafts[draft_key(to)]
      local label = d and d.sent and 'Request' or status == 'Waiting for reply' and 'Reply' or 'Message'
      local hint = d and (d.busy and 'Sending…' or d.sent and 'Check before retry' or 'Resume draft')
        or (p.runtime.send and 'Preview before sending' or 'Demo · preview only')
      return label, hint
    end
    local function reader(saved, position)
      vim.wo[s.win].linebreak = true
      local body = { reply_label, text(to.host) .. ' · ' .. text(to.session), '' }
      for _, line in ipairs(vim.split(message, '\n', { plain = true })) do body[#body+1] = text(line) end
      local buttons = {}
      if s.messages then
        local label, hint = message_action()
        buttons[1] = { id = 'message', label = label,
          run = function()
            local resume = vim.fn.winsaveview()
            compose(to, function() reader(saved, resume) end)
          end }
        if simple then
          body[#body+1] = ''
          buttons[1].first_row, buttons[1].last_row = #body+1, #body+2
          body[#body+1] = ' › ' .. label
          body[#body+1] = '   ' .. hint
        end
      end
      paint(body, buttons, function() dashboard(notice, saved) end, position)
    end
    if has_reply then
      local first_line = message:match('%S[^\r\n]*') or message
      local inline
      if simple and not earlier and #message <= 1024 then
        local parts, cells = {}, 0
        for _, line in ipairs(vim.split(message, '\n', { plain = true })) do
          local value = text(line)
          cells = cells + math.max(1, math.ceil(vim.fn.strdisplaywidth(value) / math.max(1, width-4)))
          if cells > 6 then break end
          parts[#parts+1] = value
        end
        if cells <= 6 then inline = parts end
      end
      if simple then lines[#lines+1] = '' end
      row('reply', simple and not inline and reply_label .. ' · Read full' or reply_label,
        inline and inline[1] or teaser(first_line, width-3), short == 'Waiting' and 24 or 8,
        function() reader(vim.fn.winsaveview()) end)
      if inline then
        for i = 2, #inline do lines[#lines+1] = '   ' .. inline[i] end
        actions[#actions].last_row = #lines
      end
      if simple then lines[#lines+1] = '' end
    end
    if to and s.messages then
      local key = draft_key(to)
      local pending = data.pending_message
      if not p.drafts[key] and type(pending) == 'table' and pending.worktree == root and vim.deep_equal(pending.to, to)
        and type(pending.key) == 'string' and type(pending.body) == 'string' then
        pending.sent = true
        p.drafts[key] = pending
      end
      local label, hint = message_action()
      row('message', label, hint, 30, function() compose(to) end)
    end
    if simple and has_reply then lines[#lines+1] = '' end
    local change_agent
    if s.data and p.choose_agent and type(data.pending_message) ~= 'table' then
      local function choose()
        local revision, epoch = s.revision, s.epoch
        local function valid()
          return focused(s) and s.revision == revision and epoch == s.epoch and workspace()
        end
        p.choose_agent(root, valid, function(ok) if ok and valid() then refresh() end end)
      end
      if to and simple then change_agent = choose
      elseif to then
        row('assign', 'Change agent', 'Choose another session', 2, choose)
      else row('assign', 'Choose agent', 'Connected sessions', 30, choose) end
    end
    if host.task_actions == 1 and host.switch_tasks and origin.buftype == '' then
      row('switch', 'Switch task', text(vim.fs.basename(root)), 12, function()
        if not workspace() then return end
        api.nvim_set_current_win(origin.win)
        if not alive(s) or not workspace() or api.nvim_get_current_win() ~= origin.win then return end
        host.switch_tasks(function()
          if current == s and alive(s) and workspace() then api.nvim_set_current_win(s.win) end
        end, function(selected, win)
          if plugin ~= p or current ~= s or not alive(s) or api.nvim_get_current_win() ~= win then return end
          local next_origin = host.capture_context(win)
          if not next_origin or project(next_origin) ~= selected then return end
          if selected == root and next_origin.buf == origin.buf then api.nvim_set_current_win(s.win); return end
          close(s)
          if api.nvim_get_current_win() ~= win then return end
          local fresh = host.capture_context(win)
          if fresh and fresh.buf == next_origin.buf and project(fresh) == selected then open(p, fresh) end
        end)
      end, 'Switch')
    end
    local plan = require('tessera_agent.plan').read(root)
    if plan then
      local result = p.plans[root]
      row('plan', 'Plan', result and result.digest == plan.digest and vim.deep_equal(result.to, to)
        and result.label or 'Read PLAN.md', 16, function() show_plan(to, vim.fn.winsaveview()) end)
    end
    if modules.jira then
      local ok, issue = pcall(p.issue or function() end, root)
      local selected = ok and type(issue) == 'table' and issue.worktree == root and type(issue.key) == 'string'
      row('issue', selected and text(issue.key) or 'Jira',
        selected and teaser(text(issue.summary), width-3) or 'Choose a project issue', 5,
        function() jump('jira:main') end, 'Jira')
    end
    local changes = s.working
    local detail = changes and ('%s unstaged  +%d −%d'):format(file_count(#changes.files), changes.plus, changes.minus)
      or 'Working tree'
    if host.can_show_changes and host.can_show_changes(origin) then
      row('changes', 'Changes', detail, 10, function()
        if workspace() then host.panel_changes(origin, root) end
      end)
    elseif p.changes and origin.buftype == '' then
      row('changes', 'Changes', detail, 10, function()
        if not workspace() then return end
        quit()
        if workspace() and api.nvim_get_current_win() == origin.win then p.changes(root) end
      end)
    end
    if modules.review then
      local result = turn_detail(turn)
      row('review', 'Review', result and ('Agent turn · ' .. result) or 'Turns, drafts and fixes',
        turn and turn.status == 'completed' and 28 or 15, function() jump('review:hub') end)
    end
    if p.terminal then row('terminal', 'Terminal', 'Workspace shell', 4, function() jump('terminal') end) end
    if change_agent then row('assign', 'Change agent', 'Choose another session', 2, change_agent) end
    if to and not has_reply then lines[#lines+1] = '   No reply captured' end
    if simple then vim.wo[s.win].linebreak = true end
    paint(lines, actions, nil, view, short)
    s.refit = function()
      if api.nvim_win_get_width(s.win) ~= width then
        dashboard(notice, vim.fn.winsaveview(), { status, to, message, short, turn, earlier })
      end
    end
    s.route = function(next_intent)
      if focused(s) and workspace() then
        intent = next_intent
        refresh()
      end
    end
    local destination = intent
    intent = nil
    if destination == 'plan' and plan then
      show_plan(to, vim.fn.winsaveview())
    elseif destination == 'reply' and to and short == 'Waiting' and s.messages then
      compose(to)
    end
  end
  refresh = function(notice)
    paint({ 'Reading assignment…' }, { { id = 'refresh', label = 'Refresh', run = function() refresh() end } })
    local revision, epoch = s.revision, s.epoch
    local function valid()
      return focused(s) and revision == s.revision and epoch == s.epoch and workspace()
    end
    local pending = host.working_summary and host.can_show_changes and host.can_show_changes(origin)
    local ready = false
    local function finish_git(index)
      if not pending or not valid() then return end
      pending, s.working = false, index
      if ready then dashboard(notice) end
    end
    s.working = nil
    if pending then
      -- Do not shift touch targets after the panel becomes interactive.
      if not pcall(host.working_summary, root, finish_git) then pending = false end
      if pending then vim.defer_fn(function() finish_git(nil) end, 450) end
    end
    p.runtime.read(root, function(data, messages)
      if not valid() then return end
      s.data, s.messages = data, messages
      ready = true
      if not pending then dashboard(notice) end
    end)
  end
  api.nvim_create_autocmd('VimResized', { group = p.group, buffer = s.buf, callback = function()
    if focused(s) and api.nvim_get_current_win() == s.win and s.refit then s.refit() end
  end })
  refresh()
end

function M.teardown()
  if not plugin then return end
  local p = plugin
  plugin = nil
  for root in pairs(p.observed) do stop_observing(p, root) end
  for root in pairs(p.waiting) do stop_observing(p, root) end
  if current then close(current) end
  if p.handle then p.handle:dispose() end
  api.nvim_del_augroup_by_id(p.group)
end

function M.setup(opts)
  M.teardown()
  local p = { runtime = require('tessera_agent.runtime').new(opts), issue = opts.issue,
    choose_agent = opts.choose_agent, changes = opts.changes,
    activity = opts.activity, terminal = opts.terminal, drafts = {}, observed = {},
    plans = {}, browser = opts.plan_browser, on_event = opts.on_event, waiting = {},
    group = api.nvim_create_augroup('TesseraAgent', { clear = true }) }
  plugin = p
  local function register()
    local host = opts.host or _G.AgentLayout
    if plugin ~= p or p.handle or not host or not host.register_module or not host.attach_panel then return end
    p.host = host
    local function refresh(context)
      local enabled = context and (context.buftype == '' or context.buftype == 'terminal') or false
      local result = { revision = 1, actions = { { id = 'open', label = 'Agent', priority = 99, enabled = enabled,
        unavailable_reason = not enabled and 'Open from the project or a file' or nil,
        run = function(source)
          if plugin == p and source == context and host.context_valid(source) then open(p, source) end
        end } }, entries = { { id = 'main', action = 'open', selected = false,
          surfaces = { 'activity', 'general', 'context' }, alongside = 'activity' } } }
      if host.task_actions == 1 then
        for id, label in pairs({ plan = 'Review plan', reply = 'Reply' }) do
          result.actions[#result.actions+1] = { id = id, label = label, enabled = enabled,
            run = function(source)
              if plugin == p and source == context and host.context_valid(source) then open(p, source, id) end
            end }
          result.entries[#result.entries+1] = { id = id, action = id, surfaces = { 'task' }, selected = false }
        end
      end
      return result
    end
    p.handle = assert(host.register_module({ version = 1, owner = owner, id = 'agent', label = 'Agent', refresh = refresh }))
    if p.handle.project_status then
      p.handle:project_status('main', function(root, read, publish, surface)
        if not read then
          if p.summary and p.summary.root == root then publish(p.summary.status, p.summary.short) end
          return
        end
        p.runtime.read(root, function(data, messages)
          if plugin ~= p then return end
          local status, to, _, short = assignment(p, root, data)
          local plan = surface == 'task' and require('tessera_agent.plan').read(root)
          local result = p.plans[root]
          local detail, hint, destination
          if plan then
            local same = data and result and result.digest == plan.digest and vim.deep_equal(result.to, to)
            detail = 'Plan · ' .. (same and result.label or 'Read PLAN.md')
            if not same and short ~= 'Working' and short ~= 'Stopping' then
              hint, destination = 'Review plan', 'plan'
            end
          end
          if short == 'Waiting' then
            hint, destination = messages and 'Reply to agent' or 'Open waiting agent', 'reply'
          end
          publish(status, short, detail, hint, destination)
        end)
      end)
    end
    p.handle:update(refresh(host.capture_context(api.nvim_get_current_win())))
  end
  api.nvim_create_autocmd('User', { group = p.group, pattern = 'TesseraHostReady', callback = register })
  register()
end
return M
