local test_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(test_dir .. '/select_core.lua')
-- Compose the real local wrapper/runtime with the Lua adapter in an isolated
-- Git/XDG sandbox. No provider, browser, native service or network is used.
local package_root = vim.fn.fnamemodify(
  vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))), ':p')
vim.opt.runtimepath:prepend(package_root)
local checkout = vim.fs.dirname(package_root:gsub('/$', ''))
local binary = vim.uv.fs_realpath(checkout .. '/target/debug/tessera-review')
local wrapper = vim.uv.fs_realpath(checkout .. '/bin/pln')
assert(binary and vim.fn.executable(binary) == 1, 'Build the local runtime before this integration check')
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local original_system, original_notify = vim.system, vim.notify
local env_keys = { 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'TESSERA_REVIEW_RUNTIME',
  'TESSERA_PLANNOTATOR', 'TESSERA_TEST_NATIVE_LOG', 'TESSERA_NVIM_REVIEW' }
local original_env = {}
for _, key in ipairs(env_keys) do original_env[key] = vim.env[key] end
local original_cwd = vim.fn.getcwd()
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox .. '/repo', 'p')
sandbox = vim.uv.fs_realpath(sandbox)
local root = sandbox .. '/repo'
local native_log = sandbox .. '/unexpected-native'
vim.fn.writefile({ '#!/bin/sh', 'printf touched >> "$TESSERA_TEST_NATIVE_LOG"', 'exit 97' }, sandbox .. '/blocked-native')
assert(vim.uv.fs_chmod(sandbox .. '/blocked-native', 493))
local function git(...)
  local args = { 'git', '-C', root }; vim.list_extend(args, { ... })
  local result = original_system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
end
git('init', '-q')
vim.fn.writefile({ 'original' }, root .. '/file.txt')
git('add', 'file.txt')
local function bytes(path) return table.concat(vim.fn.readfile(path, 'b'), '\n') end
local git_before = { head = bytes(root .. '/.git/HEAD'), index = bytes(root .. '/.git/index'),
  file = bytes(root .. '/file.txt') }
local calls = {}
vim.system = function(command, options, callback)
  if command[1] == wrapper then
    calls[#calls + 1] = { args = vim.deepcopy(command), opts = vim.deepcopy(options) }
  end
  return original_system(command, options, callback)
end
vim.notify = function() end
local function call(capability, args, input)
  local result
  runtime.call(capability, args, root, input, function(code, data, stdout, stderr)
    result = { code = code, data = data, stdout = stdout, stderr = stderr }
  end)
  assert(vim.wait(10000, function() return result ~= nil end, 10), 'native call did not complete')
  return result
end
local ok, error = xpcall(function()
  vim.env.XDG_STATE_HOME, vim.env.XDG_CONFIG_HOME, vim.env.XDG_DATA_HOME =
    sandbox .. '/state', sandbox .. '/config', sandbox .. '/data'
  vim.env.TESSERA_PLANNOTATOR, vim.env.TESSERA_TEST_NATIVE_LOG = sandbox .. '/blocked-native', native_log
  vim.env.TESSERA_NVIM_REVIEW = 'none'
  vim.cmd.cd(root)
  plugin.setup({ notes = true, last_turn = true, pln = wrapper, runtime = binary })
  -- Changing the ambient runtime after setup cannot change the negotiated pair.
  vim.env.TESSERA_REVIEW_RUNTIME = sandbox .. '/blocked-native'
  local capabilities
  runtime.probe(function(value) capabilities = value end)
  assert(vim.wait(10000, function() return capabilities ~= nil end, 10))
  for _, key in ipairs({ 'browser', 'inbox', 'agent', 'notes', 'turn', 'receipt_retry',
    'note_send_expected_recipient', 'note_discard_expected_batch' }) do assert(capabilities[key], key) end
  assert(vim.fn.isdirectory(sandbox .. '/state') == 0, 'capability negotiation initialized state')
  local added = call('notes', { 'note', 'add' }, vim.json.encode({
    path = 'file.txt', side = 'new', line_start = 1, line_end = 1, excerpt = 'original',
    text = 'Keep this anchor', revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } },
  }))
  assert(added.code == 0 and added.data.draft.id, added.stderr)
  local store = sandbox .. '/state/tessera/review/drafts/' .. vim.fn.sha256(root) .. '.json'
  local before = bytes(store)
  -- Absent binding deliberately differs from this confirmed target. The real
  -- runtime must reject before any native process, receipt creation or send.
  local sent = call('note_send_expected_recipient',
    { 'note', 'send', '--expect-recipient', 'codex', 'confirmed-session' },
    vim.json.encode({ ids = { added.data.draft.id } }))
  assert(sent.code ~= 0 and sent.data.version == 1 and sent.data.status == 'conflict'
    and sent.data.code == 'recipient_changed', sent.stdout .. sent.stderr)
  assert(sent.data.actual_recipient == vim.NIL and bytes(store) == before)
  local discarded = call('note_discard_expected_batch',
    { 'note', 'discard', '--expect-batch', 'confirmed-batch',
      '--expect-receipt', sandbox .. '/state/tessera/review/receipts/confirmed.json' }, '{}')
  assert(discarded.code ~= 0 and discarded.data.version == 1 and discarded.data.status == 'conflict'
    and discarded.data.code == 'pending_batch_changed', discarded.stdout .. discarded.stderr)
  assert(bytes(store) == before)
  assert(vim.fn.isdirectory(sandbox .. '/state/tessera/review/receipts') == 0)
  local current = call('turn', { 'turn', 'current', '--json' })
  assert(current.code == 0 and current.data.version == 1 and current.data.worktree == root, current.stderr)
  assert(vim.fn.filereadable(native_log) == 0, 'a native/browser/provider process was attempted')
  assert(bytes(root .. '/.git/HEAD') == git_before.head and bytes(root .. '/.git/index') == git_before.index
    and bytes(root .. '/file.txt') == git_before.file, 'fixture Git/worktree bytes changed')
  for _, invocation in ipairs(calls) do
    assert(invocation.opts.env.TESSERA_REVIEW_RUNTIME == binary, 'wrapper runtime was not pinned')
  end
  assert(calls[1].args[2] == '--help' and calls[2].args[2] == '--capabilities')
end, debug.traceback)
plugin.teardown()
vim.system, vim.notify = original_system, original_notify
for _, key in ipairs(env_keys) do vim.env[key] = original_env[key] end
vim.cmd.cd(original_cwd)
vim.fn.delete(sandbox, 'rf')
assert(ok, error)
print('PASS: real pinned wrapper/runtime capabilities, conditional conflicts, isolated state and no native calls')
