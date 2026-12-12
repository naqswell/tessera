-- Rust owns draft storage, anchor reconciliation, selection and send receipts.
local M = { generation = 0, request = 0 }
local api = vim.api
local runtime = require('tessera_review.runtime')
local function notify(text)
  local host = require('tessera_review.host').api()
  if host and host.touch_feedback and host.touch_feedback(text) then return end
  vim.notify('Review notes: ' .. text)
end
local function origin_or_current(origin, range)
  if origin then return vim.deepcopy(origin) end
  local turn = require('tessera_review.last_turn')
  if turn.is_current() then
    local snapshot = require('tessera_review.source').snapshot(nil, range)
    if snapshot then snapshot.root = turn.worktree() end
    return snapshot
  end
  return require('tessera_review.source').snapshot(nil, range)
end
function M.setup(enabled)
  M.enabled = enabled == true
  if M.enabled then require('tessera_review.note_marks').setup() end
end
function M.available()
  return M.enabled and require('tessera_review.ui_core').available() and runtime.capabilities.notes == true
end
function M.close()
  M.generation = M.generation + 1
  local reader = M.form
  M.form = nil
  if reader then reader:close() end
end

local function body(reader)
  return table.concat(api.nvim_buf_get_lines(reader.buf, 0, -1, false), '\n')
end

function M.resume(reader, root)
  if not reader or M.form ~= reader or not reader:valid() or not reader.origin_snapshot
    or reader.origin_snapshot.root ~= root then return end
  api.nvim_set_current_win(reader.win)
  if reader:valid() and api.nvim_get_current_win() == reader.win then vim.cmd.startinsert() end
end

local function leave(reader)
  if M.form ~= reader then return end
  if reader.saving then notify('Saving draft…'); return end
  if body(reader) == reader.initial then M.close(); return end
  local valid, tick = reader:guard(), api.nvim_buf_get_changedtick(reader.buf)
  require('tessera_review.host').select({ 'Keep writing', 'Save draft', 'Discard edits' },
    { prompt = 'Unsaved note · ' .. vim.fn.strtrans(vim.fs.basename(reader.context.path)) },
    runtime.guard(function(choice)
      if M.form ~= reader or not valid() or reader.saving
        or api.nvim_buf_get_changedtick(reader.buf) ~= tick then return end
      if choice == 'Save draft' then M.save(false)
      elseif choice == 'Discard edits' then M.close()
      elseif api.nvim_get_current_win() == reader.win then vim.cmd.startinsert() end
    end))
end

