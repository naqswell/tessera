-- Adapter to the host's one module registry; standalone has no registry.
local M = {}
local config = require("tessera_jira.config")
local owner = {}
local api, handle, host, group, last_context
local revision, lifetime = 0, 0
local running, attaching, refreshing = false, false, false
local published = false

local function supported(value)
  return type(value) == "table" and type(value.register_module) == "function"
    and type(value.capture_context) == "function" and type(value.context_valid) == "function"
end

local function prime(win)
  if vim.api.nvim_win_is_valid(win) and vim.w[win].tessera_panel_role ~= "chrome" then
    config.prime(config.native_source(win))
  end
end

local function refresh(context)
  local result = { revision = revision, actions = {}, entries = {} }
  if not running or not config.selected() or not config.context_valid(context) then return result end
  last_context = context
  local binding, status = config.bind_context(context)
  if status == "unselected" then return result end
  local retained = api.retained()
  local available, unavailable = api.capability()
  local enabled = available and (retained ~= nil or binding ~= nil)
  local token, configured = lifetime, config.generation()
  result.actions = { {
    id = "open", label = "Jira", enabled = enabled, priority = 100,
    unavailable_reason = not available and unavailable
      or (not enabled and "No cached Jira binding for this source." or nil),
    run = function(source)
      if not running or token ~= lifetime or configured ~= config.generation()
        or not handle or not published or not api.capability()
        or source ~= context or not config.context_valid(source) then return end
      -- A retired retained reader must not turn an old Return action into Open.
      if retained and api.retained() ~= retained then return end
      api.open(source)
    end,
  } }
  result.entries = { { id = "main", action = "open",
    surfaces = { "activity", "general", "context" },
    selected = retained ~= nil and context.tab == retained.tab } }
  return result
end

local function capture()
  if not supported(host) then return end
  local ok, context = pcall(host.capture_context, vim.api.nvim_get_current_win())
  if ok then return context end
end

function M.reconcile(retry)
  if running and handle and published and not attaching and not refreshing then api.reconcile(host, retry) end
end

function M.changed()
  revision = revision + 1
  if not running or not handle or refreshing then return end
  refreshing = true
  local context = last_context
  if not config.context_valid(context) then context = capture() end
  local ok, accepted, reason = pcall(handle.update, handle, refresh(context))
  refreshing = false
  published = ok and accepted == true
  if not published then
    vim.notify("Jira module presentation rejected: " .. tostring(ok and reason or accepted), vim.log.levels.WARN)
  end
end

local function ready()
  if not running or attaching then return end
  local candidate = rawget(_G, "AgentLayout")
  if not supported(candidate) then return end
  if handle and host == candidate then
    if not published then M.changed() end
    M.reconcile(true)
    return
  end
  attaching = true
  if handle then handle:dispose(); handle = nil; lifetime = lifetime + 1 end
  published = false
  host = candidate
  local ok, value, reason = pcall(host.register_module, {
    version = 1, id = "jira", label = "Jira", owner = owner, refresh = refresh,
  })
  if ok and type(value) == "table" and type(value.update) == "function"
    and type(value.dispose) == "function" then handle = value end
  attaching = false
  if not ok or not handle then
    vim.notify("Jira module registration unavailable: " .. tostring(ok and reason or value), vim.log.levels.WARN)
    return
  end
  if handle.project_status then
    handle:project_status("main", function(root, _, publish)
      local issue = api.current_issue(root)
      if issue then publish(issue.key .. " · " .. issue.summary, issue.key) end
    end)
  end
  last_context = capture()
  M.changed()
  M.reconcile(true)
end

function M.prime_sources()
  for _, win in ipairs(vim.api.nvim_list_wins()) do prime(win) end
end

function M.start(callbacks)
  if running then return end
  api, running = callbacks, true
  lifetime = lifetime + 1
  group = vim.api.nvim_create_augroup("TesseraJiraRegistration", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group, pattern = "TesseraHostReady",
    callback = function(event)
      if type(event.data) == "table" and event.data.version == 1 then ready() end
    end,
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "BufFilePost", "DirChanged", "WinEnter" }, {
    group = group, callback = function()
      if attaching or refreshing or api.transferring() then return end
      prime(vim.api.nvim_get_current_win())
      local token = lifetime
      vim.schedule(function() if running and lifetime == token then M.reconcile() end end)
    end,
  })
  M.prime_sources()
  ready()
end

function M.stop()
  running = false
  published = false
  lifetime = lifetime + 1
  if group then vim.api.nvim_del_augroup_by_id(group); group = nil end
  if handle then handle:dispose(); handle = nil end
  host, last_context = nil, nil
end

return M
