-- Host comparison producer. Explicit composition only; no plugin discovery.
local M = {}
local api = vim.api
local contexts = require('source_context')
local transport = require('comparison_patch')
local root_proofs = setmetatable({}, { __mode = 'k' })
local records, claimed, watched, leases = {}, {}, {}, setmetatable({}, { __mode = 'k' })
local serial = 0
local function valid(win) return type(win) == 'number' and api.nvim_win_is_valid(win) end
local function integer(n) return type(n) == 'number' and n >= 1 and n < 9007199254740991 and n == math.floor(n) end
local function range_ok(r)
  if type(r) ~= 'table' or getmetatable(r) or #r ~= 2
    or not integer(r[1]) or not integer(r[2]) or r[1] > r[2] then return false end
  for key in pairs(r) do if key ~= 1 and key ~= 2 then return false end end
  return true
end
local function path(value)
  if value == '/dev/null' then return nil end
  if type(value) ~= 'string' or not value:match('^[ab]/') then return nil end
  -- Git terminates unquoted paths containing spaces with a literal TAB.
  -- A TAB inside the filename would instead require a quoted header.
  value = value:sub(3):gsub('\t$', '')
  if value == '' or value:find('[\t\r\n"]') or value:sub(1, 1) == '/'
    or ('/' .. value .. '/'):find('/%.%./') or ('/' .. value .. '/'):find('/%./')
    or value:find('%z') then return nil end
  return value
