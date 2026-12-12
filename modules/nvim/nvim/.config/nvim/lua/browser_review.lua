-- Optional browser providers share the comparison already selected in Neovim.
local M = { running = {}, checks = {} }

local function key(root, revisions) return vim.json.encode({ root, revisions }) end
function M.invalidate() M.checks = {} end

function M.provider()
  local selected = vim.env.TESSERA_NVIM_REVIEW
  if not selected or selected == '' then
    local path = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath('config')), 'tessera', 'nvim-review')
    if vim.fn.filereadable(path) == 1 then selected = vim.fn.readfile(path)[1] or '' end
  end
  selected = selected or 'none'
  if selected == 'none' or selected == 'plannotator' then return selected end
  return 'none' -- An invalid setting must not silently select a different provider.
end

function M.label() return 'Review' end

function M.available(root, revisions, onchange)
  if M.provider() ~= 'plannotator' or vim.fn.executable('pln') ~= 1 then return false end
  -- Keep the entry point visible even when the selected comparison is empty;
  -- the empty state offers an explicit choice instead of hiding Review.
  local id = key(root, revisions)
  local entry = M.checks[id] or {}
  entry.onchange = onchange
  M.checks[id] = entry
  return true
end

function M.show_result()
  if M.result and vim.api.nvim_buf_is_valid(M.result) then
    vim.cmd('botright split')
    vim.api.nvim_win_set_buf(0, M.result)
  else vim.notify('No Plannotator result yet') end
end

