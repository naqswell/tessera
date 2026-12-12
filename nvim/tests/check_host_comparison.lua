-- Explicit composition with the actual host producer, context service and
-- Review consumer. No installed configuration or external runtime is loaded.
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local host = assert(vim.env.TESSERA_TEST_HOST_NVIM)
package.path = host .. '/lua/?.lua;' .. package.path
local api = vim.api
local producer = require('comparison_source')
local contexts = require('source_context')
local source = require('tessera_review.source')
local plugin = require('tessera_review')
local notes = require('tessera_review.review_notes')
local runtime = require('tessera_review.runtime')
contexts.setup(); producer.setup()
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = assert(vim.uv.fs_realpath(root))
local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
local patch = { 'diff --git a/file b/file', '--- a/file', '+++ b/file',
  '@@ -10,3 +20,3 @@', '-old one', '-old two', '+new one', '+new two', ' context' }
local a, b = { source = 'commit', commit = string.rep('a', 40) }, { source = 'commit', commit = string.rep('b', 40) }
local metadata = producer.metadata(root, 'compare', a, b, 'Exact comparison')
local function render(meta)
  local ticket = producer.begin(win, buf)
  api.nvim_buf_set_lines(buf, 0, -1, false, patch)
  assert(producer.publish(ticket, meta or metadata, table.concat(patch, '\n') .. '\n'))
end
local original_system, original_notify = vim.system, vim.notify
local checkout = vim.fs.dirname(vim.fs.dirname(dir))
local function git(repo, ...)
  local args = { 'git', '--no-replace-objects', '-C', repo }
  vim.list_extend(args, { ... })
  local result = original_system(args, { text = false }):wait()
  assert(result.code == 0, result.stderr)
  return result.stdout