local function form(context, origin, draft, reply, parent)
  if not require('tessera_review.ui_core').require_ready() then return end
  local function admitted() return draft ~= nil or require('tessera_review.source').live(origin) end
  if not admitted() then return end
  local previous = M.form
  if previous and previous:valid() and not previous.origin_snapshot then return end
  if previous and previous:valid() and (previous.saving or body(previous) ~= previous.initial) then
    if previous.origin_snapshot.root == origin.root then
      M.resume(previous, origin.root)
      notify('Finish the open note first')
    else notify('Finish the open note in the other task first') end
    return
  end
  M.close()
  if not admitted() then return end
  local frozen = vim.deepcopy(context)
  local reader
  reader = require('tessera_review.panel').open({
    id = 'review-note', label = reply and 'Reply' or draft and 'Edit draft' or 'New note',
    origin = parent and { win = parent.win, tab = parent.tab, buf = parent.buf } or origin,
    source = origin, editable = true, request_close = leave,
    lines = vim.split(draft and draft.text or '', '\n', { plain = true }),
    on_close = function()
      if M.form == reader then M.form = nil; M.generation = M.generation + 1 end
      require('tessera_review.hub').changed(origin.root)
    end,
  })
  M.form = reader
  if not reader or not reader:valid() then return end
  if not admitted() then M.close(); return end
  reader.context, reader.origin_snapshot, reader.draft = frozen, vim.deepcopy(origin), draft and vim.deepcopy(draft)
  reader.reply, reader.initial, reader.parent = reply, body(reader), parent
  require('tessera_review.hub').changed(origin.root)
  local range = tostring(frozen.line_start)
  if frozen.line_end ~= frozen.line_start then range = range .. '-' .. frozen.line_end end
  local location = (draft and draft.changed and 'Code changed · ' or '') .. 'L' .. range
    .. ' · ' .. frozen.side .. ' · ' .. vim.fn.strtrans(vim.fs.basename(frozen.path)) .. ' · ' .. frozen.revision.label
  location = vim.fn.strcharpart(vim.fn.strtrans(location), 0, 128)
  while #location > 128 do location = vim.fn.strcharpart(location, 0, vim.fn.strchars(location) - 1) end
  reader:set(nil, {
    { id = 'back', label = 'Back', primary = true, run = function() reader:request_close() end },
    { id = 'save', label = draft and 'Save' or 'Save draft', primary = true, priority = 30,
      run = function() M.save(false) end },
    { id = 'anchor', label = 'Code', primary = true, priority = 20, run = function()
      local excerpt
      excerpt = require('tessera_review.panel').open({ id = 'review-anchor', label = 'Original excerpt',
        origin = { win = reader.win, tab = reader.tab, buf = reader.buf }, source = origin,
        lines = vim.split(frozen.excerpt, '\n', { plain = true }),
        actions = { { id = 'back', label = 'Back', primary = true, run = function() excerpt:close() end } },
        on_close = function()
          vim.schedule(function()
            if M.form == reader and reader:valid() and api.nvim_get_current_win() == reader.win then
              vim.cmd.startinsert()
            end
          end)
        end })
    end },
    { id = 'send', label = 'Send…', enabled = not draft
      and runtime.capabilities.note_send_expected_recipient == true, run = function() M.save(true) end },
  }, { kind = draft and draft.changed and 'warning' or 'info', label = location, action_id = 'anchor' })
  if not require('tessera_review.presentation').kit then
    vim.wo[reader.win].winbar = ' ' .. location:gsub('%%', '%%%%')
  end
  if not admitted() then M.close(); return end
  if reader:valid() then
    vim.cmd.startinsert()
    if not admitted() then M.close() end
  end
end

function M.compose(range, frozen)
  if not require('tessera_review.presentation').require_ready() then return end
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled then notify('capability is disabled'); return end
  -- Capture before help, menus or a composer can change the source focus.
  local origin, err
  if frozen then origin, err = require('tessera_review.source').snapshot(frozen)
  else origin, err = origin_or_current(nil, range) end
  if not origin then notify(err or 'source unavailable'); return end
  local context
  context, err = require('tessera_review.source').anchor(origin, range)
  if not context then notify(err); return end
  origin.root = context.root
  local generation = M.generation
  local reader_valid = require('tessera_review.panel').guard_for(api.nvim_get_current_win())
  runtime.ensure('notes', function()
    if generation ~= M.generation or api.nvim_get_current_tabpage() ~= origin.tab
      or (reader_valid and not reader_valid())
      or not require('tessera_review.source').live(origin)
      or (frozen and not require('tessera_review.source').matches(origin.identity)) then return end
    form(context, origin)
  end)
end

function M.edit_draft(draft, origin, parent)
  if draft.status ~= 'draft' then notify('pending drafts must be retried or explicitly discarded first'); return end
  form(draft, origin, draft, nil, parent)
end

