local test_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
if vim.env.TESSERA_TEST_PRESENTATION and vim.env.TESSERA_TEST_PRESENTATION ~= '' then
  vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_PRESENTATION)
end
dofile(test_dir .. '/select_core.lua')
-- Run from the repository: nvim --headless -u NONE -i NONE -l nvim/tests/check_standalone.lua
local api = vim.api
local package_root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
package_root = vim.fn.fnamemodify(package_root, ':p')
vim.opt.runtimepath:prepend(package_root)
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local panel = require('tessera_review.panel')
local notes = require('tessera_review.review_notes')
local turn = require('tessera_review.last_turn')
local browser = require('tessera_review.browser_review')
local original = { system = vim.system, executable = vim.fn.executable,
  select = vim.ui.select, notify = vim.notify }
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = vim.uv.fs_realpath(root)
assert(original.system({ 'git', '-C', root, 'init', '-q' }, { text = true }):wait().code == 0)
vim.fn.mkdir(root .. '/bin', 'p')
for _, executable in ipairs({ 'pln', 'tessera-review' }) do
  vim.fn.writefile({ '#!/bin/sh', 'exit 1' }, root .. '/bin/' .. executable)
  assert(vim.uv.fs_chmod(root .. '/bin/' .. executable, 493))
end
local capabilities = { schema_version = 1, product = 'tessera-review',
  runtime_executable = root .. '/bin/tessera-review', wrapper_protocol = 1, protocols = {
    browser_feedback = 1, assignment = 1, notes = 1, last_turn = 1, receipt_retry = 1,
    note_send_expected_recipient = 1, note_discard_expected_batch = 1,
  } }
vim.fn.writefile({ 'BASE', 'NEW', 'third' }, root .. '/file.txt')
vim.fn.writefile({ 'diff --git a/file.txt b/file.txt', '--- a/file.txt', '+++ b/file.txt',
  '@@ -1 +1 @@', '+one' }, root .. '/one.patch')
vim.fn.writefile({ 'diff --git a/file.txt b/file.txt', '--- a/file.txt', '+++ b/file.txt',
  '@@ -1 +1 @@', '+two' }, root .. '/two.patch')
local help = table.concat(vim.fn.readfile(vim.fs.joinpath(package_root, '..', 'bin', 'pln')), '\n')
local calls, pending, menus, notices = {}, {}, {}, {}
local missing, unknown, defer = false, false, false
local note_state = { version = 1, worktree = root,
  recipient = { host = 'codex', session = 'explicit-session' }, pending = {},
  drafts = { { id = 'draft-1', path = 'file.txt', side = 'new', line_start = 2, line_end = 2,
    excerpt = 'NEW', text = 'Проверь это', selected = true, status = 'draft', changed = true,
    revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } } } } }
local agent_state = { agents = { { host = 'codex', session = 'explicit-session' } },
  current = { to = { host = 'codex', session = 'explicit-session' } } }
local first = { id = 'one', status = 'running', started_at = 1, patch = root .. '/one.patch',
  patch_exists = true, boundary = 'unverified', files = { { path = 'file.txt' } } }
