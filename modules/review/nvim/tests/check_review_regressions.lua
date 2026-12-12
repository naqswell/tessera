local test_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(test_dir .. '/select_core.lua')
-- Regression coverage for the five independent-review findings.
-- Uses real isolated Git roots; only the native wrapper boundary is a fixture.
local api = vim.api
local package_root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
package_root = vim.fn.fnamemodify(package_root, ':p')
vim.opt.runtimepath:prepend(package_root)
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local source = require('tessera_review.source')
local browser = require('tessera_review.browser_review')
local notes = require('tessera_review.review_notes')
local turn = require('tessera_review.last_turn')
local original = { system = vim.system, select = vim.ui.select, notify = vim.notify,
  cwd = vim.fn.getcwd(), path = vim.env.PATH, runtime = vim.env.TESSERA_REVIEW_RUNTIME,
  browser = vim.env.TESSERA_NVIM_REVIEW }
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox, 'p')
sandbox = vim.uv.fs_realpath(sandbox)
local a, b = sandbox .. '/a', sandbox .. '/b'
local function git(root, ...)
  local args = { 'git', '-C', root }; vim.list_extend(args, { ... })
  local result = original.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
for _, root in ipairs({ a, b }) do
  vim.fn.mkdir(root, 'p')
  git(root, 'init', '-q')
  git(root, 'config', 'user.name', 'Fixture')
  git(root, 'config', 'user.email', 'fixture@example.invalid')
  vim.fn.writefile({ 'old', 'line two' }, root .. '/file.txt')
  git(root, 'add', 'file.txt')
  git(root, '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
end
local base = git(b, 'rev-parse', 'HEAD')
vim.fn.writefile({ 'new', 'line two' }, b .. '/file.txt')
git(b, 'add', 'file.txt')
git(b, '-c', 'commit.gpgsign=false', 'commit', '-qm', 'target')
local target = git(b, 'rev-parse', 'HEAD')
local exact = original.system({ 'git', '-C', b, 'diff', '--binary', '--no-ext-diff',
  '--no-textconv', '--no-color', base, target, '--' }, { text = false }):wait().stdout
vim.fn.mkdir(sandbox .. '/bin', 'p')
local wrapper, native = sandbox .. '/bin/pln', sandbox .. '/bin/tessera-review'
for _, path in ipairs({ wrapper, native, sandbox .. '/other-runtime' }) do
  vim.fn.writefile({ '#!/bin/sh', 'exit 1' }, path)
  assert(vim.uv.fs_chmod(path, 493))
end
assert(vim.uv.fs_symlink(native, sandbox .. '/runtime-link'))
local known_help = 'Tessera wrapper protocol: 1\n  --capabilities --json    Non-launching runtime capability negotiation\n'
local function metadata()
  return { schema_version = 1, product = 'tessera-review', wrapper_protocol = 1,
    runtime_executable = native, protocols = { browser_feedback = 1, assignment = 1, notes = 1,
      last_turn = 1, receipt_retry = 1, note_send_expected_recipient = 1, note_discard_expected_batch = 1 } }
end
local help, caps, calls, menus, delayed, messages = known_help, metadata(), {}, {}, {}, {}
local hold_agent, conflict_send, conflict_discard = false, false, false
local assigned = { host = 'codex', session = 'session-a' }
local agent_data = { current = { to = assigned }, agents = { assigned } }
local draft = { id = 'draft-a', path = 'file.txt', side = 'new', line_start = 1, line_end = 1,
  excerpt = 'old', text = 'A comment', selected = true, status = 'draft', changed = false,
  revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } } }
local note_data = { version = 1, worktree = a, recipient = assigned, drafts = { draft }, pending = {} }
vim.fn.writefile(vim.split(exact, '\n', { plain = true }), sandbox .. '/saved.patch')
local completed = { id = 'retained-completed', status = 'completed', started_at = 1,
  harness = 'codex', session = 'session-old', boundary = 'prompt-stop',
  patch = sandbox .. '/saved.patch', patch_exists = true, files = {} }
local turn_data = { version = 1, worktree = a, assigned = assigned, current = vim.NIL,
  latest = completed, iterations = { completed } }
