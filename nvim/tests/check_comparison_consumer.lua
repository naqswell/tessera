local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local api = vim.api
local plugin = require('tessera_review')
local source = require('tessera_review.source')
local runtime = require('tessera_review.runtime')
local notes = require('tessera_review.review_notes')
local browser = require('tessera_review.browser_review')
local original = { system = vim.system, notify = vim.notify, ensure = runtime.ensure,
  call = runtime.call, exec = runtime.exec, provider = vim.env.TESSERA_NVIM_REVIEW }
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = assert(vim.uv.fs_realpath(root))
assert(vim.system({ 'git', '-C', root, 'init', '-q' }):wait().code == 0)
vim.fn.writefile({ 'rendered header', '-old display', '+new display', 'four' }, root .. '/file')
vim.cmd.edit(root .. '/file')
local win, buf, tab = api.nvim_get_current_win(), api.nvim_get_current_buf(), api.nvim_get_current_tabpage()
local generation, lease, captured_range, anchor_calls = 1, true, nil, 0
local left, right = { source = 'commit', commit = string.rep('a', 40) }, { source = 'commit', commit = string.rep('b', 40) }
local function metadata(range)
  local selected = range or { api.nvim_win_get_cursor(win)[1], api.nvim_win_get_cursor(win)[1] }
  local token = generation
  return { root = root, revisions = { right.commit, left.commit },
    comparison = { version = 1, owner = 'host', generation = token, tab = tab, win = win, buf = buf,
      changedtick = api.nvim_buf_get_changedtick(buf), kind = 'compare', root = root, path = 'file', side = 'old',
      selection = { first = selected[1], last = selected[2] }, left = vim.deepcopy(left), right = vim.deepcopy(right) },
    validate = function() return lease and token == generation end }
end
local adapter = {}
adapter.snapshot = function(range) captured_range = range; return metadata(range) end
adapter.cached_snapshot = function(context)
  return metadata(context.selection and { context.selection.anchor[1], context.selection.cursor[1] }
    or { context.cursor[1], context.cursor[1] })
end
adapter.anchor = function(snapshot, range)
  anchor_calls = anchor_calls + 1
  assert(snapshot.validate and range[1] == snapshot.comparison.selection.first)
  return { root = root, path = 'file', side = snapshot.comparison.side,
    revision = { kind = 'compare', label = 'Exact comparison', left = left, right = right },
    line_start = 20, line_end = 20 + range[2] - range[1], excerpt = 'original source text' }
end
vim.notify = function() end
local function focus() api.nvim_set_current_win(win) end
local function setup()
  plugin.setup({ source = adapter, notes = true })
  runtime.probed, runtime.capabilities = true, { browser = true, agent = true, notes = true }
  focus()
end
local function context()
  return { tab = tab, win = win, buf = buf, cwd = root, name = root .. '/file', buftype = '', filetype = '',
    cursor = { 2, 0 }, changedtick = api.nvim_buf_get_changedtick(buf),
    selection = { kind = 'line', anchor = { 2, 0 }, cursor = { 3, 0 } } }