local turn_state = { version = 1, worktree = root, current = first, latest = first, iterations = { first } }
local saved, sent
vim.notify = function(text) notices[#notices + 1] = text end
vim.ui.select = function(items, opts, callback) menus[#menus + 1] = { items = items, opts = opts, callback = callback } end
vim.system = function(command, options, callback)
  if command[1] == 'git' and command[4] == 'rev-parse' then return original.system(command, options, callback) end
  calls[#calls + 1] = { command = vim.deepcopy(command), options = vim.deepcopy(options) }
  local a, b = command[2], command[3]
  local result = { code = 0, stdout = '{}', stderr = '' }
  if a == '--help' then result.stdout = unknown and 'other wrapper' or help
  elseif a == '--capabilities' then result.stdout = vim.json.encode(capabilities)
  elseif a == 'note' and b == 'list' then result.stdout = vim.json.encode(note_state)
  elseif a == 'note' and b == 'add' then saved = vim.json.decode(options.stdin); result.stdout = '{"draft":{"id":"draft-1"}}'
  elseif a == 'note' and b == 'send' then sent = vim.json.decode(options.stdin); result.stdout = '{"status":"accepted"}'
  elseif a == 'agent' and b == '--json' then result.stdout = vim.json.encode(agent_state)
  elseif a == 'turn' and (b == 'current' or b == 'list') then result.stdout = vim.json.encode(turn_state)
  elseif command[1] == 'git' then result.stdout = 'diff --git a/file.txt b/file.txt\n+exact\r\n'
  elseif a == 'review' then result.stdout = '{"tessera":{"status":"accepted","receipt":"retained"}}' end
  if not callback then return { wait = function() return result end } end
  if defer then pending[#pending + 1] = function() callback(result) end else callback(result) end
  return { wait = function() return result end }
end
local function flush() vim.wait(30, function() return false end, 1) end
local function setup()
  plugin.setup({ notes = true, last_turn = true,
    presentation = vim.env.TESSERA_TEST_PRESENTATION and vim.env.TESSERA_TEST_PRESENTATION ~= ''
      and { enabled = true } or nil,
    pln = root .. '/bin/pln', runtime = root .. '/bin/' .. (missing and 'missing' or 'tessera-review') })
end
local function select(index)
  local menu = table.remove(menus)
  assert(menu, 'missing selection')
  menu.callback(menu.items[index])
  flush()
end
local function focus_source()
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/file.txt'))
  api.nvim_win_set_cursor(0, { 2, 0 })
end
local function has_call(a, b)
  for _, call in ipairs(calls) do if call.command[2] == a and call.command[3] == b then return true end end
  return false
end
local function action(reader, id) reader:invoke(id, reader.revision); flush() end
local ok, error = xpcall(function()
  setup()
  assert(not _G.AgentUI and not _G.AgentLayout)
  assert(not package.loaded.agent_ui and not package.loaded.layout_ui)
  assert(#calls == 0, 'setup must not probe or launch')
  assert(vim.fn.exists(':ReviewNote') == 2)
  setup()
  assert(vim.fn.exists(':ReviewNote') == 2)
  plugin.teardown()
  assert(vim.fn.exists(':ReviewNote') == 0, 'owned commands leaked')
  api.nvim_create_user_command('ReviewNote', function() end, {})
  setup(); plugin.teardown()
  assert(vim.fn.exists(':ReviewNote') == 2, 'user command removed')
  api.nvim_del_user_command('ReviewNote')

  missing = true; setup(); focus_source(); notes.compose(); flush()
  assert(not notes.form and #calls == 0, 'missing runtime was launched')
  missing, unknown = false, true
  setup(); notes.compose(); flush()
  assert(not notes.form and #calls == 1 and calls[1].command[2] == '--help',
    'unknown wrapper received a launching subcommand')

  unknown = false; setup(); focus_source()
  vim.env.TESSERA_NVIM_REVIEW = 'none'
  notes.compose(); flush()
  assert(notes.form, 'browser none must not disable editor notes')
  local composer = notes.form
  assert(composer.context.excerpt == 'NEW' and composer.context.line_start == 2)
  assert(composer.context.side == 'new')
  api.nvim_buf_set_lines(composer.buf, 0, -1, false, { 'Please', 'Проверь это' })
  -- A later cwd/source buffer change cannot change the frozen anchor or command cwd.
  vim.cmd('stopinsert')
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  api.nvim_win_set_cursor(0, { 3, 0 })
  api.nvim_set_current_win(composer.win)
  -- A fresh Save from the retained composer uses the original anchor, not the
  -- source cursor changed during the trip away.
  notes.save(false); flush()
  assert(saved.path == 'file.txt' and saved.excerpt == 'NEW' and saved.line_start == 2)
  assert(saved.text == 'Please\nПроверь это' and not has_call('note', 'send'))
  assert(not notes.form)
  for _, call in ipairs(calls) do
    if call.command[2] == 'note' then assert(call.options.cwd == root) end
  end

  notes.list({ root = root }); flush()
  local sheet = assert(notes.sheet)
  assert(table.concat(api.nvim_buf_get_lines(sheet.buf, 0, -1, false), '\n'):find('Code changed', 1, true))
  action(sheet, 'send'); select(2)
  assert(sent and sent.ids[1] == 'draft-1')
  sheet = notes.sheet
  action(sheet, 'edit')
  local stale_menu = table.remove(menus)
  sheet:close()
  stale_menu.callback(stale_menu.items[1]); flush()
  assert(not notes.form, 'stale menu reopened editor')

  -- Pending batches only expose explicit retry/discard; retry preserves native protocol.
  note_state.pending = { { receipt = 'saved-receipt', batch = 'batch-1', count = 1 } }
  notes.list({ root = root }); flush()
  sheet = notes.sheet
  for _, item in ipairs(sheet.actions) do assert(item.id ~= 'send') end
  note_state.pending = { { receipt = 'newer-receipt', batch = 'batch-2', count = 1 } }
  action(sheet, 'retry-1')
  assert(has_call('send', 'saved-receipt'))
  assert(not has_call('send', 'newer-receipt'), 'stale retry changed its native receipt')
  sheet = notes.sheet
  action(sheet, 'discard'); select(1)
  assert(not has_call('note', 'discard'), 'keeping pending discarded native state')
  note_state.pending = {}
  sheet:close()

  -- Recipient choice is explicit even when there is only one connected candidate.
  agent_state.current = vim.NIL
  local chosen
  browser.choose_agent(root, vim.notify, function(value) chosen = value end); flush()
  assert(chosen == nil and #menus > 0)
  select(3); assert(chosen == false)
  browser.choose_agent(root, vim.notify, function(value) chosen = value end); flush()
  select(2); assert(chosen == true and has_call('agent', '--clear'))
  agent_state.current = { to = agent_state.agents[1] }

  focus_source()
  turn.open_latest(require('tessera_review.source').snapshot()); flush()
  assert(turn.open.id == 'one' and turn.open.status == 'running')
  local reader = turn.reader
  api.nvim_win_set_cursor(reader.win, { 5, 0 })
  local snapshot = require('tessera_review.source').snapshot()
  local anchor = assert(turn.anchor(snapshot))
  assert(anchor.line_start == 5 and anchor.excerpt == '+one' and anchor.revision.iteration == 'one')
  local updated = vim.deepcopy(first); updated.patch = root .. '/two.patch'; updated.status = 'completed'
  turn_state = { version = 1, worktree = root, latest = updated, iterations = { updated } }
  turn.refresh(); flush()
  assert(turn.open.status == 'completed')
  assert(api.nvim_win_get_cursor(reader.win)[1] == 5)
  local second = vim.deepcopy(first); second.id, second.started_at = 'two', 2
  turn_state = { version = 1, worktree = root, current = second, latest = second, iterations = { second, updated } }
  api.nvim_set_current_tabpage(api.nvim_list_tabpages()[1])
  local active = api.nvim_get_current_tabpage()
  turn.refresh(); flush()
  assert(turn.new_changes and turn.open.id == 'one')
  assert(api.nvim_get_current_tabpage() == active, 'poll stole focus')
  assert(api.nvim_buf_get_lines(reader.buf, 4, 5, false)[1] == '+two')
  api.nvim_set_current_win(reader.win)
  reader:invoke('new', reader.revision)
  assert(turn.open.id == 'two')
  assert(api.nvim_buf_get_lines(reader.buf, 4, 5, false)[1] == '+one',
    'queued New changes presentation did not commit the selected patch')
  anchor = assert(turn.anchor(require('tessera_review.source').snapshot()))
  assert(anchor.revision.iteration == 'two' and anchor.excerpt == '+one')
  for _, status in ipairs({ 'failed', 'interrupted', 'incomplete' }) do
    second.status = status
    turn.open_iteration(second, turn.origin)
    assert(turn.open.status == status and vim.wo[turn.reader.win].winbar:find(status, 1, true))
  end
  turn.close(); assert(not turn.timer and not turn.reader)

  -- Fixed actions stay separate from reader scrolling and stale revisions.
  local count = 0
  reader = panel.open({ id = 'fixture', label = 'Fixture', lines = vim.fn['repeat']({ 'content' }, 100),
    actions = { { id = 'run', label = 'Run', run = function() count = count + 1 end } } })
  assert(api.nvim_win_get_config(reader.win).relative == '')
  assert(vim.w[reader.chrome_win].tessera_panel_role == 'chrome')
  local position = api.nvim_win_get_position(reader.chrome_win)
  api.nvim_win_set_cursor(reader.win, { 90, 0 })
  assert(vim.deep_equal(position, api.nvim_win_get_position(reader.chrome_win)))
  reader:menu(); local stale = table.remove(menus)
  reader:set(nil)
  stale.callback(stale.items[1]); assert(count == 0)
  action(reader, 'run'); assert(count == 1)
  local content_win, chrome_win = reader.win, reader.chrome_win
  reader:close(); reader:close()
  assert(not api.nvim_win_is_valid(content_win) and not api.nvim_win_is_valid(chrome_win))

  -- Optional host chrome receives only presentation; standalone chrome is absent.
  local attached, updates, detached, attached_presentation = nil, 0, 0, nil
  require('tessera_review.host').setup({ attach_panel = function(spec)
    attached = spec
    return { update = function(_, value) updates = updates + 1; attached_presentation = value; return true end,
      detach = function() detached = detached + 1 end }
  end })
  reader = panel.open({ id = 'host-fixture', label = 'Fixture', origin = { root = root },
    lines = { 'exact content' } })
  assert(attached.version == 1 and attached.buf == reader.buf and not reader.chrome_win)
  local close
  for _, action in ipairs(attached_presentation.actions) do if action.id == 'close' then close = action end end
  assert(close and close.enabled and close.priority == 1000 and close.label == 'Close')
  reader:set({ 'exact content two' })
  assert(updates == 2)
  reader:close(); reader:close(); assert(detached == 1)
  require('tessera_review.host').setup(nil)

  -- Optional Diffview sides retain commit/index/working identity and original text.
  focus_source()
  local old_buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(old_buf, 0, -1, false, { 'BASE', 'old line' })
  local new_buf = api.nvim_get_current_buf()
  local view = { adapter = { ctx = { toplevel = root } },
    cur_entry = {}, cur_layout = {
      a = { file = { bufnr = old_buf, path = 'file.txt', rev = { type = 2, stage = 0 } } },
      b = { file = { bufnr = new_buf, path = 'file.txt', rev = { type = 1 } } },
    } }
  package.loaded['diffview.lib'] = { get_current_view = function() return view end }
  package.loaded['diffview.vcs.rev'] = { RevType = { LOCAL = 1, STAGE = 2, COMMIT = 3 } }
  api.nvim_set_current_buf(old_buf); api.nvim_win_set_cursor(0, { 2, 0 })
  local old_anchor = assert(require('tessera_review.source').anchor(require('tessera_review.source').snapshot()))
  assert(old_anchor.side == 'old' and old_anchor.excerpt == 'old line')
  assert(old_anchor.revision.left.source == 'index' and old_anchor.revision.right.source == 'working')
  api.nvim_set_current_buf(new_buf); api.nvim_win_set_cursor(0, { 2, 0 })
  local new_anchor = assert(require('tessera_review.source').anchor(require('tessera_review.source').snapshot()))
  assert(new_anchor.side == 'new' and new_anchor.excerpt == 'NEW')
  package.loaded['diffview.lib'], package.loaded['diffview.vcs.rev'] = nil, nil

  -- Exact historical comparison keeps captured bytes; no arbitrary timeout kills review.
  vim.env.TESSERA_NVIM_REVIEW = 'plannotator'
  browser.open(root, { 'target', 'base' }); flush()
  assert(browser.result and browser.result:find('retained', 1, true))
  local launched
  for _, call in ipairs(calls) do
    if call.command[2] == 'review' then launched = call end
  end
  assert(launched and launched.command[#launched.command - 1] == '--patch-file')
  assert(launched.options.stdin:find('+exact\r\n', 1, true) and launched.options.timeout == nil)
  local before = #calls
  browser.open(root, { '--output=unexpected' }); flush()
  assert(#calls == before, 'revision option reached Git')

  setup(); focus_source()
  vim.cmd('ReviewHub'); flush()
  local function active(kind)
    for item in pairs(panel.readers) do
      if item.tab == api.nvim_get_current_tabpage() and item.kind == kind then return item end
    end
    assert(false, 'missing active ' .. kind)
  end
  local hub = active('review-hub')
  action(hub, 'browser-result')
  local receipt = active('review-result')
  local body = table.concat(api.nvim_buf_get_lines(receipt.buf, 0, -1, false), '\n')
  assert(body:find('Inbox accepted feedback', 1, true) and body:find('retained', 1, true))
  action(receipt, 'back')
  assert(active('review-hub') == hub)
  browser.show_result({ root = root .. '/other' })
  assert(active('review-hub') == hub, 'receipt leaked to another worktree')
  action(hub, 'browser')
  assert(menus[#menus].opts.prompt == 'Review comparison')
  local start = #calls
  select(3)
  assert(#calls > start and calls[#calls].command[2] == 'review'
    and calls[#calls].command[#calls[#calls].command] == 'staged', 'scope was lost')
  action(hub, 'browser')
  hub:close(); flush()
  start = #calls
  select(1)
  assert(#calls == start, 'expired hub launched review')

  -- Delayed help/process callbacks from a torn-down generation do nothing.
  defer = true; runtime.probed = false
  notes.list({ root = root })
  plugin.teardown()
  for _, callback in ipairs(pending) do callback() end
  flush()
  assert(not notes.sheet and not notes.form and not turn.timer and next(panel.readers) == nil)
  assert(vim.fn.filereadable(root .. '/one.patch') == 1, 'teardown deleted saved state')
end, debug.traceback)
plugin.teardown()
vim.system, vim.fn.executable, vim.ui.select, vim.notify = original.system, original.executable, original.select, original.notify
vim.fn.delete(root, 'rf')
assert(ok, error)
print('PASS: standalone capabilities, frozen anchors, explicit recipient, native send/retry, Last Turn and lifecycle')
