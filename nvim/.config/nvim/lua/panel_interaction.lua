-- Host fixed-panel feature, MIT (c) 2026 naqswell; see repository LICENSE.
-- Generic Store mechanics live exclusively in the explicit tessera_ui_core
-- dependency. See docs/ui-core-integration.md for provenance and API 1.
local M = {}
local function copy(state)
  local result = {}
  for key, value in pairs(state) do result[key] = value end
  return result
end
function M.initial(lifetime)
  return { lifetime = lifetime, presentation = 0, geometry = 0 }
end
function M.reduce(state, msg)
  local next = copy(state)
  if msg.kind == 'present' then
    if msg.presentation == state.presentation then return state end
    next.presentation, next.failure = msg.presentation, nil
    next.pressed, next.activation, next.pending_navigation, next.menu = nil, nil, nil, nil
  elseif msg.kind == 'geometry' then
    if msg.geometry == state.geometry then return state end
    next.geometry, next.pressed, next.activation, next.menu = msg.geometry, nil, nil, nil
    if msg.cancel_navigation then next.pending_navigation = nil end
    if msg.view_left then next.selected_view = nil end
  elseif msg.kind == 'failed' then
    next.failure, next.pressed, next.activation, next.menu = 'effect_failed', nil, nil, nil
  elseif msg.kind == 'cancel' then
    if not state.pressed and not state.activation then return state end
    next.pressed, next.activation = nil, nil
  elseif msg.kind == 'consumed' then
    if not state.activation or state.activation.token ~= msg.token then return state end
    next.activation = nil
  elseif msg.kind == 'menu_close' then
    if state.menu ~= msg.token then return state end
    next.menu = nil
  elseif msg.presentation ~= state.presentation then return state
  elseif msg.kind == 'navigation_pending' then
    next.pending_navigation, next.navigation_error = msg.request, nil
  elseif msg.kind == 'navigation_result' then
    if msg.lifetime ~= state.lifetime or msg.request ~= state.pending_navigation then return state end
    next.pending_navigation = nil
    if msg.success then next.selected_view = msg.view else next.navigation_error = 'navigation_failed' end
  elseif msg.geometry ~= state.geometry then return state
  elseif msg.kind == 'menu_open' then
    next.menu, next.pressed = msg.token, nil
  elseif msg.kind == 'press' then
    next.selected, next.activation = msg.id or state.selected, nil
    next.pressed = msg.id and { id = msg.id, token = msg.token, row = msg.row, col = msg.col } or nil
  elseif msg.kind == 'release' then
    local p = state.pressed
    next.pressed, next.activation = nil, nil
    if p and msg.id == p.id and msg.row == p.row and msg.col == p.col then
      next.activation = { id = p.id, token = p.token }
    end
  elseif msg.kind == 'activate' then
    next.pressed, next.activation = nil, { id = msg.id, token = msg.token }
  elseif msg.kind == 'select' then
    if state.selected == msg.id and not state.pressed then return state end
    next.selected, next.pressed = msg.id, nil
  else return state end
  return next
end

-- Schema-aware bounded copies only. No native resources or arbitrary graph
-- traversal: unknown fields, metatables and non-scalar leaves are rejected.
local function integer(v) return type(v) == 'number' and v >= 0 and v <= 9007199254740991 and v == math.floor(v) end
local function positive(v) return integer(v) and v > 0 end
local function boolean(v) return type(v) == 'boolean' end
local function enum(...)
  local values = {}
  for _, v in ipairs({ ... }) do values[v] = true end
  return function(v) return type(v) == 'string' and values[v] == true end
end
local function control(v) return type(v) == 'string' and #v <= 64 and v:match('^control:%d+$') ~= nil end
local fields = {
  lifetime = positive, presentation = integer, geometry = integer, id = control,
  selected = control, token = positive, row = integer, col = integer, request = positive,
  menu = positive, pending_navigation = positive, success = boolean, navigation = boolean,
  cancel_navigation = boolean, view_left = boolean,
  view = enum('files', 'module'), selected_view = enum('files', 'module'),
  surface = enum('general', 'context', 'panel'),
  key = enum('<ScrollWheelUp>', '<ScrollWheelDown>', '<ScrollWheelLeft>', '<ScrollWheelRight>'),
  navigation_error = enum('navigation_failed'), failure = enum('effect_failed'),
  origin_ref_id = positive, request_id = positive,
}
local function schema(required, optional)
  local result = {}
  for name in (required or ''):gmatch('%S+') do result[name] = true end
  for name in (optional or ''):gmatch('%S+') do result[name] = false end
  return result
