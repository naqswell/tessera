local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local api = vim.api
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local notes = require('tessera_review.review_notes')
local turn = require('tessera_review.last_turn')
local panel = require('tessera_review.panel')
local source = require('tessera_review.source')
local original = { call = runtime.call, select = vim.ui.select, notify = vim.notify }
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = vim.uv.fs_realpath(root)
vim.fn.writefile({ 'original', 'second' }, root .. '/file')
vim.cmd.edit(root .. '/file')
local origin = { root = root, win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(),
  tab = api.nvim_get_current_tabpage(), revisions = { 'working' }, cursor = { 1, 0 } }
local draft = { id = 'draft-one', path = 'file', side = 'new', line_start = 1, line_end = 1,
  excerpt = 'original', text = 'saved draft', selected = true, status = 'draft',
  revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } } }
local recipient = { host = 'codex', session = 'explicit-session' }
local requests, menus
runtime.call = function(capability, args, worktree, input, callback)
  requests[#requests + 1] = { capability = capability, args = vim.deepcopy(args), worktree = worktree,
    input = input, callback = callback }
end
vim.ui.select = function(items, opts, callback)
  menus[#menus + 1] = { items = items, opts = opts, callback = callback }
end
vim.notify = function() end
local function respond(request, data, code)
  request.callback(code or 0, data, '', '')
end
local function pop() return assert(table.remove(menus, 1), 'expected dialog') end
local function start(pending)
  plugin.setup({ notes = true, last_turn = true })
  api.nvim_set_current_win(origin.win)
  runtime.probed = true
  runtime.capabilities = { notes = true, turn = true, agent = true, receipt_retry = true,
    note_send_expected_recipient = true, note_discard_expected_batch = true }
  requests, menus = {}, {}
  local data = { version = 1, worktree = root, recipient = recipient, drafts = { vim.deepcopy(draft) },
    pending = pending and { { batch = 'batch-original', receipt = 'receipt-original' } } or {} }
  notes.list(origin)
  respond(requests[#requests], data)
  assert(notes.sheet and notes.sheet:valid())
  return notes.sheet, data
end
local function action(sheet, id) sheet:invoke(id, sheet.revision) end
local function depart(sheet, come_back)
  local revision, interaction = sheet.revision, sheet:model().interaction
  api.nvim_set_current_win(origin.win)
  if come_back then api.nvim_set_current_win(sheet.win) end
  assert(sheet.revision == revision, 'departure changed published actions')
  assert(sheet:model().interaction > interaction)
end
local function quiet(callback)
  local count, focus, dialogs = #requests, api.nvim_get_current_win(), #menus
  callback()
  assert(#requests == count, 'stale callback submitted work')
  assert(api.nvim_get_current_win() == focus, 'stale callback stole focus')
  assert(#menus == dialogs, 'stale callback opened another dialog')
end
local ok, err = xpcall(function()
  do
    local sheet = start()
    action(sheet, 'send'); respond(requests[#requests], { agents = { recipient } })
    local confirm = pop()
    sheet:set(nil) -- same republish as VimResized; the original confirmation is stale
    quiet(function() confirm.callback('Send') end)
    assert(sheet.status and sheet.status.action_id == 'send' and sheet.status.label:find('Not sent'))
  end
  for _, back in ipairs({ false, true }) do
    -- First picker and every nested draft action preserve the same authority.
    local sheet = start()
    action(sheet, 'edit'); local first = pop()
    depart(sheet, back)
    quiet(function() first.callback(first.items[1]) end)
    for _, choice in ipairs({ 'Edit text', 'Exclude', 'Remove' }) do
      sheet = start()
      action(sheet, 'edit'); first = pop(); first.callback(first.items[1])
      local nested = pop()
      depart(sheet, back)
      quiet(function() nested.callback(choice) end)
      assert(not notes.form)
    end
    -- Delayed recipient result must not even open a confirmation.
    sheet = start()
    action(sheet, 'send')
    local lookup = requests[#requests]
    assert(lookup.args[1] == 'agent')
    depart(sheet, back)
    quiet(function() respond(lookup, { agents = { recipient } }) end)
    -- Nor may an already displayed confirmation send after departure/return.
    sheet = start()
    action(sheet, 'send'); respond(requests[#requests], { agents = { recipient } })
    local confirm = pop()
    depart(sheet, back)
    quiet(function() confirm.callback('Send') end)
    sheet = start(true)
    action(sheet, 'discard'); confirm = pop()
    depart(sheet, back)
    quiet(function() confirm.callback('Discard batch') end)
    -- Reassignment uses the same source/reader authority across its lookup,
    -- picker and bind result. No fallback to another source is permitted.
    sheet = start()
    action(sheet, 'assign'); lookup = requests[#requests]
    depart(sheet, back)
    quiet(function() respond(lookup, { agents = { recipient } }) end)
    sheet = start()
    action(sheet, 'assign'); respond(requests[#requests], { agents = { recipient } })
    local assign = pop()
    depart(sheet, back)
    quiet(function() assign.callback(assign.items[1]) end)
    sheet = start()
    action(sheet, 'assign'); respond(requests[#requests], { agents = { recipient } })
    assign = pop(); assign.callback(assign.items[1])
    local binding = requests[#requests]
    assert(binding.args[1] == 'agent' and binding.args[2] == recipient.host)
    depart(sheet, back)
    quiet(function() respond(binding, { status = 'bound' }) end)
    -- A submitted mutation remains submitted; its response cannot reload UI.
    sheet = start()
    action(sheet, 'edit'); first = pop(); first.callback(first.items[1])
    pop().callback('Exclude')
    local mutation = requests[#requests]
    depart(sheet, back)
    quiet(function() respond(mutation, { status = 'updated' }) end)
    assert(not sheet.busy)
    sheet = start()
    action(sheet, 'refresh'); local list = requests[#requests]
    depart(sheet, back)
    quiet(function() respond(list, { version = 1, worktree = root, drafts = { draft }, pending = {} }) end)
    assert(notes.sheet == sheet)
  end
  -- A fresh confirmation after returning works against the same presentation.
  local superseded = start()
  action(superseded, 'send'); local old_lookup = requests[#requests]
  action(superseded, 'send'); local new_lookup = requests[#requests]
  quiet(function() respond(old_lookup, { agents = { recipient } }) end)
  respond(new_lookup, { agents = { recipient } })
  assert(#menus == 1); pop().callback('Cancel')
  local sheet = start()
  depart(sheet, true)
  action(sheet, 'send'); respond(requests[#requests], { agents = { recipient } })
  pop().callback('Send')
  local send = requests[#requests]
  assert(vim.deep_equal(send.args, { 'note', 'send', '--expect-recipient', recipient.host, recipient.session }))
  assert(vim.deep_equal(vim.json.decode(send.input).ids, { 'draft-one' }))
  depart(sheet, true)
  quiet(function() respond(send, { status = 'accepted' }) end)
  assert(not sheet.busy)
  sheet = start(true); depart(sheet, true)
  action(sheet, 'discard'); pop().callback('Discard batch')
  assert(vim.deep_equal(requests[#requests].args,
    { 'note', 'discard', '--expect-batch', 'batch-original', '--expect-receipt', 'receipt-original' }))
  local discard = requests[#requests]
  depart(sheet, true)
  quiet(function() respond(discard, { status = 'discarded' }) end)
  -- A fresh edit/save works; a delayed save result cannot close/reopen UI.
  sheet = start(); depart(sheet, true)
  action(sheet, 'edit'); local first = pop(); first.callback(first.items[1]); pop().callback('Edit text')
  local form = assert(notes.form)
  vim.cmd.stopinsert()
  notes.save(false)
  local save = requests[#requests]
  assert(vim.deep_equal(save.args, { 'note', 'update' }))
  depart(form, true)
  quiet(function() respond(save, { draft = draft }) end)
  assert(notes.form == form and form:valid() and not form.saving)
  -- Last Turn retain-reference completion must not chain a draft write.
  sheet = start()
  local saved = vim.deepcopy(draft); saved.revision = { kind = 'last-turn', iteration = 'turn-one', label = 'Saved patch' }
  notes.edit_draft(saved, origin)
  form = notes.form; form.draft = nil
  vim.cmd.stopinsert()
  notes.save(true)
  local reference = requests[#requests]
  assert(reference.args[1] == 'turn' and reference.args[2] == 'reference')
  depart(form, true)
  quiet(function() respond(reference, { status = 'referenced' }) end)
  assert(not form.saving)
  -- Save-then-review completion cannot open the send sheet after departure.
  sheet = start()
  notes.edit_draft(draft, origin); form = notes.form; form.draft = nil
  vim.cmd.stopinsert(); notes.save(true); save = requests[#requests]
  assert(save.args[2] == 'add')
  depart(form, true)
  quiet(function() respond(save, { draft = { id = 'new-saved-draft' } }) end)
  -- Explicit source binding changes revoke dialogs even without a repaint.
  sheet = start(); action(sheet, 'edit'); first = pop()
  sheet.source.root = root .. '/different'
  quiet(function() first.callback(first.items[1]) end)
  -- The helper leaves an opaque issued context outside State/snapshots.
  sheet = start()
  local opaque = newproxy(true)
  sheet.source.issued = opaque
  local guarded = sheet:guard(function() return opaque end)
  assert(guarded() == opaque and sheet.source.issued == opaque)
  assert(source.binding(sheet.source) == source.binding(origin))
  depart(sheet, true); assert(not guarded())
  sheet = start(); action(sheet, 'edit'); first = pop()
  sheet:close()
  quiet(function() first.callback(first.items[1]) end)
  -- Last Turn reader dialogs also use the shared reader-scoped guard.
  local patch = root .. '/saved.patch'
  vim.fn.writefile({ 'diff --git a/file b/file', '--- a/file', '+++ b/file', '@@ -1 +1 @@', '+original' }, patch)
  turn.open_iteration({ id = 'turn-one', status = 'completed', patch = patch, patch_exists = true,
    started_at = 1, files = { { path = 'file' } } }, origin)
  local reader = turn.reader
  turn.files(); local files = pop()
  depart(reader, true)
  local cursor = api.nvim_win_get_cursor(reader.win)
  quiet(function() files.callback(files.items[1]) end)
  assert(vim.deep_equal(cursor, api.nvim_win_get_cursor(reader.win)))
  turn.history(origin); local history = requests[#requests]
  depart(reader, true)
  quiet(function() respond(history, { version = 1, worktree = root, iterations = {} }) end)
  turn.history(origin); history = requests[#requests]
  respond(history, { version = 1, worktree = root, iterations = {
    { id = 'turn-two', status = 'completed', patch = patch, patch_exists = true, started_at = 2, files = {} },
  } })
  local history_menu = pop()
  depart(reader, true)
  quiet(function() history_menu.callback(history_menu.items[1]) end)
  assert(turn.open.id == 'turn-one')
  -- Delayed capability admission from a reader cannot revive a composer.
  api.nvim_win_set_cursor(reader.win, { 5, 0 })
  local ensure, ready = runtime.ensure
  runtime.ensure = function(_, callback) ready = callback end
  notes.compose()
  runtime.ensure = ensure
  assert(ready)
  depart(reader, true)
  quiet(ready)
  assert(not notes.form)
end, debug.traceback)
plugin.teardown()
runtime.call, vim.ui.select, vim.notify = original.call, original.select, original.notify
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: reader-scoped dialog guards, leave/return revocation, fresh conditional confirmations and submitted-operation tails')
