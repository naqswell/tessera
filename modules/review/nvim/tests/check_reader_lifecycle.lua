local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local api = vim.api
local plugin = require('tessera_review')
local panel = require('tessera_review.panel')
local host = require('tessera_review.host')
vim.notify = function() end
vim.system = function() error('reader lifecycle started a process') end
plugin.setup({ notes = true, last_turn = true })
local origin = { win = api.nvim_get_current_win(), buf = api.nvim_get_current_buf(), tab = api.nvim_get_current_tabpage() }
local menus, calls = {}, 0
vim.ui.select = function(items, _, callback) menus[#menus + 1] = { items = items, callback = callback } end
local function open(label)
  return assert(panel.open({ id = 'reader-' .. label, label = label, origin = origin,
    source = { root = '/fixture-only', revisions = { 'working' } }, lines = { 'one', 'two', 'three' },
    actions = { { id = 'navigate', label = 'Navigate', run = function() calls = calls + 1 end } } }))
end
local a, b = open('A'), open('B')
assert(a.store ~= b.store and a:valid() and b:valid())
local bstate = b:model()
api.nvim_set_current_win(a.win)
a:menu()
local old = table.remove(menus)
assert(old.items[2].id == 'content' and old.items[2].label == '← Back to content')
assert(old.items[3].id == 'close' and old.items[3].label == '× Close')
assert(old.items[4].id == 'source' and old.items[4].label == '← Back to source')
a:set(nil)
old.callback(old.items[1])
assert(calls == 0)
a:menu(); old = table.remove(menus)
a:menu(); local current = table.remove(menus)
old.callback(old.items[1]); assert(calls == 0)
current.callback(current.items[1]); assert(calls == 1 and a:model().action == '')
current.callback(current.items[1]); assert(calls == 1, 'menu callback executed twice')
a:menu(); old = table.remove(menus)
api.nvim_set_current_win(b.win)
old.callback(old.items[1]); assert(calls == 1, 'tab departure retained menu authority')
assert(b:model().attachment == bstate.attachment)
-- A navigation Label may request a replacement presentation in this same
-- reader. Intent admission must not drop the deferred, now-committed paint.
b:set(nil, { { id = 'replace', label = 'Replace', run = function()
  b:set({ 'selected patch', '+new line' })
end } })
b:invoke('replace', b.revision)
assert(api.nvim_buf_get_lines(b.buf, 0, 1, false)[1] == 'selected patch')
-- A terminal observer failure retires only that reader, without focus stealing.
local focus = api.nvim_get_current_win()
a.store:states(function(state) if state.menu then error('fixture observer fault') end end)
assert(a.store:accept({ type = 'menu' }))
assert(a.store:status().lifecycle == 'faulted' and a.closed and a.cleaned)
assert(b:valid() and api.nvim_get_current_win() == focus)
assert(not api.nvim_buf_is_valid(a.buf))
-- A Label coordinator exception has the same bounded terminal cleanup.
b:set(nil, { { id = 'broken', label = 'Broken', run = function() error('fixture action fault') end } })
b:invoke('broken', b.revision)
assert(b.closed and b.cleaned and b.fault == 'label_observer_failed')

-- Reentrant native host update moves focus. Roll back without restoring focus.
local c = open('C')
local buf, win = c.buf, c.win
api.nvim_win_set_cursor(win, { 2, 0 })
local detaches = 0
host.setup({ attach_panel = function()
  return { update = function()
    api.nvim_set_current_win(origin.win)
    return true
  end, detach = function() detaches = detaches + 1 end }
end })
c:reconcile(true)
assert(c:valid() and c.win == win and c.buf == buf)
assert(c:model().outcome == 'rolled_back' and c.chrome_owner == 'standalone' and detaches == 1)
assert(api.nvim_get_current_win() == origin.win and api.nvim_win_get_cursor(win)[1] == 2)

-- Reentrant content replacement must not be mistaken for a successful attach.
api.nvim_set_current_win(c.win)
local replacement = api.nvim_create_buf(true, false)
host.setup({ attach_panel = function()
  return { update = function()
    api.nvim_win_set_buf(win, replacement)
    return true
  end, detach = function() detaches = detaches + 1 end }
end })
c:reconcile(true)
assert(c.closed and c.cleaned and api.nvim_win_is_valid(win))
assert(api.nvim_win_get_buf(win) == replacement and api.nvim_get_current_win() == win)

-- Explicit close inside a native operation revokes immediately, even though
-- the Store's close Intent is queued behind the active transfer Executor.
host.setup(nil)
local d = open('D')
host.setup({ attach_panel = function()
  d:close()
  return { update = function() error('closed transaction continued') end,
    detach = function() detaches = detaches + 1 end }
end })
d:reconcile(true)
assert(d.closed and d.cleaned and not api.nvim_buf_is_valid(d.buf))
host.setup(nil)
-- Native initialization errors must not leak a content buffer or a Store.
local real_open = api.nvim_open_win
local before = {}
for _, bufid in ipairs(api.nvim_list_bufs()) do before[bufid] = true end
api.nvim_open_win = function() error('fixture native split failure') end
assert(not panel.open({ id = 'failed-open', label = 'Failed open', origin = origin }))
api.nvim_open_win = real_open
for _, bufid in ipairs(api.nvim_list_bufs()) do assert(before[bufid], 'failed initialization leaked a buffer') end
-- WinEnter reentry invalidates an action after focus restoration, before run.
local e = open('E')
local peer = api.nvim_open_win(api.nvim_create_buf(false, true), false, { win = e.win, split = 'right' })
api.nvim_set_current_win(peer)
local event = api.nvim_create_autocmd('WinEnter', { callback = function()
  if api.nvim_get_current_win() == e.win then e:invalidate() end
end })
local previous = calls
e:invoke('navigate', e.revision)
assert(calls == previous)
api.nvim_del_autocmd(event)
plugin.teardown()
print('PASS: two-reader isolation, stale menus, terminal cleanup and synchronous reentrant handoff rollback')