end
local identity = 'lifetime presentation geometry'
local intents = {
  present = schema('presentation'), paint = schema(),
  geometry = schema('geometry', 'cancel_navigation view_left'),
  cancel = schema(identity), menu_close = schema('token'),
  navigation_result = schema('lifetime presentation request success view'),
  press = schema(identity .. ' row col', 'id token'),
  release = schema(identity .. ' row col', 'id'),
  activate = schema(identity .. ' id token'),
  select = schema(identity .. ' id token'),
  focus_content = schema(identity .. ' token'),
  wheel = schema(identity .. ' token key', 'id row col'),
  menu = schema(identity .. ' token', 'navigation surface'),
  navigate = schema(identity .. ' id token'),
}
local messages = {
  present = schema('presentation'), geometry = intents.geometry, cancel = schema(),
  failed = schema(), consumed = schema('token'), menu_close = intents.menu_close,
  navigation_pending = schema('presentation request'),
  navigation_result = intents.navigation_result,
  menu_open = schema('presentation geometry token'),
  press = intents.press, release = intents.release, activate = intents.activate, select = intents.select,
}
local state_schema = schema('lifetime presentation geometry',
  'selected menu pending_navigation selected_view navigation_error failure pressed activation')
local nested = {
  pressed = schema('id token row col'), activation = schema('id token'),
}
local function plain(v) return type(v) == 'table' and getmetatable(v) == nil end
local function project(value, shape, discriminator)
  if not plain(value) then return nil end
  local result, count = {}, 0
  for key, v in pairs(value) do
    count = count + 1
    if count > 16 or type(key) ~= 'string' then return nil end
    if key == 'kind' and discriminator then
      if v ~= discriminator then return nil end
      result.kind = v
    elseif shape[key] == nil then return nil
    elseif nested[key] then
      if not plain(v) then return nil end
      local item, size = {}, 0
      for k, leaf in pairs(v) do
        size = size + 1
        if size > 4 or nested[key][k] == nil or not fields[k](leaf) then return nil end
        item[k] = leaf
      end
      for k in pairs(nested[key]) do if item[k] == nil then return nil end end
      result[key] = item
    else
      if not fields[key](v) then return nil end
      result[key] = v
    end
  end
  for key, required in pairs(shape) do if required and result[key] == nil then return nil end end
  if discriminator and result.kind == nil then return nil end
  if result.kind == 'press' and ((result.id ~= nil) ~= (result.token ~= nil)) then return nil end
  return result
end
function M.snapshot(kind, value)
  if not plain(value) then return nil end
  if kind == 'state' then return project(value, state_schema) end
  local shapes = kind == 'intent' and intents or kind == 'message' and messages
  if shapes then
    if type(value.kind) ~= 'string' or not shapes[value.kind] then return nil end
    return project(value, shapes[value.kind], value.kind)
  end
  if kind == 'label' then
    return project(value, schema('origin_ref_id request_id lifetime'), 'NavigationRequested')
  end
end

-- Feature orchestration only; queues, subject ordering and lifecycle are core's.
function M.executor(adapter)
  return { dispose = adapter.cleanup, execute = function(intent, ctx)
    if not adapter.authorized(intent) then return end
    adapter.record('intent', 'execute')
    local function send(msg)
      local ok = ctx.dispatch(msg)
      if ok then adapter.record('message', 'commit') end
      return ok
    end
    local function publish(label)
      adapter.record('label', 'publish')
      return ctx.publishLabel(label)
    end
    local function effect(kind)
      if not adapter.active() then return end
      local state = ctx.getState()
      if not state or not adapter.active() then return end
      adapter.record('effect', 'execute')
      local ok = pcall(adapter.effect, kind, intent, state, send, publish)
      if not ok and adapter.active() then
        adapter.failed(kind)
        send({ kind = 'failed' })
      end
    end
    local kind = intent.kind
    if kind == 'present' then if send(intent) then effect('paint') end
    elseif kind == 'paint' then effect('paint')
    elseif kind == 'geometry' or kind == 'menu_close' then send(intent)
    elseif kind == 'cancel' then if send({ kind = 'cancel' }) then effect('paint') end
    elseif kind == 'navigation_result' then if send(intent) then effect('navigation_done') end
    elseif kind == 'press' then if send(intent) then effect('focus'); effect('paint') end
    elseif kind == 'release' or kind == 'activate' then if send(intent) then effect('activate'); effect('paint') end
    elseif kind == 'select' then if send(intent) then effect('select'); effect('paint') end
    elseif kind == 'focus_content' then effect('focus_content'); effect('paint')
    elseif kind == 'wheel' then if send({ kind = 'cancel' }) then effect('wheel'); effect('paint') end
    elseif kind == 'menu' then
      if send({ kind = 'menu_open', token = intent.token, presentation = intent.presentation, geometry = intent.geometry }) then effect('menu') end
    elseif kind == 'navigate' then effect('navigate') end
  end }
end
return M
