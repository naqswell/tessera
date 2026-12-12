local M = {}
local api = vim.api
local contexts = require('source_context')
local records, serial, interaction_epoch = {}, 0, 0
local changed
local observed_context
local observed_geometry
local function observe_geometry()
  local now = { vim.o.columns, vim.o.lines }
  for _, win in ipairs(api.nvim_list_wins()) do
    if not contexts.is_chrome(win) then
      now[#now + 1] = { win, api.nvim_win_get_position(win),
        api.nvim_win_get_width(win), api.nvim_win_get_height(win) }
    end
  end
  if observed_geometry and not vim.deep_equal(now, observed_geometry) then interaction_epoch = interaction_epoch + 1 end
  observed_geometry = now
end
local surfaces = { activity = true, general = true, context = true, task = true }
local function text(value) return type(value) == 'string' and value ~= '' end
local function scalar(value)
  return type(value) == 'string' or (type(value) == 'number' and value == value and math.abs(value) ~= math.huge)
end
local function live(r) return not r.disposed and records[r.id] == r end
local function invalidate(r)
  serial = serial + 1
  r.generation = serial
  r.context = nil
  if changed then changed() end
end
local function presentation(value)
  if type(value) ~= 'table' or not scalar(value.revision)
    or type(value.actions) ~= 'table' or type(value.entries) ~= 'table' then
    return nil, 'invalid presentation'
  end
  local result = { revision = value.revision, actions = {}, entries = {} }
  local function array(list)
    local n = 0
    for key in pairs(list) do
      if type(key) ~= 'number' or key < 1 or key % 1 ~= 0 then return false end
      n = n + 1
    end
    return n == #list
  end
  if not array(value.actions) or not array(value.entries) then return nil, 'expected dense lists' end
  for _, a in ipairs(value.actions) do
    if type(a) ~= 'table' or not text(a.id) or not text(a.label) or result.actions[a.id]
      or type(a.enabled) ~= 'boolean' or type(a.run) ~= 'function'
      or (a.priority ~= nil and (type(a.priority) ~= 'number' or not scalar(a.priority)))
      or (a.unavailable_reason ~= nil and not text(a.unavailable_reason)) then return nil, 'invalid action' end
    result.actions[a.id] = { id = a.id, label = a.label, enabled = a.enabled,
      priority = a.priority or 0, run = a.run, unavailable_reason = a.unavailable_reason }
  end
  local ids = {}
  for _, e in ipairs(value.entries) do
    if type(e) ~= 'table' or not text(e.id) or ids[e.id] or not result.actions[e.action]
      or type(e.surfaces) ~= 'table' or not array(e.surfaces)
      or type(e.selected) ~= 'boolean' then return nil, 'invalid entry' end
    local set = {}
    for _, s in ipairs(e.surfaces) do
      if not surfaces[s] or set[s] then return nil, 'invalid surface' end
      set[s] = true
    end
    ids[e.id] = true
    result.entries[#result.entries + 1] = { id = e.id, action = e.action, surfaces = set, selected = e.selected,
      shortcut = text(e.shortcut) and not e.shortcut:find('%c') and e.shortcut or nil,
      badge = text(e.badge) and not e.badge:find('%c') and e.badge or nil,
      inline_ns = type(e.inline_ns) == 'number' and e.inline_ns > 0 and e.inline_ns or nil,
      filter_label = text(e.filter_label) and not e.filter_label:find('%c') and e.filter_label or nil,
      alongside = (e.alongside == 'diff' or e.alongside == 'activity') and e.alongside or nil,
      compact = text(e.compact) and not e.compact:find('%c') and e.compact or nil }
  end
  return result
end
local function accept(r, value, context)
  if not live(r) then return false, 'disposed' end
  local next_value, reason = presentation(value)
  if not next_value then return false, reason end
  invalidate(r)
  r.presentation, r.context = next_value, context
  if not r.ready then
    r.ready = true
    pcall(api.nvim_exec_autocmds, 'User', { pattern = 'TesseraModuleReady', modeline = false,
      data = { id = r.id, generation = r.generation, revision = next_value.revision } })
  end
  return true