end
git(root, 'init', '-q')
local object_root = vim.trim(git(checkout, 'rev-parse', '--path-format=absolute', '--git-path', 'objects'))
vim.fn.writefile({ object_root }, root .. '/.git/objects/info/alternates')
local root_oid = git(checkout, 'rev-list', '--max-parents=0', 'HEAD'):match('[^\n]+')
local target = vim.trim(git(checkout, 'rev-parse', 'HEAD'))
local parent = vim.trim(git(checkout, 'rev-parse', 'HEAD^'))
local raw_root_patch = git(root, 'show', '--format=', '--root', '--no-ext-diff', '--no-textconv', root_oid, '--', 'GLOSSARY.md')
vim.system = function() error('comparison composition launched a process') end
vim.notify = function() end
local ok, err = xpcall(function()
  plugin.setup({ notes = true, source = producer.adapter() })
  runtime.probed, runtime.capabilities = true, { notes = true }
  render()
  api.nvim_win_set_cursor(win, { 9, 0 })
  local old = assert(source.snapshot(nil, { 5, 6 }))
  local anchor = assert(source.anchor(old, { 5, 6 }))
  assert(anchor.side == 'old' and anchor.line_start == 10 and anchor.line_end == 11)
  assert(anchor.excerpt == 'old one\nold two' and old.root == root)
  local new = assert(source.snapshot(nil, { 7, 8 }))
  anchor = assert(source.anchor(new, { 7, 8 }))
  assert(anchor.side == 'new' and anchor.line_start == 20 and anchor.line_end == 21 and anchor.excerpt == 'new one\nnew two')
  assert(not source.anchor(new, { 9, 9 }))
  local issued = assert(contexts.capture(win))
  local capture = contexts.capture
  contexts.capture = function() error('cached source recaptured') end
  local cached = assert(source.cached(issued))
  contexts.capture = capture
  assert(cached.comparison.selection.first == 9 and cached.validate())
  api.nvim_win_set_cursor(win, { 5, 0 })
  assert(source.anchor(cached, { 9, 9 }).excerpt == 'context')
  for _, range in ipairs({ { 1, 1 }, { 6, 7 } }) do
    local value = assert(source.snapshot(nil, range))
    assert(value.anchor_error and not source.anchor(value, range))
    assert(value.revisions == nil and value.comparison.transport)
    assert(source.patch(value) == table.concat(patch, '\n') .. '\n')
  end
  local binding = source.binding(old)
  producer.begin(win, buf)
  assert(not source.live(old) and not source.snapshot() and not source.anchor(old, { 5, 6 }))
  render()
  local restored = assert(source.snapshot(nil, { 5, 6 }))
  assert(source.binding(restored) ~= binding and not old.validate())
  render(producer.metadata(root, 'history', a, b, 'History'))
  local history = assert(source.snapshot(nil, { 5, 6 }))
  assert(source.anchor(history, { 5, 6 }).revision.kind == 'history')
  assert(history.revisions == nil and history.comparison.transport)
  render(producer.metadata(root, 'working', { source = 'index', stage = 0 }, { source = 'working' }, 'Working'))
  assert(source.snapshot(nil, { 7, 8 }).comparison.transport)
  render(producer.metadata(root, 'staged', a, { source = 'index', stage = 0 }, 'Staged'))
  local staged = assert(source.snapshot(nil, { 7, 8 }))
  assert(type(staged.browser_error) == 'string' and staged.browser_error ~= '')
  assert(not staged.revisions and staged.comparison.transport)
  assert(source.anchor(staged, { 7, 8 }).revision.right.stage == 0)
  render()
  vim.cmd('5,6ReviewNote')
  local form = assert(notes.form, 'real producer lease did not survive composer admission')
  assert(form.context.excerpt == 'old one\nold two' and form.context.line_start == 10)
  vim.cmd.stopinsert()
  producer.revoke(win)
  assert(form:valid() and form.context.excerpt == 'old one\nold two')
  notes.close(); api.nvim_set_current_win(win)
  -- Actual producer raw-object proof, not a fake certificate. Shallow boundary
  -- metadata cannot turn a commit with a real parent into a root.
  vim.system = original_system
  local proven_root = assert(producer.root_metadata(root, root_oid, 'Root fixture'))
  assert(not producer.root_metadata(root, target, 'Not a root'))
  vim.fn.writefile({ target }, root .. '/.git/shallow')
  assert(not producer.root_metadata(root, target, 'Shallow is not root'))
  local normal = assert(producer.history_metadata(root, { source = 'commit', commit = parent }, target, 'Parent selected'))
  assert(normal.left.commit == parent and not normal.root_commit)
  assert(not producer.history_metadata(root, { source = 'commit', commit = string.rep('f', 40) }, target, 'Wrong parent'))
  vim.system = function() error('certified root recaptured Git') end
  local ticket = producer.begin(win, buf)
  local root_lines = vim.split(raw_root_patch, '\n', { plain = true })
  api.nvim_buf_set_lines(buf, 0, -1, false, root_lines)
  assert(producer.publish(ticket, proven_root, raw_root_patch))
  local line
  for i, text in ipairs(root_lines) do if text:sub(1, 1) == '+' and text:sub(1, 3) ~= '+++' then line = i; break end end
  assert(line)
  local root_snapshot = assert(source.snapshot(nil, { line, line }))
  assert(root_snapshot.comparison.version == 2 and root_snapshot.comparison.left == nil)
  assert(source.patch(root_snapshot) == raw_root_patch)
  local root_anchor = assert(source.anchor(root_snapshot, { line, line }))
  assert(root_anchor.side == 'new' and root_anchor.revision.kind == 'history'
    and root_anchor.revision.left == nil and root_anchor.revision.right.commit == root_oid)
  assert(root_anchor.excerpt == root_lines[line]:sub(2))
end, debug.traceback)
plugin.teardown()
vim.system, vim.notify = original_system, original_notify
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: actual host comparison producer/Review consumer, frozen old/new ranges, cached authority, restoration and composer admission')