end
local function endpoint(value)
  if type(value) ~= 'table' then return false end
  if value.source == 'working' then return value.commit == nil and value.stage == nil end
  if value.source == 'index' then return value.stage == 0 and value.commit == nil end
  return value.source == 'commit' and type(value.commit) == 'string'
    and (#value.commit == 40 or #value.commit == 64) and value.commit:match('^%x+$') ~= nil and value.stage == nil
end

-- Parse only complete ordinary unified hunks. Context rows refer to the new
-- side; deleted rows to old, added rows to new. Headers never become anchors.
local function mapping(lines)
  local rows, oldpath, newpath, old, new, left, right = {}, nil, nil, nil, nil, 0, 0
  for row, text in ipairs(lines) do
    if left > 0 or right > 0 then
      local prefix = text:sub(1, 1)
      if prefix == '\\' then
        -- "\ No newline at end of file" is display metadata.
      elseif prefix == '-' and left > 0 then
        rows[row] = oldpath and { path = oldpath, side = 'old', line = old, text = text:sub(2) } or nil
        old, left = old + 1, left - 1
      elseif prefix == '+' and right > 0 then
        rows[row] = newpath and { path = newpath, side = 'new', line = new, text = text:sub(2) } or nil
        new, right = new + 1, right - 1
      elseif prefix == ' ' and left > 0 and right > 0 then
        rows[row] = newpath and { path = newpath, side = 'new', line = new, text = text:sub(2) } or nil
        old, new, left, right = old + 1, new + 1, left - 1, right - 1
      else return {}, 'Incomplete or unsupported rendered hunk' end
    elseif text:match('^diff %-%-git ') then oldpath, newpath = nil, nil
    elseif text:match('^%-%-%- ') then oldpath = path(text:sub(5))
    elseif text:match('^%+%+%+ ') then newpath = path(text:sub(5))
    elseif text:match('^@@ ') then
      local a, ac, b, bc = text:match('^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@')
      if not a then return {}, 'Unsupported rendered hunk' end
      old, new = tonumber(a), tonumber(b)
      left, right = ac == '' and 1 or tonumber(ac), bc == '' and 1 or tonumber(bc)
    end
  end
  if left ~= 0 or right ~= 0 then return {}, 'Incomplete rendered hunk' end
  return rows
end

function M.revoke(win)
  local record = records[win]
  if record then record.revoked = true; records[win] = nil end
end
function M.begin(win, buf)
  M.revoke(win) -- before any native replacement/remapping operation
  if not valid(win) or not api.nvim_buf_is_valid(buf) then return nil end
  serial = serial + 1
  local record = { generation = serial, win = win, buf = buf, tab = api.nvim_win_get_tabpage(win) }
  records[win], claimed[buf] = record, true
  if not watched[buf] then
    watched[buf] = true
    api.nvim_buf_attach(buf, false, {
      on_lines = function()
        for w, r in pairs(records) do if r.buf == buf and r.ready then M.revoke(w) end end
      end,
      on_detach = function()
        for w, r in pairs(records) do if r.buf == buf then M.revoke(w) end end
        watched[buf], claimed[buf] = nil, nil
      end,
    })
  end
  return record
end
local function live(record)
  if not record or record.revoked or records[record.win] ~= record or not valid(record.win)
    or api.nvim_win_get_tabpage(record.win) ~= record.tab
    or api.nvim_win_get_buf(record.win) ~= record.buf then return false end
  if record.ready and api.nvim_buf_get_changedtick(record.buf) ~= record.tick then
    M.revoke(record.win)
    return false
  end
  return true
end
function M.publish(ticket, metadata, raw_patch, projection)
  if not live(ticket) or ticket.ready then return false end
  -- Root canonicalization belongs to render production, never cached refresh.
  if type(metadata) ~= 'table' or type(metadata.root) ~= 'string'
    or vim.uv.fs_realpath(metadata.root) ~= metadata.root
    or (not endpoint(metadata.left) and not root_proofs[metadata]) or not endpoint(metadata.right)
    or not vim.tbl_contains({ 'working', 'staged', 'compare', 'history' }, metadata.kind) then return false end
  if root_proofs[metadata] then
    local proof = root_proofs[metadata]
    if metadata.kind ~= 'history' or metadata.left ~= nil or metadata.root_commit ~= true
      or metadata.root ~= proof.root or metadata.right.commit ~= proof.commit or metadata.right.source ~= 'commit'
      or metadata.revisions ~= nil then return false end
  else
    local expected = M.metadata(metadata.root, metadata.kind, metadata.left, metadata.right, metadata.title)
    if metadata.root_commit ~= nil or not vim.deep_equal(metadata.revisions, expected.revisions)
      or metadata.browser_error ~= expected.browser_error then return false end
  end
  local lines = api.nvim_buf_get_lines(ticket.buf, 0, -1, false)
  local descriptor, patch_error = transport.describe(raw_patch)
  local rows, error = {}, patch_error
  if raw_patch == nil then
    -- Notes use the already captured original renderer text independently.
    -- This is not permission to reconstruct bytes for browser transport.
    rows, error = mapping(lines)
  elseif descriptor then
    local originals = vim.split(raw_patch, '\n', { plain = true })
    local original_rows
    original_rows, error = mapping(originals)
    if projection and projection.summary then
      -- Summary rows can display markers, but can never issue code anchors.
      ticket.summary = { rows = original_rows, metadata = metadata, display = projection.summary }
    else
      local offset = projection and projection.offset or 0
      for row, text in ipairs(lines) do
        if originals[row + offset] ~= text then break end
        rows[row] = original_rows[row + offset]
      end
    end
  end
  if not live(ticket) then return false end
  ticket.metadata = vim.deepcopy(metadata)
  ticket.transport, ticket.patch_error = descriptor, patch_error
  ticket.raw = ticket.transport and raw_patch or nil
  ticket.rows, ticket.lines, ticket.anchor_error = rows, lines, error
  ticket.tick = api.nvim_buf_get_changedtick(ticket.buf)
  ticket.ready = true
  return true
end

-- Production-only proof: read raw commit headers without replacement objects.
-- Every synchronous process boundary is guarded by the renderer's admission.
function M.history_metadata(root, left, oid, title, admitted)
  admitted = admitted or function() return true end
  if not endpoint({ source = 'commit', commit = oid }) then return nil end
  root = vim.uv.fs_realpath(root)
  if not root then return nil end
  local function run(args)
    if admitted() ~= true then return nil end
    local argv = { 'git', '--no-replace-objects', '-C', root, 'cat-file' }
    vim.list_extend(argv, args)
    local result = vim.system(argv, { text = false, timeout = 5000 }):wait()
    if admitted() ~= true or result.code ~= 0 then return nil end
    return result.stdout
  end
  local kind = run({ '-t', oid })
  if kind ~= 'commit\n' then return nil end
  local raw = run({ 'commit', oid })
  local headers = raw and raw:match('^(.-)\n\n')
  if not headers or not headers:match('^tree %x+\n') then return nil end
  if ('\n' .. headers):find('\nparent ', 1, true) then
    if not endpoint(left) or left.source ~= 'commit'
      or not ('\n' .. headers .. '\n'):find('\nparent ' .. left.commit .. '\n', 1, true) then return nil end
    return M.metadata(root, 'history', left, { source = 'commit', commit = oid }, title)
  end
  local value = { root = root, kind = 'history', root_commit = true,
    right = { source = 'commit', commit = oid }, title = title,
    browser_error = 'Root history requires complete immutable patch transport' }
  root_proofs[value] = { root = root, commit = oid }
  return value
end
function M.root_metadata(root, oid, title, admitted) return M.history_metadata(root, nil, oid, title, admitted) end
function M.current(ticket) return live(ticket) end
function M.unsupported(ticket, reason)
  if live(ticket) then ticket.error = reason end
end

-- Render-time endpoint construction, shared by the two host renderers.
function M.metadata(root, kind, left, right, title)
  root = vim.uv.fs_realpath(root)
  if not root or not endpoint(left) or not endpoint(right) then return nil end
  local value = { root = root, kind = kind, left = left, right = right, title = title }
  if left.source == 'commit' and right.source == 'commit' then value.revisions = { right.commit, left.commit }
  elseif left.source == 'index' and right.source == 'working' then value.revisions = { 'working' }
  else value.browser_error = 'This exact comparison cannot be encoded for browser review' end
  return value
end

local function selected(record, range)
  local first, previous, excerpt
  excerpt = {}
  for row = range[1], range[2] do
    local item = record.rows[row]
    if not item or not integer(item.line) then return nil, 'Select supported patch content, not headers' end
    first = first or item
    if item.path ~= first.path or item.side ~= first.side
      or (previous and item.line ~= previous.line + 1) then
      return nil, 'Mixed-side, mixed-path or noncontiguous anchors are unsupported'
    end
    excerpt[#excerpt + 1], previous = item.text, item
  end
  return { root = record.metadata.root, path = first.path, side = first.side,
    revision = { kind = record.metadata.kind, label = record.metadata.title or 'Compared changes',
      left = vim.deepcopy(record.metadata.left), right = vim.deepcopy(record.metadata.right) },
    line_start = first.line, line_end = previous.line, excerpt = table.concat(excerpt, '\n') }
end
local function capture(context, explicit)
  if contexts.validate(context) ~= true then return nil, 'Invalid original source context' end
  local record = records[context.win]
  if record and record.buf ~= context.buf then return nil, 'Host comparison source was replaced' end
  if not record then
    if claimed[context.buf] then return nil, 'Host comparison is unavailable' end
    return nil, nil
  end
  if not live(record) or not record.ready then return nil, record.error or 'Host comparison is transitioning or stale' end
  local range = explicit
  if not range then
    if context.selection then
      if context.selection.kind ~= 'line' then return nil, 'Only complete line selections are supported' end
      range = { math.min(context.selection.anchor[1], context.selection.cursor[1]),
        math.max(context.selection.anchor[1], context.selection.cursor[1]) }
    else range = { context.cursor[1], context.cursor[1] } end
  end
  if not range_ok(range) or range[2] > #record.lines then return nil, 'Invalid comparison selection' end
  range = { range[1], range[2] }
  local meta = record.metadata
  local anchor, error = selected(record, range)
  error = record.anchor_error or error
  if meta.root_commit and anchor and anchor.side ~= 'new' then error = 'Root history supports only new-side anchors' end
  local comparison = { version = meta.root_commit and 2 or 1, root_commit = meta.root_commit,
    owner = 'host', generation = record.generation,
    tab = record.tab, win = record.win, buf = record.buf, changedtick = record.tick,
    kind = meta.kind, root = meta.root, left = vim.deepcopy(meta.left), right = vim.deepcopy(meta.right),
    selection = { first = range[1], last = range[2] }, transport = vim.deepcopy(record.transport) }
  if anchor and not error then comparison.path, comparison.side = anchor.path, anchor.side end
  local function validate()
    return live(record) and record.ready == true and contexts.validate(context) == true
  end
  -- Certified metadata policy (for example staged browser review disabled)
  -- takes precedence over transport availability. A complete patch may still
  -- be anchorable while browser submission remains intentionally unsupported.
  local browser_error = meta.browser_error or record.patch_error
  local result = { root = meta.root, title = meta.title,
    comparison = comparison, validate = validate, browser_error = browser_error, anchor_error = error }
  if anchor and not error then
    result.diff_context = { root = anchor.root, path = anchor.path, side = anchor.side,
      revision = vim.deepcopy(anchor.revision) }
  end
  leases[validate] = { comparison = vim.deepcopy(comparison), anchor = anchor, error = error,
    root = result.root, revisions = vim.deepcopy(result.revisions), diff_context = vim.deepcopy(result.diff_context),
    browser_error = result.browser_error, raw = record.raw, patch_error = record.patch_error }
  return result
end
local function snapshot(range)
  local context, error = contexts.capture(api.nvim_get_current_win())
  if not context then return nil, error end
  return capture(context, range)
end
local function certificate(snapshot_value)
  local comparison = snapshot_value.comparison
  if comparison == nil then return nil, nil end
  local lease = leases[snapshot_value.validate]
  if type(comparison) ~= 'table' or (comparison.version ~= 1 and comparison.version ~= 2) or not lease
    or not vim.deep_equal(comparison, lease.comparison)
    or snapshot_value.root ~= lease.root or not vim.deep_equal(snapshot_value.revisions, lease.revisions)
    or not vim.deep_equal(snapshot_value.diff_context, lease.diff_context)
    or snapshot_value.browser_error ~= lease.browser_error or snapshot_value.anchor_error ~= lease.error then
    return nil, 'Malformed or altered host comparison'
  end
  local ok, accepted = pcall(snapshot_value.validate)
  if not ok or accepted ~= true then return nil, 'Stale host comparison' end
  return lease
end
local function anchor(snapshot_value, range)
  local lease, reason = certificate(snapshot_value)
  if not lease then return nil, reason end
  local comparison = snapshot_value.comparison
  if not range_ok(range) or range[1] ~= comparison.selection.first or range[2] ~= comparison.selection.last then
    return nil, 'Anchor range differs from admitted selection'
  end
  if lease.error then return nil, lease.error end
  return vim.deepcopy(lease.anchor)
end
local function patch(snapshot_value)
  local lease, reason = certificate(snapshot_value)
  if not lease then return nil, reason end
  if lease.patch_error then return nil, lease.patch_error end
  return lease.raw, nil
end
-- Display-only coordinates, never a replacement for an issued anchor lease.
local function locations(win, buf)
  local record = records[win]
  if not live(record) or not record.ready or record.buf ~= buf or record.anchor_error then return end
  local meta = record.metadata
  return meta.root, function(path, side, endpoint_value, first, last, excerpt)
    if not live(record) or (side ~= 'old' and side ~= 'new') then return end
    local expected = meta[side == 'old' and 'left' or 'right']
    if not expected or not vim.deep_equal(expected, endpoint_value) then return end
    local mapping = record.summary or record
    for row, item in pairs(mapping.rows) do
      if item.path == path and item.side == side and item.line == first then
        local anchor = selected(mapping, { row, row + last - first })
        if anchor and anchor.excerpt == excerpt then
          if record.summary then return mapping.display[row] end
          return row
        end
      end
    end
  end
end
function M.adapter()
  return { snapshot = snapshot, cached_snapshot = function(context) return capture(context) end,
    anchor = anchor, patch_version = 1, patch = patch, locations = locations }
end
function M.setup()
  for win in pairs(records) do M.revoke(win) end
  local group = api.nvim_create_augroup('TesseraComparisonSource', { clear = true })
  api.nvim_create_autocmd('BufWinLeave', { group = group, callback = function(event)
    for win, record in pairs(records) do
      if record.buf == event.buf then M.revoke(win) end
    end
  end })
  api.nvim_create_autocmd('WinClosed', { group = group, callback = function(event) M.revoke(tonumber(event.match)) end })
end
return M
