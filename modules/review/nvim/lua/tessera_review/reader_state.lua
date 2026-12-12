-- Review feature policy, not Store machinery. No native/domain resources here.
local M = {}
local function number(v) return type(v) == 'number' and v >= 0 and v <= 9007199254740990 and v % 1 == 0 end
local function text(v) return type(v) == 'string' and #v <= 128 end
local schemas = {
  state = { revision = number, interaction = number, menu = 'boolean', pressed = 'boolean',
    attachment = { none = true, standalone = true, host = true }, closed = 'boolean',
    outcome = { none = true, attached = true, rolled_back = true, deferred = true, failed = true },
    error = text, action = text, sequence = number, navigation = number,
    status_kind = text, status_label = text, status_action = text },
  intent = { type = text, revision = number, interaction = number, id = text,
    attachment = text, outcome = text, error = text, status_kind = text, status_label = text, status_action = text },
  message = { type = text, attachment = text, outcome = text, error = text, id = text,
    status_kind = text, status_label = text, status_action = text },
  label = { type = text, id = text, revision = number, sequence = number },
}
function M.snapshot(kind, value)
  local schema = schemas[kind]
  if not schema or type(value) ~= 'table' or getmetatable(value) then return end
  local copy = {}
  for key, item in pairs(value) do
    local check = schema[key]
    if not check then return end
    if type(check) == 'function' then if not check(item) then return end
    elseif type(check) == 'table' then if not check[item] then return end
    elseif type(item) ~= check then return end
    copy[key] = item
  end
  if kind == 'state' then
    for key in pairs(schema) do if copy[key] == nil then return end end
  elseif type(copy.type) ~= 'string' then return end
  return copy
end
function M.initial()
  return { revision = 0, interaction = 0, menu = false, pressed = false,
    attachment = 'none', closed = false, outcome = 'none', error = '', action = '', sequence = 0,
    navigation = 0, status_kind = '', status_label = '', status_action = '' }
end
function M.reduce(state, msg)
  local next = assert(M.snapshot('state', state))
  if msg.type == 'invalidate' or msg.type == 'close' or msg.type == 'failure' then
    next.revision, next.interaction = state.revision + 1, state.interaction + 1
    next.menu, next.pressed, next.action = false, false, ''
    if msg.type == 'close' or msg.type == 'failure' then
      next.closed, next.attachment, next.navigation = true, 'none', state.navigation + 1
    end
    if msg.type == 'failure' then next.error, next.outcome = msg.error, 'failed' end
  elseif msg.type == 'leave' then
    next.navigation = state.navigation + 1
    -- Navigation revokes input, not the unchanged published action map.
    next.interaction = state.interaction + 1
    next.menu, next.pressed, next.action = false, false, ''
  elseif msg.type == 'status' then
    next.status_kind, next.status_label, next.status_action = msg.status_kind, msg.status_label, msg.status_action
  elseif msg.type == 'menu' then
    next.interaction, next.menu, next.pressed = state.interaction + 1, true, false
  elseif msg.type == 'dismiss' then next.menu, next.pressed = false, false
  elseif msg.type == 'press' then
    next.interaction, next.pressed = state.interaction + 1, true
  elseif msg.type == 'attachment' then
    next.attachment, next.outcome, next.error = msg.attachment, msg.outcome, msg.error or ''
  elseif msg.type == 'action' then
    next.menu, next.pressed = false, false
    next.sequence, next.action = state.sequence + 1, msg.id
  elseif msg.type == 'action_done' then next.action = '' end
  return next
end
function M.new(core, effects)
  local store
  store = core.new({
    initialState = M.initial(), snapshot = M.snapshot, reducer = M.reduce,
    executor = {
      execute = function(intent, ctx)
        local state = ctx.getState()
        if not state or state.closed then return end
        if intent.type == 'invalidate' or intent.type == 'leave' or intent.type == 'close' or intent.type == 'failure' then
          ctx.dispatch({ type = intent.type, error = intent.error })
        elseif intent.type == 'menu' then
          ctx.dispatch({ type = 'menu' })
          if store:status().lifecycle == 'active' and effects.menu then effects.menu(ctx.getState()) end
        elseif intent.type == 'press' then ctx.dispatch({ type = 'press' })
        elseif intent.type == 'dismiss' then ctx.dispatch({ type = 'dismiss' })
        elseif intent.type == 'attachment' then
          ctx.dispatch({ type = 'attachment', attachment = intent.attachment,
            outcome = intent.outcome, error = intent.error })
        elseif intent.type == 'paint' then
          ctx.dispatch({ type = 'invalidate' })
          if intent.status_kind ~= nil then
            ctx.dispatch({ type = 'status', status_kind = intent.status_kind,
              status_label = intent.status_label, status_action = intent.status_action })
          end
          if store:status().lifecycle == 'active' then effects.paint(intent.interaction) end
        elseif intent.type == 'transfer' then
          -- No intermediate ownership notification: the native adapter is one
          -- synchronous guarded transaction. A revision invalidates old input.
          if effects.can_transfer and not effects.can_transfer() then return end
          ctx.dispatch({ type = 'invalidate' })
          if store:status().lifecycle ~= 'active' then return end
          local result = effects.transfer()
          if result then ctx.dispatch({ type = 'attachment', attachment = result.attachment,
            outcome = result.outcome, error = result.error }) end
        elseif intent.type == 'invoke' or intent.type == 'menu_result' then
          if intent.revision ~= state.revision or not intent.id then return end
          if intent.type == 'menu_result' and (not state.menu or intent.interaction ~= state.interaction) then return end
          if not effects.valid_action(intent.id) then return end
          ctx.dispatch({ type = 'action', id = intent.id })
          local committed = ctx.getState()
          if not committed or store:status().lifecycle ~= 'active' then return end
          ctx.publishLabel({ type = 'action', id = intent.id,
            revision = committed.revision, sequence = committed.sequence })
        elseif intent.type == 'action_done' and intent.interaction == state.sequence then
          ctx.dispatch({ type = 'action_done' })
        end
      end,
      dispose = effects.dispose,
    },
    onFault = effects.onFault,
  })
  return store
end
return M