function M.choose_agent(root, feedback, done, force)
  local function query(command, options, callback)
    local ok, err = pcall(vim.system, command, options, vim.schedule_wrap(callback))
    if not ok then feedback('Cannot select review agent: ' .. tostring(err)); done(false) end
  end
  -- Probe help before using the new command: older pln treats unknown words as review targets.
  query({ 'pln', '--help' }, { text = true, timeout = 5000 }, function(help)
    if not (help.stdout or ''):find('agent --clear', 1, true) then done(true); return end
    query({ 'pln', 'agent', '--json' }, { cwd = root, text = true, timeout = 15000 }, function(result)
      local ok, state = pcall(vim.json.decode, result.stdout or '')
      if result.code ~= 0 or not ok or type(state) ~= 'table' then
        feedback('No agent connection confirmed; final feedback stays local unless a worktree agent is assigned')
        done(true); return
      end
      local current = type(state.current) == 'table' and state.current or nil
      local connected = false
      if current then
        local to = current.to or current
        for _, agent in ipairs(state.agents or {}) do
          if agent.host == to.host and agent.session == to.session then connected = true; break end
        end
      end
      if not force and connected then done(true); return end
      local stale = current and not connected
      local entries = {}
      local function assign(args)
        query(args, { cwd = root, text = true, timeout = 15000 }, function(saved)
          if saved.code ~= 0 then feedback(vim.trim(saved.stderr or 'Cannot assign agent')) end
          done(saved.code == 0)
        end)
      end
      for _, agent in ipairs(state.agents or {}) do
        entries[#entries + 1] = { label = agent.host .. ' · ' .. agent.session:sub(1, 8)
          .. (agent.label and ' · ' .. agent.label or ''),
          action = function() assign({ 'pln', 'agent', agent.host, agent.session }) end }
      end
      entries[#entries + 1] = { label = 'Inspect only', action = function() assign({ 'pln', 'agent', '--clear' }) end }
      if stale then
        entries[#entries + 1] = { label = 'Cancel', action = function() done(false) end }
      end
      if #(state.agents or {}) == 0 and not stale then
        feedback('No connected agent for this repository; use pln agent after connecting it')
        done(true); return
      end
      require('layout_ui').actions(entries, stale and 'Assigned agent not connected' or 'Send feedback to',
        nil, nil, nil, function(confirmed)
        if not confirmed then done(false) end
      end)
    end)
  end)
end

function M.resolve_unpushed(root, callback)
  local function merge_base(ref)
    local ok = pcall(vim.system, { 'git', '-C', root, 'merge-base', 'HEAD', ref },
      { text = true, timeout = 5000 }, vim.schedule_wrap(function(result)
        local base = vim.trim(result.stdout or '')
        if result.code == 0 and base ~= '' then callback(base, ref)
        else callback(nil, 'No upstream base; showing uncommitted changes') end
      end))
    if not ok then callback(nil, 'No upstream base; showing uncommitted changes') end
  end
  local function try(refname, onfail)
    local ok = pcall(vim.system, { 'git', '-C', root, 'rev-parse', '--abbrev-ref', '--symbolic-full-name', refname },
      { text = true, timeout = 5000 }, vim.schedule_wrap(function(result)
        local ref = vim.trim(result.stdout or '')
        if result.code == 0 and ref ~= '' then merge_base(ref) else onfail() end
      end))
    if not ok then onfail() end
  end
  -- Prefer the configured upstream; @{push} can still infer a destination.
  try('@{upstream}', function() try('@{push}', function()
    callback(nil, 'No upstream branch; showing uncommitted changes')
  end) end)
end

local function empty_review(root, revisions, feedback)
  local label = (revisions[1] == 'working' or revisions[1] == nil) and 'Working changes'
    or revisions[1] == 'unpushed' and 'Unpushed changes'
    or revisions[1] == 'uncommitted' and 'Uncommitted changes'
    or revisions[1] == 'staged' and 'Staged changes'
    or ('Comparison ' .. tostring(revisions[1]))
  require('review_welcome').show(root, revisions, label)
end

function M.open(root, revisions, feedback)
  local provider = M.provider()
  if provider == 'none' then feedback('Browser review is disabled'); return end
  if vim.fn.executable('pln') ~= 1 then feedback('Install Tessera Review to provide pln'); return end
  local key = vim.json.encode({ root, revisions })
  if M.running[key] then feedback('This Plannotator review is already open'); return end
  -- Reserve before the asynchronous capture so repeated clicks cannot race.
  M.running[key] = true
  local function capture_comparison()
  local cmd = { 'git', '-C', root, 'diff', '--binary', '--no-ext-diff', '--no-textconv', '--no-color' }
  if revisions[1] == 'staged' then cmd[#cmd + 1] = '--cached'
  elseif revisions[1] == 'uncommitted' then cmd[#cmd + 1] = 'HEAD'
  elseif revisions[1] == 'unpushed' then cmd[#cmd + 1] = revisions[2]
  elseif revisions[1] ~= 'working' then
    cmd[#cmd + 1] = revisions[2] or revisions[1] .. '^'
    cmd[#cmd + 1] = revisions[1]
  end
  cmd[#cmd + 1] = '--'
  local capturing, capture_error = pcall(vim.system, cmd, { text = true, timeout = 15000 }, vim.schedule_wrap(function(capture)
    if capture.code ~= 0 then
      M.running[key] = nil; feedback('Cannot capture comparison: ' .. vim.trim(capture.stderr or '')); return
    end
    -- Native Git modes keep Plannotator's own live-thread context. Arbitrary
    -- historical ranges remain exact static inspections, never a different diff.
    local function start(native, inbox)
      if native then
        feedback(inbox and 'Use the normal Send Feedback button. A saved worktree assignment controls agent delivery.'
          or 'Local review: agent delivery is not confirmed. Start Inbox and select the worktree agent first')
      else
        feedback('Exact history snapshot; Send Feedback uses the saved worktree agent, if assigned')
      end
      local comparison = revisions[1] == 'unpushed' and 'Unpushed changes'
        or table.concat(revisions, ' vs ')
      local command = { 'pln', 'review', '--title', vim.fn.fnamemodify(root, ':t') .. ' · ' .. comparison }
      if native then
        vim.list_extend(command, { '--git', '--no-git-remote-check' })
        vim.list_extend(command, native)
      else vim.list_extend(command, { '--patch-file', '-' }) end
      local ok, process = pcall(vim.system, command,
        { cwd = root, text = true, stdin = not native and capture.stdout or nil }, vim.schedule_wrap(function(result)
          M.running[key] = nil
          local text = (result.stdout or '') .. (result.stderr or '')
          if not M.result or not vim.api.nvim_buf_is_valid(M.result) then
            M.result = vim.api.nvim_create_buf(false, true)
            vim.bo[M.result].bufhidden = 'hide'
            vim.bo[M.result].buftype = 'nofile'
            vim.api.nvim_buf_set_name(M.result, 'tessera-review-result')
          end
          vim.bo[M.result].modifiable = true
          vim.api.nvim_buf_set_lines(M.result, 0, -1, false, vim.split(text, '\n', { plain = true }))
          vim.bo[M.result].modifiable = false
          local parsed, decision = pcall(vim.json.decode, result.stdout or '')
          if parsed and type(decision) == 'table' and type(decision.tessera) == 'table' then
            feedback(decision.tessera.status == 'accepted' and 'Feedback sent to the assigned agent'
              or 'Delivery not confirmed; :BrowserReviewResult has the saved receipt')
          elseif result.code ~= 0 and text:find('assigned agent is not connected', 1, true) then
            feedback('Assigned agent is not connected · use :ReviewAgent to choose or Inspect only')
          else feedback(('Plannotator exited %d; :BrowserReviewResult shows its output'):format(result.code)) end
        end))
      if not ok then M.running[key] = nil; feedback('Cannot start Plannotator: ' .. tostring(process)); return end
      M.running[key] = process
    end
    local function launch(native)
      if not native then start(nil); return end
      -- Read-only readiness check: never start Inbox or register an agent here.
      local started = pcall(vim.system, { 'pln', 'inbox', 'status', '--json' },
        { text = true, timeout = 5000 }, vim.schedule_wrap(function(status)
          local decoded, state = pcall(vim.json.decode, status.stdout or '')
          start(native, status.code == 0 and decoded and type(state) == 'table' and state.running == true)
        end))
      if not started then start(native, false) end
    end
    local function select_mode()
      if revisions[1] == 'working' then launch({ '--diff-type', 'unstaged' })
      elseif revisions[1] == 'unpushed' then launch({ '--diff-type', 'since-base', '--base', revisions[2] })
      elseif revisions[1] == 'uncommitted' then launch({ '--diff-type', 'uncommitted' })
      elseif revisions[1] == 'staged' then launch({ '--diff-type', 'staged' })
      else
        local started, err = pcall(vim.system, { 'git', '-C', root, 'rev-parse', '--revs-only', '--end-of-options', 'HEAD', revisions[1] .. '^{commit}' },
          { text = true, timeout = 5000 }, vim.schedule_wrap(function(resolved)
            local refs = vim.split(vim.trim(resolved.stdout or ''), '\n', { plain = true })
            if resolved.code == 0 and #refs == 2 and refs[1] == refs[2] then
              launch(revisions[2] and { '--diff-type', 'branch', '--base', revisions[2] } or { '--diff-type', 'last-commit' })
            else launch(nil) end
          end))
        if not started then M.running[key] = nil; feedback('Cannot resolve comparison: ' .. tostring(err)) end
      end
    end
    if capture.stdout ~= '' then select_mode()
    elseif revisions[1] == 'working' or revisions[1] == 'uncommitted' or revisions[1] == 'unpushed' then
      local started, err = pcall(vim.system, { 'git', '-C', root, 'ls-files', '--others', '--exclude-standard' },
        { text = true, timeout = 5000 }, vim.schedule_wrap(function(files)
          if files.code == 0 and files.stdout ~= '' then select_mode()
          else M.running[key] = nil; empty_review(root, revisions, feedback) end
        end))
      if not started then M.running[key] = nil; feedback('Cannot list changes: ' .. tostring(err)) end
    else M.running[key] = nil; empty_review(root, revisions, feedback) end
  end))
  if not capturing then M.running[key] = nil; feedback('Cannot capture comparison: ' .. tostring(capture_error)) end
  end
  local function resolve_scope()
    if revisions[1] ~= 'unpushed' or revisions[2] then capture_comparison(); return end
    M.resolve_unpushed(root, function(base, ref)
      if not base then
        M.running[key] = nil
        require('review_welcome').explain(root, {
          comparison = 'Unpushed changes',
          reason = 'This branch has no upstream, so there is no unpushed range to compare.',
          primary_label = 'Uncommitted',
          primary = function() M.open(root, { 'uncommitted' }, feedback) end,
        })
        return
      end
      revisions = { 'unpushed', base, ref }
      capture_comparison()
    end)
  end
  M.choose_agent(root, feedback, function(proceed)
    if proceed then resolve_scope() else M.running[key] = nil end
  end)
end

vim.api.nvim_create_user_command('BrowserReviewResult', M.show_result, {})
vim.api.nvim_create_user_command('ReviewUnpushed', function()
  if AgentUI then AgentUI.unpushed(); return end
  M.open(vim.fn.getcwd(), { 'unpushed' }, vim.notify)
end, {})
vim.api.nvim_create_user_command('ReviewAgent', function()
  local root = AgentUI and AgentUI.project_root() or vim.fn.getcwd()
  M.choose_agent(root, vim.notify, function() end, true)
end, {})
vim.api.nvim_create_user_command('ReviewInbox', function(args)
  local command = { 'pln', 'inbox', '--open' }
  if args.args ~= '' then command[#command + 1] = args.args end
  local root = AgentUI and AgentUI.browser_review_context() or vim.fn.getcwd()
  local ok, err = pcall(vim.system, command, { cwd = root or vim.fn.getcwd(), text = true }, vim.schedule_wrap(function(result)
    if result.code ~= 0 then vim.notify('Cannot open Inbox: ' .. vim.trim(result.stderr or ''), vim.log.levels.ERROR) end
  end))
  if not ok then vim.notify(tostring(err), vim.log.levels.ERROR) end
end, { nargs = '?' })

return M
