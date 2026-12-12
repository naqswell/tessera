-- Session-local history. Keep opaque worktree identities inside the editor.
local M = {}
local entries, listeners, working, blocked = {}, {}, {}, {}
local rex, previous = false, nil
local record = 'tessera-' .. vim.fn.getpid()
local function report(state, message)
  if not rex or not vim.api.nvim_ui_send then return end
  local body = 'id=' .. record .. ':app=tessera:state=' .. state
  if state == 'blocked' then body = body .. ':kind=question' end
  if message then body = body .. ':msg=' .. vim.base64.encode(message) end
  if body ~= previous and pcall(vim.api.nvim_ui_send, '\27]7501;' .. body .. '\27\\') then previous = body end
end

function M.setup(enabled)
  rex = enabled and (vim.env.REX_BLOCK or '') ~= ''
  if rex then
    vim.api.nvim_create_autocmd('VimLeavePre', { once = true, callback = function()
      if previous then report('clear') end
    end })
  end
end

function M.list(root)
  local items, unread = {}, 0
  for _, event in ipairs(entries) do
    if event.root == root then
      items[#items+1] = event
      if not event.read then unread = unread + 1 end
    end
  end
  return items, unread
end

function M.watch(fn)
  listeners[fn] = true
  return function() listeners[fn] = nil end
end

function M.summary(root)
  local items, unread = M.list(root)
  local suffix = unread > 0 and ' · ' .. unread or ''
  local compact = unread > 0 and ' ' .. unread or ''
  if blocked[root] then return 'Reply needed' .. suffix, 'Ask' .. compact, unread end
  if working[root] then return 'Working' .. suffix, 'Busy' .. compact, unread end
  if unread > 0 then
    for _, item in ipairs(items) do
      if not item.read and item.state == 'error' then return 'Error · ' .. unread, 'Err' .. compact, unread end
    end
    return unread .. ' unread', unread .. ' new', unread
  end
end

local function changed(root)
  local count, error_seen, waiting = 0, false, false
  for _, event in ipairs(entries) do
    if not event.read then
      count = count + 1
      error_seen = error_seen or event.state == 'error'
      waiting = waiting or event.state == 'blocked'
    end
  end
  local busy = false
  for project in pairs(working) do
    if not blocked[project] then busy = true; break end
  end
  if count == 0 and busy then
    report('working', 'Agent working')
  elseif count == 0 then
    if previous then report('clear') end
  else
    local state = waiting and 'blocked' or error_seen and 'error' or 'done'
    local label = waiting and 'Reply requested' or error_seen and 'Check errors' or 'Results ready'
    report(state, ('%s · %d unread'):format(label, count))
  end
  vim.schedule(function()
    for fn in pairs(listeners) do fn(root) end
  end)
end

function M.mark(root, items)
  local dirty = false
  for _, event in ipairs(items) do
    if event.root == root and not event.read then event.read, dirty = true, true end
  end
  if dirty then changed(root) end
end

function M.add(root, target, label, state, key)
  if type(root) ~= 'string' or root == '' then return end
  root = vim.uv.fs_realpath(root) or root
  if state == 'working' or state == 'idle' then
    working[root] = state == 'working' or nil
    changed(root)
    return
  end
  if state == 'clear' then
    blocked[root] = nil
    for _, event in ipairs(entries) do
      if event.root == root and event.target == target and event.state == 'blocked' then
        event.state, event.read, event.label = 'resolved', true, 'Earlier reply request'
      end
    end
    changed(root)
    return
  end
  if state == 'blocked' then blocked[root] = true end
  if key then
    for _, event in ipairs(entries) do
      if event.root == root and event.target == target and event.key == key then return end
    end
  end
  table.insert(entries, 1, { root = root, target = target, label = vim.fn.strtrans(label),
    state = state, key = key, time = os.date('%H:%M') })
  local removed = #entries > 60 and table.remove(entries)
  changed(root)
  if removed and removed.root ~= root then changed(removed.root) end
end

return M