function M.save(send_after)
  local reader = M.form
  if not reader or not reader:valid() or reader.saving then return end
  local submitted = body(reader)
  local text = submitted
  if text:match('^%s*$') then notify('write a note first'); return end
  if reader.reply then text = '> ' .. reader.reply:gsub('\n', '\n> ') .. '\n\n' .. text end
  local context = vim.deepcopy(reader.context)
  local origin = vim.deepcopy(reader.origin_snapshot)
  local generation = M.generation
  local valid = reader:guard()
  if not valid() then return end
  reader.saving = true
  local function finish(code, data, _, stderr)
    if code == 0 then require('tessera_review.hub').changed(origin.root) end
    if generation ~= M.generation or M.form ~= reader then return end
    reader.saving = false
    local saved = code == 0 and type(data) == 'table' and type(data.draft) == 'table' and data.draft.id
    local expected = reader.saved_id or (reader.draft and reader.draft.id)
    if type(saved) == 'string' and saved ~= '' and (not expected or saved == expected) then
      -- Never add the same note twice after a resize or further typing.
      reader.initial, reader.saved_id = submitted, saved
    elseif code == 0 then
      if valid() then notify('Save unconfirmed · check Drafts before retrying') end
      return
    end
    if not valid() then return end
    if code ~= 0 then notify('not saved; text kept: ' .. stderr); return end
    if data and data.draft then require('tessera_review.note_marks').saved(origin.root, data.draft, context) end
    if body(reader) ~= submitted then
      notify('Earlier text saved · save again for new edits')
      return
    end
    M.close()
    if reader.parent and reader.parent == M.sheet and reader.parent:valid()
      and api.nvim_get_current_win() == reader.parent.win then reader.parent.reload() end
    if send_after and not reader.draft and data and data.draft then
      M.list(origin, { data.draft.id })
    else notify(reader.draft and 'draft updated · not sent' or 'draft saved · not sent') end
  end
  local function write()
    if not valid() then reader.saving = false; return end
    if reader.draft or reader.saved_id then
      runtime.call('notes', { 'note', 'update' }, origin.root,
        vim.json.encode({ id = reader.saved_id or reader.draft.id, text = text }), finish)
    else
      context.root, context.text = nil, text
      runtime.call('notes', { 'note', 'add' }, origin.root, vim.json.encode(context), finish)
    end
  end
  if not reader.draft and not reader.saved_id and context.revision.kind == 'last-turn' then
    runtime.call('turn', { 'turn', 'reference', context.revision.iteration }, origin.root, nil, function(code, _, _, stderr)
      if generation ~= M.generation or M.form ~= reader then return end
      if not valid() then reader.saving = false; return end
      if code ~= 0 then reader.saving = false; notify('cannot retain iteration: ' .. stderr); return end
      write()
    end)
  else write() end
end

local function recipient(data)
  local to = type(data.recipient) == 'table' and data.recipient or nil
  return to and (to.to or to) or nil
end

