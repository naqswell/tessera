-- Synchronous, presentation-only handoff of an existing reader's chrome.
local M = {}
local api = vim.api

local function presentation(reader)
  local actions, revision = {}, reader.revision
  local closed = false
  for _, action in ipairs(reader.actions) do
    local id = action.id
    if id == 'close' then closed = true end
    actions[#actions + 1] = { id = id, label = action.label, enabled = action.enabled ~= false,
      busy = action.busy == true, checked = action.checked, unavailable_reason = action.unavailable_reason,
      first_row = action.first_row, last_row = action.last_row, row_only = action.row_only,
      primary = action.primary == true, priority = action.priority or 0, run = function() reader:invoke(id, revision) end }
  end
  -- Consistent primary Close for every attached reader, independent of domain
  -- actions and still available when a feature action is unavailable.
  if not closed then
    actions[#actions + 1] = { id = 'close', label = 'Close', enabled = true, priority = 1000,
      primary = true, run = function() reader:request_close() end }
  end
  return { revision = revision, actions = actions, status = reader.status }
end

function M.update(reader)
  if reader.transferring then return end
  if reader.handle then
    local ok, accepted = pcall(reader.handle.update, reader.handle, presentation(reader))
    if not ok or accepted ~= true then
      reader.rollback_pending = true
      reader:reconcile()
    end
  elseif reader.kit_chrome then
    local ok, result = pcall(reader.kit_chrome.draw)
    if not ok or not result then reader:fail('presentation_failed') end
  end
end

function M.install(reader)
  function reader:remove_standalone()
    if self.kit_chrome then self.kit_chrome.dispose(); self.kit_chrome = nil end
    local win, buf = self.chrome_win, self.chrome_buf
    self.chrome_win, self.chrome_buf = nil, nil
    if win and api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
      api.nvim_win_close(win, true)
    end
    if buf and api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
  end
  function reader:create_standalone()
    if not self:valid() then return false end
    self.chrome_buf = api.nvim_create_buf(false, true)
    vim.bo[self.chrome_buf].bufhidden = 'wipe'
    local buf = self.chrome_buf
    local win = api.nvim_open_win(buf, false, {
      win = self.win, split = 'above', height = 2, style = 'minimal',
    })
    -- WinNew/BufWinEnter can close or replace content before open_win returns.
    if not self:valid() or not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf then
      if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then pcall(api.nvim_win_close, win, true) end
      if api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
      return false
    end
    self.chrome_win = win
    vim.w[self.chrome_win].tessera_panel_role = 'chrome'
    vim.w[self.chrome_win].tessera_panel_content_win = self.win
    vim.wo[self.chrome_win].winfixheight = true
    vim.wo[self.chrome_win].wrap = false
    vim.wo[win].conceallevel = 0
    vim.wo[win].winbar = ''
    self.kit_chrome = require('tessera_review.presentation_chrome').attach(self)
    return self.kit_chrome ~= nil
  end
  function reader:reconcile(force)
    if self.closed or self.transferring then return end
    if not self:valid() then self:close(); return end
    if not require('tessera_review.host').handoff_available() then return end
    local host = require('tessera_review.host').api()
    if not host or type(host.attach_panel) ~= 'function' then return end
    if self.handle and self.attachment_host == host and not self.rollback_pending then return end
    if self.attachment_error and self.attempted_host == host and not force and not self.rollback_pending then return end
    -- Defer hidden views, another focused window, open menus and pressed input.
    if api.nvim_get_current_tabpage() ~= self.tab or api.nvim_get_current_win() ~= self.win
      or self.menu_pending or self.pressed then return end
    self:accept({ type = 'transfer' })
  end
  function reader:can_transfer()
    return self:valid() and not self.transferring and not self.menu_pending and not self.pressed
      and api.nvim_get_current_win() == self.win
      and require('tessera_review.host').handoff_available()
  end
  function reader:transfer_native()
    -- The Store executes this inline, never as a queued native handoff.
    if not self:valid() or self.transferring or api.nvim_get_current_win() ~= self.win then return end
    local host = require('tessera_review.host').api()
    local view, cursor = vim.fn.winsaveview(), api.nvim_win_get_cursor(self.win)
    local revision = self.revision
    self.authority = {}
    local authority = self.authority
    self.transferring = true
    self.attempted_host = host
    local old_handle = self.handle
    local handle
    local function intact()
      return self:valid() and self.revision == revision and self.authority == authority
        and api.nvim_get_current_win() == self.win
    end
    local ok, attached = pcall(function()
      self.handle = nil
      if old_handle then old_handle:detach() end
      if not intact() then return false end
      self:remove_standalone()
      if not intact() then return false end
      if not self.rollback_pending then
        handle = require('tessera_review.host').attach({
          version = 1, id = 'review', label = self.label, tab = self.tab,
          win = self.win, buf = self.buf, origin = self.origin, close = function() self:request_close() end,
        })
      end
      if not intact() or not handle then return false end
      local accepted = handle:update(presentation(self))
      return accepted == true and intact()
    end)
    local result
    if ok and attached then
      self.handle, self.attachment_host = handle, host
      -- Ownership is committed by the Executor only after this returns.
      result = { attachment = 'host', outcome = 'attached' }
    else
      if handle then pcall(handle.detach, handle) end
      self.attachment_host = nil
      local restored = false
      if self:valid() then
        local created, value = pcall(function()
          self:remove_standalone()
          if not self:valid() then return false end
          return self:create_standalone()
        end)
        restored = created and value == true
      end
      result = { attachment = restored and 'standalone' or 'none',
        outcome = restored and 'rolled_back' or 'failed', error = 'attachment_failed' }
      if not restored then self.store:dispose() end
    end
    self.rollback_pending = false
    -- Never take focus back after a reentrant native callback moved it.
    if intact() then
      api.nvim_win_set_cursor(self.win, cursor)
      if intact() then vim.fn.winrestview(view) end
    end
    self.transferring = false
    if not self:valid() then self.store:dispose(); return end
    if not self.handle then M.update(self) end
    return result
  end
end
return M
