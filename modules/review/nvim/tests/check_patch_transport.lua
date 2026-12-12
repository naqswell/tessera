local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
local package_root = vim.fs.dirname(dir)
vim.opt.runtimepath:prepend(package_root)
local checkout = vim.fs.dirname(package_root)
local api = vim.api
local plugin = require('tessera_review')
local source = require('tessera_review.source')
local comparison = require('tessera_review.comparison')
local browser = require('tessera_review.browser_review')
local runtime = require('tessera_review.runtime')
local original = { system = vim.system, notify = vim.notify, agent = browser.choose_agent,
  ensure = runtime.ensure, call = runtime.call }
local env_keys = { 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'TESSERA_PLANNOTATOR',
  'TESSERA_REVIEW_RUNTIME', 'TESSERA_NVIM_REVIEW', 'TEST_PATCH_LOG', 'TEST_PATCH_ARGS' }
local saved_env = {}
for _, k in ipairs(env_keys) do saved_env[k] = vim.env[k] end
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox .. '/repo', 'p'); sandbox = assert(vim.uv.fs_realpath(sandbox))
local root = sandbox .. '/repo'
local function run(args)
  local result = original.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
run({ 'git', '-C', root, 'init', '-q' })
-- Borrow immutable existing objects read-only. No fixture commit is created,
-- no source refs/index are changed, and the fixture has its own state.
local oid = run({ 'git', '-C', checkout, 'rev-list', '--max-parents=0', 'HEAD' }):match('[^\n]+')
local objects = run({ 'git', '-C', checkout, 'rev-parse', '--path-format=absolute', '--git-path', 'objects' })
vim.fn.writefile({ objects }, root .. '/.git/objects/info/alternates')
local raw_commit = run({ 'git', '-C', root, 'cat-file', 'commit', oid })
assert(not ('\n' .. raw_commit:match('^(.-)\n\n')):find('\nparent ', 1, true))
local original_text = run({ 'git', '-C', root, 'show', oid .. ':GLOSSARY.md' })
local first_line = original_text:match('[^\n]+')
local wrapper = assert(vim.uv.fs_realpath(checkout .. '/bin/pln'))
local binary = assert(vim.uv.fs_realpath(checkout .. '/target/debug/tessera-review'))
local native = sandbox .. '/native'
vim.fn.writefile({ '#!/bin/sh', 'test "$1" = review || exit 97',
  'printf "%s\\n" "$@" >> "$TEST_PATCH_ARGS"', 'cat > "$TEST_PATCH_LOG"',
  'printf \'{"decision":"dismissed","message":""}\\n\'' }, native)
