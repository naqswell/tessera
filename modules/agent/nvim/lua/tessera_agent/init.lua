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

local function assignment(p, root, data)
  if not data then return 'Status unavailable', nil, nil, '?' end
  local to = target(data.assigned) and data.assigned or nil
  if not to then return 'No assigned agent', nil, nil, 'None' end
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
  return status, to, message, short, turn, earlier
end

local function open(p, origin)
  local root = project(origin)
  if not root then vim.notify('Agent needs a Git worktree'); return end
  if current then
    if alive(current) and current.root == root then api.nvim_set_current_win(current.win); return end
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
  local function paint(lines, actions, back, view)
    if not focused(s) then return end
    s.revision = s.revision + 1
    local revision = s.revision
    actions[#actions+1] = { id = 'back', label = 'Back', primary = true, run = back or quit }
    vim.bo[s.buf].modifiable = true
    api.nvim_buf_set_lines(s.buf, 0, -1, false, lines)
    vim.bo[s.buf].modifiable = false
    api.nvim_buf_clear_namespace(s.buf, ns, 0, -1)
    for _, a in ipairs(actions) do
      local fn = a.run
      a.enabled = true
      a.run = function()
        if focused(s) and revision == s.revision and api.nvim_get_current_win() == s.win then fn() end
      end
      if a.first_row then
        api.nvim_buf_set_extmark(s.buf, ns, a.first_row-1, 0, {
          end_row = a.first_row, hl_group = 'TesseraUIAction', hl_eol = true })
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
    if draft and draft.sent then preview(draft, return_to); return end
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
      actions[1] = { id = 'send', label = submit, priority = 30, run = confirm }
      if not item.sent then
        actions[2] = { id = 'edit', label = 'Edit', priority = 20, run = function() compose(item.to, return_to) end }
      else lines[#lines+1] = 'Retry uses the same request.' end
    end
    paint(lines, actions, return_to or function() refresh() end)
  end
  dashboard = function(notice, view)
    vim.wo[s.win].linebreak = false
    local data = s.data or {}
    local status, to, message, short, turn, earlier = assignment(p, root, s.data)
    p.summary = { root = root, status = status, short = short }
    local width = api.nvim_win_get_width(s.win)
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
    if modules.jira then
      local ok, issue = pcall(p.issue or function() end, root)
      local selected = ok and type(issue) == 'table' and issue.worktree == root and type(issue.key) == 'string'
      row('issue', selected and text(issue.key) or 'Jira',
        selected and teaser(text(issue.summary), width-3) or 'Choose a project issue', 5,
        function() jump('jira:main') end, 'Jira')
    end
    local has_reply = type(message) == 'string' and message:find('%S')
    local reply_label = earlier and 'Earlier reply' or 'Last reply'
    local function reader(saved, position)
      vim.wo[s.win].linebreak = true
      local body = { reply_label, text(to.host) .. ' · ' .. text(to.session), '' }
      for _, line in ipairs(vim.split(message, '\n', { plain = true })) do body[#body+1] = text(line) end
      local buttons = {}
      if s.messages then
        buttons[1] = { id = 'message', label = status == 'Waiting for reply' and 'Reply' or 'Message',
          run = function()
            local resume = vim.fn.winsaveview()
            compose(to, function() reader(saved, resume) end)
          end }
      end
      paint(body, buttons, function() dashboard(notice, saved) end, position)
    end
    if has_reply then
      row('reply', reply_label, teaser(message, width-3), 8, function() reader(vim.fn.winsaveview()) end)
    end
    if to and s.messages then
      local key = draft_key(to)
      local pending = data.pending_message
      if not p.drafts[key] and type(pending) == 'table' and pending.worktree == root and vim.deep_equal(pending.to, to)
        and type(pending.key) == 'string' and type(pending.body) == 'string' then
        pending.sent = true
        p.drafts[key] = pending
      end
      local d = p.drafts[key]
      local label = d and d.sent and 'Request' or status == 'Waiting for reply' and 'Reply' or 'Message'
      row('message', label, d and (d.busy and 'Sending…'
        or d.sent and 'Check before retry' or 'Resume draft') or 'Preview before sending', 30, function() compose(to) end)
    end
    if s.data and p.choose_agent and type(data.pending_message) ~= 'table' then
      local function choose()
        local revision, epoch = s.revision, s.epoch
        local function valid()
          return focused(s) and s.revision == revision and epoch == s.epoch and workspace()
        end
        p.choose_agent(root, valid, function(ok) if ok and valid() then refresh() end end)
      end
      if to then
        actions[#actions+1] = { id = 'assign', label = 'Change agent', run = choose }
      else row('assign', 'Choose agent', 'Connected sessions', 30, choose) end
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
    if to and not has_reply then lines[#lines+1] = '   No reply captured' end
    paint(lines, actions, nil, view)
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
  refresh()
end

function M.teardown()
  if not plugin then return end
  local p = plugin
  plugin = nil
  if current then close(current) end
  if p.handle then p.handle:dispose() end
  api.nvim_del_augroup_by_id(p.group)
end

function M.setup(opts)
  M.teardown()
  local p = { runtime = require('tessera_agent.runtime').new(opts), issue = opts.issue,
    choose_agent = opts.choose_agent, changes = opts.changes,
    activity = opts.activity, terminal = opts.terminal, drafts = {},
    group = api.nvim_create_augroup('TesseraAgent', { clear = true }) }
  plugin = p
  local function register()
    local host = opts.host or _G.AgentLayout
    if plugin ~= p or p.handle or not host or not host.register_module or not host.attach_panel then return end
    p.host = host
    local function refresh(context)
      local enabled = context and (context.buftype == '' or context.buftype == 'terminal') or false
      return { revision = 1, actions = { { id = 'open', label = 'Agent', priority = 99, enabled = enabled,
        unavailable_reason = not enabled and 'Open from the project or a file' or nil,
        run = function(source)
          if plugin == p and source == context and host.context_valid(source) then open(p, source) end
        end } }, entries = { { id = 'main', action = 'open', selected = false,
          surfaces = { 'activity', 'general', 'context' }, alongside = 'activity' } } }
    end
    p.handle = assert(host.register_module({ version = 1, owner = owner, id = 'agent', label = 'Agent', refresh = refresh }))
    if p.handle.project_status then
      p.handle:project_status('main', function(root, read, publish)
        if not read then
          if p.summary and p.summary.root == root then publish(p.summary.status, p.summary.short) end
          return
        end
        p.runtime.read(root, function(data)
          if plugin ~= p then return end
          local status, _, _, short = assignment(p, root, data)
          publish(status, short)
        end)
      end)
    end
    p.handle:update(refresh(host.capture_context(api.nvim_get_current_win())))
  end
  api.nvim_create_autocmd('User', { group = p.group, pattern = 'TesseraHostReady', callback = register })
  register()
end
return M
