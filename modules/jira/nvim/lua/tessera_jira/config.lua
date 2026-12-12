local M = {}
local profiles, projects = {}, {}
local cache, generation = {}, 0
local bindings = setmetatable({}, { __mode = "k" })

function M.generation() return generation end
function M.selected()
  for _, profile in pairs(projects) do if profile ~= false then return true end end
  return false
end

function M.native_source(win)
  if not vim.api.nvim_win_is_valid(win) then return end
  local buf = vim.api.nvim_win_get_buf(win)
  return { win = win, buf = buf, tab = vim.api.nvim_win_get_tabpage(win),
    name = vim.api.nvim_buf_get_name(buf), buftype = vim.bo[buf].buftype,
    cwd = vim.api.nvim_win_call(win, vim.fn.getcwd) }
end

function M.context_valid(context)
  local host = rawget(_G, "AgentLayout")
  if type(host) ~= "table" or type(host.context_valid) ~= "function" then return false end
  local ok, valid = pcall(host.context_valid, context)
  return ok and valid == true
end

local function source_key(source)
  return vim.json.encode({ source.name, source.buftype, source.cwd })
end

function M.cached(source)
  local entry = source and cache[source_key(source)]
  if entry then return vim.deepcopy(entry.value), entry.status end
  return nil, M.selected() and "unavailable" or "unselected"
end

function M.bind_context(context)
  if not M.context_valid(context) then return nil, "invalid context" end
  local value, status = M.cached(context)
  bindings[context] = { value = value, status = status, generation = generation }
  return vim.deepcopy(value), status
end

local function subprocess(value, source_id, label)
  assert(type(value) == "table", label .. " must be a table")
  assert(type(value.command) == "table" and vim.islist(value.command) and #value.command > 0,
    label .. ".command must be a nonempty argument array")
  for _, arg in ipairs(value.command) do
    assert(type(arg) == "string" and arg ~= "", "command arguments must be nonempty strings")
  end
  value.env = value.env or {}
  for key, item in pairs(value.env) do
    assert(type(key) == "string" and type(item) == "string", label .. ".env must contain string keys and values")
  end
  value.env.TESSERA_JIRA_SOURCE_ID = source_id
end

local function environment(overrides)
  local result = vim.fn.environ()
  for key in pairs(result) do
    if key:match("^TESSERA_") then
      result[key] = nil
    end
  end
  for key, value in pairs(overrides) do
    result[key] = value
  end
  return result
end

local function resolve_command(command, root)
  if command[1]:find("/", 1, true) and command[1]:sub(1, 1) ~= "/" then
    command[1] = vim.fs.normalize(vim.fs.joinpath(root, command[1]))
  end
end

function M.setup(options)
  options = options or {}
  assert(options.command == nil and options.jql == nil, "Configure explicit profiles and projects; global Jira defaults are unsupported")
  local next_profiles, next_projects = {}, {}
  for name, profile in pairs(options.profiles or {}) do
    assert(type(name) == "string" and type(profile) == "table", "Invalid Jira profile")
    assert(type(profile.source_id) == "string" and profile.source_id:match("%S"), "profile.source_id is required")
    local copy = vim.deepcopy(profile)
    subprocess(copy, copy.source_id, "profile")
    if copy.handoff ~= nil then
      subprocess(copy.handoff, copy.source_id, "profile.handoff")
    end
    if copy.delivery ~= nil then
      subprocess(copy.delivery, copy.source_id, "profile.delivery")
    end
    if copy.project_handoff ~= nil then
      assert(type(copy.project_handoff) == "boolean" and (not copy.project_handoff or copy.handoff),
        "profile.project_handoff requires a configured handoff command")
    end
    copy.jql = copy.jql or "assignee = currentUser() ORDER BY updated DESC"
    copy.max_results = copy.max_results or 50
    assert(type(copy.jql) == "string", "profile.jql must be a string")
    assert(type(copy.max_results) == "number" and copy.max_results >= 1
      and copy.max_results <= 100 and copy.max_results % 1 == 0,
      "profile.max_results must be an integer from 1 to 100")
    next_profiles[name] = copy
  end
  for root, name in pairs(options.projects or {}) do
    assert(type(root) == "string" and root:sub(1, 1) == "/", "Project roots must be absolute paths")
    local canonical = vim.uv.fs_realpath(root)
    assert(canonical and vim.uv.fs_stat(canonical).type == "directory", "Project root must exist: " .. root)
    assert(name == false or next_profiles[name], "Unknown project profile")
    assert(next_projects[canonical] == nil, "Duplicate canonical project root")
    next_projects[canonical] = name
  end
  profiles, projects = next_profiles, next_projects
  cache, generation = {}, generation + 1
  bindings = setmetatable({}, { __mode = "k" })
end

local function canonical_file(path)
  local real = vim.uv.fs_realpath(path)
  if real then
    return real
  end
  if vim.uv.fs_lstat(path) then
    return nil -- An existing but unresolvable symlink must not gain local scope.
  end
  -- A new, unsaved file can still belong to an existing project. Resolve its
  -- nearest existing ancestor before appending missing path components.
  local tail, cursor = {}, vim.fs.normalize(path)
  while cursor ~= "/" do
    table.insert(tail, 1, vim.fs.basename(cursor))
    cursor = vim.fs.dirname(cursor)
    real = vim.uv.fs_realpath(cursor)
    if real then
      return vim.fs.joinpath(real, unpack(tail))
    end
    if vim.uv.fs_lstat(cursor) then
      return nil
    end
  end
end

local function resolve_source(source)
  local name = source.name
  local path
  if source.buftype == "" and name ~= "" then
    path = canonical_file(name)
  else
    path = vim.uv.fs_realpath(source.cwd)
  end
  local best, selected
  for root, profile in pairs(projects) do
    if path and (path == root or root == "/" or path:sub(1, #root + 1) == root .. "/")
      and (not best or #root > #best) then
      best, selected = root, profile
    end
  end
  if selected == false or not M.selected() then
    return nil, "unselected"
  end
  if not best then
    return nil, "unavailable"
  end
  local profile = vim.deepcopy(profiles[selected])
  resolve_command(profile.command, best)
  if profile.handoff then
    resolve_command(profile.handoff.command, best)
    profile.handoff.environment = environment(profile.handoff.env)
  end
  if profile.delivery then
    resolve_command(profile.delivery.command, best)
    profile.delivery.environment = environment(profile.delivery.env)
  end
  return {
    root = best,
    profile_name = selected,
    profile = profile,
    environment = environment(profile.env),
  }, "available"
end

-- Local source events/setup populate this cache, never registry refresh/menu paint.
function M.prime(source)
  if not source then return end
  local value, status = resolve_source(source)
  cache[source_key(source)] = { value = value, status = status }
end

function M.resolve(context)
  if context ~= nil then
    if not M.context_valid(context) then return nil, "invalid context" end
    local binding = bindings[context]
    if binding then
      if binding.generation ~= generation then return nil, "configuration changed" end
      return vim.deepcopy(binding.value), binding.status
    end
    return M.cached(context)
  end
  local source = M.native_source(vim.api.nvim_get_current_win())
  M.prime(source)
  return M.cached(source)
end

return M