assert(vim.uv.fs_chmod(native, 493))
local patch = 'diff --git a/file b/file\r\n--- a/file\r\n+++ b/file\r\n@@ -1 +1 @@\r\n-old\r\n+new é\r\n'
local payload, generation, alive = patch, 1, true
local root_mode, side, path = false, nil, nil
local issued, submitted, messages, agent_calls = {}, {}, {}, 0
local win, buf, tab = api.nvim_get_current_win(), api.nvim_get_current_buf(), api.nvim_get_current_tabpage()
api.nvim_buf_set_lines(buf, 0, -1, false, { 'display row', 'another display row' })
local function descriptor(bytes)
  return { version = 1, kind = 'patch', format = 'git-unified', encoding = 'utf-8',
    scope = 'comparison', bytes = #bytes, sha256 = vim.fn.sha256(bytes) }
end
local function metadata(range)
  local token = generation
  local selection = range or { 1, 1 }
  local c = { version = root_mode and 2 or 1, owner = 'host', generation = token,
    tab = tab, win = win, buf = buf, changedtick = api.nvim_buf_get_changedtick(buf),
    selection = { first = selection[1], last = selection[2] },
    root = root, kind = root_mode and 'history' or 'staged', path = path, side = side,
    right = root_mode and { source = 'commit', commit = oid } or { source = 'index', stage = 0 },
    transport = descriptor(payload) }
  if root_mode then c.root_commit = true else c.left = { source = 'commit', commit = oid } end
  local value = { root = root, title = root_mode and 'Root commit' or 'Frozen comparison', comparison = c,
    anchor_error = not side and 'Header selection' or nil,
    validate = function() return alive and generation == token end }
  issued[value.validate] = payload
  return value
end
local adapter = { patch_version = 1, snapshot = metadata,
  patch = function(snapshot) return issued[snapshot.validate] end,
  anchor = function(snapshot)
    return { root = root, path = path, side = side, line_start = 1, line_end = 1, excerpt = first_line,
      revision = { kind = 'history', label = 'Root commit', right = snapshot.comparison.right } }
  end }
local function wait(predicate) assert(vim.wait(15000, predicate, 10), 'patch fixture timed out') end
local function bytes(file) return table.concat(vim.fn.readfile(file, 'b'), '\n') end
local function invoke(snapshot) browser.open(root, snapshot.revisions, vim.notify, snapshot) end
local ok, err = xpcall(function()
  vim.env.XDG_STATE_HOME, vim.env.XDG_CONFIG_HOME, vim.env.XDG_DATA_HOME =
    sandbox .. '/state', sandbox .. '/config', sandbox .. '/data'
  vim.env.TESSERA_PLANNOTATOR, vim.env.TESSERA_REVIEW_RUNTIME = native, binary
  vim.env.TEST_PATCH_LOG, vim.env.TEST_PATCH_ARGS = sandbox .. '/stdin', sandbox .. '/argv'
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  vim.notify = function(message) messages[#messages + 1] = tostring(message) end
  plugin.setup({ source = adapter, pln = wrapper, runtime = binary })
  -- Only the real wrapper may be invoked by the plugin; any Git recapture fails.
  vim.system = function(argv, options, callback)
    assert(argv[1] == wrapper, 'plugin recaptured Git/current HEAD')
    assert(options.env.TESSERA_REVIEW_RUNTIME == binary)
    if argv[2] == 'review' then submitted[#submitted + 1] = { argv = argv, options = options } end
    return original.system(argv, options, callback)
  end
  browser.choose_agent = function(_, _, done)
    agent_calls = agent_calls + 1
    done(true) -- Explicit offline fixture admission, never native agent discovery.
  end
  local caps
  runtime.probe(function(value) caps = value end)
  wait(function() return caps ~= nil end)
  local captured = assert(source.snapshot())
  -- Change the isolated repository's HEAD/index after capture. The transport
  -- remains the rendered bytes; this is fixture setup, not review capture.
  vim.fn.writefile({ oid }, root .. '/.git/HEAD')
  run({ 'git', '-C', root, 'read-tree', oid })
  local head, index = bytes(root .. '/.git/HEAD'), bytes(root .. '/.git/index')
  invoke(captured)
  wait(function() return browser.result ~= nil end)
  assert(browser.results[root].status == 'Local only · no agent notified',
    'unassigned native completion must not imply delivery')
  assert(#submitted == 1 and agent_calls == 1 and bytes(sandbox .. '/stdin') == patch)
  assert(vim.deep_equal(submitted[1].argv, { wrapper, 'review', '--patch-file', '-', '--title', 'Frozen comparison' }))
  assert(submitted[1].options.cwd == root and submitted[1].options.stdin == patch)
  assert(bytes(root .. '/.git/HEAD') == head and bytes(root .. '/.git/index') == index)
  -- Descriptor/schema/hook admission rejects unknown versions and ambiguity.
  for _, change in ipairs({
    function(v) v.comparison.transport.version = 2 end,
    function(v) v.comparison.transport.bytes = comparison.MAX_PATCH_BYTES + 1 end,
    function(v) v.comparison.transport.sha256 = string.rep('A', 64) end,
    function(v) v.comparison.transport.scope = 'selection' end,
    function(v) v.comparison.transport.encoding = 'latin-1' end,
    function(v) v.revisions = { 'staged' } end,
    function(v) v.title = {} end,
  }) do
    local value = vim.deepcopy(captured); change(value)
    assert(not source.snapshot(value))
  end
  local patch_hook = adapter.patch
  local wrong_digest = vim.deepcopy(captured)
  wrong_digest.comparison.transport.sha256 = string.rep('0', 64)
  assert(source.patch(wrong_digest) == nil, 'well-formed incorrect digest accepted')
  adapter.patch_version = '1'; assert(not source.snapshot(captured)); adapter.patch_version = 1
  for _, failure in ipairs({
    function() return nil, nil end, function() return nil, 'unavailable' end,
    function() error('unavailable') end, function() return patch, 'ambiguous' end,
    function() return patch:sub(1, -2) end, function() return patch .. 'extra' end,
  }) do adapter.patch = failure; assert(source.patch(captured) == nil) end
  adapter.patch = patch_hook
  for _, invalid in ipairs({ patch .. '\0', patch .. '\255', patch .. '\237\160\128',
    'GIT binary patch\nliteral 1\nx\n', 'Binary files a/x and b/x differ\n',
    'diff --cc file\n@@@ -1 -1 +1 @@@\n' }) do
    payload = invalid
    assert(source.patch(assert(source.snapshot())) == nil)
  end
  local prefix = 'diff --git a/large b/large\nnew file mode 100644\n--- /dev/null\n+++ b/large\n@@ -0,0 +1 @@\n+'
  payload = prefix .. string.rep('x', comparison.MAX_PATCH_BYTES - #prefix - 1) .. '\n'
  local boundary = assert(source.snapshot())
  assert(#assert(source.patch(boundary)) == comparison.MAX_PATCH_BYTES)
  browser.result = nil
  invoke(boundary)
  wait(function() return browser.result ~= nil end)
  assert(#submitted == 2 and vim.uv.fs_stat(sandbox .. '/stdin').size == comparison.MAX_PATCH_BYTES)
  assert(vim.fn.sha256(bytes(sandbox .. '/stdin')) == boundary.comparison.transport.sha256)
  payload = payload .. 'x'; assert(source.snapshot() == nil)
  payload = ''
  local calls = agent_calls
  invoke(assert(source.snapshot()))
  assert(agent_calls == calls and #submitted == 2 and messages[#messages]:find('No changes', 1, true))
  payload = patch
  local without_newline = payload:sub(1, -3)
  payload = without_newline
  assert(source.patch(assert(source.snapshot())) == without_newline)
  payload = patch
  -- Expiry in the byte hook and after capability admission never reaches selection.
  adapter.patch = function(snapshot) generation = generation + 1; return issued[snapshot.validate] end
  assert(source.patch(assert(source.snapshot())) == nil); adapter.patch = patch_hook
  local ready
  runtime.ensure = function(_, done) ready = done end
  invoke(assert(source.snapshot())); generation = generation + 1; ready()
  assert(agent_calls == calls and #submitted == 2)
  runtime.ensure = original.ensure
  browser.choose_agent = function(_, _, done) ready = done end
  invoke(assert(source.snapshot())); generation = generation + 1; ready(true)
  assert(#submitted == 2)
  -- Same payload, new selection: one running review. Post-launch expiry does
  -- not cancel or discard its result.
  browser.choose_agent = function(_, _, done) done(true) end
  local finish
  runtime.call = function(capability, args, worktree, input, done)
    assert(capability == 'browser' and input == patch and worktree == root)
    finish = done
  end
  invoke(assert(source.snapshot(nil, { 1, 1 })))
  local first_finish = finish
  invoke(assert(source.snapshot(nil, { 2, 2 })))
  assert(finish == first_finish and messages[#messages] == 'This review is already open')
  generation = generation + 1
  finish(0, nil, 'native result', '')
  assert(browser.result == 'native result')
  runtime.call = original.call
  -- Version 2 is exclusively raw-root history, never an absent-left normal diff.
  root_mode, side, path = true, 'new', 'GLOSSARY.md'
  local root_diff = original.system({ 'git', '--no-replace-objects', '-C', root, 'show',
    '--format=', '--root', '--no-ext-diff', '--no-textconv', oid, '--', path }, { text = false }):wait()
  assert(root_diff.code == 0 and root_diff.stdout ~= '')
  payload = root_diff.stdout
  local root_snapshot = assert(source.snapshot())
  local anchor = assert(source.anchor(root_snapshot, { 1, 1 }))
  assert(vim.deep_equal(anchor.revision, { kind = 'history', label = 'Root commit',
    right = { source = 'commit', commit = oid } }))
  browser.result = nil
  invoke(root_snapshot)
  wait(function() return browser.result ~= nil end)
  assert(#submitted == 3 and bytes(sandbox .. '/stdin') == payload)
  for _, mutate in ipairs({
    function(v) v.comparison.root_commit = nil end,
    function(v) v.comparison.root_commit = 1 end,
    function(v) v.comparison.left = {} end,
    function(v) v.comparison.left = vim.NIL end,
    function(v) v.comparison.left = { source = 'commit', commit = oid } end,
    function(v) v.comparison.kind = 'compare' end,
    function(v) v.comparison.right = { source = 'index', stage = 0 } end,
    function(v) v.comparison.side = 'old' end,
    function(v) v.comparison.version = 1 end,
    function(v) v.comparison.version = 3 end,
    function(v) v.validate = nil end,
    function(v) v.comparison.right.commit = 'HEAD' end,
  }) do local v = vim.deepcopy(root_snapshot); mutate(v); assert(not source.snapshot(v)) end
  local without_patch = vim.deepcopy(root_snapshot)
  without_patch.comparison.transport = nil
  assert(not source.snapshot(without_patch))
  without_patch.browser_error = 'No root patch available'
  assert(source.snapshot(without_patch) and source.anchor(without_patch, { 1, 1 }))
  invoke(without_patch)
  assert(#submitted == 3, 'root comparison fell back to working/HEAD')
  -- Accepted immutable root anchor survives expiry and is reconciled by the
  -- real runtime against a real, existing parentless commit's file contents.
  generation = generation + 1
  anchor.text, anchor.root = 'Root note', nil
  local added
  runtime.call('notes', { 'note', 'add' }, root, vim.json.encode(anchor), function(code, data, _, stderr)
    assert(code == 0, stderr); added = data
  end)
  wait(function() return added ~= nil end)
  local reloaded
  runtime.call('notes', { 'note', 'list', '--json' }, root, nil, function(code, data, _, stderr)
    assert(code == 0, stderr); reloaded = data
  end)
  wait(function() return reloaded ~= nil end)
  local draft = assert(reloaded.drafts[1])
  assert(draft.revision.kind == 'history' and draft.revision.left == nil
    and draft.revision.right.commit == oid and draft.excerpt == first_line and not draft.changed)
  assert(bytes(root .. '/.git/HEAD') == head and bytes(root .. '/.git/index') == index)
end, debug.traceback)
plugin.teardown()
vim.system, vim.notify = original.system, original.notify
browser.choose_agent, runtime.ensure, runtime.call = original.agent, original.ensure, original.call
for _, k in ipairs(env_keys) do vim.env[k] = saved_env[k] end
vim.fn.delete(sandbox, 'rf')
assert(ok, err)
print('PASS: immutable patch byte transport, real wrapper/native fake, root-history Rust persistence and adversarial leases/schema')
