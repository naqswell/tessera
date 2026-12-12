-- Consumer of the approved module-registration v1 contract, not a registry.
local M = { owner = {}, generation = 0, revision = 0 }
local api = vim.api
local source = require('tessera_review.source')
local runtime = require('tessera_review.runtime')

local function empty() return { revision = M.revision, actions = {}, entries = {} } end
local function valid(host, context)
  if not context then return false, 'Source context unavailable' end
  local ok, accepted, reason = pcall(host.context_valid, context)
  return ok and accepted == true, reason or (not ok and tostring(accepted) or 'Source context changed')
end

local function retained(kind, root)
  local readers = {}
  for reader in pairs(require('tessera_review.panel').readers) do
    if reader:valid() and reader.kind == kind and reader.source and reader.source.root == root then
      readers[#readers + 1] = reader
    end
  end
  return readers
end

local function return_or_open(kind, snapshot, open)
  local readers = retained(kind, snapshot.root)
  local function focus(reader)
    if not (reader and reader:valid() and reader.kind == kind and reader.source
      and reader.source.root == snapshot.root) then return end
    -- Entering a window can trigger Neovim's scrolloff correction before any
    -- plugin callback runs. Restore the retained view synchronously so a
    -- read-only module return does not silently move the reader cursor.
    local view = api.nvim_win_call(reader.win, vim.fn.winsaveview)
    api.nvim_set_current_win(reader.win)
    if reader:valid() and api.nvim_get_current_win() == reader.win then
      api.nvim_win_call(reader.win, function()
        if reader:valid() and api.nvim_get_current_win() == reader.win then vim.fn.winrestview(view) end
      end)
    end
  end
  if #readers == 1 then focus(readers[1])
  elseif #readers > 1 then
    local generation = M.generation
    require('tessera_review.host').select(readers, { prompt = 'Choose retained Review view',
      format_item = function(reader) return reader.label .. ' · ' .. reader.source.root .. ' · ' .. reader.buf end },
      function(reader)
        if generation == M.generation and source.matches(snapshot.identity) then focus(reader) end
      end)
  else open(snapshot) end
end

function M.refresh(context)
  if not M.live then return empty() end
  M.context = context -- Keep the issued object itself, never a copied credential.
  local host = M.host
  local recognized, reason = valid(host, context)
  local snapshot, missing
  if recognized then snapshot, reason, missing = source.cached(context) end
  local binding = snapshot and source.binding(snapshot)
  local generation = M.generation
  local function still_valid()
    if generation ~= M.generation or not M.live or M.host ~= host or not valid(host, context) then return false end
    local current = source.cached(context)
    return current ~= nil and source.live(snapshot) and source.live(current) and source.binding(current) == binding
  end
  if snapshot then snapshot.identity = still_valid end
  local actions, entries = {}, {}
  local caps = runtime.capabilities
  local index = M.notes and snapshot and snapshot.comparison and host.change_index
    and host.change_index(context.win, context.buf)
  local function add(id, label, capability, operation, surfaces, extra_reason, kind, requires_core)
    local shortcut = id == 'note' and 'Comment' or id == 'notes' and 'Drafts'
      or id == 'last-turn' and snapshot and snapshot.comparison and 'Last Turn' or nil
    local badge
    if id == 'notes' and snapshot then
      local count = require('tessera_review.note_marks').count(snapshot.root)
      if count > 0 then shortcut, badge = ('Drafts (%d)'):format(count), '◆ ' .. count end
    end
    local progress = id == 'viewed' or id == 'unseen'
    if id == 'viewed' then shortcut = label
    elseif id == 'unseen' then
      local remaining = #index.files - require('tessera_review.viewed').count(index)
      if index.selected then shortcut = 'Next unseen'
      elseif remaining < #index.files or #index.files > 3 then
        shortcut = remaining == 0 and '✓ All seen' or ('%d unseen ›'):format(remaining)
      end
    end
    if id == 'last-turn' and index and index.selected and #index.files > 1 then shortcut = nil end
    local touch = (shortcut or id == 'hub' or id == 'resume-note') and host and host.inline_actions == 1
    local cold_file = touch and missing == 'cold_file' and (context.name ~= '' or id == 'hub')
    local probe = touch and not runtime.probed and runtime.wrapper and runtime.runtime
    local core = require('tessera_review.ui_core')
    local kit = require('tessera_review.presentation')
    local unavailable = (requires_core ~= false and not core.available() and core.diagnostic)
      or ((id == 'notes' or id == 'note' or id == 'last-turn' or id == 'hub' or progress) and not kit.available() and kit.error)
      or extra_reason or (not snapshot and not cold_file and reason)
      or (not caps[capability] and not probe and 'Runtime capability not cached/available; run :ReviewCapabilities')
    actions[#actions + 1] = {
      id = id, label = label, enabled = not unavailable, unavailable_reason = unavailable or nil,
      priority = id == 'viewed' and 120 or id == 'unseen' and 110 or id == 'browser' and 100 or 50,
      run = function(issued)
        if cold_file and not unavailable and issued == context and generation == M.generation
          and M.live and M.host == host and valid(host, context) then
          source.resolve_file(context, id == 'hub')
          if not valid(host, context) then return end
          snapshot = source.cached(context)
          if not snapshot then vim.notify('No Git worktree for this file'); return end
          binding, snapshot.identity = source.binding(snapshot), still_valid
        end
        if unavailable or issued ~= context or not still_valid() then
          vim.notify('Review source changed; open a new interaction')
          return
        end
        local frozen = source.snapshot(snapshot)
        if frozen then operation(frozen) end
      end,
    }
    local selected = false
    if kind and snapshot then
      for _, reader in ipairs(retained(kind, snapshot.root)) do
        if reader.tab == context.tab and reader.buf == context.buf then selected = true end
      end
    end
    entries[#entries + 1] = { id = id, action = id, surfaces = surfaces, selected = selected,
      alongside = id == 'hub' and 'diff' or nil,
      inline_ns = id == 'note' and require('tessera_review.note_marks').button
        or id == 'line' and require('tessera_review.note_marks').marks or nil,
      filter_label = id == 'line' and 'comments' or nil,
      shortcut = shortcut, badge = badge, compact = id == 'note' and 'Note' or id == 'notes' and 'Drafts'
        or id == 'last-turn' and 'Turn' or id == 'unseen' and (index.selected and 'Unseen›' or shortcut)
        or id == 'viewed' and (label == 'Mark viewed' and '□ Seen' or '✓ Seen') or nil }
  end
  if M.notes or M.turn then
    add('hub', 'Review', M.notes and 'notes' or 'turn', function(frozen)
      return_or_open('review-hub', frozen, function(saved) require('tessera_review.hub').open(saved) end)
    end, { 'activity', 'general', 'context' }, nil, 'review-hub')
  end
  if index and #index.files > 0 then
    local viewed = require('tessera_review.viewed')
    if index.selected then
      add('viewed', viewed.label(index), 'notes', function() viewed.toggle(index) end, { 'context' })
    end
    if #index.files > 1 then
      add('unseen', 'Next unviewed file', 'notes', function() viewed.next(index) end, { 'context' })
    end
  end
  add('inbox', 'Inbox', 'inbox', function(frozen) require('tessera_review').open_inbox(frozen) end,
    { 'general' }, nil, nil, false)
  if M.browser == 'plannotator' then
    local surfaces = (M.notes or M.turn) and { 'general', 'context' } or { 'activity', 'general', 'context' }
    add('browser', 'Plannotator', 'browser', function(frozen) require('tessera_review').open(frozen) end,
      surfaces, snapshot and snapshot.browser_error)
  end
  if M.notes then
    if host and host.task_actions == 1 then
      local editor = require('tessera_review.review_notes')
      local form = snapshot and editor.open_form(snapshot.root)
      if form or missing == 'cold_file' then
        add('resume-note', 'Resume note', 'notes', function(frozen)
          local current = editor.open_form(frozen.root)
          if not current or (form and form ~= current) then
            vim.notify('Open note changed · reopen Review')
            return
          end
          editor.resume(current, frozen.root)
        end, form and { 'general', 'task' } or { 'task' }, nil, 'review-note')
      end
    end
    if caps.note_checks then
      add('checks', 'Check fixes', 'note_checks', function(frozen)
        return_or_open('review-checks', frozen, function(saved)
          require('tessera_review.checks').open(saved, saved)
        end)
      end, host and host.task_actions == 1 and { 'general', 'context', 'task' } or { 'general', 'context' }, nil, 'review-checks')
    end
    if host and host.inline_actions == 1 then
      local ids = snapshot and require('tessera_review.note_marks').at(context.buf, context.cursor[1], snapshot.root) or {}
      add('line', 'Line comments', 'notes', function(frozen)
        require('tessera_review.review_notes').line(frozen, ids)
      end, {}, #ids == 0 and 'No comments on this line' or nil)
    end
    add('notes', 'Drafts', 'notes', function(frozen)
      return_or_open('review-notes', frozen, function(saved)
        require('tessera_review.review_notes').list(saved, nil, saved.identity)
      end)
    end, host and host.task_actions == 1 and { 'activity', 'general', 'context', 'task' }
      or { 'activity', 'general', 'context' }, nil, 'review-notes')
    add('note', 'Add note', 'notes', function(frozen)
      require('tessera_review.review_notes').compose(frozen.range, frozen)
    end, { 'general', 'context' }, snapshot and snapshot.anchor_error)
  end
  if M.turn then
    add('last-turn', 'Last Turn', 'turn', function(frozen)
      return_or_open('review-last-turn', frozen, function(saved)
        require('tessera_review.last_turn').open_latest(saved, saved.identity)
      end)
    end, { 'activity', 'general', 'context' }, nil, 'review-last-turn')
  end
  return { revision = M.revision, actions = actions, entries = entries }
end

function M.changed()
  if not M.live or not M.handle or M.updating then return end
  M.updating = true
  M.revision = M.revision + 1
  local ok, presentation = pcall(M.refresh, M.context)
  if not ok then presentation = empty() end
  local called, accepted, reason = pcall(M.handle.update, M.handle, presentation)
  M.error = (not called or accepted ~= true) and (reason or 'Host rejected Review presentation') or nil
  M.updating = false
end

function M.reconcile(force)
  if not M.live then return end
  require('tessera_review.panel').reconcile(force)
end

function M.register()
  if not M.live or M.registering then return end
  local host = require('tessera_review.host').registry()
  if not host then return end
  if M.handle and M.host == host then M.reconcile(true); return end
  M.registering = true
  if M.handle then M.handle:dispose(); M.handle = nil end
  M.host = host
  local ok, handle, reason = pcall(host.register_module, {
    version = 1, id = 'review', label = 'Review', owner = M.owner, refresh = M.refresh_callback,
  })
  M.registering = false
  if not ok or type(handle) ~= 'table' or type(handle.update) ~= 'function'
    or type(handle.dispose) ~= 'function' then
    M.error = reason or (not ok and tostring(handle) or 'Host declined Review registration')
    return
  end
  M.handle = handle
  if M.notes and handle.file_badges then
    local function load_badges(root, publish)
      if M.handle ~= handle or not require('tessera_review.presentation').available()
        or not require('tessera_review.ui_core').available() then return end
      if not runtime.probed then
        runtime.probe(function(caps) if caps.note_attention then load_badges(root, publish) end end)
        return
      end
      if not runtime.capabilities.note_attention then return end
      runtime.call('note_attention', { 'note', 'attention' }, root, nil, function(rc, data)
        if rc ~= 0 or not data or data.version ~= 1 or data.worktree ~= root or type(data.files) ~= 'table' then return end
        local rows = {}
        for path, counts in pairs(data.files) do
          if type(counts) == 'table' then
            rows[path] = { ['◆'] = { count = counts[1], label = counts[1] == 1 and 'draft' or 'drafts' },
              ['!'] = { count = counts[2], label = 'open' } }
          end
        end
        publish(rows)
      end)
    end
    handle:file_badges(load_badges)
    if handle.project_status then
      handle:project_status('hub', function(root, read, publish, surface)
        local form = require('tessera_review.review_notes').open_form(root)
        if form and surface == 'task' then
          publish('Open note · ' .. vim.fn.strtrans(vim.fs.basename(form.context.path))
            .. ' · L' .. form.context.line_start, 'Note', nil, 'Resume note', 'resume-note')
          return
        end
        if not read then
          local count = require('tessera_review.note_marks').count(root)
          if count > 0 then publish('◆' .. count) end
          return
        end
        load_badges(root, function(rows)
          local drafts, open = 0, 0
          for _, row in pairs(rows) do
            drafts = drafts + row['◆'].count
            open = open + row['!'].count
          end
          local labels, marks = {}, {}
          if open > 0 then
            labels[#labels+1], marks[#marks+1] = open .. ' open', '!' .. open
          end
          if drafts > 0 then
            labels[#labels+1], marks[#marks+1] = drafts .. (drafts == 1 and ' draft' or ' drafts'), '◆' .. drafts
          end
          local function summary(remaining)
            if remaining and remaining > open then
              labels[#labels+1] = (remaining - open) .. ' to check'
            end
            if #labels > 0 then
              local checks = open > 0 or (remaining and remaining > 0)
              publish(table.concat(labels, ' · '), table.concat(marks, ' '), nil,
                checks and 'Check fixes' or 'Inspect drafts', checks and 'checks' or 'notes')
            elseif surface == 'task' then
              publish('No open remarks or drafts', '0')
            end
          end
          if surface == 'task' and runtime.capabilities.note_checks then
            runtime.call('note_checks', { 'note', 'checks' }, root, nil, function(rc, result)
              if rc ~= 0 or not result or result.version ~= 1 or result.worktree ~= root
                or type(result.items) ~= 'table' or not vim.islist(result.items) then
                summary(nil)
                return
              end
              local remaining = 0
              for _, item in ipairs(result.items) do
                if type(item) == 'table' and item.decision ~= 'fixed' then remaining = remaining + 1 end
              end
              summary(remaining)
            end)
          else
            summary(nil)
          end
        end)
      end)
    end
  end
  local captured, context = pcall(host.capture_context, api.nvim_get_current_win())
  M.context = captured and context or nil
  M.changed()
  if not M.error then M.reconcile(true) end
end

function M.setup(opts)
  M.teardown()
  M.live = true
  M.notes, M.turn = opts.notes == true, opts.last_turn == true
  -- Provider settings are read once outside refresh; menus consume only this cache.
  M.browser = require('tessera_review.browser_review').provider()
  local generation = M.generation
  M.refresh_callback = function(context)
    if generation ~= M.generation or not M.live then return empty() end
    return M.refresh(context)
  end
  M.group = api.nvim_create_augroup('TesseraReviewRegistration', { clear = true })
  api.nvim_create_autocmd('User', { group = M.group, pattern = 'TesseraHostReady',
    callback = function(event)
      if generation == M.generation and event.data and event.data.version == 1 then M.register() end
    end })
  api.nvim_create_autocmd({ 'WinEnter', 'TabEnter' }, { group = M.group, callback = function()
    vim.schedule(function() if generation == M.generation then M.reconcile() end end)
  end })
  M.register()
end

function M.teardown()
  M.live = false
  M.generation = M.generation + 1
  if M.group then pcall(api.nvim_del_augroup_by_id, M.group); M.group = nil end
  if M.handle then M.handle:dispose(); M.handle = nil end
  M.host, M.context, M.error, M.updating, M.registering = nil, nil, nil, false, false
end
return M