end
local ok, err = xpcall(function()
  setup()
  local hook = adapter.snapshot
  -- Recognized data is terminal, including on a surface Diffview would claim.
  package.loaded['diffview.lib'] = { get_current_view = function() error('certified source fell through') end }
  local snapshot = assert(source.snapshot(nil, { 3, 2 }))
  assert(vim.deep_equal(captured_range, { 2, 3 }))
  assert(snapshot.comparison.selection.first == 2 and snapshot.comparison.selection.last == 3)
  assert(source.snapshot(snapshot).validate == snapshot.validate)
  local binding = source.binding(snapshot)
  generation = generation + 2 -- A -> B -> A with unchanged native buffer/metadata.
  local restored = assert(source.snapshot(nil, { 2, 3 }))
  assert(source.binding(restored) ~= binding and not source.live(snapshot))
  assert(source.snapshot(snapshot) == nil and source.anchor(snapshot, { 2, 3 }) == nil)
  local issued = context()
  local cached_hook = adapter.cached_snapshot
  adapter.cached_snapshot = function(value) assert(value == issued); return cached_hook(value) end
  local cached = assert(source.cached(issued))
  assert(cached.comparison.selection.first == 2 and cached.comparison.selection.last == 3)
  assert(cached.validate == source.snapshot(cached).validate)
  assert(source.anchor(cached, { 1, 1 }) == nil)
  local anchor = assert(source.anchor(cached, { 2, 3 }))
  assert(anchor.line_start == 20 and anchor.line_end == 21 and anchor.excerpt == 'original source text' and anchor.side == 'old')
  local anchor_hook = adapter.anchor
  for _, failure in ipairs({
    function() return nil, nil end,
    function() error('mapping unavailable') end,
    function() return {}, 'ambiguous' end,
    function() return { root = root .. '/wrong' } end,
  }) do
    adapter.anchor = failure
    assert(source.anchor(cached, { 2, 3 }) == nil, 'claimed anchor fell back')
  end
  adapter.anchor = anchor_hook
  local malformed_frozen = vim.deepcopy(cached)
  malformed_frozen.comparison.version = 2
  assert(source.snapshot(malformed_frozen) == nil and source.anchor(malformed_frozen, { 2, 3 }) == nil)
  cached.comparison.side = 'new'
  assert(source.anchor(cached, { 2, 3 }).side == 'new')
  cached.comparison.kind = 'history'
  assert(source.anchor(cached, { 2, 3 }) == nil)
  local mutations = {
    function(v) v.comparison.version = 2 end,
    function(v) v.comparison = nil end,
    function(v) v.validate = nil end,
    function(v) v.validate = function() return 1 end end,
    function(v) v.validate = function() error('revoked') end end,
    function(v) v.root = root .. '/other' end,
    function(v) v.revisions = { 'working' } end,
    function(v) v.comparison.left.source = 'unknown' end,
    function(v) v.comparison.selection.last = 0 end,
    function(v) v.comparison.extra = function() end end,
    function(v) v.comparison.path = '../outside' end,
    function(v) v.diff_context = { root = root .. '/other' } end,
  }
  for _, mutate in ipairs(mutations) do
    adapter.snapshot = function(range) local v = metadata(range); mutate(v); return v end
    assert(source.snapshot(nil, { 2, 3 }) == nil)
    adapter.cached_snapshot = function() local v = metadata({ 2, 3 }); mutate(v); return v end
    assert(source.cached(issued) == nil)
  end
  for _, failure in ipairs({
    function() return nil, 'recognized unsupported' end,
    function() error('transition') end,
    function() return false end,
    function() return nil, '' end,
    function() return metadata(), 'ambiguous' end,
  }) do
    adapter.snapshot, adapter.cached_snapshot = failure, failure
    assert(source.snapshot() == nil and source.cached(issued) == nil)
  end
  adapter.snapshot, adapter.cached_snapshot = hook, cached_hook
  local multifile = metadata({ 2, 3 })
  multifile.comparison.path, multifile.comparison.side = nil, nil
  multifile.anchor_error = 'Mixed/header/noncontiguous selection'
  adapter.snapshot = function() return multifile end
  local browser_only = assert(source.snapshot(nil, { 2, 3 }))
  local before = anchor_calls
  assert(source.anchor(browser_only, { 2, 3 }) == nil and anchor_calls == before)
  adapter.snapshot = hook
  package.loaded['diffview.lib'] = nil
  -- Only not-my-surface falls back; ordinary file anchors keep their behavior.
  adapter.snapshot, adapter.anchor = function() return nil, nil end, function() return nil, nil end
  local plain = assert(source.snapshot())
  assert(not plain.comparison and plain.root == root and source.anchor(plain, { 2, 2 }).excerpt == '-old display')
  adapter.snapshot = hook
  adapter.anchor = function(s, range)
    return { root = root, path = 'file', side = s.comparison.side, line_start = 20, line_end = 20,
      excerpt = 'original source text', revision = { kind = 'compare', label = 'Exact', left = left, right = right } }
  end
  -- Ex range reaches capture before capability admission; a delayed completion
  -- cannot open a composer after same-buffer replacement/restoration.
  local ready
  runtime.ensure = function(_, callback) ready = callback end
  vim.cmd('2,3ReviewNote')
  assert(vim.deep_equal(captured_range, { 2, 3 }) and ready and not notes.form)
  generation = generation + 2
  ready()
  assert(not notes.form and api.nvim_get_current_win() == win)
  runtime.ensure = function(_, callback) callback() end
  -- Native TabEnter during composer creation must also revoke admission.
  local autocmd = api.nvim_create_autocmd('TabEnter', { once = true, callback = function() generation = generation + 1 end })
  notes.compose({ 2, 3 })
  pcall(api.nvim_del_autocmd, autocmd)
  assert(not notes.form)
  focus()
  notes.compose({ 2, 3 })
  local form = assert(notes.form)
  vim.cmd.stopinsert()
  generation = generation + 1
  local writes = 0
  runtime.call = function(_, args, worktree, input, callback)
    assert(args[1] == 'note' and args[2] == 'add' and worktree == root)
    assert(vim.json.decode(input).excerpt == 'original source text')
    writes = writes + 1; callback(0, { draft = { id = 'accepted' } }, '', '')
  end
  api.nvim_buf_set_lines(form.buf, 0, -1, false, { 'Persist the immutable anchor' })
  notes.save(false)
  assert(writes == 1, 'accepted anchor retained a perpetual source lease')
  -- Browser capture may finish asynchronously; no expired lease can submit.
  focus()
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  local captured, launches = nil, 0
  runtime.call = function(_, args, _, _, callback)
    if args[1] == 'agent' then
      local agent = { host = 'codex', session = 'explicit' }
      callback(0, { current = agent, agents = { agent } }, '', '')
    else launches = launches + 1 end
  end
  runtime.exec = function(_, _, callback) captured = callback end
  local origin = assert(source.snapshot())
  browser.open(root, origin.revisions, vim.notify, origin)
  assert(captured)
  generation = generation + 2
  captured({ code = 0, stdout = 'exact patch', stderr = '' })
  assert(launches == 0)
  origin = assert(source.snapshot())
  browser.open(root, origin.revisions, vim.notify, origin)
  captured({ code = 0, stdout = 'exact patch', stderr = '' })
  assert(launches == 1)
end, debug.traceback)
plugin.teardown()
package.loaded['diffview.lib'] = nil
vim.system, vim.notify = original.system, original.notify
runtime.ensure, runtime.call, runtime.exec = original.ensure, original.call, original.exec
vim.env.TESSERA_NVIM_REVIEW = original.provider
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: certified comparison tri-state, exact selections/anchors, lease revocation, async/native admission and immutable drafts')
