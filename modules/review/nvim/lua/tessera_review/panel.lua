-- Native resource coordinator for one bounded Store per Review reader.
local M = { readers = {} }
local api = vim.api
local row_ns = api.nvim_create_namespace('TesseraReviewActionRows')
local feature = require('tessera_review.reader_state')
local dependency = require('tessera_review.ui_core')

function M.open(spec)
  if not require('tessera_review.presentation').require_ready() then return end
  if not dependency.require_ready() then return end
  local reader = { origin = vim.deepcopy(spec.origin), source = vim.deepcopy(spec.source),
    kind = spec.id, label = spec.label, actions = {}, authority = {}, navigation_authority = {}, paint_serial = 0 }
  function reader:model() return self.store and self.store:getState() end
  setmetatable(reader, { __index = function(self, key)
    local state = self:model()
    if key == 'closed' then return not state or state.closed or self.store:status().lifecycle ~= 'active' end
    if key == 'revision' then return state and state.revision end
    if key == 'menu_pending' then return state and state.menu end
    if key == 'pressed' then return state and state.pressed end
    if key == 'chrome_owner' then return state and state.attachment end
    if key == 'attachment_error' then return state and state.error ~= '' and state.error or nil end
    if key == 'status' and state and state.status_kind ~= '' then
      return { kind = state.status_kind, label = state.status_label, action_id = state.status_action }
    end
  end })
  function reader:native_valid()
    return self.buf and self.win and self.tab and api.nvim_buf_is_valid(self.buf)
      and api.nvim_win_is_valid(self.win) and api.nvim_win_get_buf(self.win) == self.buf
      and api.nvim_win_get_tabpage(self.win) == self.tab
  end
  function reader:valid() return not self.closed and self:native_valid() end
  function reader:origin_valid()
    local o = self.origin
    return o and type(o.win) == 'number' and o.win > 0 and api.nvim_win_is_valid(o.win)
      and api.nvim_win_get_tabpage(o.win) == o.tab and api.nvim_win_get_buf(o.win) == o.buf
      and o.tab ~= self.tab
  end
  function reader:back_to_source()
    if not self:valid() or self.transferring or not self.chrome_win
      or api.nvim_get_current_tabpage() ~= self.tab then return end
    if self:origin_valid() then api.nvim_set_current_win(self.origin.win)
    else vim.notify('Original Review source is unavailable.', vim.log.levels.WARN) end
  end
  function reader:guard(callback, operation)
    -- Dialog authority is distinct from the published action-map revision.
    -- Keep native/opaque resources in this closure, never in Store State.
    local state = self:model()
    local authority, tab, win, buf = self.authority, self.tab, self.win, self.buf
    local navigation_authority = self.navigation_authority
    local source = require('tessera_review.source')
    local binding = source.binding(self.source or {})
    return function(...)
      if not state or not self:valid()
        or (operation and self.navigation_authority ~= navigation_authority)
        or (not operation and self.authority ~= authority)
        or self.tab ~= tab or self.win ~= win or self.buf ~= buf
        or api.nvim_get_current_tabpage() ~= tab then return end
      local current = self:model()
      if not current or (operation and current.navigation ~= state.navigation)
        or (not operation and (current.revision ~= state.revision or current.interaction ~= state.interaction
          or current.sequence ~= state.sequence))
        or source.binding(self.source or {}) ~= binding then return end
      if callback then return callback(...) end
      return true
    end
  end
  function reader:accept(intent)
    if self.closed then return false end
    local admitted = self.store:accept(intent)
    -- Admission is not a completion/success receipt.
    return admitted and self.store:status().lifecycle == 'active'
  end
  local function cleanup()
    if reader.cleaned then return end
    reader.cleaned = true
    if reader.kit_chrome then reader.kit_chrome.dispose(); reader.kit_chrome = nil end
    reader.pending_paint = nil
    M.readers[reader] = nil
    if reader.autocmd then pcall(api.nvim_del_autocmd, reader.autocmd) end
    local handle = reader.handle
    reader.handle = nil
    if handle then pcall(handle.detach, handle) end
    if spec.on_close then pcall(spec.on_close) end
    -- Capture owned identities. Deferred cleanup cannot acquire replacement UI.
    local windows = { { reader.chrome_win, reader.chrome_buf }, { reader.win, reader.buf } }
    local function retire()
      local retry = false
      for _, pair in ipairs(windows) do
        if pair[1] and api.nvim_win_is_valid(pair[1]) and api.nvim_win_get_buf(pair[1]) == pair[2] then
          if not pcall(api.nvim_win_close, pair[1], true) then retry = true end
        end
      end
      for _, pair in ipairs(windows) do
        if pair[2] and api.nvim_buf_is_valid(pair[2]) then
          if not pcall(api.nvim_buf_delete, pair[2], { force = true }) then retry = true end
        end
      end
      return retry
    end
    if retire() then vim.schedule(retire) end
    if reader.return_focus and reader:origin_valid() then pcall(api.nvim_set_current_win, reader.origin.win) end
    local registration = package.loaded['tessera_review.registration']
    if registration then registration.changed() end
  end
  reader.store = feature.new(dependency.core, {
    valid_action = function(id)
      if not reader:valid() or reader.transferring or api.nvim_get_current_tabpage() ~= reader.tab then return false end
      for _, action in ipairs(reader.actions) do
        if action.id == id then return action.enabled ~= false and action.busy ~= true end
      end
      return false
    end,
    transfer = function() return reader:transfer_native() end,
    can_transfer = function() return reader:can_transfer() end,
    menu = function(state) reader:show_menu(state) end,
    paint = function(id)
      local request = reader.pending_paint
      if not request or request.id ~= id then return end
      reader.pending_paint = nil
      reader:paint(request.lines, request.actions)
    end,
    dispose = cleanup,
    onFault = function(code) reader.fault = code end,
  })
  -- Labels are one-time outward requests; native completion is a separate Intent.
  reader.store:labels(function(label)
    if not reader:valid() or reader.transferring or reader.revision ~= label.revision
      or api.nvim_get_current_tabpage() ~= reader.tab then return end
    local action
    for _, item in ipairs(reader.actions) do
      if item.id == label.id and item.enabled ~= false and item.busy ~= true then action = item; break end
    end
    if not action then return end
    local authority = reader.authority
    api.nvim_set_current_win(reader.win)
    if not reader:valid() or reader.revision ~= label.revision
      or reader.authority ~= authority or api.nvim_get_current_win() ~= reader.win then return end
    action.run()
    reader:accept({ type = 'action_done', interaction = label.sequence })
  end)
  function reader:invoke(id, revision)
    self:accept({ type = 'invoke', id = id, revision = revision })
  end
  function reader:invalidate(input_only)
    -- Native authority revokes immediately, even during an active Executor.
    -- The bounded presentation revision commits through the serialized Intent.
    self.authority = {}
    if input_only then self.navigation_authority = {} end
    self.press_position = nil
    return self:accept({ type = input_only and 'leave' or 'invalidate' })
  end
  function reader:menu()
    if not self:valid() or self.transferring then return end
    self:accept({ type = 'menu' })
  end
  function reader:show_menu(state)
    if not self:valid() or self.transferring or not state.menu then return end
    local valid = self:guard()
    local actions = vim.deepcopy(self.actions)
    local content, close, source
    if self.chrome_win then
      content = { id = 'content', label = '← Back to content' }
      close = { id = 'close', label = '× Close' }
      actions[#actions + 1] = content
      actions[#actions + 1] = close
      if self:origin_valid() then
        source = { id = 'source', label = '← Back to source' }
        actions[#actions + 1] = source
      end
    end
    vim.ui.select(actions, { prompt = self.label .. ' actions',
      format_item = function(item) return item.label .. ((item.enabled == false or item.busy) and ' (unavailable)' or '') end },
      function(item)
        if not valid() or not self.menu_pending then return end
        if item and (item == content or item == close or item == source) then
          self:accept({ type = 'dismiss' })
          if not valid() then return end
          if item == close then self:request_close()
          elseif item == source then self:back_to_source()
          else api.nvim_set_current_win(self.win) end
        elseif item and item.enabled ~= false and item.busy ~= true then
          self:accept({ type = 'menu_result', id = item.id, interaction = state.interaction, revision = state.revision })
        else self:accept({ type = 'dismiss' }) end
        vim.schedule(function() if self:valid() then self:reconcile() end end)
      end)
  end
  -- User gestures may require confirmation. Cleanup must always be unconditional.
  function reader:request_close()
    if not self:valid() or self.transferring then return end
    if spec.request_close then return spec.request_close(self) end
    self:close()
  end
  function reader:close()
    if self.closed then return end
    self.authority = {}
    self.navigation_authority = {}
    local focused = api.nvim_get_current_win()
    self.return_focus = focused == self.win and self:native_valid()
      or focused == self.chrome_win or vim.w[focused].tessera_panel_content_win == self.win
    self:accept({ type = 'close' })
    self.store:dispose()
  end
  function reader:fail(code)
    self:accept({ type = 'failure', error = code })
    self.store:dispose()
  end
  function reader:set(lines, actions, status)
    if not self:valid() or self.transferring then return end
    if status ~= nil and status ~= false then
      if type(status) ~= 'table' or getmetatable(status)
        or not vim.tbl_contains({ 'info', 'warning', 'error', 'success', 'busy' }, status.kind)
        or type(status.label) ~= 'string' or #status.label == 0 or #status.label > 128 or status.label:find('[%z\r\n\t]')
        or type(status.action_id) ~= 'string' or #status.action_id > 128 then return false, 'invalid_status' end
      for key in pairs(status) do
        if key ~= 'kind' and key ~= 'label' and key ~= 'action_id' then return false, 'invalid_status' end
      end
    end
    local notice = status == false and nil or status or self.status
    if status == false then notice = nil end
    if notice then
      local enabled = false
      for _, action in ipairs(actions or self.actions) do
        if action.id == notice.action_id and action.enabled ~= false and action.busy ~= true then enabled = true end
      end
      if not enabled then return false, 'invalid_status_action' end
    end
    self.authority, self.press_position = {}, nil
    self.paint_serial = self.paint_serial + 1
    local request = { id = self.paint_serial, lines = lines, actions = actions }
    self.pending_paint = request
    if not self:accept({ type = 'paint', interaction = request.id,
      status_kind = notice and notice.kind or '', status_label = notice and notice.label or '',
      status_action = notice and notice.action_id or '' }) and self.pending_paint == request then
      self.pending_paint = nil
    end
    return true
  end
  function reader:paint(lines, actions)
    if not self:valid() or self.transferring then return end
    local revision = self.revision
    local authority = self.authority
    local function intact() return self:valid() and self.revision == revision and self.authority == authority end
    if lines then
      local view = api.nvim_win_call(self.win, vim.fn.winsaveview)
      if not intact() then return end
      vim.bo[self.buf].modifiable = true
      api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
      if not intact() then return end
      vim.bo[self.buf].modifiable = spec.editable == true
      vim.bo[self.buf].modified = false
      api.nvim_win_call(self.win, function()
        if intact() then
          view.lnum = math.min(view.lnum, api.nvim_buf_line_count(self.buf))
          vim.fn.winrestview(view)
        end
      end)
      if not intact() then return end
    end
    if actions then
      self.actions = actions
      api.nvim_buf_clear_namespace(self.buf, row_ns, 0, -1)
      for _, action in ipairs(actions) do
        if action.first_row then
          local kit = require('tessera_review.presentation').kit
          api.nvim_buf_set_extmark(self.buf, row_ns, action.first_row - 1, 0, {
            end_row = action.first_row, end_col = 0, hl_eol = true,
            hl_group = kit and 'TesseraUIAction' or 'Title' })
        end
      end
    end
    require('tessera_review.panel_handoff').update(self)
  end
  require('tessera_review.panel_handoff').install(reader)
  local initialized = pcall(function()
    reader.buf = api.nvim_create_buf(false, true)
    vim.cmd('tab sbuffer ' .. reader.buf)
    if reader.closed then return end
    reader.tab, reader.win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
    if not reader:valid() then reader.store:dispose(); return end
    vim.bo[reader.buf].bufhidden = 'wipe'
    vim.bo[reader.buf].filetype = spec.filetype or 'text'
    if not reader:valid() then reader.store:dispose(); return end
    vim.bo[reader.buf].modifiable = spec.editable == true
    vim.b[reader.buf].tessera_panel = true
    vim.w[reader.win].tessera_panel_role = 'content'
    vim.wo[reader.win].wrap = spec.filetype ~= 'diff'
    M.readers[reader] = true
    if not reader:create_standalone() then reader.store:dispose(); return end
    reader:accept({ type = 'attachment', attachment = 'standalone', outcome = 'none' })
    vim.keymap.set('n', 'g?', function() reader:menu() end, { buffer = reader.buf })
    vim.keymap.set('n', 'q', function() reader:request_close() end, { buffer = reader.buf })
    reader.autocmd = api.nvim_create_autocmd({ 'WinClosed', 'VimResized', 'WinResized', 'TabLeave' }, {
      callback = function(event)
        if event.event == 'VimResized' then reader:set(nil)
        elseif event.event == 'WinResized' then
          if reader.kit_chrome and reader.kit_chrome.resized() then reader:set(nil) end
        elseif event.event == 'TabLeave' then reader:invalidate(true)
        elseif tonumber(event.match) == reader.win then reader:close() end
      end,
    })
    if not reader:set(spec.lines or { '' }, spec.actions or {}, spec.status) then
      reader:fail('invalid_presentation'); return
    end
    reader:reconcile()
    local registration = package.loaded['tessera_review.registration']
    if registration then registration.changed() end
  end)
  if not initialized then reader:fail('native_open_failed'); return end
  if not reader:valid() then return end
  return reader
end
function M.guard_for(win)
  -- Explicit invocation window only; never infer source/recipient from history.
  for reader in pairs(M.readers) do
    if reader:valid() and (reader.win == win or reader.chrome_win == win
      or vim.w[win].tessera_panel_content_win == reader.win) then return reader:guard() end
  end
end
function M.reconcile(force)
  for reader in pairs(M.readers) do reader:reconcile(force) end
end
function M.teardown()
  local readers = {}
  for reader in pairs(M.readers) do readers[#readers + 1] = reader end
  for _, reader in ipairs(readers) do reader:close() end
end
return M