end
function M.register(spec)
  if type(spec) ~= 'table' or spec.version ~= 1 or not text(spec.id) or not text(spec.label)
    or type(spec.owner) ~= 'table' or type(spec.refresh) ~= 'function' then return nil, 'invalid registration' end
  local existing = records[spec.id]
  if existing then
    if existing.owner ~= spec.owner then return nil, 'module owner conflict' end
    if existing.label ~= spec.label or existing.refresh ~= spec.refresh then return nil, 'registration metadata mismatch' end
    return existing.handle
  end
  serial = serial + 1
  local r = { id = spec.id, label = spec.label, owner = spec.owner, refresh = spec.refresh,
    identity = serial, generation = serial }
  local handle = {}
  function handle:project_status(entry, provider)
    if live(r) and text(entry) and type(provider) == 'function' then
      r.project = { entry = entry, read = provider, token = {} }
    end
  end
  function handle:file_badges(provider)
    if live(r) and type(provider) == 'function' then r.file_badges = provider end
  end
  function handle:update(value) return accept(r, value) end
  function handle:dispose()
    if not live(r) then return end
    r.disposed = true
    r.project = nil
    records[r.id] = nil
    invalidate(r)
    r.presentation, r.refresh, r.owner, r.file_badges = nil, nil, nil, nil
  end
  r.handle, records[r.id] = handle, r
  if changed then changed() end
  return handle
end
function M.owns(id) return records[id] ~= nil end
-- A project visit may outlive the provider or be superseded by a refresh.
function M.project_status(root, explicit, publish, surface)
  for id, record in pairs(records) do
    local provider = record.project
    if provider then
      pcall(provider.read, root, explicit, function(label, short, detail, attention, destination)
        local function safe(s) return text(s) and #s <= 128 and not s:find('%c') end
        if not safe(label) and safe(short) then label = short end
        if live(record) and record.project == provider and safe(label) then
          publish(provider.token, label, safe(short) and short or nil, safe(detail) and detail or nil,
            safe(attention) and attention or nil, safe(destination) and destination or nil)
        end
      end, surface)
    end
  end
end
-- Explicit Files entry only. Never call providers from a tree renderer.
function M.file_badges(root, publish)
  for _, record in pairs(records) do
    local provider = record.file_badges
    if provider then
      pcall(provider, root, function(rows)
        if live(record) and provider == record.file_badges and type(rows) == 'table' then
          publish(record.id, rows, function() return live(record) and provider == record.file_badges end)
        end
      end)
    end
  end
end
function M.snapshot()
  local result = {}
  for _, r in pairs(records) do
    result[#result + 1] = { id = r.id, label = r.label,
      revision = r.presentation and r.presentation.revision, generation = r.generation }
  end
  table.sort(result, function(a, b) return a.id < b.id end)
  return contexts.readonly(result)
