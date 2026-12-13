-- Publish only a named branch and a reviewed commit. No implicit push in PR creation.
local M, api = {}, vim.api
local active = {}
local failed = { failure = true, timed_out = true, action_required = true, startup_failure = true }

local function status(item)
  return type(item.conclusion) == 'string' and item.conclusion or item.status or 'unknown'
end

local function caption(value)
  return type(value) == 'string' and vim.fn.strtrans(vim.fn.strcharpart(value, 0, 120)) or 'Unnamed'
end

-- A run may be retried while the picker is open. Read the selected attempt,
-- never the latest jobs for a mutable workflow name or branch.
local function ci(root, s, github, select_item, check)
  local sha = s.sha:sub(1, 8)
  local function jobs(run)
    local path = ('/actions/runs/%d/attempts/%d/jobs?per_page=100'):format(run.id, run.run_attempt)
    local result = github(path)
    check()
    local errors, other = {}, {}
    for _, job in ipairs(result.jobs) do
      if job.run_id ~= run.id or job.head_sha ~= s.sha or (job.run_attempt and job.run_attempt ~= run.run_attempt) then
        error('Job identity changed · reopen CI status', 0)
      end
      local lines = failed[status(job)] and errors or other
      lines[#lines+1] = status(job) .. ' · ' .. caption(job.name)
      for _, step in ipairs(type(job.steps) == 'table' and job.steps or {}) do
        if failed[status(step)] or step.status == 'in_progress' then
          lines[#lines+1] = '  ↳ ' .. caption(step.name)
        end
      end
    end
    local lines = { caption(run.name), ('%s · #%d · attempt %d'):format(sha, run.run_number, run.run_attempt) }
    if #errors + #other == 0 then lines[#lines+1] = 'No jobs reported yet' end
    vim.list_extend(lines, errors)
    vim.list_extend(lines, other)
    if result.total_count > #result.jobs then lines[#lines+1] = 'Showing the first 100 jobs' end
    return select_item({ 'Back', 'Refresh' }, { prompt = 'CI jobs', body = table.concat(lines, '\n'), line = 1 })
  end
  local runs
  while true do
    if not runs then
      runs = github('/actions/runs?head_sha=' .. s.sha .. '&per_page=20').workflow_runs
      check()
      for _, run in ipairs(runs) do
        if run.head_sha ~= s.sha or type(run.id) ~= 'number' or type(run.run_attempt) ~= 'number' then
          error('Cannot identify workflow run', 0)
        end
        if failed[status(run)] then
          require('task_notifications').add(root, 'publish', 'CI · ' .. status(run) .. ' · ' .. sha,
            'error', ('ci:%s:%s'):format(run.id, run.run_attempt))
        end
      end
    end
    local choices = { 'Back', 'Refresh' }
    vim.list_extend(choices, runs)
    local choice = select_item(choices, {
      prompt = 'CI · ' .. sha .. (#runs == 0 and ' · No runs' or ''),
      format_item = function(run)
        if type(run) == 'string' then return run end
        return status(run) .. ' · ' .. caption(run.name)
      end,
      describe_item = function(run)
        if run == 'Back' then return 'Publish' end
        if run == 'Refresh' then return 'Reload runs for ' .. sha end
        if type(run) == 'table' then return ('#%d · attempt %d · %s'):format(run.run_number, run.run_attempt, caption(run.event)) end
      end,
    })
    if not choice or choice == 'Back' then return choice end
    if choice == 'Refresh' then runs = nil
    else
      local action
      repeat action = jobs(choice) until action ~= 'Refresh'
      if not action then return end
    end
  end
end

function M.open(host, repository)
  local root = repository()
  if not root then vim.notify('Open a Git project first'); return end
  local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
  local function current()
    return api.nvim_get_current_win() == win and api.nvim_get_current_buf() == buf and repository() == root
  end
  local function start(mode)
    if not current() then return end
    if active[root] then vim.notify('Publication already in progress'); return end
    active[root] = true
    local resume
    local function run(args, reason, input)
      if not current() then error('Project changed', 0) end
      local ok = pcall(vim.system, args, { cwd = root, text = true, stdin = input,
        timeout = 45000, env = { GIT_TERMINAL_PROMPT = '0', GH_PROMPT_DISABLED = '1' } },
        vim.schedule_wrap(function(result) resume(result) end))
      if not ok then error(reason, 0) end
      local result = coroutine.yield()
      if result.code ~= 0 then error(reason, 0) end
      return (result.stdout or ''):gsub('\n$', '')
    end
    local function git(...)
      return (run({ 'git', ... }, 'Cannot read Git state · check origin and branch'))
    end
    local function snapshot()
      local branch = git('symbolic-ref', 'HEAD'):match('^refs/heads/(.+)$')
      local url = git('remote', 'get-url', '--push', '--all', 'origin')
      local slug = url:match('^https://github%.com/([%w_.-]+/[%w_.-]+)$')
        or url:match('^git@github%.com:([%w_.-]+/[%w_.-]+)$')
        or url:match('^ssh://git@github%.com/([%w_.-]+/[%w_.-]+)$')
      if not slug then error('Use one GitHub.com origin push URL (SSH or HTTPS)', 0) end
      slug = slug:gsub('%.git$', '')
      if not branch or not branch:match('^[%w_][%w_./-]*$') or slug:find('%.%.')
        or not slug:match('^[%w_-]+/[%w_.-]+$') or slug:find('/%.$') then
        error('Unsupported branch or repository name', 0)
      end
      local sha = git('rev-parse', '--verify', 'HEAD^{commit}')
      return { branch = branch, url = url, slug = slug, sha = sha }
    end
    local function workflow()
      local s = snapshot()
      local ref = 'refs/heads/' .. s.branch
      local function remote()
        local line = git('ls-remote', '--refs', s.url, ref)
        if line == '' then return '' end
        local hash, name = line:match('^(%x+)\t(.+)$')
        if name ~= ref then error('Cannot identify remote branch', 0) end
        return hash
      end
      local function github(path, payload)
        local argv = { 'gh', 'api', '--hostname', 'github.com', 'repos/' .. s.slug .. path }
        if payload then vim.list_extend(argv, { '--method', 'POST', '--input', '-' }) end
        return vim.json.decode((run(argv, payload and 'PR not confirmed · check GitHub before retrying'
          or 'Check gh installation, login and repository access', payload and vim.json.encode(payload))))
      end
      local function select_item(items, opts)
        if not current() or vim.o.columns < 16 then return end
        opts.touch = true
        host.touch_select(items, opts, function(choice) resume(choice) end)
        return coroutine.yield()
      end
      local lines = { s.slug, s.branch .. ' · ' .. s.sha:sub(1, 12) }
      if mode == 'ci' then
        local result = ci(root, s, github, select_item, function()
          if not vim.deep_equal(snapshot(), s) then error('Branch changed · reopen CI status', 0) end
        end)
        if result == 'Back' and current() then M.open(host, repository) end
        return
      end
      local old = remote()
      local title, base
      if mode == 'push' then
        if old == s.sha then vim.notify('Already pushed'); return end
        lines[#lines+1] = old == '' and 'Create remote branch' or 'From ' .. old:sub(1, 12)
        local range = old == '' and s.sha or old .. '..' .. s.sha
        lines[#lines+1] = old == '' and 'Recent history (up to 10)' or git('rev-list', '--count', range) .. ' commits · latest 10'
        lines[#lines+1] = git('log', '--no-show-signature', '-10', '--format=%h %s', range, '--')
      else
        if old ~= s.sha then error('Push this commit before creating a PR', 0) end
        base = github('').default_branch
        if not base or base == s.branch then error('Select a feature branch first', 0) end
        if not current() then return end
        local subject = git('log', '-1', '--format=%s', s.sha)
        if not current() then return end
        host.touch_input({ prompt = 'Pull request title', default = subject, touch = true, submit = 'Preview' }, resume)
        title = coroutine.yield()
        if not title or not title:find('%S') or title:find('%c') then return end
        lines[#lines+1] = 'Into ' .. base
        lines[#lines+1] = title
      end
      local label = mode == 'push' and 'Push' or 'Create PR'
      local choice = select_item({ 'Back', label }, {
        prompt = table.concat(lines, ' · '):gsub('\n', ' · '), confirm = label })
      if choice == 'Back' and current() then M.open(host, repository) end
      if choice ~= label then return end
      if not vim.deep_equal(snapshot(), s) or remote() ~= old then error('Branch changed · preview again', 0) end
      if mode == 'push' then
        run({ 'git', '-c', 'push.followTags=false', 'push', '--recurse-submodules=no',
          '--', s.url, s.sha .. ':' .. ref }, 'Push not confirmed · inspect origin before retrying')
        vim.notify('Pushed ' .. s.sha:sub(1, 12) .. ' to ' .. s.slug .. ':' .. s.branch)
        require('task_notifications').add(root, 'publish', 'Pushed ' .. s.sha:sub(1, 8), 'done')
      else
        local pr = github('/pulls', { title = title, head = s.branch, base = base })
        require('task_notifications').add(root, 'publish', 'Created PR #' .. pr.number, 'done')
        vim.notify('PR #' .. pr.number .. ' · ' .. pr.html_url
          .. (pr.head.sha ~= s.sha and ' · remote head changed' or ''))
      end
    end
    local thread = coroutine.create(workflow)
    resume = function(value)
      if coroutine.status(thread) == 'running' then vim.schedule(function() resume(value) end); return end
      local ok, err = coroutine.resume(thread, value)
      if coroutine.status(thread) == 'dead' then active[root] = nil end
      if not ok then vim.notify(tostring(err), vim.log.levels.WARN) end
    end
    resume()
  end
  local function branch_status()
    if not current() then return end
    local changes = require('mobile_changes')
    local real = vim.uv.fs_realpath(root)
    if not real then return end
    changes.project_summary(real, function(info)
      if not current() then return end
      if not info then vim.notify('Cannot read branch status'); return end
      local lines = {
        'Branch: ' .. info.branch,
        'HEAD: ' .. info.head:sub(1, 12),
        'Tracking: ' .. (info.upstream or 'none'),
        (changes.branch_status(info)),
        '',
        ('%d unstaged · %d staged'):format(info.working, info.staged),
        ('%d new · %d conflicts'):format(info.untracked, info.conflicts),
        '',
        'Local tracking data only. Publish targets origin, which may differ from the upstream.',
      }
      host.touch_select({ 'Back', 'Refresh' }, { prompt = 'Branch status', body = table.concat(lines, '\n'),
        touch = true, line = 1 }, function(choice)
        if not current() then return end
        if choice == 'Refresh' then branch_status()
        elseif choice == 'Back' then M.open(host, repository) end
      end)
    end, current)
  end
  local entries = {
    { label = 'Branch status', description = 'Compare local and tracked branches', action = branch_status },
    { label = 'Push…', description = 'Preview commits for origin', action = function() start('push') end },
    { label = 'Create PR…', description = 'Propose the pushed branch for merge', action = function() start('pr') end },
    { label = 'CI status', description = 'Check GitHub runs for this commit', action = function() start('ci') end },
  }
  if vim.g.tessera_task_navigation == true and host.prepare_commit then
    table.insert(entries, 2, { label = 'Prepare commit', description = 'Choose files and preview locally',
      action = function() if current() then host.prepare_commit(root) end end })
  end
  host.actions(entries, 'Publish', host.menu, false, nil, nil, { escape = function() end, valid = function()
    return api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage()
      and api.nvim_win_get_buf(win) == buf
  end })
end
return M
