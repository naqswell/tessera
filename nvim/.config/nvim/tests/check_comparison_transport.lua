vim.opt.runtimepath:prepend(vim.fn.getcwd())
local api = vim.api
local source, bytes = require('comparison_source'), require('comparison_patch')
require('source_context').setup(); source.setup()
local adapter = source.adapter()
assert(adapter.patch_version == 1)
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = assert(vim.uv.fs_realpath(root))
local function git(...)
  local argv = { 'git', '--no-replace-objects', '-C', root }; vim.list_extend(argv, { ... })
  local result = vim.system(argv, { text = false }):wait()
  assert(result.code == 0, result.stderr)
  return result.stdout
end
local function oid(...) return vim.trim(git(...)) end
git('init', '-qb', 'main')
local function commit()
  git('add', '.')
  git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')
  return oid('rev-parse', 'HEAD')
end
vim.fn.writefile({ 'root one', 'root two' }, root .. '/old-name')
local first = commit()
vim.fn.rename(root .. '/old-name', root .. '/new-name')
vim.fn.writefile({ 'root one', 'changed two' }, root .. '/new-name')
local second = commit()
local head, index = oid('rev-parse', 'HEAD'), vim.fn.readblob(root .. '/.git/index')
local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
local function render(meta, raw, clip)
  local ticket = source.begin(win, buf)
  local lines = vim.split(raw, '\n', { plain = true })
  if clip then
    while #lines > clip do table.remove(lines) end
    lines[#lines + 1] = 'Preview truncated.'
  end
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  assert(source.publish(ticket, meta, raw))
  return assert(adapter.snapshot({ 1, 1 }))
end
local ok, err = pcall(function()
  assert(bytes.describe('').sha256 == vim.fn.sha256(''))
  local sample = 'diff --git a/a b/a\r\n--- a/a\r\n+++ b/a\r\n@@ -1 +1 @@\r\n-old\r\n+新\r\n\\ No newline at end of file\r\n'
  assert(bytes.describe(sample).bytes == #sample)
  assert(not bytes.describe('a\0b'))
  for _, invalid in ipairs({ '\192\128', '\237\160\128', '\244\144\128\128', '\226\130' }) do assert(not bytes.describe(invalid)) end
  assert(not bytes.describe('GIT binary patch\nliteral 1\n'))
  assert(not bytes.describe('diff --cc file\n@@@ -1 -1 +1 @@@\n'))
  assert(bytes.describe(string.rep('a', bytes.MAX_BYTES)).bytes == bytes.MAX_BYTES)
  assert(not bytes.describe(string.rep('a', bytes.MAX_BYTES + 1)))
  local normal = assert(source.history_metadata(root, { source = 'commit', commit = first }, second, 'Selected entry'))
  assert(not source.root_metadata(root, second), 'ordinary commit became parentless')
  local merge = oid('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
    'commit-tree', oid('rev-parse', 'HEAD^{tree}'), '-p', first, '-p', second, '-m', 'merge fixture')
  assert(not source.root_metadata(root, merge), 'merge became parentless')
  assert(source.history_metadata(root, { source = 'commit', commit = second }, merge, 'Explicit parent'))
  assert(not source.root_metadata(root, oid('rev-parse', 'HEAD^{tree}')), 'tree became root commit')
  assert(not source.root_metadata(root, first, 'Cancelled', function() return false end))
  -- Shallow boundary has an actual parent header and must not imply root.
  vim.fn.writefile({ second }, root .. '/.git/shallow')
  assert(not source.root_metadata(root, second))
  vim.fn.delete(root .. '/.git/shallow')
  local raw = git('-c', 'core.quotepath=false', 'diff', '-M', '--no-ext-diff', '--no-textconv', first, second)
  local snapshot = render(normal, raw, 3)
  assert(snapshot.revisions == nil and snapshot.browser_error == nil)
  assert(snapshot.comparison.transport.sha256 == vim.fn.sha256(raw))
  assert(adapter.patch(snapshot) == raw, 'clipping altered retained bytes')
  assert(snapshot.anchor_error, 'header became anchor')
  local altered = vim.deepcopy(snapshot)
  altered.comparison.transport.bytes = #raw + 1
  assert(not adapter.patch(altered))
  altered = vim.deepcopy(snapshot); altered.comparison.transport.sha256 = string.rep('0', 64)
  assert(not adapter.patch(altered))
  local before = snapshot
  snapshot = render(normal, raw)
  assert(before.validate() == false and not adapter.patch(before))
  local addition
  for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
    if line == '+changed two' then addition = i end
  end
  assert(addition)
  local item = assert(adapter.snapshot({ addition, addition }))
  local anchor = assert(adapter.anchor(item, { addition, addition }))
  assert(anchor.path == 'new-name' and anchor.side == 'new' and anchor.line_start == 2 and anchor.excerpt == 'changed two')
  assert(anchor.revision.kind == 'history')
  -- Exact bytes survive working-tree changes until a new render revokes them.
  vim.fn.writefile({ 'later work' }, root .. '/new-name')
  assert(adapter.patch(snapshot) == raw)
  local saved = snapshot.comparison.generation
  render(normal, sample)
  snapshot = render(normal, raw)
  assert(snapshot.comparison.generation > saved and not before.validate())
  assert(adapter.patch(render(normal, sample)) == sample, 'CRLF/trailing newline changed')
  assert(adapter.patch(render(normal, '')) == '', 'empty patch is not success')
  local unavailable = render(normal, 'bad\0bytes')
  assert(unavailable.browser_error and unavailable.comparison.transport == nil and not adapter.patch(unavailable))

  local parentless = assert(source.root_metadata(root, first, 'Root entry'))
  git('replace', first, second)
  assert(source.root_metadata(root, first), 'replacement object changed raw root proof')
  assert(not source.root_metadata(root, second))
  git('replace', '-d', first)
  local root_patch = git('show', '--format=', '--root', '--no-ext-diff', '--no-textconv', first, '--', 'old-name')
  local cert = render(parentless, root_patch)
  assert(cert.comparison.version == 2 and cert.comparison.root_commit == true)
  assert(cert.comparison.left == nil and cert.comparison.right.commit == first)
  assert(cert.revisions == nil and adapter.patch(cert) == root_patch)
  local row
  for i, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do if line == '+root one' then row = i end end
  local selected = assert(adapter.snapshot({ row, row + 1 }))
  local note = assert(adapter.anchor(selected, { row, row + 1 }))
  assert(note.side == 'new' and note.line_start == 1 and note.line_end == 2 and note.excerpt == 'root one\nroot two')
  assert(note.revision.left == nil and note.revision.kind == 'history')
  assert(note.revision.root_commit == nil and note.revision.version == nil)
  local ticket = source.begin(win, buf)
  assert(source.publish(ticket, parentless))
  local notes_only = assert(adapter.snapshot({ row, row + 1 }))
  assert(notes_only.browser_error and not notes_only.comparison.transport)
  assert(adapter.anchor(notes_only, { row, row + 1 }).side == 'new')
  assert(not adapter.patch(notes_only))
  altered = vim.deepcopy(selected); altered.comparison.side = 'old'
  assert(not adapter.anchor(altered, { row, row + 1 }))
  source.revoke(win)
  assert(not adapter.patch(cert) and not selected.validate())
  assert(oid('rev-parse', 'HEAD') == head and vim.deep_equal(index, vim.fn.readblob(root .. '/.git/index')))
  assert(vim.fn.readfile(root .. '/new-name')[1] == 'later work')
end)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS exact patch bytes/limits/digest/clipping, rename history anchors, verified raw parentless v2 and immutable snapshots')
