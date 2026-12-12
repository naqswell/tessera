-- Validation of the explicitly injected host comparison contract, not a host
-- adapter. Native leases stay in closures, never in serialized comparison data.
local M = {}
M.MAX_PATCH_BYTES = 16 * 1024 * 1024
local function integer(n, minimum)
  return type(n) == 'number' and n >= minimum and n < 9007199254740991 and n % 1 == 0
end
local function text(s) return type(s) == 'string' and s ~= '' end
local function plain(value, seen)
  if type(value) ~= 'table' then
    return type(value) == 'string' or type(value) == 'boolean'
      or (type(value) == 'number' and value == value and math.abs(value) < math.huge)
  end
  if getmetatable(value) or seen[value] then return false end
  seen[value] = true
  for k, v in pairs(value) do
    if (type(k) ~= 'string' and type(k) ~= 'number') or not plain(v, seen) then return false end
  end
  seen[value] = nil
  return true
end
local function endpoint(e)
  if type(e) ~= 'table' then return false end
  for key in pairs(e) do
    if key ~= 'source' and key ~= 'commit' and key ~= 'stage' then return false end
  end
  if e.source == 'working' then return e.commit == nil and e.stage == nil end
  if e.source == 'index' then return e.stage == 0 and e.commit == nil end
  return e.source == 'commit' and type(e.commit) == 'string'
    and (#e.commit == 40 or #e.commit == 64) and e.commit:match('^[0-9a-fA-F]+$') ~= nil and e.stage == nil
end
local function path(p)
  return text(p) and p:sub(1, 1) ~= '/' and not p:find('%z')
    and not ('/' .. p .. '/'):find('/%.%./') and not ('/' .. p .. '/'):find('/%./')
end
function M.range(value)
  if type(value) ~= 'table' or #value ~= 2 or not integer(value[1], 1) or not integer(value[2], 1) then
    return nil, 'Invalid comparison selection'
  end
  for k in pairs(value) do if k ~= 1 and k ~= 2 then return nil, 'Invalid comparison selection' end end
  return { math.min(value[1], value[2]), math.max(value[1], value[2]) }
end
function M.live(snapshot)
  if not snapshot.comparison then return true end
  if type(snapshot.validate) ~= 'function' then return false end
  local ok, valid = pcall(snapshot.validate)
  return ok and valid == true
end
function M.call(hook, ...)
  if hook == nil then return nil end
  if type(hook) ~= 'function' then return nil, 'Invalid comparison hook' end
  local ok, value, err = pcall(hook, ...)
  if not ok then return nil, 'Comparison hook failed: ' .. tostring(value) end
  if value == nil and err == nil then return nil end
  if value == nil and text(err) then return nil, err end
  if type(value) ~= 'table' or err ~= nil or getmetatable(value) then
    return nil, 'Malformed comparison hook result'
  end
  return value
end
local function transport(t)
  if type(t) ~= 'table' or getmetatable(t) then return false end
  local fields = { version = true, kind = true, format = true, encoding = true, scope = true, bytes = true, sha256 = true }
  for key in pairs(t) do if not fields[key] then return false end end
  return t.version == 1 and t.kind == 'patch' and t.format == 'git-unified'
    and t.encoding == 'utf-8' and t.scope == 'comparison'
    and integer(t.bytes, 0) and t.bytes <= M.MAX_PATCH_BYTES
    and type(t.sha256) == 'string' and #t.sha256 == 64 and t.sha256:match('^[0-9a-f]+$') ~= nil
end
function M.certify(value, native, range, adapter)
  local c = value.comparison
  local bad = 'Invalid or conflicting comparison metadata'
  if type(c) ~= 'table' or not plain(c, {}) then return nil, bad end
  local root_commit = c.version == 2
  if (c.version ~= 1 and not root_commit) or c.owner ~= 'host'
    or (root_commit and (c.root_commit ~= true or c.kind ~= 'history' or c.left ~= nil
      or not endpoint(c.right) or c.right.source ~= 'commit' or (c.side ~= nil and c.side ~= 'new')))
    or (not root_commit and (c.root_commit ~= nil or not endpoint(c.left)))
    or not integer(c.generation, 0) or not integer(c.changedtick, 0)
    or not vim.tbl_contains({ 'working', 'staged', 'compare', 'history' }, c.kind)
    or not integer(c.tab, 1) or not integer(c.win, 1) or not integer(c.buf, 1)
    or not text(c.root) or c.root:sub(1, 1) ~= '/' or c.root:find('%z') or c.root ~= value.root
    or not endpoint(c.right) or type(value.validate) ~= 'function'
    or (c.kind == 'history' and (c.right.source ~= 'commit'
      or (not root_commit and c.left.source ~= 'commit')))
    or c.tab ~= native.tab or c.win ~= native.win or c.buf ~= native.buf
    or not vim.api.nvim_win_is_valid(native.win) or not vim.api.nvim_buf_is_valid(native.buf)
    or vim.api.nvim_win_get_buf(native.win) ~= native.buf
    or vim.api.nvim_win_get_tabpage(native.win) ~= native.tab
    or (native.changedtick ~= nil and c.changedtick ~= native.changedtick)
    or c.changedtick ~= vim.api.nvim_buf_get_changedtick(native.buf) then return nil, bad end
  local s = c.selection
  if type(s) ~= 'table' or not integer(s.first, 1) or not integer(s.last, 1) or s.first > s.last
    or s.first ~= range[1] or s.last ~= range[2]
    or s.last > vim.api.nvim_buf_line_count(native.buf) then return nil, bad end
  for _, key in ipairs({ 'browser_error', 'anchor_error' }) do
    if value[key] ~= nil and not text(value[key]) then return nil, bad end
  end
  if value.title ~= nil and not text(value.title) then return nil, bad end
  if c.path ~= nil and not path(c.path) then return nil, bad end
  if c.side ~= nil and c.side ~= 'old' and c.side ~= 'new' then return nil, bad end
  if (not c.path or not c.side) and not value.anchor_error then return nil, bad end
  local revisions
  if not root_commit and c.left.source == 'commit' and c.right.source == 'commit' then
    revisions = { c.right.commit, c.left.commit }
  elseif not root_commit and c.left.source == 'index' and c.right.source == 'working' then revisions = { 'working' } end
  if value.revisions ~= nil then
    if not revisions or not vim.deep_equal(value.revisions, revisions) then return nil, bad end
  elseif not value.browser_error and c.transport == nil then return nil, bad end
  if c.transport ~= nil and (not transport(c.transport) or value.revisions ~= nil
    or not adapter or adapter.patch_version ~= 1 or type(adapter.patch) ~= 'function') then return nil, bad end
  local d = value.diff_context
  if d ~= nil then
    if type(d) ~= 'table' or not plain(d, {}) or d.root ~= c.root or d.path ~= c.path or d.side ~= c.side
      or type(d.revision) ~= 'table' or not vim.deep_equal(d.revision.left, c.left)
      or not vim.deep_equal(d.revision.right, c.right) then return nil, bad end
  end
  if not M.live(value) then return nil, 'Comparison lease expired' end
  local result = {}
  for _, key in ipairs({ 'root', 'revisions', 'title', 'diff_context', 'browser_error', 'anchor_error', 'comparison' }) do
    if value[key] ~= nil and not plain(value[key], {}) then return nil, bad end
    result[key] = vim.deepcopy(value[key])
  end
  result.validate = value.validate
  return result
end
function M.anchor(snapshot, range, hook)
  local c = snapshot.comparison
  if not M.live(snapshot) then return nil, 'Comparison lease expired' end
  local admitted = { c.selection.first, c.selection.last }
  if not vim.deep_equal(range, admitted) then return nil, 'Comparison selection changed' end
  if c.kind == 'history' and ((c.version ~= 2 and c.left.source ~= 'commit') or c.right.source ~= 'commit') then
    return nil, 'History anchors require two exact commits'
  end
  if snapshot.anchor_error then return nil, snapshot.anchor_error end
  local value, err = M.call(hook, vim.deepcopy(snapshot), vim.deepcopy(range))
  if not value then return nil, err or 'Comparison anchor unavailable' end
  if not M.live(snapshot) then return nil, 'Comparison lease expired' end
  if not plain(value, {}) or value.root ~= c.root or value.path ~= c.path or value.side ~= c.side
    or not integer(value.line_start, 1) or not integer(value.line_end, 1) or value.line_end < value.line_start
    or type(value.excerpt) ~= 'string' or type(value.revision) ~= 'table'
    or not text(value.revision.kind) or not text(value.revision.label)
    or (c.kind == 'history' and value.revision.kind ~= 'history')
    or not vim.deep_equal(value.revision.left, c.left) or not vim.deep_equal(value.revision.right, c.right) then
    return nil, 'Invalid comparison anchor'
  end
  if c.version == 2 then
    if snapshot.title ~= nil and value.revision.label ~= snapshot.title then return nil, 'Root history label changed' end
    for key in pairs(value.revision) do
      if key ~= 'kind' and key ~= 'label' and key ~= 'right' then return nil, 'Invalid root history revision' end
    end
  end
  return vim.deepcopy(value)
end
-- Validate without decoding/normalizing: ASCII runs stay in native string code.
local function utf8(bytes)
  local i = 1
  while true do
    i = bytes:find('[\128-\255]', i)
    if not i then return true end
    local a, b, c, d = bytes:byte(i, i + 3)
    local function continuation(n) return n and n >= 128 and n <= 191 end
    if a >= 194 and a <= 223 and continuation(b) then i = i + 2
    elseif a >= 224 and a <= 239 and continuation(b) and continuation(c)
      and (a ~= 224 or b >= 160) and (a ~= 237 or b <= 159) then i = i + 3
    elseif a >= 240 and a <= 244 and continuation(b) and continuation(c) and continuation(d)
      and (a ~= 240 or b >= 144) and (a ~= 244 or b <= 143) then i = i + 4
    else return false end
  end
end
function M.patch(snapshot, adapter)
  local t = snapshot.comparison and snapshot.comparison.transport
  if not transport(t) or not adapter or adapter.patch_version ~= 1 or type(adapter.patch) ~= 'function' then
    return nil, 'Unsupported comparison patch transport'
  end
  if not M.live(snapshot) then return nil, 'Comparison lease expired' end
  local ok, bytes, err = pcall(adapter.patch, vim.deepcopy(snapshot))
  if not ok then return nil, 'Comparison patch hook failed' end
  if not M.live(snapshot) then return nil, 'Comparison lease expired' end
  if bytes == nil and text(err) then return nil, err end
  if type(bytes) ~= 'string' or err ~= nil then return nil, 'Claimed comparison patch unavailable' end
  if #bytes > M.MAX_PATCH_BYTES or #bytes ~= t.bytes or bytes:find('%z') or not utf8(bytes)
    or vim.fn.sha256(bytes) ~= t.sha256 then return nil, 'Comparison patch bytes do not match the descriptor' end
  for line in bytes:gmatch('[^\n]+') do
    if line:match('^GIT binary patch\r?$') or line:match('^Binary files .+ differ\r?$')
      or line:match('^diff %-%-cc ') or line:match('^diff %-%-combined ') or line:match('^@@@') then
      return nil, 'Binary and combined merge patches are unsupported'
    end
  end
  if not M.live(snapshot) then return nil, 'Comparison lease expired' end
  return bytes
end
return M
