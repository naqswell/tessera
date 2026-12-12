local M = {}
local uv = vim.uv
local serial = 0

local function private_directory(path)
  local stat = uv.fs_lstat(path)
  if not stat then
    local ok, err = uv.fs_mkdir(path, 448) -- 0700
    if not ok then
      error(err)
    end
    stat = assert(uv.fs_lstat(path))
  end
  if stat.type ~= "directory" or stat.mode % 512 ~= 448 or stat.uid ~= uv.getuid() then
    error("Snapshot directory must be an owned, private directory (0700): " .. path)
  end
end

local function trusted_ancestors(path)
  local cursor = path
  while true do
    local stat = assert(uv.fs_lstat(cursor))
    local writable = math.floor(stat.mode / 2) % 2 == 1 or math.floor(stat.mode / 16) % 2 == 1
    local sticky_root = stat.uid == 0 and math.floor(stat.mode / 512) % 2 == 1
    if stat.type ~= "directory" or (stat.uid ~= 0 and stat.uid ~= uv.getuid())
      or (writable and not sticky_root) then
      error("Snapshot state has an untrusted ancestor: " .. cursor)
    end
    if cursor == "/" then
      break
    end
    cursor = vim.fs.dirname(cursor)
  end
end

local function state_root()
  local requested = vim.fs.normalize(vim.fn.stdpath("state"))
  assert(requested:sub(1, 1) == "/", "Snapshot state path must be absolute")
  local stat = uv.fs_lstat(requested)
  assert(not stat or stat.type == "directory", "Snapshot state root must not be a symlink")
  local cursor, missing = requested, {}
  while not uv.fs_lstat(cursor) do
    table.insert(missing, 1, vim.fs.basename(cursor))
    cursor = vim.fs.dirname(cursor)
  end
  -- Canonicalize ancestor aliases (e.g. macOS /var and /tmp), then use only
  -- the canonical path. The state root itself may not be a symlink.
  local canonical = assert(uv.fs_realpath(cursor))
  trusted_ancestors(canonical)
  for _, part in ipairs(missing) do
    canonical = canonical .. "/" .. part
    private_directory(canonical)
  end
  private_directory(canonical)
  return canonical
end

function M.save(data, identity, raw_response)
  local root = state_root()
  for _, part in ipairs({ "tessera", "jira", "contexts" }) do
    root = root .. "/" .. part
    private_directory(root)
  end
  serial = serial + 1
  local name = string.format("%s-%s-%s", uv.os_getpid(), uv.hrtime(), serial)
  local target = root .. "/" .. name .. ".json"
  local pending = root .. "/." .. name .. ".pending"
  local bytes = vim.json.encode({
    schema_version = 1,
    source_id = identity.source_id,
    project_root = identity.project_root,
    profile_name = identity.profile_name,
    raw_response = raw_response,
    context = data,
  }) .. "\n"
  local fd, err = uv.fs_open(pending, "wx", 384) -- Exclusive creation, 0600.
  if not fd then
    error(err)
  end
  local ok, result = pcall(function()
    local offset = 0
    while offset < #bytes do
      local n = assert(uv.fs_write(fd, bytes:sub(offset + 1), offset))
      assert(n > 0, "Snapshot write made no progress")
      offset = offset + n
    end
    assert(uv.fs_fchmod(fd, 256)) -- Read-only, 0400.
    assert(uv.fs_fsync(fd))
    assert(uv.fs_close(fd))
    fd = nil
    -- A hard link publishes the complete file atomically and cannot replace
    -- an existing name. Rename is deliberately not used (it can overwrite).
    assert(uv.fs_link(pending, target))
    return target
  end)
  if fd then
    uv.fs_close(fd)
  end
  uv.fs_unlink(pending)
  if not ok then
    error(result)
  end
  return result
end

return M
