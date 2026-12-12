local M = { running = {}, results = {} }
local runtime = require('tessera_review.runtime')

function M.provider()
  local selected = vim.env.TESSERA_NVIM_REVIEW
  if not selected or selected == '' then
    local base = vim.env.XDG_CONFIG_HOME or vim.fs.dirname(vim.fn.stdpath('config'))
    local path = vim.fs.joinpath(base, 'tessera', 'nvim-review')
    if vim.fn.filereadable(path) == 1 then selected = vim.fn.readfile(path)[1] end
  end
  return selected == 'plannotator' and selected or 'none'
end

function M.choose_agent(root, feedback, done, force, identity)
  local source = require('tessera_review.source')
  identity = identity or source.identity()
  local function valid()
    if source.matches(identity) then return true end
    feedback('Review source changed; choose the recipient again for the intended worktree')
    done(false)
    return false
  end
  if not valid() then return end
  runtime.call('agent', { 'agent', '--json' }, root, nil, function(code, data, _, stderr)
    if not valid() then return end
    if code ~= 0 or not data then feedback('Cannot verify assigned agent: ' .. stderr); done(false); return end
    local current = type(data.current) == 'table' and (data.current.to or data.current) or nil
    local connected = false
    for _, agent in ipairs(data.agents or {}) do
      if current and agent.host == current.host and agent.session == current.session then connected = true end
    end
    if connected and not force then done(true); return end
    if not current and #(data.agents or {}) == 0 and not force then
      feedback('No connected agent; feedback remains local')
      done(true)
      return
    end
    local choices = {}
    for _, agent in ipairs(data.agents or {}) do
      choices[#choices + 1] = { label = agent.host .. ' · ' .. agent.session,
        args = { 'agent', agent.host, agent.session } }
    end
    choices[#choices + 1] = { label = current and 'Inspect only · clear agent' or 'Inspect only',
      args = { 'agent', '--clear' } }
    choices[#choices + 1] = { label = 'Cancel' }
    require('tessera_review.host').select(choices, { prompt = root .. ' · '
      .. (current and not connected and 'Assigned agent not connected' or 'Send feedback to'),
      format_item = function(item) return item.label end }, runtime.guard(function(choice)
        if not valid() then return end
        if not choice or not choice.args then done(false); return end
        runtime.call('agent', choice.args, root, nil, function(rc, _, _, error)
          if rc ~= 0 then feedback(error) end
          local hub = package.loaded['tessera_review.hub']
          if rc == 0 and hub then hub.changed(root) end
          done(rc == 0)
        end)
      end))
  end)
end

function M.resolve_unpushed(root, callback)
  local function try(ref, fallback)
    runtime.exec({ 'git', '-C', root, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', ref },
      { text = true, timeout = 5000 }, function(result)
        if result.code ~= 0 then fallback(); return end
        local name = vim.trim(result.stdout or '')
        runtime.exec({ 'git', '-C', root, 'merge-base', 'HEAD', name },
          { text = true, timeout = 5000 }, function(base)
            callback(base.code == 0 and vim.trim(base.stdout or '') or nil, name)
          end)
      end)
  end
  try('@{upstream}', function() try('@{push}', function() callback(nil) end) end)
end

local function completed(root, feedback, code, data, stdout, stderr)
  -- The wrapper announces an unbound review before passing native output
  -- through verbatim. Neither the browser's completion page nor that output
  -- is an Inbox receipt.
  local local_only = vim.startswith(stderr, 'Local inspection only:')
  local delivery = data and type(data.tessera) == 'table' and data.tessera.status
  local status = local_only and (code == 0 and 'Local only · no agent notified' or 'Local review failed · no agent notified') or
    delivery == 'accepted' and code == 0 and 'Inbox accepted feedback' or
    delivery == 'unconfirmed' and 'Delivery unconfirmed' or
    (code == 0 and 'Review closed · no Inbox receipt' or 'Review exited ' .. code)
  M.result = stdout .. (stdout ~= '' and stderr ~= '' and '\n' or '') .. stderr
  M.results[root] = { status = status, output = M.result }
  if M.on_event then
    pcall(M.on_event, root, status, (code ~= 0 or delivery == 'unconfirmed') and 'error' or 'done')
  end
  local hub = package.loaded['tessera_review.hub']
  if hub then hub.browser_completed(root) end
  feedback(status .. ' · :BrowserReviewResult')
end

function M.show_result(origin)
  local result = origin and M.results[origin.root]
  if not result then vim.notify('No Plannotator result for this worktree yet'); return end
  local reader
  reader = require('tessera_review.panel').open({ id = 'review-result', label = 'Browser result',
    source = origin, origin = origin,
    actions = { { id = 'back', label = 'Back', primary = true, run = function() reader:close() end } },
    lines = vim.split(result.status .. '\n' .. result.output, '\n', { plain = true }) })
end

local function open_patch(origin, feedback)
  local source = require('tessera_review.source')
  local frozen, err = source.snapshot(origin)
  if not frozen then feedback(err); return end
  local function valid() return source.live(frozen) and source.matches(frozen.identity) end
  if not valid() then return end
  if frozen.browser_error then feedback(frozen.browser_error); return end
  local c = frozen.comparison
  -- Selection, cursor, path/side and display generation are not payload identity.
  local key = vim.json.encode({ root = frozen.root, transport = c.transport,
    left = c.left, right = c.right })
  if M.running[key] then feedback('This review is already open'); return end
  local bytes
  bytes, err = source.patch(frozen)
  if bytes == nil then feedback(err); return end
  if not valid() then return end
  if bytes == '' then feedback('No changes in the captured comparison'); return end
  runtime.ensure('browser', function()
    if not valid() or M.running[key] then return end
    local token = {}
    M.running[key] = token
    local function finish() if M.running[key] == token then M.running[key] = nil end end
    M.choose_agent(frozen.root, feedback, function(proceed)
      if not proceed or not valid() then finish(); return end
      runtime.call('browser', { 'review', '--patch-file', '-', '--title',
        frozen.title or (vim.fn.fnamemodify(frozen.root, ':t') .. ' · Captured comparison') },
        frozen.root, bytes, function(code, data, stdout, stderr)
          -- Submission owns immutable stdin. Later source revocation neither
          -- cancels the native review nor loses its native result/receipt.
          finish()
          completed(frozen.root, feedback, code, data, stdout, stderr)
        end)
    end, false, frozen.identity)
  end)
end

function M.open(root, revisions, feedback, origin)
  if not require('tessera_review.ui_core').require_ready() then return end
  feedback = feedback or vim.notify
  if M.provider() == 'none' then feedback('Browser review is disabled'); return end
  if origin and origin.comparison and origin.comparison.transport then
    if root ~= origin.root then feedback('Comparison worktree changed'); return end
    return open_patch(origin, feedback)
  end
  if origin and origin.comparison and (origin.comparison.version == 2 or origin.browser_error) then
    feedback(origin.browser_error or 'Root history requires immutable patch transport')
    return
  end
  revisions = vim.deepcopy(revisions or { 'working' })
  if #revisions == 0 then revisions = { 'working' } end
  for _, revision in ipairs(revisions) do
    if type(revision) ~= 'string' or revision == '' or revision:sub(1, 1) == '-' then
      feedback('Invalid comparison revision'); return
    end
  end
  local key = vim.json.encode({ root, revisions })
  local identity = origin and origin.identity or require('tessera_review.source').identity()
  local function valid()
    local source = require('tessera_review.source')
    return (not origin or source.live(origin)) and source.matches(identity)
  end
  if not valid() then return end
  if M.running[key] then feedback('This review is already open'); return end
  runtime.ensure('browser', function()
    if not valid() then return end
    if M.running[key] then return end
    local token = {}
    M.running[key] = token
    local function finish() if M.running[key] == token then M.running[key] = nil end end
    local function capture()
      if not valid() then finish(); return end
      local mode, base = revisions[1], revisions[2]
      local cmd = { 'git', '-C', root, 'diff', '--binary', '--no-ext-diff', '--no-textconv', '--no-color' }
      local native
      if mode == 'working' then native = { '--diff-type', 'unstaged' }
      elseif mode == 'uncommitted' then cmd[#cmd + 1] = 'HEAD'; native = { '--diff-type', 'uncommitted' }
      elseif mode == 'staged' then cmd[#cmd + 1] = '--cached'; native = { '--diff-type', 'staged' }
      elseif mode == 'unpushed' then cmd[#cmd + 1] = base; native = { '--diff-type', 'since-base', '--base', base }
      else
        -- Arbitrary history is always the exact captured static patch.
        vim.list_extend(cmd, { base or mode .. '^', mode })
      end
      cmd[#cmd + 1] = '--'
      runtime.exec(cmd, { text = false, timeout = 15000 }, function(result)
        if not valid() then finish(); return end
        if result.code ~= 0 then finish(); feedback('Cannot capture comparison: ' .. (result.stderr or '')); return end
        local function launch()
          if not valid() then finish(); return end
          local args = { 'review', '--title', vim.fn.fnamemodify(root, ':t') .. ' · ' .. table.concat(revisions, ' vs ') }
          if native then vim.list_extend(args, { '--git', '--no-git-remote-check' }); vim.list_extend(args, native)
          else vim.list_extend(args, { '--patch-file', '-' }) end
          runtime.call('browser', args, root, not native and result.stdout or nil, function(code, data, stdout, stderr)
            finish()
            completed(root, feedback, code, data, stdout, stderr)
          end)
        end
        if result.stdout ~= '' then launch(); return end
        if mode == 'working' or mode == 'uncommitted' or mode == 'unpushed' then
          runtime.exec({ 'git', '-C', root, 'ls-files', '--others', '--exclude-standard' },
            { text = true, timeout = 5000 }, function(files)
              if not valid() then finish(); return end
              if files.code == 0 and files.stdout ~= '' then launch()
              else finish(); require('tessera_review.review_welcome').show(root, revisions, mode, { origin = origin }) end
            end)
        else finish(); require('tessera_review.review_welcome').show(root, revisions, mode, { origin = origin }) end
      end)
    end
    M.choose_agent(root, feedback, function(proceed)
      if not proceed or not valid() then finish(); return end
      if revisions[1] ~= 'unpushed' or revisions[2] then capture(); return end
      M.resolve_unpushed(root, function(base, ref)
        if not valid() then finish(); return end
        if not base then
          finish()
          require('tessera_review.review_welcome').explain(root, { comparison = 'Unpushed changes',
            reason = 'No upstream base is available. Choose another comparison explicitly.', origin = origin })
          return
        end
        revisions = { 'unpushed', base, ref }
        capture()
      end)
    end, false, identity)
  end)
end

function M.teardown() M.running, M.on_event = {}, nil end
return M
