local test_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(test_dir .. '/select_core.lua')
-- Consumer-contract checks. The production host registry is not copied here.
local api = vim.api
local package_root = vim.fn.fnamemodify(
  vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2))), ':p')
vim.opt.runtimepath:prepend(package_root)
local plugin = require('tessera_review')
local registration = require('tessera_review.registration')
local source = require('tessera_review.source')
local runtime = require('tessera_review.runtime')
local panel = require('tessera_review.panel')
local notes = require('tessera_review.review_notes')
local original = { system = vim.system, select = vim.ui.select, notify = vim.notify,
  browser = vim.env.TESSERA_NVIM_REVIEW, host = _G.AgentLayout, cwd = vim.fn.getcwd() }
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
assert(vim.system({ 'git', '-C', root, 'init', '-q' }, {}):wait().code == 0)
vim.fn.writefile({ 'one', 'frozen two', 'frozen three', 'four' }, root .. '/file')
vim.fn.writefile({ 'other source' }, root .. '/other')
local menus, operations = {}, 0
vim.ui.select = function(items, opts, callback) menus[#menus + 1] = { items = items, opts = opts, callback = callback } end
vim.notify = function() end
vim.env.TESSERA_NVIM_REVIEW = 'none'
local function flush() vim.wait(40, function() return false end, 1) end
local function freeze(value)
  if type(value) ~= 'table' then return value end
  local fields = {}
  for key, item in pairs(value) do fields[key] = freeze(item) end
  return setmetatable({}, { __index = fields, __newindex = function() error('immutable native context') end })
end
local function native(win)
  local buf = api.nvim_win_get_buf(win)
  return { tab = api.nvim_win_get_tabpage(win), win = win, buf = buf,
    changedtick = api.nvim_buf_get_changedtick(buf), name = api.nvim_buf_get_name(buf),
    filetype = vim.bo[buf].filetype, buftype = vim.bo[buf].buftype,
    cwd = vim.fn.getcwd(api.nvim_win_get_number(win), api.nvim_tabpage_get_number(api.nvim_win_get_tabpage(win))),
    cursor = api.nvim_win_get_cursor(win), cwd_scope = 'global' }
end
local function same_source(a, b)
  for _, key in ipairs({ 'tab', 'win', 'buf', 'changedtick', 'name', 'filetype', 'buftype', 'cwd' }) do
    if a[key] ~= b[key] then return false end
  end
  return true
end
local function chrome_count(reader)
  local count = 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(reader.tab)) do
    if vim.w[win].tessera_panel_role == 'chrome' and vim.w[win].tessera_panel_content_win == reader.win then
      count = count + 1
    end
  end
  return count