function M.list(origin, only_ids, guard, inspect, accepted)
  if not require('tessera_review.presentation').require_ready() then return end
  if not require('tessera_review.ui_core').require_ready() then return end
  if not M.enabled then notify('capability is disabled'); return end
  origin = origin_or_current(origin)
  if not origin then notify('source unavailable'); return end
  local invoking_tab = api.nvim_get_current_tabpage()
  local reader_valid = require('tessera_review.panel').guard_for(api.nvim_get_current_win())
  local generation = M.generation
  M.request = M.request + 1
  local request = M.request
  runtime.call('notes', { 'note', 'list', '--json' }, origin.root, nil, function(code, data, _, stderr)
    if generation ~= M.generation or request ~= M.request then return end
    if reader_valid and not reader_valid() then return end
    if guard and not require('tessera_review.source').matches(guard) then return end
    if api.nvim_get_current_tabpage() ~= invoking_tab then return end
    if code ~= 0 or not data then notify('cannot list drafts: ' .. stderr); return end
    if data.version ~= 1 or type(data.drafts) ~= 'table' or type(data.pending) ~= 'table' then
      notify('unsupported notes response version or shape'); return
    end
    if data.worktree ~= origin.root then notify('runtime returned a different or missing worktree'); return end
    if origin.update_hub then origin.update_hub('notes', data) end
    require('tessera_review.note_marks').replace(origin.root, data.drafts)
    if inspect then inspect(data.drafts); return end
    if M.sheet then M.sheet:close() end
    local to = vim.deepcopy(recipient(data))
    local lines, ids = { to and ('Recipient: ' .. to.host .. ' · ' .. to.session) or 'No assigned agent', '' }, {}
    local only, rows = {}, {}
    for _, id in ipairs(only_ids or {}) do only[id] = true end
    for _, draft in ipairs(data.drafts or {}) do
      local included = draft.status == 'draft' and draft.selected == true and (not only_ids or only[draft.id])
      if included then ids[#ids + 1] = draft.id end
      if draft.status == 'draft' then rows[#rows + 1] = { first = #lines + 1, draft = draft } end
      lines[#lines + 1] = ('%s %s:%d-%d · %s side · %s'):format(included and '[x]' or '[ ]',
        draft.path, draft.line_start, draft.line_end, draft.side,
        draft.unavailable == true and 'Source unavailable' or draft.changed == true and 'Code changed' or draft.revision.label)
      vim.list_extend(lines, vim.split(draft.text, '\n', { plain = true }))
      lines[#lines + 1] = ''
    end
    if #data.drafts > 0 then
      lines[#lines + 1] = ('%d of %d included'):format(#ids, #data.drafts)
    elseif #data.pending == 0 then
      lines[#lines + 1] = 'No drafts left.'
    end
    local before_banner = #lines
    local banner = 0
    if accepted and #data.pending == 0 then
      table.insert(lines, 1, 'Accepted by Inbox · ' .. accepted.count)
      if not to or to.host ~= accepted.host or to.session ~= accepted.session then
        table.insert(lines, 2, 'Sent to: ' .. accepted.host .. ' · ' .. accepted.session)
        table.insert(lines, 3, '')
      end
      banner = #lines - before_banner
      if runtime.capabilities.note_checks then
        lines[#lines + 1] = 'After edits, tap Check fixes.'
      end
    end
    local sheet
    local function reload(confirmation)
      local valid = sheet:guard()
      if valid() then M.list(origin, only_ids, valid, nil, confirmation) end
    end
    local function mutation(args, input, capability)
      if not sheet:valid() or sheet.busy then return end
      local valid = sheet:guard()
      if not valid() then return end
      sheet.busy = true
      runtime.call(capability or 'notes', args, origin.root, input, function(rc, result, _, error)
        require('tessera_review.hub').changed(origin.root)
        if not sheet:valid() then return end
        sheet.busy = false
        if not valid() then return end
        if rc ~= 0 then
          if result and result.status == 'conflict'
            and (result.code == 'recipient_changed' or result.code == 'pending_batch_changed') then
            notify(result.code .. ' · refreshed state requires a new confirmation')
            reload()
          else notify(error) end
          return
        end
        if capability == 'note_send_expected_recipient' and result and result.status == 'accepted'
          and not result.warning and not result.pending and result.count == #ids then
          reload({ count = result.count, host = to.host, session = to.session })
        else
          notify(result and (result.warning or result.status) or 'updated')
          reload()
        end
      end)
    end
    local function draft_menu(draft)
      if sheet.busy then return end
      if draft.status ~= 'draft' then notify('draft belongs to a pending batch'); return end
      local valid = sheet:guard()
      local select = require('tessera_review.host').select
      select({ 'Edit text', draft.selected and 'Exclude' or 'Include', 'Remove', 'Cancel' },
        { prompt = ('%s · L%d · %s'):format(vim.fn.strtrans(draft.path), draft.line_start, draft.side),
          body = draft.text }, runtime.guard(function(action)
          if not valid() or sheet.busy then return end
          if action == 'Edit text' then M.edit_draft(draft, origin, sheet)
          elseif action == 'Exclude' or action == 'Include' then
            mutation({ 'note', 'update' }, vim.json.encode({ id = draft.id, selected = action == 'Include' }))
          elseif action == 'Remove' then
            select({ 'Keep', 'Remove' }, { prompt = 'Remove local draft?', body = draft.text, confirm = 'Remove' },
              runtime.guard(function(choice)
                if choice == 'Remove' and valid() then mutation({ 'note', 'delete', draft.id }) end
              end))
          end
        end))
    end
    local actions = {
      { id = 'refresh', label = 'Refresh', run = reload },
      { id = 'assign', label = to and 'Reassign agent' or 'Assign agent', priority = not to and #ids > 0 and 20 or 0, run = function()
        local valid = sheet:guard()
        require('tessera_review.browser_review').choose_agent(origin.root, notify, function(ok)
          if ok then require('tessera_review.hub').changed(origin.root) end
          if ok and valid() then reload() end
        end, true, valid)
      end },
      { id = 'edit', label = 'Edit drafts', priority = #data.drafts > 0 and 10 or 0, run = function()
        local valid = sheet:guard()
        require('tessera_review.host').select(data.drafts or {}, { prompt = 'Draft',
          format_item = function(draft) return draft.path .. ' · ' .. draft.text end },
          runtime.guard(function(draft)
            if not draft or not valid() then return end
            draft_menu(draft)
          end))
      end },
    }
    actions[#actions + 1] = { id = 'back', label = 'Back', primary = true, run = function() sheet:close() end }
    for i, entry in ipairs(rows) do
      local draft, first = entry.draft, entry.first + banner
      actions[#actions + 1] = { id = 'draft-' .. i, label = 'Draft ' .. i .. ' · L' .. draft.line_start,
        row_only = true, first_row = first, last_row = first + 1, priority = -1,
        run = function() draft_menu(draft) end }
    end
    if runtime.capabilities.note_checks then
      actions[#actions + 1] = { id = 'checks', label = 'Check fixes', priority = 15, run = function()
        if sheet:valid() then require('tessera_review.checks').open(sheet, origin) end
      end }
    end
    if type(data.pending) == 'table' and #data.pending > 0 then
      for _, pending in ipairs(data.pending) do lines[#lines + 1] = 'Pending delivery · receipt ' .. tostring(pending.receipt) end
      for index, pending in ipairs(data.pending) do
        local receipt = pending.receipt
        if type(receipt) == 'string' and receipt ~= '' then
          actions[#actions + 1] = { id = 'retry-' .. index, label = 'Retry saved receipt ' .. index,
            enabled = runtime.capabilities.receipt_retry == true, run = function()
            -- A stale sheet must never retry a newer worktree batch.
            -- Native send resolves this exact saved receipt and idempotency key.
            mutation({ 'send', receipt }, nil, 'receipt_retry')
          end }
        end
        local batch = pending.batch
        if type(receipt) == 'string' and receipt ~= '' and type(batch) == 'string' and batch ~= '' then
          actions[#actions + 1] = { id = index == 1 and 'discard' or 'discard-' .. index,
            label = 'Discard pending batch ' .. index .. '…',
            enabled = runtime.capabilities.note_discard_expected_batch == true, run = function()
              local valid = sheet:guard()
              require('tessera_review.host').select({ 'Keep pending', 'Discard batch' },
                { prompt = batch .. ' · ' .. receipt .. ' · Native request may already exist', confirm = 'Discard' },
                runtime.guard(function(choice)
                  if choice == 'Discard batch' and valid() then
                    mutation({ 'note', 'discard', '--expect-batch', batch, '--expect-receipt', receipt },
                      '{}', 'note_discard_expected_batch')
                  end
                end))
            end }
        end
      end
    elseif to and #ids > 0 then
      actions[#actions + 1] = { id = 'send', label = 'Send ' .. #ids .. ' → ' .. to.host, priority = 30,
        enabled = runtime.capabilities.note_send_expected_recipient == true, run = function()
          -- Rust atomically checks this confirmed recipient under its binding lock.
          -- Explicit IDs freeze membership, not concurrent edits to draft text.
          local valid = sheet:guard()
          local same_visit = sheet:guard(nil, true)
          local confirmed_ids = vim.deepcopy(ids)
          runtime.call('agent', { 'agent', '--json' }, origin.root, nil, function(agent_code, state)
            if not valid() then return end
            local connected = false
            for _, agent in ipairs(agent_code == 0 and state and state.agents or {}) do
              if agent.host == to.host and agent.session == to.session then connected = true end
            end
            local label = connected and 'Send' or 'Send anyway (agent disconnected)'
            require('tessera_review.host').select({ 'Cancel', label },
              { prompt = ('%d → %s · %s · %s'):format(#confirmed_ids, to.host, to.session, origin.root),
                confirm = connected and 'Send' or 'Send anyway' },
              runtime.guard(function(choice)
                if choice == label and valid() then
                  mutation({ 'note', 'send', '--expect-recipient', to.host, to.session },
                    vim.json.encode({ ids = confirmed_ids }), 'note_send_expected_recipient')
                elseif choice == label and M.sheet == sheet and same_visit()
                  and api.nvim_get_current_win() == sheet.win and not sheet.busy then
                  sheet:set(nil, nil, { kind = 'warning', label = 'Not sent · tap Send', action_id = 'send' })
                end
              end))
          end)
      end }
    end
    sheet = require('tessera_review.panel').open({
      id = 'review-notes', label = 'Drafts', origin = origin, source = origin, lines = lines, actions = actions,
      on_close = function()
        if M.sheet == sheet then M.sheet = nil; M.request = M.request + 1 end
      end,
    })
    M.sheet = sheet
    if sheet then sheet.reload = reload end
  end)
end

-- A marker represents the exact IDs painted at pointer-down. Re-read their
-- state before presenting actions, without opening the worktree Drafts page.
function M.line(origin, ids)
  local source = require('tessera_review.source')
  local marks = require('tessera_review.note_marks')
  local host = require('tessera_review.host')
  local generation = M.generation
  local function valid()
    return generation == M.generation and M.enabled and api.nvim_get_current_win() == origin.win
      and api.nvim_get_current_tabpage() == origin.tab and source.matches(origin.identity)
      and api.nvim_win_get_cursor(origin.win)[1] == origin.cursor[1]
  end
  if not valid() or #ids == 0 then return end
  M.list(origin, nil, valid, function(list)
    local items = {}
    for _, draft in ipairs(list) do
      if vim.tbl_contains(ids, draft.id) and not draft.changed and not draft.unavailable then
        items[#items + 1] = draft
      end
    end
    local function show(draft)
      if not draft or not valid() then return end
      local editable = draft.status == 'draft'
      local choices = editable and { 'Back', 'Edit', 'Reply', 'Delete' } or { 'Back' }
      local title = ('L%d · %s'):format(draft.line_start, editable and 'Draft' or 'Pending delivery')
      host.select(choices, { prompt = title, body = draft.text, line = origin.cursor[1] },
        runtime.guard(function(choice)
          if not valid() or not editable then return end
          if choice == 'Edit' then M.edit_draft(draft, origin)
          elseif choice == 'Reply' then
            -- The notes protocol stores independent anchored drafts, not
            -- server-side threads. Include the quoted text in the new note.
            form({ root = origin.root, path = draft.path, side = draft.side, revision = draft.revision,
              line_start = draft.line_start, line_end = draft.line_end, excerpt = draft.excerpt },
              origin, nil, draft.text)
          elseif choice == 'Delete' then
            host.select({ 'Keep', 'Delete' }, { prompt = 'Delete draft? ' .. draft.text, confirm = 'Delete' },
              runtime.guard(function(answer)
                if not valid() then return end
                if answer ~= 'Delete' then show(draft); return end
                runtime.call('notes', { 'note', 'delete', draft.id }, origin.root, nil, function(rc, data, _, err)
                  if generation ~= M.generation then return end
                  if rc == 0 and data and data.deleted == draft.id then
                    require('tessera_review.hub').changed(origin.root)
                    marks.remove(origin.root, draft.id)
                  elseif valid() then notify(err or 'Could not delete draft') end
                end)
              end))
          end
        end))
    end
    if #items == 0 then notify('Comments changed · markers refreshed')
    elseif #items == 1 then show(items[1])
    else host.select(items, { prompt = 'Line comments', format_item = function(d)
      return vim.fn.strcharpart(d.text:gsub('%s+', ' '), 0, math.max(8, math.min(64, vim.o.columns) - 5))
    end }, runtime.guard(show)) end
  end)
end
function M.send_selected(origin) M.list(origin) end
function M.teardown()
  require('tessera_review.note_marks').teardown()
  M.request = M.request + 1
  M.close()
  if M.sheet then M.sheet:close(); M.sheet = nil end
  M.enabled = false
end
return M