vim.notify = function(text) messages[#messages + 1] = text end
vim.ui.select = function(items, opts, callback) menus[#menus + 1] = { items = items, opts = opts, callback = callback } end
vim.system = function(command, options, callback)
  if command[1] == 'git' then return original.system(command, options, callback) end
  calls[#calls + 1] = { args = vim.deepcopy(command), opts = vim.deepcopy(options) }
  local result = { code = 0, stdout = '{}', stderr = '' }
  if command[2] == '--help' then result.stdout = help
  elseif command[2] == '--capabilities' then
    result.stdout = type(caps) == 'string' and caps or vim.json.encode(caps)
  elseif command[2] == 'agent' and command[3] == '--json' then result.stdout = vim.json.encode(agent_data)
  elseif command[2] == 'note' and command[3] == 'list' then result.stdout = vim.json.encode(note_data)
  elseif command[2] == 'note' and command[3] == 'send' and conflict_send then
    result.code, result.stdout = 1, '{"status":"conflict","code":"recipient_changed"}'
  elseif command[2] == 'note' and command[3] == 'discard' and conflict_discard then
    result.code, result.stdout = 1, '{"status":"conflict","code":"pending_batch_changed"}'
  elseif command[2] == 'turn' then result.stdout = vim.json.encode(turn_data)
  else result.stdout = '{"status":"accepted"}' end
  assert(callback, 'unexpected synchronous native call')
  if hold_agent and command[2] == 'agent' and command[3] == '--json' then
    delayed[#delayed + 1] = function() callback(result) end
  else callback(result) end
  return {}
end
local function flush() vim.wait(30, function() return false end, 1) end
local function setup(opts)
  plugin.setup(vim.tbl_extend('force', {
    notes = true, last_turn = true, pln = wrapper, runtime = native,
  }, opts or {}))
end
local function edit(root)
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/file.txt'))
end
local function get_calls(first, second)
  local result = {}
  for _, call in ipairs(calls) do
    if call.args[2] == first and (not second or call.args[3] == second) then result[#result + 1] = call end
  end
  return result
end
local function action(reader, id)
  api.nvim_set_current_win(reader.win)
  reader:invoke(id, reader.revision); flush()
end
local function select(index)
  local menu = assert(table.remove(menus), 'missing confirmation')
  menu.callback(menu.items[index]); flush()
  return menu
end
local function last_call(first, second)
  local matching = get_calls(first, second)
  return matching[#matching]
end
local ok, error = xpcall(function()
  vim.cmd.cd(a)
  setup(); edit(a)
  assert(source.snapshot().root == a, 'plain-file source must resolve its actual Git root')
  -- P1: Diffview in B while process cwd remains A must capture B/base..target.
  local scratch = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(scratch, 'diffview://' .. b .. '/history/file.txt')
  api.nvim_buf_set_lines(scratch, 0, -1, false, { 'new', 'line two' })
  local old = api.nvim_create_buf(false, true)
  local view = { adapter = { ctx = { toplevel = b } }, cur_entry = {}, cur_layout = {
    a = { file = { bufnr = old, path = 'file.txt', rev = { type = 3, commit = base } } },
    b = { file = { bufnr = scratch, path = 'file.txt', rev = { type = 3, commit = target } } },
  } }
  view.left, view.right = view.cur_layout.a.file.rev, view.cur_layout.b.file.rev
  package.loaded['diffview.lib'] = { get_current_view = function() return view end }
  package.loaded['diffview.vcs.rev'] = { RevType = { LOCAL = 1, STAGE = 2, COMMIT = 3 } }
  api.nvim_set_current_buf(scratch)
  local captured = assert(source.snapshot())
  assert(vim.fn.getcwd() == a and captured.root == b)
  assert(vim.deep_equal(captured.revisions, { target, base }))
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  vim.cmd.BrowserReview(); flush()
  assert(vim.wait(2000, function() return last_call('review') ~= nil end, 10))
  local review = last_call('review')
  assert(review.opts.cwd == b and review.opts.stdin == exact)
  assert(runtime.capabilities.browser and not runtime.capabilities.inbox,
    'browser feedback was treated as an undocumented Inbox-open advertisement')
  assert(review.args[#review.args - 1] == '--patch-file', 'history silently became a working review')
  -- Compatibility alias deliberately selects uncommitted, while preserving
  -- Diffview's source worktree B rather than the unrelated process cwd A.
  vim.fn.writefile({ 'uncommitted change', 'line two' }, b .. '/file.txt')
  local alias_before = #get_calls('review')
  vim.cmd.ReviewUncommitted(); flush()
  assert(vim.wait(2000, function() return #get_calls('review') == alias_before + 1 end, 10))
  local alias = last_call('review')
  assert(alias.opts.cwd == b and alias.opts.stdin == nil)
  assert(alias.args[#alias.args - 1] == '--diff-type' and alias.args[#alias.args] == 'uncommitted')
  assert(not vim.tbl_contains(alias.args, '--patch-file'))
  -- An outstanding alias action must not follow focus into another source.
  hold_agent = true
  vim.cmd.ReviewUncommitted(); flush()
  local alias_pending = assert(table.remove(delayed, 1))
  package.loaded['diffview.lib'], package.loaded['diffview.vcs.rev'] = nil, nil
  edit(a)
  hold_agent = false
  alias_pending(); flush()
  assert(#get_calls('review') == alias_before + 1, 'alias revived after source replacement')
  package.loaded['diffview.lib'] = { get_current_view = function() return view end }
  package.loaded['diffview.vcs.rev'] = { RevType = { LOCAL = 1, STAGE = 2, COMMIT = 3 } }
  api.nvim_set_current_buf(scratch)
  vim.fn.writefile({ 'new', 'line two' }, b .. '/file.txt')
  local before = #get_calls('review')
  view.right = { type = 99 }
  assert(source.snapshot().browser_error)
  vim.cmd.BrowserReview(); flush()
  assert(#get_calls('review') == before, 'unsupported Diffview comparison silently launched')
  package.loaded['diffview.lib'], package.loaded['diffview.vcs.rev'] = nil, nil
  assert(source.snapshot() == nil, 'unknown scratch surface inferred cwd as source')
  edit(a)

  -- The compatibility name follows normal command ownership and cached gates.
  plugin.teardown()
  assert(vim.fn.exists(':ReviewUncommitted') == 0)
  local user_calls = 0
  api.nvim_create_user_command('ReviewUncommitted', function() user_calls = user_calls + 1 end, {})
  setup(); vim.cmd.ReviewUncommitted()
  plugin.teardown(); vim.cmd.ReviewUncommitted()
  assert(user_calls == 2, 'user-owned alias overwritten or removed')
  api.nvim_del_user_command('ReviewUncommitted')
  setup()
  runtime.probed, runtime.capabilities = true, {}
  local gated = #calls
  vim.cmd.ReviewUncommitted(); flush()
  assert(#calls == gated, 'missing browser capability launched alias')
  runtime.capabilities = { browser = true, agent = true }
  vim.env.TESSERA_NVIM_REVIEW = 'none'
  vim.cmd.ReviewUncommitted(); flush()
  assert(#calls == gated, 'browser none launched alias')
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'

  -- P2: both delayed response and delayed selection invalidate on same-tab B.
  local same_tab = api.nvim_get_current_tabpage()
  agent_data.current = vim.NIL
  hold_agent = true
  local result
  browser.choose_agent(a, vim.notify, function(value) result = value end, true)
  edit(b)
  assert(api.nvim_get_current_tabpage() == same_tab and source.snapshot().root == b)
  hold_agent = false
  table.remove(delayed, 1)(); flush()
  assert(result == false and #menus == 0, 'stale response opened an A recipient picker in B')
  edit(a)
  browser.choose_agent(a, vim.notify, function(value) result = value end, true); flush()
  local picker = assert(table.remove(menus))
  assert(picker.opts.prompt:find(a, 1, true), 'picker hides worktree identity')
  local agent_calls = #get_calls('agent')
  edit(b); picker.callback(picker.items[1]); flush()
  assert(result == false and #get_calls('agent') == agent_calls, 'stale picker changed A assignment from B')
  edit(a)
  agent_data.current = { to = assigned }

  -- Protocol negotiation: legacy, malformed, mismatched pairs never mutate.
  for _, bad_help in ipairs({
    'Usage: pln\nagent --clear\nnote send\nturn\n',
    'Tessera wrapper protocol: 10\n  --capabilities --json  advertised\n',
    'Tessera wrapper protocol: 1\n',
  }) do
    help = bad_help; setup(); calls = {}
    runtime.call('note_send_expected_recipient',
      { 'note', 'send', '--expect-recipient', 'codex', 'session-a' }, a, '{"ids":["draft-a"]}', function() end)
    flush()
    assert(#calls == 1 and calls[1].args[2] == '--help', 'legacy wrapper received unknown subcommands')
  end
  help = known_help
  -- Only the exact additive Inbox-open version enables opening. Browser
  -- feedback and similarly named keys are never compatibility substitutes.
  for _, version in ipairs({ false, '1', 0, 2, {}, vim.NIL, 1 }) do
    caps = metadata()
    caps.protocols.inbox = 1
    if version ~= vim.NIL then caps.protocols.inbox_open = version end
    setup(); calls = {}
    local negotiated
    runtime.probe(function(value) negotiated = value end); flush()
    assert(negotiated and negotiated.inbox == (version == 1))
    assert(#calls == 2, 'capability probe launched native work')
    local before = #calls
    plugin.open_inbox(assert(source.snapshot()))
    flush()
    assert(#calls == before + (version == 1 and 1 or 0), 'Inbox gate ignored exact version')
  end
  local invalid = { 'not json' }
  for field, value in pairs({ schema_version = 2, product = 'other', wrapper_protocol = 2,
    runtime_executable = sandbox .. '/other-runtime', protocols = 'invalid' }) do
    local data = metadata(); data.protocols.inbox_open = 1
    data[field] = value; invalid[#invalid + 1] = data
  end
  for _, data in ipairs(invalid) do
    caps = data; setup(); calls = {}
    runtime.call('notes', { 'note', 'add' }, a, '{}', function() end); flush()
    assert(#calls == 2 and calls[2].args[2] == '--capabilities', 'invalid pair enabled a mutating operation')
    plugin.open_inbox(assert(source.snapshot())); flush()
    assert(#calls == 2, 'invalid runtime response enabled Inbox')
  end
  -- Missing/version-mismatched individual protocols do not disable safe reads.
  caps = metadata()
  caps.protocols.note_send_expected_recipient = nil
  caps.protocols.note_discard_expected_batch = '1'
  caps.protocols.receipt_retry = 2
  setup(); edit(a); calls = {}; vim.env.TESSERA_NVIM_REVIEW = 'none'
  notes.list(); flush()
  local sheet = assert(notes.sheet)
  action(sheet, 'send')
  assert(#menus == 0 and #get_calls('note', 'send') == 0)
  sheet:close()
  note_data.pending = { { batch = 'batch-a', receipt = sandbox .. '/receipt-a' } }
  notes.list(); flush(); sheet = notes.sheet
  action(sheet, 'discard'); action(sheet, 'retry-1')
  assert(#menus == 0 and #get_calls('note', 'discard') == 0 and #get_calls('send') == 0)
  sheet:close(); note_data.pending = {}
  turn.open_latest(); flush()
  assert(turn.open and turn.open.id == completed.id, 'Last Turn depends on conditional notes or browser selection')
  turn.close()

  -- Wrapper and runtime are canonical and pinned for help, negotiation and calls.
  caps = metadata(); caps.runtime_executable = sandbox .. '/runtime-link'
  setup(); edit(a); calls = {}
  vim.env.TESSERA_REVIEW_RUNTIME = sandbox .. '/other-runtime'
  vim.env.PATH = '/usr/bin:/bin'
  notes.list(); flush()
  for _, call in ipairs(calls) do
    assert(call.args[1] == wrapper and call.opts.env.TESSERA_REVIEW_RUNTIME == native,
      'wrapper/runtime selection changed after setup')
  end
  vim.env.PATH = original.path

  -- P1: assignment changes after confirmation opens: conditional send conflicts.
  caps = metadata()
  local send_before = #get_calls('note', 'send')
  sheet = notes.sheet
  action(sheet, 'send')
  local confirmation = assert(table.remove(menus))
  assert(confirmation.opts.prompt:find('session-a', 1, true))
  note_data.recipient = { host = 'codex', session = 'session-b' }
  note_data.drafts[2] = vim.tbl_extend('force', vim.deepcopy(draft), { id = 'draft-b' })
  conflict_send = true
  confirmation.callback(confirmation.items[2]); flush()
  local send = last_call('note', 'send')
  assert(vim.deep_equal(vim.list_slice(send.args, 2), { 'note', 'send', '--expect-recipient', 'codex', 'session-a' }))
  assert(vim.deep_equal(vim.json.decode(send.opts.stdin).ids, { 'draft-a' }), 'confirmation membership changed')
  assert(#get_calls('note', 'send') == send_before + 1 and #menus == 0, 'conflict automatically resent')
  sheet = assert(notes.sheet)
  assert(table.concat(api.nvim_buf_get_lines(sheet.buf, 0, -1, false), '\n'):find('session-b', 1, true))
  conflict_send = false
  action(sheet, 'send'); select(2)
  assert(last_call('note', 'send').args[6] == 'session-b', 'new recipient was not newly confirmed')
  notes.sheet:close()

  -- P2: pending batch replacement after confirmation never discards the new batch.
  note_data.pending = { { batch = 'batch-a', receipt = sandbox .. '/receipt-a' } }
  notes.list(); flush(); sheet = notes.sheet
  action(sheet, 'discard')
  confirmation = assert(table.remove(menus))
  note_data.pending = { { batch = 'batch-b', receipt = sandbox .. '/receipt-b' } }
  conflict_discard = true
  confirmation.callback(confirmation.items[2]); flush()
  local discard = last_call('note', 'discard')
  assert(vim.deep_equal(vim.list_slice(discard.args, 2), {
    'note', 'discard', '--expect-batch', 'batch-a', '--expect-receipt', sandbox .. '/receipt-a',
  }))
  assert(#get_calls('note', 'discard') == 1 and #menus == 0, 'conflict automatically discarded a replacement')
  sheet = notes.sheet
  action(sheet, 'retry-1')
  assert(last_call('send').args[3] == sandbox .. '/receipt-b')
  sheet = notes.sheet
  conflict_discard = false
  action(sheet, 'discard'); select(2)
  assert(last_call('note', 'discard').args[5] == 'batch-b')
  notes.sheet:close()

  -- P2: newer mismatch diagnostics stay visible alongside an older retained patch.
  edit(a); turn.open_latest(); flush()
  local reader, shown = turn.reader, vim.deepcopy(api.nvim_buf_get_lines(turn.reader.buf, 0, -1, false))
  local current_tab = api.nvim_get_current_tabpage()
  turn_data.assigned = { host = 'opencode', session = 'new-assignment' }
  turn_data.last_ignored = { event = 'idle', session = 'wrong-session', reason = 'session-mismatch' }
  turn.refresh(); flush()
  assert(turn.open.id == completed.id and turn.open.status == 'completed')
  assert(api.nvim_get_current_tabpage() == current_tab)
  assert(vim.deep_equal(shown, api.nvim_buf_get_lines(reader.buf, 0, -1, false)), 'diagnostics shifted patch anchors')
  local diagnostics = table.concat(turn.diagnostic_lines(), '\n')
  assert(diagnostics:find('new-assignment', 1, true) and diagnostics:find('wrong-session', 1, true)
    and diagnostics:find('session-mismatch', 1, true))
  assert(vim.wo[reader.win].winbar:find('Capture warning', 1, true))
  local ns = api.nvim_get_namespaces()['tessera_review.last_turn.diagnostics']
  local marks = api.nvim_buf_get_extmarks(reader.buf, ns, 0, -1, { details = true })
  assert(#marks == 1 and #marks[1][4].virt_lines >= 2)
  action(reader, 'diagnostics')
  assert(table.concat(api.nvim_buf_get_lines(0, 0, -1, false), '\n'):find('wrong-session', 1, true))
end, debug.traceback)
plugin.teardown()
vim.system, vim.ui.select, vim.notify = original.system, original.select, original.notify
vim.env.PATH, vim.env.TESSERA_REVIEW_RUNTIME, vim.env.TESSERA_NVIM_REVIEW = original.path, original.runtime, original.browser
vim.cmd.cd(original.cwd)
vim.fn.delete(sandbox, 'rf')
assert(ok, error)
print('PASS: five review regressions, exact Diffview identity, negotiated/pinned protocols and conditional conflicts')
