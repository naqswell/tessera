-- A reminder is a new, explicitly confirmed batch, never a receipt retry.
local runtime = require('tessera_review.runtime')
local host = require('tessera_review.host')
local M = {}

function M.open(origin, submitted)
  local root, reader = origin.root
  local back = { id = 'back', label = 'Back', primary = true, run = function() reader:close() end }
  reader = require('tessera_review.panel').open({ id = 'review-followup', label = 'Preview',
    origin = origin, source = origin, lines = { 'Reading open comments…' }, actions = { back } })
  if not reader then return end
  local function finish(message)
    reader:set({ message }, { back }, false)
    vim.api.nvim_win_set_cursor(reader.win, { 1, 0 })
  end
  local guard = reader:guard(nil, true)
  runtime.call('note_followup', { 'note', 'preview-open' }, root, nil, function(rc, data)
    if not guard() then return end
    local to = data and data.recipient
    if rc ~= 0 or not data or data.version ~= 1 or data.worktree ~= root
      or type(data.body) ~= 'string' or type(data.token) ~= 'string'
      or type(data.count) ~= 'number' or data.count < 1 or type(to) ~= 'table'
      or type(to.host) ~= 'string' or type(to.session) ~= 'string' then
      finish(data and data.status == 'pending' and 'Pending delivery. Check Drafts first.'
        or 'Preview unavailable. Go back and refresh Review.')
      return
    end
    local target = vim.fn.strtrans(to.host .. ' · ' .. to.session)
    local lines = { ('%d still open → %s'):format(data.count, target), 'Original comments and code', '' }
    vim.list_extend(lines, vim.split(data.body, '\n', { plain = true }))
    local busy = false
    local function confirm()
      if busy then return end
      local valid = reader:guard()
      local label = 'Resend ' .. data.count
      host.select({ 'Cancel', label }, { prompt = target .. ' · ' .. vim.fn.strtrans(root),
        confirm = 'Resend', describe_item = function(choice)
          return choice == label and 'Send a new message' or 'Keep reviewing'
        end }, runtime.guard(function(choice)
          if choice ~= label or busy or not valid() then return end
          busy = true
          submitted()
          reader:set({ 'Sending…' }, { back }, false)
          local active = reader:guard(nil, true)
          runtime.call('note_followup', { 'note', 'resend-open', '--expect-recipient', to.host, to.session },
            root, vim.json.encode({ token = data.token }), function(code, result)
              if not active() then return end
              if code == 0 and result and result.status == 'accepted' then
                finish('Sent. Check these comments again after the next edits.')
              elseif result and (result.status == 'pending' or result.status == 'unconfirmed') then
                finish('Delivery not confirmed. Check the receipt in Drafts.')
              else
                finish('Could not confirm delivery. Refresh Review and check Drafts before trying again.')
              end
            end)
        end))
    end
    reader:set(lines, { back, { id = 'resend', label = 'Resend ' .. data.count .. '…',
      priority = 30, run = confirm } }, false)
  end)
end
return M
