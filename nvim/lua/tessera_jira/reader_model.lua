-- Feature schema and pure UI reducer. No Neovim, transport or opaque resources.
local M = { MAX_HISTORY = 4096, MAX_QUERY = 1048576, MAX_STATUS = 4096 }
local modes = { list = true, issue = true, context = true, draft = true, submission = true }
local operations = { [""] = true, search = true, issue = true, context = true, draft = true,
  prepare = true, send = true, retry = true, show = true }
local function integer(n) return type(n) == "number" and n >= 0 and n <= 9007199254740991 and n % 1 == 0 end
local function string_limit(n) return function(value) return type(value) == "string" and #value <= n end end
local function enum(values) return function(value) return values[value] == true end end
local function boolean(value) return type(value) == "boolean" end
local function history(value)
  if type(value) ~= "table" or getmetatable(value) ~= nil or #value > M.MAX_HISTORY then return end
  local result, count = {}, 0
  for key, id in pairs(value) do
    if not integer(key) or key < 1 or key > #value or not integer(id) or id < 1 then return end
    result[key], count = id, count + 1
  end
  if count ~= #value then return end
  return result
end
local state_schema = {
  panel = string_limit(64), generation = integer, query = string_limit(M.MAX_QUERY),
  mode = enum(modes), page = integer, detail = integer, offset = integer,
  next = integer, selected = string_limit(65536), pending = enum(operations),
  loading = boolean, status = string_limit(M.MAX_STATUS), error = string_limit(M.MAX_STATUS),
  history = history,
  pending_action = string_limit(64),
}
local intent_schema = {
  kind = enum({ search = true, issue = true, next = true, refresh = true, back = true,
    cancel = true, request = true, result = true, notice = true, overlay = true }),
  panel = string_limit(64), query = string_limit(M.MAX_QUERY), offset = integer, reset = boolean,
  key = string_limit(65536), id = integer, generation = integer,
  mode = enum(modes), status = string_limit(M.MAX_STATUS), selected = string_limit(65536),
}
local message_schema = {
  kind = enum({ begin = true, cancel = true, search = true, issue = true, back = true,
    error = true, notice = true, overlay = true }),
  generation = integer, query = string_limit(M.MAX_QUERY), page = integer, detail = integer,
  offset = integer, next = integer, history = history, selected = string_limit(65536),
  pending = enum(operations), mode = enum(modes), status = string_limit(M.MAX_STATUS),
  pending_action = string_limit(64),
}
local label_schema = { kind = enum({ restore_list = true }), panel = string_limit(64) }
local required = {
  state = { "panel", "generation", "query", "mode", "page", "detail", "offset",
    "pending", "loading", "status", "history" },
  intent = { "kind", "panel" }, message = { "kind", "generation" }, label = { "kind", "panel" },
}

function M.snapshot(kind, value)
  local schema = ({ state = state_schema, intent = intent_schema, message = message_schema, label = label_schema })[kind]
  if not schema or type(value) ~= "table" or getmetatable(value) ~= nil then return end
  local copy = {}
  for key, field in pairs(value) do
    local check = schema[key]
    if not check then return end
    local valid = check(field)
    if not valid then return end
    copy[key] = key == "history" and valid or field
  end
  for _, key in ipairs(required[kind]) do if copy[key] == nil then return end end
  return copy
end

function M.initial(panel, query)
  return { panel = panel, generation = 0, query = query, mode = "list", page = 0, detail = 0,
    offset = 0, history = {}, pending = "", loading = false, status = "Ready" }
end

function M.reduce(state, msg)
  local next_state = assert(M.snapshot("state", state))
  if msg.kind == "begin" or msg.kind == "cancel" then
    if msg.generation ~= state.generation + 1 then return next_state end
    next_state.generation, next_state.error = msg.generation, nil
    next_state.pending = msg.kind == "begin" and msg.pending or ""
    next_state.pending_action = msg.kind == "begin" and (msg.pending_action or msg.pending) or nil
    next_state.loading = msg.kind == "begin"
    if msg.kind == "begin" then next_state.status = "Loading " .. msg.pending .. "..." end
  elseif msg.generation ~= state.generation then
    return next_state
  elseif msg.kind == "notice" then
    next_state.status = msg.status
  else
    next_state.pending, next_state.loading, next_state.error = "", false, nil
    next_state.pending_action = nil
    if msg.kind == "error" then
      next_state.status, next_state.error = msg.status, msg.status
    elseif msg.kind == "search" then
      next_state.query, next_state.page = msg.query, msg.page
      next_state.offset, next_state.next, next_state.history = msg.offset, msg.next, history(msg.history)
      next_state.mode, next_state.selected, next_state.status = "list", nil, "Ready"
    elseif msg.kind == "issue" then
      next_state.mode, next_state.selected, next_state.detail, next_state.status = "issue", msg.selected, msg.detail, "Ready"
    elseif msg.kind == "back" then
      next_state.mode, next_state.selected, next_state.status = "list", nil, "Ready"
      next_state.page, next_state.offset, next_state.next = msg.page, msg.offset, msg.next
      next_state.history = history(msg.history)
    elseif msg.kind == "overlay" then
      next_state.mode, next_state.selected, next_state.status = msg.mode, msg.selected, msg.status
    end
  end
  return next_state
end

return M