end
-- A single interaction refreshes all contributions once, before constructing
-- any surface. Paint only reads that accepted map and never calls module code.
function M.begin(win)
  -- Resize autocmds can arrive after the native change. Observe synchronously
  -- before freezing input, so a delayed notification cannot revoke fresh input
  -- merely because a navigation/menu window was opened or dismissed.
  observe_geometry()
  local context, reason = contexts.capture(win)
  if not context then return nil, reason end
  observed_context = context
  local batch = { context = context, epoch = interaction_epoch, generations = {} }
  local pending = {}
  for _, r in pairs(records) do pending[#pending + 1] = r end
  table.sort(pending, function(a, b) return a.id < b.id end)
  for _, r in ipairs(pending) do
    if live(r) then
      local before = r.generation
      local ok, value = pcall(r.refresh, context)
      if not live(r) then
        -- A module may dispose itself during presentation; never resurrect it.
      elseif not ok or not contexts.validate(context) then
        invalidate(r)
      elseif before ~= r.generation then
        -- An explicit nested update wins over a stale refresh return.
      else
        local accepted = accept(r, value, context)
        if not accepted then invalidate(r) end
      end
      if live(r) and r.context == context then
        batch.generations[r.id] = { record = r, generation = r.generation }
      end
    end
  end
  return batch
end
local function geometry(context)
  local result = { vim.o.columns, vim.o.lines }
  for i = 1, #context.windows do
    local win = context.windows[i].win
    if not api.nvim_win_is_valid(win) then return nil end
    result[#result + 1] = { win, api.nvim_win_get_position(win),
      api.nvim_win_get_width(win), api.nvim_win_get_height(win) }
  end
  return result
end
function M.valid(token)
  if not token or token.used or token.epoch ~= interaction_epoch or not live(token.record)
    or token.record.generation ~= token.generation or not contexts.validate(token.context)
    or api.nvim_get_current_tabpage() ~= token.context.tab
    or not vim.deep_equal(token.geometry, geometry(token.context)) then return false end
  local p = token.record.presentation
  local a = p and p.actions[token.action]
  return a ~= nil and a.enabled and p.revision == token.revision
end
function M.dispatch(token)
  if not M.valid(token) then return false, 'stale interaction' end
  token.used = true
  local ok, reason = contexts.restore(token.context)
  if not ok then return false, reason end
  -- Restoration may fire arbitrary native autocmds; recheck owner/presentation.
  if not live(token.record) or token.record.generation ~= token.generation
    or not contexts.validate(token.context) or token.epoch ~= interaction_epoch
    or api.nvim_get_current_win() ~= token.context.win
    or api.nvim_get_current_tabpage() ~= token.context.tab
    or not vim.deep_equal(token.geometry, geometry(token.context)) then
    return false, 'source changed during focus restoration'
  end
  token.record.presentation.actions[token.action].run(token.context)
  return true
end
function M.entries(surface, batch)
  local result = {}
  -- Inline targets are a projection of registered decorations, not a menu.
  if surface ~= 'inline' and not surfaces[surface] then return result end
  for _, r in pairs(records) do
    local frozen = batch and batch.generations[r.id]
    local p = r.presentation
    if p and (not batch or (frozen and frozen.record == r and frozen.generation == r.generation)) then
      for _, e in ipairs(p.entries) do
        if e.surfaces[surface] or (surface == 'inline' and e.inline_ns) then
          local a = p.actions[e.action]
          local token = batch and { record = r, generation = r.generation, revision = p.revision,
            action = e.action, entry = e.id, context = batch.context, epoch = batch.epoch,
            geometry = geometry(batch.context) }
          local function key(value)
            return (value:gsub('[^%w_-]', function(char) return ('%%%02X'):format(char:byte()) end))
          end
          result[#result + 1] = { id = key(r.id) .. ':' .. key(e.id), module = r.id, label = a.label,
            task_owner = surface == 'task' and r.project and r.project.token or nil,
            task_entry = surface == 'task' and e.id or nil,
            project = r.project and r.project.entry == e.id and r.project.token or nil,
            enabled = a.enabled, selected = e.selected, priority = a.priority, shortcut = e.shortcut, compact = e.compact,
            inline_ns = e.inline_ns, badge = e.badge, filter_label = e.filter_label, alongside = e.alongside,
            unavailable_reason = a.unavailable_reason, token = token,
            action = token and function() return M.dispatch(token) end or nil }
        end
      end
    end
  end
  table.sort(result, function(a, b)
    if a.priority ~= b.priority then return a.priority > b.priority end
    return a.id < b.id
  end)
  return result
end
function M.observe(win)
  if not next(records) or not api.nvim_win_is_valid(win) or api.nvim_get_current_win() ~= win
    or contexts.is_chrome(win) then return end
  if observed_context and observed_context.win == win and contexts.validate(observed_context) then return end
  M.begin(win)
end
function M.setup(host, on_change)
  contexts.setup()
  changed = on_change
  host.register_module, host.module_snapshot = M.register, M.snapshot
  host.task_actions = 1
  host.capture_context, host.context_valid = contexts.capture, contexts.validate
  local group = api.nvim_create_augroup('TesseraModuleRegistry', { clear = true })
  api.nvim_create_autocmd('TabLeave', { group = group,
    callback = function() interaction_epoch = interaction_epoch + 1 end })
  api.nvim_create_autocmd({ 'VimResized', 'WinResized' }, { group = group, callback = observe_geometry })
  local pending
  api.nvim_create_autocmd({ 'WinEnter', 'WinNew', 'WinClosed', 'BufEnter', 'BufWinEnter',
    'BufFilePost', 'FileType', 'DirChanged' }, {
    group = group, callback = function()
      if not next(records) then return end
      local win = api.nvim_get_current_win()
      if contexts.is_chrome(win) then return end
      pending = win
      vim.schedule(function()
        if pending ~= win then return end
        pending = nil
        -- Returning from navigation to the same recognized source is not a new
        -- invocation context. In particular, menu dismissal must not refresh
        -- away the action that is already queued for guarded dispatch.
        M.observe(win)
      end)
    end,
  })
end
function M.ready()
  api.nvim_exec_autocmds('User', { pattern = 'TesseraHostReady', modeline = false, data = { version = 1 } })
end
return M
