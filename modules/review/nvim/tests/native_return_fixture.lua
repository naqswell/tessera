-- Offline actual-host fixture. Only process responses and installation are
-- replaced; navigation, chrome, input, Store and Review are the real modules.
return function(options)
  local api = vim.api
  local requests, command_errors, notifications = {}, {}, {}
  vim.notify = function(message, level)
    notifications[#notifications + 1] = { message = tostring(message), level = level }
  end
  local original_cmd = vim.cmd
  vim.cmd = setmetatable({}, {
    __index = original_cmd,
    __call = function(_, command)
      local before, stack = vim.v.errmsg, debug.traceback()
      local result = original_cmd(command)
      if vim.v.errmsg ~= before or tostring(command):find('FileExplorer', 1, true) then
        command_errors[#command_errors + 1] = { command = command, before = before,
          after = vim.v.errmsg, stack = stack }
      end
      return result
    end,
  })
  local wrapper, runtime = options.project .. '/pln', options.project .. '/runtime'
  for _, path in ipairs({ wrapper, runtime }) do
    vim.fn.writefile({ '#!/bin/sh', 'exit 97' }, path)
    assert(vim.uv.fs_chmod(path, 493))
  end
  local patch = { 'diff --git a/source.txt b/source.txt', '--- a/source.txt',
    '+++ b/source.txt', '@@ -1,60 +1,60 @@' }
  for i = 1, 60 do patch[#patch + 1] = '+Fixture patch line ' .. i end
  vim.fn.writefile(patch, options.project .. '/saved.patch')
  local turn = { id = 'fixture-turn', status = 'completed', started_at = 1,
    harness = 'fixture', session = 'offline', boundary = 'prompt-stop',
    patch = options.project .. '/saved.patch', patch_exists = true, files = {} }
  local system, drafts = vim.system, {}
  local history = { turn }
  if options.comments then
    turn.started_at, turn.snapshot = 1700001000000, 'new'
    turn.files = { { path = 'source.txt', additions = 60, deletions = 0 } }
    for i, key in ipairs({ 'middle', 'old' }) do
      local previous = vim.deepcopy(turn)
      previous.id, previous.snapshot, previous.started_at = 'turn-' .. i, key, turn.started_at - i*60000
      history[#history+1] = previous
    end
  end
  local check = { id = 'sent-1', token = 'fresh', path = 'source.txt', decision = 'unchecked',
    location = 'changed', original_line = 2, line = 2, text = 'Проверь условие', before = 'Source line 2',
    current = 'Changed line' }
  vim.system = function(argv, opts, callback)
    if vim.deep_equal(argv, { 'git', '-C', options.project, 'rev-parse', '--show-toplevel' }) then
      return system(argv, opts, callback)
    end
    if options.comments and argv[1] == 'git' and argv[2] == '-C' and argv[3] == options.project
      and (vim.tbl_contains(argv, 'diff') or vim.tbl_contains(argv, '--no-optional-locks')
        and (vim.tbl_contains(argv, 'status') or vim.tbl_contains(argv, '--show-toplevel'))) then
      return system(argv, opts, callback)
    end
    if argv[1] ~= wrapper then
      local blocked = { code = 1, stdout = '', stderr = 'Offline fixture blocked subprocess' }
      if callback then vim.schedule(function() callback(blocked) end) end
      return { wait = function() return blocked end, kill = function() end }
    end
    requests[#requests + 1] = vim.deepcopy(argv)
    local result = { code = 0, stderr = '', stdout = '' }
    if argv[2] == '--help' then result.stdout = 'Tessera wrapper protocol: 1\n  --capabilities --json\n'
    elseif argv[2] == '--capabilities' then result.stdout = vim.json.encode({
      schema_version = 1, product = 'tessera-review', wrapper_protocol = 1, runtime_executable = runtime,
      protocols = { last_turn = 1, notes = 1, assignment = 1, note_checks = 1,
        note_attention = options.comments and 1 or nil, note_followup = 1, turn_compare = options.comments and 1 or nil,
        note_send_expected_recipient = 1, note_discard_expected_batch = 1 },
    })
    elseif options.comments and argv[3] == 'attention' then
      result.stdout = vim.json.encode({ version = 1, worktree = options.project,
        files = { ['source.txt'] = { 2, 1 }, ['nested/file'] = { 0, 1 } } })
    elseif options.comments and argv[3] == 'preview-open' then
      result.stdout = vim.json.encode({ version = 1, worktree = options.project, count = 1,
        body = 'Original code\nOther comment', token = 'preview',
        recipient = { host = 'fixture', session = 'offline' } })
    elseif options.comments and argv[3] == 'resend-open' then
      assert(argv[4] == '--expect-recipient' and argv[5] == 'fixture' and argv[6] == 'offline')
      assert(vim.json.decode(opts.stdin).token == 'preview')
      result.stdout = vim.json.encode({ status = 'accepted' })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'send' then
      assert(argv[4] == '--expect-recipient' and argv[5] == 'fixture' and argv[6] == 'offline')
      local ids = vim.json.decode(opts.stdin).ids
      assert(#ids == 2 and ids[1] == drafts[1].id and ids[2] == drafts[2].id)
      drafts = {}
      check.decision = 'recheck'
      result.stdout = vim.json.encode({ status = 'accepted', count = 2 })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'checks' then
      result.stdout = vim.json.encode({ version = 1, worktree = options.project, items = { check,
        { id = 'sent-2', token = 'other', path = 'missing', decision = 'open', location = 'unavailable',
          text = 'Other comment', before = 'Deleted' } } })
    elseif options.comments and argv[2] == 'note' and (argv[3] == 'code' or argv[3] == 'decide') then
      local input = vim.json.decode(opts.stdin)
      assert(input.id == check.id and input.token == check.token)
      if argv[3] == 'decide' then
        check.token, check.decision = check.token .. '!', input.decision
      end
      result.stdout = vim.json.encode({ version = 1, worktree = options.project, id = check.id,
        code = 'Source line 1\nChanged line\nSource line 3', line = 2 })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'add' then
      local draft = vim.json.decode(opts.stdin)
      draft.id, draft.selected, draft.status = tostring(#drafts + 1), true, 'draft'
      drafts[#drafts + 1] = draft
      result.stdout = vim.json.encode({ draft = draft })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'list' then
      result.stdout = vim.json.encode({ version = 1, worktree = options.project, drafts = drafts,
        pending = {}, recipient = { host = 'fixture', session = 'offline' } })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'update' then
      local input = vim.json.decode(opts.stdin)
      local draft = assert(drafts[tonumber(input.id)])
      draft.text = input.text
      result.stdout = vim.json.encode({ draft = draft })
    elseif options.comments and argv[2] == 'note' and argv[3] == 'delete' then
      assert(table.remove(drafts, tonumber(argv[4])).id == argv[4])
      result.stdout = vim.json.encode({ deleted = argv[4] })
    elseif options.comments and argv[2] == 'agent' then
      result.stdout = vim.json.encode({ agents = { { host = 'fixture', session = 'offline' } } })
    elseif options.comments and argv[2] == 'turn' and argv[3] == 'compare' then
      assert(argv[5] == 'new' and (argv[4] == 'middle' or argv[4] == 'old'))
      result.stdout = vim.json.encode({ version = 1, worktree = options.project,
        older = argv[4], newer = argv[5], files = {
          { path = 'source.txt', additions = 1, deletions = 1,
            patch = 'diff --git a/source.txt b/source.txt\n--- a/source.txt\n+++ b/source.txt\n@@ -1 +1 @@\n-' .. argv[4] .. '\n+new\n' },
          { path = 'two.txt', additions = 1, deletions = 0, patch = '@@ -0,0 +1 @@\n+second file\n' }
        } })
    elseif argv[2] == 'turn' and argv[3] == 'current' then
      result.stdout = vim.json.encode({ version = 1, worktree = options.project,
        current = vim.NIL, latest = turn, iterations = history })
    else error('unexpected runtime operation: ' .. vim.inspect(argv)) end
    if callback then vim.schedule(function() callback(result) end) end
    return { wait = function() return result end, kill = function() error('unexpected cancellation') end }
  end
  vim.opt.runtimepath:prepend(options.host)
  vim.opt.runtimepath:prepend(options.core)
  assert(require('tessera_ui_core').API_VERSION == 1)
  dofile(options.host .. '/tests/panel_test_init.lua')
  vim.pack.add = function(specs)
    for _, spec in ipairs(specs) do
      local name = (type(spec) == 'table' and spec.src or spec):match('/([^/]+)$')
      local path = options.pack .. '/' .. name
      assert(vim.fn.isdirectory(path) == 1, path)
      vim.opt.runtimepath:append(path)
      -- Normal plugin entry points, without package discovery or installation.
      for _, entry in ipairs(vim.fn.glob(path .. '/plugin/**/*.lua', false, true)) do dofile(entry) end
      for _, entry in ipairs(vim.fn.glob(path .. '/plugin/**/*.vim', false, true)) do vim.cmd.source(entry) end
    end
  end
  dofile(options.host .. '/init.lua')
  AgentLayout.set_mode('mobile')
  AgentUI.open_file(options.project .. '/source.txt', true)
  local before_review = { errmsg = vim.v.errmsg, commands = vim.deepcopy(command_errors) }
  vim.o.mousetime = 0
  vim.opt.runtimepath:prepend(options.review)
  require('tessera_review').setup({ notes = true, last_turn = true, pln = wrapper, runtime = runtime,
    source = options.comments and require('comparison_source').adapter() or nil,
    presentation = options.comments and { enabled = true } or nil })
  if not options.comments then vim.cmd.ReviewCapabilities() end
  return_stats = function()
    return { requests = #requests, before_review = before_review, commands = vim.deepcopy(command_errors),
      errmsg = vim.v.errmsg, notifications = vim.deepcopy(notifications) }
  end
end
