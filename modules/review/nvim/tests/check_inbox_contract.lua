-- Real selected wrapper/runtime; only the native executable is an offline fake.
-- Deliberately no UI Core runtimepath and no browser selection.
local api = vim.api
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
local package_root = vim.fs.dirname(dir)
vim.opt.runtimepath:prepend(package_root)
local checkout = vim.fs.dirname(package_root)
local wrapper = assert(vim.uv.fs_realpath(checkout .. '/bin/pln'))
local binary = assert(vim.uv.fs_realpath(checkout .. '/target/debug/tessera-review'))
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local source = require('tessera_review.source')
local registration = require('tessera_review.registration')
local original_system, original_notify = vim.system, vim.notify
local keys = { 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'TESSERA_REVIEW_RUNTIME',
  'TESSERA_PLANNOTATOR', 'TESSERA_NVIM_REVIEW', 'TESSERA_TEST_INBOX_LOG', 'TESSERA_TEST_INHERITED' }
local environment = {}
for _, key in ipairs(keys) do environment[key] = vim.env[key] end
local cwd, old_host = vim.fn.getcwd(), _G.AgentLayout
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox .. '/repo', 'p')
sandbox = assert(vim.uv.fs_realpath(sandbox))
local root, log = sandbox .. '/repo', sandbox .. '/native.log'
local fake = sandbox .. '/fake-native'
vim.fn.writefile({ '#!/bin/sh',
  'printf "%s\\n" "$PWD" "$TESSERA_REVIEW_RUNTIME" "$TESSERA_TEST_INHERITED" "$@" >> "$TESSERA_TEST_INBOX_LOG"',
  'echo "fixture Inbox unavailable" >&2', 'exit 23' }, fake)
assert(vim.uv.fs_chmod(fake, 493))
assert(original_system({ 'git', '-C', root, 'init', '-q' }):wait().code == 0)
vim.fn.writefile({ 'source' }, root .. '/file')
local calls, notices, processes = {}, {}, 0
vim.system = function(command, options, callback)
  processes = processes + 1
  if command[1] == wrapper then
    calls[#calls + 1] = { command = vim.deepcopy(command), options = vim.deepcopy(options) }
  end
  return original_system(command, options, callback)
end
vim.notify = function(message, level) notices[#notices + 1] = { message = tostring(message), level = level } end
local function wait(predicate) assert(vim.wait(10000, predicate, 10), 'Inbox fixture timeout') end
local function entry(presentation)
  for _, action in ipairs(presentation.actions) do if action.id == 'inbox' then return action end end
  error('missing Inbox contribution')
end
local ok, err = xpcall(function()
  vim.env.XDG_STATE_HOME, vim.env.XDG_CONFIG_HOME, vim.env.XDG_DATA_HOME =
    sandbox .. '/state', sandbox .. '/config', sandbox .. '/data'
  vim.env.TESSERA_PLANNOTATOR, vim.env.TESSERA_TEST_INBOX_LOG = fake, log
  vim.env.TESSERA_TEST_INHERITED, vim.env.TESSERA_NVIM_REVIEW = 'inherited-exactly', 'none'
  vim.cmd.edit(root .. '/file')
  vim.cmd.cd(sandbox) -- Source root differs from ambient cwd.
  local context = { tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(), cursor = { 1, 0 }, name = root .. '/file',
    cwd = sandbox, filetype = '', buftype = '', changedtick = api.nvim_buf_get_changedtick(0) }
  _G.AgentLayout = {
    capture_context = function() return context end,
    context_valid = function(value) return value == context end,
    register_module = function()
      return { update = function() return true end, dispose = function() end }
    end,
  }
  package.preload.tessera_ui_core = function() error('core deliberately unavailable') end
  plugin.setup({ pln = wrapper, runtime = binary })
  assert(not require('tessera_review.ui_core').available())
  assert(processes == 0, 'setup launched work')
  assert(not entry(registration.refresh(context)).enabled)
  assert(processes == 0, 'uncached refresh probed')
  assert(source.snapshot().root == root) -- Explicit source discovery, not refresh.
  calls = {}
  vim.env.TESSERA_REVIEW_RUNTIME = fake -- Ambient replacement must be ignored.
  local caps
  runtime.probe(function(value) caps = value end)
  wait(function() return caps ~= nil end)
  assert(caps.inbox, 'build/select the runtime advertising inbox_open:1')
  assert(#calls == 2 and calls[1].command[2] == '--help' and calls[2].command[2] == '--capabilities')
  assert(vim.fn.filereadable(log) == 0 and vim.fn.isdirectory(sandbox .. '/state') == 0,
    'probe launched native tooling or initialized state')
  local refresh_before = processes
  local presentation = registration.refresh(context)
  assert(entry(presentation).enabled and processes == refresh_before, 'cached refresh probed or required core/browser')
  entry(presentation).run(context)
  wait(function() return #notices > 0 end)
  assert(#calls == 3 and calls[3].options.cwd == root)
  assert(vim.deep_equal(calls[3].command, { wrapper, 'inbox', '--open' }))
  assert(vim.deep_equal(vim.fn.readfile(log), { root, binary, 'inherited-exactly', 'inbox', '--open' }))
  assert(notices[#notices].level == vim.log.levels.ERROR
    and notices[#notices].message:find('fixture Inbox unavailable', 1, true), 'native failure was hidden')
  local count = #notices
  vim.cmd('ReviewInbox Thread_123')
  wait(function() return #notices > count end)
  assert(vim.deep_equal(calls[#calls].command, { wrapper, 'inbox', '--open', 'Thread_123' }))
  local lines = vim.fn.readfile(log)
  assert(lines[#lines] == 'Thread_123' and #lines == 11, 'explicit thread changed or retried')
  local frozen = assert(source.snapshot())
  count = #notices
  plugin.open_inbox(frozen, 'invalid-thread')
  wait(function() return #notices > count end)
  assert(vim.deep_equal(vim.fn.readfile(log), lines), 'invalid thread reached native executable')
  local rejected
  runtime.call('inbox', { 'inbox', '--open', 'Thread_123', 'extra' }, root, nil, function(code)
    rejected = code
  end)
  wait(function() return rejected ~= nil end)
  assert(rejected ~= 0 and vim.deep_equal(vim.fn.readfile(log), lines), 'extra arguments reached native executable')
  for _, call in ipairs(calls) do
    assert(call.command[1] == wrapper and call.options.env.TESSERA_REVIEW_RUNTIME == binary,
      'selected wrapper/runtime changed')
    assert(not call.options.clear_env, 'inherited environment discarded')
  end
  assert(#calls == 6, 'error silently fell back or retried')
end, debug.traceback)
plugin.teardown()
vim.system, vim.notify, _G.AgentLayout = original_system, original_notify, old_host
for _, key in ipairs(keys) do vim.env[key] = environment[key] end
vim.cmd.cd(cwd)
vim.fn.delete(sandbox, 'rf')
assert(ok, err)
print('PASS: real inbox_open negotiation, core-free cached General dispatch, frozen root, pinned inherited environment and native errors')
