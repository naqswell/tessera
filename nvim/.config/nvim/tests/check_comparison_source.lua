-- Native producer authority and exact rendered mapping; no plugin/core mocks.
vim.opt.runtimepath:prepend(vim.fn.getcwd())
local api = vim.api
local source = require('comparison_source')
local contexts = require('source_context')
contexts.setup(); source.setup()
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = assert(vim.uv.fs_realpath(root))
local adapter = source.adapter()
local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
local patch = { 'diff --git a/file b/file', '--- a/file', '+++ b/file',
  '@@ -10,3 +20,3 @@', '-old one', '-old two', '+new one', '+new two', ' context' }
local meta = source.metadata(root, 'compare', { source = 'commit', commit = string.rep('a', 40) },
  { source = 'commit', commit = string.rep('b', 40) }, 'A')
local function render(metadata)
  local ticket = source.begin(win, buf)
  api.nvim_buf_set_lines(buf, 0, -1, false, patch)
  assert(source.publish(ticket, metadata or meta, table.concat(patch, '\n') .. '\n'))
  assert(not source.publish(ticket, metadata or meta), 'published generation was reusable')
end
local ok, error = pcall(function()
  assert(adapter.snapshot() == nil, 'ordinary file was claimed')
  render()
  api.nvim_win_set_cursor(win, { 9, 0 })
  local old = assert(adapter.snapshot({ 5, 6 }))
  assert(old.comparison.selection.first == 5 and old.comparison.selection.last == 6)
  assert(old.comparison.win == win and old.comparison.buf == buf)
  assert(old.validate() == true)
  local anchor = assert(adapter.anchor(old, { 5, 6 }))
  assert(anchor.side == 'old' and anchor.line_start == 10 and anchor.line_end == 11)
  assert(anchor.excerpt == 'old one\nold two' and anchor.path == 'file' and anchor.root == root)
  assert(anchor.revision.left.commit == string.rep('a', 40))
  local added = assert(adapter.snapshot({ 7, 8 }))
  anchor = assert(adapter.anchor(added, { 7, 8 }))
  assert(anchor.side == 'new' and anchor.line_start == 20 and anchor.line_end == 21)
  assert(anchor.excerpt == 'new one\nnew two')
  assert(not adapter.anchor(added, { 9, 9 }), 'range replaced with cursor')
  local header = assert(adapter.snapshot({ 1, 1 }))
  assert(header.anchor_error and not header.comparison.path and header.revisions == nil and header.comparison.transport)
  -- Certified "browser disabled" policy survives an available patch transport.
  local staged_meta = assert(source.metadata(root, 'staged',
    { source = 'commit', commit = string.rep('a', 40) }, { source = 'index', stage = 0 }, 'Staged'))
  assert(staged_meta.browser_error)
  render(staged_meta)
  local staged = assert(adapter.snapshot({ 5, 6 }))
  assert(staged.comparison.kind == 'staged' and staged.comparison.transport)
  assert(type(staged.browser_error) == 'string' and staged.browser_error ~= '')
  assert(staged.revisions == nil)
  assert(not adapter.anchor(header, { 1, 1 }))
  local mixed = assert(adapter.snapshot({ 6, 7 }))
  assert(mixed.anchor_error and not adapter.anchor(mixed, { 6, 7 }))
  local malformed, why = adapter.snapshot({ 8, 7 })
  assert(not malformed and why)

  local context = assert(contexts.capture(win))
  local capture, system = contexts.capture, vim.system
  contexts.capture = function() error('cached recapture') end
  vim.system = function() error('cached process') end
  local cached = assert(adapter.cached_snapshot(context))
  assert(cached.comparison.selection.first == 9 and cached.validate() == true)
  contexts.capture, vim.system = capture, system
  api.nvim_win_set_cursor(win, { 5, 0 })
  assert(cached.comparison.selection.first == 9, 'cached selection followed cursor')
  assert(cached.validate() == true)
  for _, mutate in ipairs({
    function(v) v.comparison.version = 2 end,
    function(v) v.comparison.selection.first = 1 end,
    function(v) v.root = root .. '/other' end,
    function(v) v.comparison.left.commit = string.rep('c', 40) end,
    function(v) v.validate = function() return 1 end end,
    function(v) v.validate = function() error('validator failure') end end,
    function(v) v.validate = nil end,
  }) do
    local value = vim.deepcopy(old)
    mutate(value)
    assert(not adapter.anchor(value, { 5, 6 }), 'altered certificate accepted')
  end
  -- Revocation precedes any native callback; A->B->A never restores authority.
  local generation = old.comparison.generation
  local ticket = source.begin(win, buf)
  local observed
  api.nvim_create_autocmd('User', { pattern = 'ComparisonReplacement', once = true,
    callback = function()
      observed = old.validate()
      local value, reason = adapter.cached_snapshot(context)
      assert(not value and reason, 'transition fell back')
    end })
  api.nvim_exec_autocmds('User', { pattern = 'ComparisonReplacement' })
  assert(observed == false)
  local b = vim.deepcopy(meta); b.title = 'B'
  assert(source.publish(ticket, b, table.concat(patch, '\n') .. '\n'))
  render()
  local restored = assert(adapter.snapshot({ 5, 6 }))
  assert(restored.comparison.generation > generation and old.validate() == false)
  local delayed
  vim.schedule(function() delayed = old.validate() end)
  assert(vim.wait(1000, function() return delayed ~= nil end))
  assert(delayed == false)
  api.nvim_buf_set_lines(buf, 4, 5, false, { '-changed' })
  assert(restored.validate() == false, 'buffer mutation did not revoke')
  local value, reason = adapter.snapshot()
  assert(not value and reason, 'revoked claimed surface fell back')
  render(source.metadata(root, 'history', meta.left, meta.right, 'History'))
  local history = assert(adapter.snapshot({ 5, 6 }))
  assert(adapter.anchor(history, { 5, 6 }).revision.kind == 'history')
  -- Persisted immutable anchor is still usable data after all editor leases die.
  source.revoke(win)
  assert(anchor.excerpt == 'new one\nnew two')
  render()
  local closing = assert(adapter.snapshot({ 5, 6 }))
  local other = api.nvim_create_buf(false, true)
  api.nvim_win_set_buf(win, other)
  api.nvim_win_set_buf(win, buf)
  assert(closing.validate() == false, 'same-buffer restore reused authority')
end)
vim.fn.delete(root, 'rf')
assert(ok, error)
print('PASS comparison schema, exact old/new ranges/text, cached context, pre-callback revocation and same-buffer A-B-A')