end
local function host_fixture()
  local host = { issued = {}, registrations = {}, register_calls = 0, attach_calls = 0, detaches = 0 }
  function host.capture_context(win)
    local raw = native(win); raw.version = 1
    raw.selection = host.selection
    raw.windows = {}
    for _, peer in ipairs(api.nvim_tabpage_list_wins(raw.tab)) do
      if vim.w[peer].tessera_panel_role ~= 'chrome' then raw.windows[#raw.windows + 1] = native(peer) end
    end
    local context = freeze(raw)
    host.issued[context] = raw
    return context
  end
  function host.context_valid(context)
    local raw = host.issued[context]
    if not raw or not api.nvim_win_is_valid(raw.win) or not same_source(raw, native(raw.win)) then return false, 'stale context' end
    local peers = {}
    for _, peer in ipairs(api.nvim_tabpage_list_wins(raw.tab)) do
      if vim.w[peer].tessera_panel_role ~= 'chrome' then peers[#peers + 1] = native(peer) end
    end
    if #peers ~= #raw.windows then return false, 'peer set changed' end
    for index, peer in ipairs(peers) do if not same_source(peer, raw.windows[index]) then return false, 'peer changed' end end
    return true
  end
  function host.register_module(spec)
    host.register_calls = host.register_calls + 1
    assert(spec.version == 1 and spec.id == 'review' and type(spec.owner) == 'table')
    local live = host.registrations[spec.id]
    if live then
      assert(live.spec.owner == spec.owner and live.spec.refresh == spec.refresh and live.spec.label == spec.label)
      return live
    end
    local handle = { spec = spec, disposed = false }
    function handle:update(presentation)
      if self.disposed then return false, 'disposed' end
      self.presentation = presentation
      return true
    end
    function handle:dispose()
      self.disposed = true
      if host.registrations[spec.id] == self then host.registrations[spec.id] = nil end
    end
    host.registrations[spec.id] = handle
    return handle
  end
  function host.attach_panel(spec)
    host.attach_calls = host.attach_calls + 1
    assert(spec.version == 1 and spec.id == 'review')
    local identity = { tab = spec.tab, win = spec.win }
    assert(chrome_count(identity) == 0, 'host chrome created before standalone chrome was removed')
    if host.decline then return nil end
    if host.throw_attach then error('fixture attach failed before accepting ownership') end
    local buf = api.nvim_create_buf(false, true)
    local win = api.nvim_open_win(buf, false, { win = spec.win, split = 'above', height = 2, style = 'minimal' })
    vim.w[win].tessera_panel_role = 'chrome'
    vim.w[win].tessera_panel_content_win = spec.win
    local handle = { spec = spec, win = win, buf = buf }
    function handle:update(presentation)
      if host.fail_update then return false end
      if host.throw_update then error('fixture initial update failed') end
      for _, action in ipairs(presentation.actions) do assert(type(action.enabled) == 'boolean') end
      self.presentation = presentation
      return true
    end
    function handle:detach()
      if self.detached then return end
      self.detached = true
      host.detaches = host.detaches + 1
      if api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
      if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf, { force = true }) end
    end
    return handle
  end
  return host
end
local function setup(opts)
  plugin.setup(vim.tbl_extend('force', { notes = true, last_turn = true }, opts or {}))
  runtime.probed = true
  runtime.capabilities = { notes = true, turn = true, browser = true, agent = true,
    note_send_expected_recipient = true, note_discard_expected_batch = true, receipt_retry = true }
end
local function warm_source()
  vim.system = original.system
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/file'))
  local snapshot = assert(source.snapshot())
  vim.system = function() operations = operations + 1; error('registry/presentation attempted a process') end
  return snapshot
end
local function action(presentation, id)
  for _, item in ipairs(presentation.actions) do if item.id == id then return item end end
end
local function ready()
  api.nvim_exec_autocmds('User', { pattern = 'TesseraHostReady', data = { version = 1 } }); flush()
end
local function open_reader(origin)
  return panel.open({ id = 'review-notes', label = 'Drafts', origin = origin,
    source = { root = root, revisions = { 'working' } },
    lines = vim.fn['repeat']({ 'retained content' }, 80),
    actions = { { id = 'local-action', label = 'Local action', run = function() error('readiness executed an action') end } } })
end
local ok, error = xpcall(function()
  _G.AgentLayout = nil
  setup()
  local origin = warm_source()
  assert(not registration.handle and operations == 0, 'absent host produced operations')
  local reader = open_reader(origin)
  api.nvim_win_set_cursor(reader.win, { 30, 0 })
  local view = vim.fn.winsaveview()
  local buf, win, source_before = reader.buf, reader.win, vim.deepcopy(reader.source)
  local host = host_fixture()
  _G.AgentLayout = host
  ready()
  assert(registration.handle and host.register_calls == 1 and reader.handle)
  assert(reader.buf == buf and reader.win == win and reader.chrome_owner == 'host' and chrome_count(reader) == 1)
  assert(vim.deep_equal(reader.source, source_before) and vim.deep_equal(reader.origin, origin))
  assert(api.nvim_get_current_win() == win and api.nvim_win_get_cursor(win)[1] == 30)
  assert(vim.fn.winsaveview().topline == view.topline)
  ready(); assert(host.register_calls == 1 and host.attach_calls == 1, 'readiness transferred twice')
  assert(operations == 0)
  host.fail_update = true
  reader:set(nil)
  assert(not reader.handle and reader.chrome_owner == 'standalone' and chrome_count(reader) == 1,
    'failed foreground update did not restore standalone ownership')
  host.fail_update = false; ready()
  assert(reader.handle and chrome_count(reader) == 1)

  -- Exact retained return is navigation only, with no list/query/refetch.
  api.nvim_set_current_win(origin.win)
  local context = host.capture_context(origin.win)
  local presentation = registration.handle.spec.refresh(context)
  assert(not action(presentation, 'browser') and action(presentation, 'notes').enabled,
    vim.inspect({ presentation = presentation, roots = source.roots, context_cwd = context.cwd, origin = origin }))
  action(presentation, 'notes').run(context)
  assert(api.nvim_get_current_win() == reader.win and operations == 0)
  -- Re-entering a short retained reader must not let Neovim's scrolloff
  -- correction move the saved cursor just because focus returned.
  api.nvim_set_current_win(reader.win)
  vim.o.scrolloff = 4
  api.nvim_win_set_height(reader.win, 8)
  vim.fn.winrestview({ lnum = 20, topline = 15, col = 0 })
  api.nvim_set_current_win(origin.win)
  context = host.capture_context(origin.win)
  presentation = registration.handle.spec.refresh(context)
  action(presentation, 'notes').run(context)
  assert(api.nvim_get_current_win() == reader.win and operations == 0)
  local retained = vim.fn.winsaveview()
  assert(retained.lnum == 20 and retained.topline == 15, vim.inspect(retained))
  reader:close()

  -- Frozen native cursor/selection, not current focus/cwd, reaches the real composer.
  warm_source()
  local source_win = api.nvim_get_current_win()
  local other_buf = vim.fn.bufadd(root .. '/other'); vim.fn.bufload(other_buf)
  local other_win = api.nvim_open_win(other_buf, false, { split = 'right', win = source_win })
  api.nvim_win_set_cursor(source_win, { 2, 0 })
  host.selection = { kind = 'line', anchor = { 2, 0 }, cursor = { 3, 0 }, exclusive = false }
  context = host.capture_context(source_win)
  presentation = registration.handle.spec.refresh(context)
  assert(action(presentation, 'note').enabled and not pcall(function() context.cursor[1] = 99 end))
  api.nvim_win_set_cursor(source_win, { 1, 0 })
  api.nvim_set_current_win(other_win)
  action(presentation, 'note').run(context)
  assert(notes.form and notes.form.context.excerpt == 'frozen two\nfrozen three')
  assert(notes.form.context.line_start == 2 and notes.form.context.line_end == 3)
  assert(notes.form.origin_snapshot.win == source_win and notes.form.source.root == root)
  notes.close(); host.selection = nil
  action(presentation, 'note').run({ version = 1 })
  assert(not notes.form, 'fabricated context was accepted')
  api.nvim_buf_set_lines(api.nvim_win_get_buf(source_win), 1, 2, false, { 'changed' })
  action(presentation, 'note').run(context)
  assert(not notes.form, 'changed context was accepted')
  vim.bo[api.nvim_win_get_buf(source_win)].modified = false
  api.nvim_win_close(other_win, true)
  assert(operations == 0, 'cached refresh/frozen compose invoked a process')

  -- The same frozen path keeps Diffview's own root/revision/side adapter.
  local file_buf = api.nvim_get_current_buf()
  local diff_buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_name(diff_buf, 'diffview://fixture/selected/file')
  api.nvim_buf_set_lines(diff_buf, 0, -1, false, { 'old revision', 'frozen diff line' })
  api.nvim_set_current_buf(diff_buf); api.nvim_win_set_cursor(0, { 2, 0 })
  local diff_view = { adapter = { ctx = { toplevel = root .. '/different-worktree' } },
    left = { type = 3, commit = 'base-commit' }, right = { type = 3, commit = 'target-commit' },
    cur_entry = {}, cur_layout = {
      a = { file = { bufnr = diff_buf, path = 'old-file', rev = { type = 3, commit = 'base-commit' } } },
      b = { file = { bufnr = file_buf, path = 'new-file', rev = { type = 3, commit = 'target-commit' } } },
    } }
  package.loaded['diffview.lib'] = { tabpage_to_view = function(tab)
    if tab == api.nvim_win_get_tabpage(source_win) then return diff_view end
  end, get_current_view = function() return diff_view end }
  package.loaded['diffview.vcs.rev'] = { RevType = { LOCAL = 1, STAGE = 2, COMMIT = 3 } }
  context = host.capture_context(source_win)
  presentation = registration.handle.spec.refresh(context)
  local cached = assert(source.cached(context))
  assert(cached.root == root .. '/different-worktree'
    and vim.deep_equal(cached.revisions, { 'target-commit', 'base-commit' }))
  diff_view.right.commit = 'another-comparison'
  action(presentation, 'note').run(context)
  assert(not notes.form, 'changed Diffview metadata reused a frozen action')
  diff_view.right.commit = 'target-commit'
  presentation = registration.handle.spec.refresh(context)
  api.nvim_win_set_cursor(source_win, { 1, 0 })
  action(presentation, 'note').run(context)
  assert(notes.form and notes.form.context.root == root .. '/different-worktree'
    and notes.form.context.side == 'old' and notes.form.context.excerpt == 'frozen diff line')
  assert(notes.form.context.revision.left.commit == 'base-commit'
    and notes.form.context.revision.right.commit == 'target-commit')
  notes.close()
  package.loaded['diffview.lib'], package.loaded['diffview.vcs.rev'] = nil, nil
  api.nvim_set_current_buf(file_buf)

  -- Capability matrix and permanent generations, with host already present.
  local old_handle, old_callback = registration.handle, action(presentation, 'notes').run
  plugin.teardown()
  assert(old_handle.disposed and not host.registrations.review)
  assert(old_handle:update(presentation) == false)
  setup({ notes = false, last_turn = true }); origin = warm_source()
  local new_handle = registration.handle
  assert(new_handle ~= old_handle and new_handle.spec.owner == old_handle.spec.owner)
  old_handle:dispose(); assert(host.registrations.review == new_handle)
  context = host.capture_context(origin.win)
  presentation = new_handle.spec.refresh(context)
  assert(not action(presentation, 'notes') and not action(presentation, 'note') and not action(presentation, 'browser'))
  assert(action(presentation, 'last-turn').enabled)
  runtime.capabilities.turn = false
  presentation = new_handle.spec.refresh(context)
  assert(action(presentation, 'last-turn').enabled == false and action(presentation, 'last-turn').unavailable_reason)
  old_callback(context); assert(not notes.sheet)
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  setup(); origin = warm_source()
  runtime.capabilities.browser = false
  presentation = registration.handle.spec.refresh(host.capture_context(origin.win))
  assert(action(presentation, 'browser').enabled == false)
  assert(action(presentation, 'hub').label == 'Review')
  assert(action(presentation, 'browser').label == 'Plannotator')
  for _, entry in ipairs(presentation.entries) do
    if entry.id == 'browser' then assert(not vim.tbl_contains(entry.surfaces, 'activity')) end
  end
  assert(action(presentation, 'notes').enabled and action(presentation, 'last-turn').enabled)
  vim.env.TESSERA_NVIM_REVIEW = 'none'
  setup({ notes = false, last_turn = false }); origin = warm_source()
  presentation = registration.handle.spec.refresh(host.capture_context(origin.win))
  assert(#presentation.actions == 1 and #presentation.entries == 1)
  assert(action(presentation, 'inbox') and not action(presentation, 'inbox').enabled)
  assert(vim.deep_equal(presentation.entries[1].surfaces, { 'general' }))
  -- Cached Inbox authority is independent of browser preference and UI Core.
  -- This injected capability exercises the consumer; actual negotiation is
  -- covered separately against the selected wrapper/runtime.
  local core = require('tessera_review.ui_core')
  local available, call = core.available, runtime.call
  core.available = function() return false end
  runtime.capabilities.inbox = true
  context = host.capture_context(origin.win)
  presentation = registration.handle.spec.refresh(context)
  local inbox = action(presentation, 'inbox')
  assert(inbox.enabled)
  local inbox_calls = {}
  runtime.call = function(capability, args, worktree)
    inbox_calls[#inbox_calls + 1] = { capability, args, worktree }
  end
  inbox.run({})
  assert(#inbox_calls == 0, 'fabricated source accepted')
  inbox.run(context)
  assert(#inbox_calls == 1 and inbox_calls[1][1] == 'inbox'
    and vim.deep_equal(inbox_calls[1][2], { 'inbox', '--open' }) and inbox_calls[1][3] == origin.root)
  local ensure, pending = runtime.ensure
  runtime.ensure = function(capability, ready)
    assert(capability == 'inbox'); pending = ready
  end
  inbox.run(context)
  runtime.ensure = ensure
  assert(pending and #inbox_calls == 1)
  api.nvim_buf_set_lines(origin.buf, 0, 1, false, { 'changed context' })
  pending()
  inbox.run(context)
  assert(#inbox_calls == 1, 'stale Inbox context recaptured')
  vim.bo[origin.buf].modified = false
  runtime.capabilities.inbox = false
  context = host.capture_context(origin.win)
  presentation = registration.handle.spec.refresh(context)
  assert(not action(presentation, 'inbox').enabled)
  action(presentation, 'inbox').run(context)
  assert(#inbox_calls == 1)
  core.available, runtime.call = available, call

  -- Late host defers while hidden, focused in standalone chrome or in a menu.
  for _, defer_kind in ipairs({ 'hidden', 'chrome', 'menu' }) do
    plugin.teardown(); _G.AgentLayout = nil; setup(); origin = warm_source()
    reader = open_reader(origin)
    local standalone = reader.chrome_win
    if defer_kind == 'hidden' then api.nvim_set_current_win(origin.win)
    elseif defer_kind == 'chrome' then api.nvim_set_current_win(standalone)
    else reader:menu() end
    local focused = api.nvim_get_current_win()
    host = host_fixture(); _G.AgentLayout = host; ready()
    assert(not reader.handle and reader.chrome_owner == 'standalone' and chrome_count(reader) == 1)
    assert(api.nvim_get_current_win() == focused and host.attach_calls == 0)
    if defer_kind == 'menu' then table.remove(menus).callback(nil)
    else api.nvim_set_current_win(reader.win) end
    flush()
    assert(reader.handle and reader.chrome_owner == 'host' and chrome_count(reader) == 1)
    assert(not api.nvim_win_is_valid(standalone))
  end

  -- Attach refusal/errors and initial-update failures reconstruct one chrome.
  for _, failure in ipairs({ 'decline', 'throw_attach', 'fail_update', 'throw_update' }) do
    plugin.teardown(); _G.AgentLayout = nil; setup(); origin = warm_source()
    reader = open_reader(origin)
    api.nvim_win_set_cursor(reader.win, { 20, 0 })
    local revision, identity = reader.revision, { reader.tab, reader.win, reader.buf }
    host = host_fixture(); host[failure] = true; _G.AgentLayout = host
    ready()
    assert(not reader.handle and reader.chrome_owner == 'standalone' and reader.attachment_error)
    assert(chrome_count(reader) == 1 and vim.deep_equal(identity, { reader.tab, reader.win, reader.buf }))
    assert(api.nvim_get_current_win() == reader.win and api.nvim_win_get_cursor(reader.win)[1] == 20)
    reader:invoke('local-action', revision) -- Old input must not survive rollback.
    if failure:find('update') then assert(host.detaches == 1) end
    host[failure] = nil; ready()
    assert(reader.handle and chrome_count(reader) == 1)
  end
  -- Files-return origin is not the retained domain source, including at handoff.
  plugin.teardown(); _G.AgentLayout = nil; setup(); origin = warm_source()
  local files_origin = vim.deepcopy(origin); files_origin.root = root .. '/not-the-source'
  reader = open_reader(files_origin)
  assert(source.snapshot().root == root)
  host = host_fixture(); _G.AgentLayout = host; ready()
  assert(source.cached(host.capture_context(reader.win)).root == root)
  assert(source.cached(host.capture_context(reader.win)).browser_error, 'reader inferred a browser comparison from Files origin')
  assert(reader.origin.root == root .. '/not-the-source' and reader.source.root == root)

  -- Replaced content is not recreated, closed, or used as a fallback source.
  local replacement = api.nvim_create_buf(true, false)
  local replaced_win = reader.win
  api.nvim_win_set_buf(replaced_win, replacement)
  registration.reconcile()
  assert(reader.closed and api.nvim_win_is_valid(replaced_win) and api.nvim_win_get_buf(replaced_win) == replacement)
  assert(api.nvim_get_current_win() == replaced_win)

  -- A legacy host without registry readiness cannot start a destructive handoff.
  plugin.teardown(); _G.AgentLayout = nil; setup(); origin = warm_source()
  reader = open_reader(origin)
  _G.AgentLayout = { attach_panel = function() error('legacy host must not receive late handoff') end }
  ready()
  assert(reader.chrome_owner == 'standalone' and chrome_count(reader) == 1)
  assert(operations == 0, 'registration/handoff ran an operation')

  -- UI disposal revokes completion callbacks, never a submitted native send.
  local completion, killed, called
  vim.system = function(_, _, callback)
    completion = callback
    return { kill = function() killed = true end }
  end
  runtime.exec({ 'fixture-submitted-send' }, {}, function() called = true end)
  plugin.teardown()
  completion({ code = 0, stdout = '{"status":"accepted"}', stderr = '' })
  flush()
  assert(not killed and not called, 'UI disposal cancelled a send or accepted its stale completion')
end, debug.traceback)
plugin.teardown()
vim.system, vim.ui.select, vim.notify = original.system, original.select, original.notify
vim.env.TESSERA_NVIM_REVIEW, _G.AgentLayout = original.browser, original.host
vim.cmd.cd(original.cwd)
vim.fn.delete(root, 'rf')
assert(ok, error)
print('PASS: registry consumer, frozen compose, cached capability matrix, permanent disposal and late chrome rollback')
