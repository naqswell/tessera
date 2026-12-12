local M = { commands = {}, configured = false }
local api = vim.api

local function snapshot()
  local value, error = require('tessera_review.source').snapshot()
  if not value then vim.notify(error, vim.log.levels.WARN) end
  return value
end
function M.choose_comparison(origin)
  if not require('tessera_review.ui_core').require_ready() then return end
  origin = vim.deepcopy(origin or snapshot())
  if not origin then return end
  local function guard(callback)
    return require('tessera_review.runtime').guard(function(...)
      local source = require('tessera_review.source')
      if source.live(origin) and source.matches(origin.identity) then return callback(...) end
    end)
  end
  local scopes = { 'working', 'uncommitted', 'staged', 'unpushed', 'HEAD', 'Exact range', 'Last Turn' }
  local host = require('tessera_review.host')
  local descriptions = {
    working = 'Edits not yet staged',
    uncommitted = 'Staged, unstaged and new files',
    staged = 'What the next commit includes',
    unpushed = 'Local work since upstream',
    HEAD = 'The latest commit',
    ['Exact range'] = 'Choose two commits to compare',
    ['Last Turn'] = 'Latest saved agent changes',
  }
  host.select(scopes, { prompt = 'Review comparison', describe_item = function(item) return descriptions[item] end }, guard(function(choice)
    if not choice then return end
    if choice == 'Last Turn' then require('tessera_review.last_turn').open_latest(origin); return end
    if choice == 'Exact range' then
      host.input({ prompt = 'Base commit: ' }, guard(function(base)
        if not base or base == '' then return end
        host.input({ prompt = 'Target commit: ' }, guard(function(target)
          if target and target ~= '' then M.open(origin, { target, base }) end
        end))
      end))
    else M.open(origin, { choice }) end
  end))
end
function M.open(origin, revisions)
  if not require('tessera_review.ui_core').require_ready() then return end
  origin = vim.deepcopy(origin or snapshot())
  if origin and revisions and origin.comparison and origin.comparison.transport then
    vim.notify('This source is a captured comparison; select the intended source comparison before opening browser review')
    return
  end
  if origin and origin.browser_error and not revisions then vim.notify(origin.browser_error); return end
  if origin then require('tessera_review.browser_review').open(origin.root,
    revisions or origin.revisions, vim.notify, origin) end
end

function M.open_inbox(origin, thread)
  local source = require('tessera_review.source')
  origin = source.snapshot(origin)
  if not origin or not source.matches(origin.identity) then return end
  local runtime = require('tessera_review.runtime')
  runtime.ensure('inbox', function()
    if not source.matches(origin.identity) then return end
    local argv = { 'inbox', '--open' }
    if thread and thread ~= '' then argv[#argv + 1] = thread end
    runtime.call('inbox', argv, origin.root, nil, function(code, _, _, error)
      if code ~= 0 then vim.notify(error, vim.log.levels.ERROR) end
    end)
  end)
end

local function command(name, callback, opts)
  -- User/host commands are never overwritten or removed by teardown.
  if vim.fn.exists(':' .. name) == 2 then return end
  opts = vim.tbl_extend('force', opts or {}, { desc = 'Tessera Review: ' .. name })
  api.nvim_create_user_command(name, callback, opts)
  M.commands[name] = callback
end

-- Optional adapter for a worktree-bound panel. Use the same picker and
-- exact-recipient checks as Drafts, without launching a browser.
function M.choose_agent(root, valid, done)
  if not M.configured or not valid() then return end
  require('tessera_review.runtime').ensure('agent', function()
    if not valid() then return end
    require('tessera_review.browser_review').choose_agent(root, vim.notify, function(ok)
      if ok then require('tessera_review.hub').changed(root) end
      if valid() then done(ok) end
    end, true, valid)
  end)
end

function M.setup(opts)
  M.teardown()
  opts = opts or {}
  M.configured = true
  require('tessera_review.runtime').setup(opts)
  require('tessera_review.browser_review').on_event = opts.on_event
  require('tessera_review.source').setup(opts.source)
  local host_adapter = opts.presentation
  if type(host_adapter) == 'table' and type(host_adapter.attach_panel) ~= 'function'
    and type(host_adapter.register_module) ~= 'function' then host_adapter = nil end
  require('tessera_review.host').setup(host_adapter)
  require('tessera_review.presentation').setup(opts.presentation)
  require('tessera_review.ui_core').setup()
  require('tessera_review.review_notes').setup(opts.notes == true)
  require('tessera_review.last_turn').setup(opts.last_turn == true)
  command('BrowserReview', function() M.open() end)
  command('Review', function() M.choose_comparison() end)
  command('BrowserReviewResult', function()
    local origin = snapshot()
    if origin then require('tessera_review.browser_review').show_result(origin) end
  end)
  command('ReviewUncommitted', function() M.open(nil, { 'uncommitted' }) end)
  command('ReviewUnpushed', function() M.open(nil, { 'unpushed' }) end)
  command('ReviewAgent', function()
    local origin = snapshot()
    if origin then require('tessera_review.browser_review').choose_agent(
      origin.root, vim.notify, function() end, true, origin.identity) end
  end)
  command('ReviewInbox', function(args)
    local origin = snapshot()
    if origin then M.open_inbox(origin, args.args) end
  end, { nargs = '?' })
  command('ReviewNote', function(args)
    require('tessera_review.review_notes').compose(args.range > 0 and { args.line1, args.line2 } or nil)
  end, { range = true })
  command('ReviewNotes', function() require('tessera_review.review_notes').list() end)
  if opts.notes or opts.last_turn then
    command('ReviewHub', function()
      local origin = snapshot()
      if origin then require('tessera_review.hub').open(origin) end
    end)
  end
  command('ReviewSend', function() require('tessera_review.review_notes').send_selected() end)
  command('LastTurn', function() require('tessera_review.last_turn').open_latest() end)
  command('LastTurnHistory', function() require('tessera_review.last_turn').history() end)
  command('ReviewCapabilities', function()
    -- Explicit warm-up only; registry discovery/menus never execute this.
    snapshot()
    require('tessera_review.runtime').probe(function()
      require('tessera_review.registration').changed()
    end)
  end)
  require('tessera_review.registration').setup(opts)
end

function M.teardown()
  require('tessera_review.registration').teardown()
  require('tessera_review.runtime').teardown()
  require('tessera_review.review_notes').teardown()
  require('tessera_review.last_turn').teardown()
  require('tessera_review.review_welcome').close()
  require('tessera_review.panel').teardown()
  require('tessera_review.browser_review').teardown()
  for name in pairs(M.commands) do
    local current = api.nvim_get_commands({})[name]
    if current and current.definition == 'Tessera Review: ' .. name then pcall(api.nvim_del_user_command, name) end
  end
  M.commands, M.configured = {}, false
end
return M
