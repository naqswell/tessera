local test_dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(test_dir .. '/select_core.lua')
-- Opt-in composition with the host checkout; no installed configuration is loaded.
local api = vim.api
local package_root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h')
local host_path = assert(vim.env.TESSERA_TEST_HOST_NVIM, 'Set TESSERA_TEST_HOST_NVIM to the host nvim config checkout')
vim.opt.runtimepath:prepend(package_root)
package.path = host_path .. '/lua/?.lua;' .. package.path
local registry = require('module_registry')
local chrome = require('panel_chrome')
local plugin = require('tessera_review')
local runtime = require('tessera_review.runtime')
local source = require('tessera_review.source')
local registration = require('tessera_review.registration')
local panel = require('tessera_review.panel')
local notes = require('tessera_review.review_notes')
local checkout = vim.fs.dirname(package_root)
local wrapper = assert(vim.uv.fs_realpath(checkout .. '/bin/pln'))
local binary = assert(vim.uv.fs_realpath(checkout .. '/target/debug/tessera-review'))
local system, notify = vim.system, vim.notify
local sandbox = vim.fn.tempname()
vim.fn.mkdir(sandbox .. '/repo', 'p')
sandbox = vim.uv.fs_realpath(sandbox)
local root = sandbox .. '/repo'
local env = {}
for _, key in ipairs({ 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME',
  'TESSERA_NVIM_REVIEW', 'TESSERA_PLANNOTATOR' }) do env[key] = vim.env[key] end
vim.env.XDG_STATE_HOME, vim.env.XDG_CONFIG_HOME, vim.env.XDG_DATA_HOME =
  sandbox .. '/state', sandbox .. '/config', sandbox .. '/data'
vim.fn.writefile({ '#!/bin/sh', 'exit 97' }, sandbox .. '/blocked-native')
assert(vim.uv.fs_chmod(sandbox .. '/blocked-native', 493))
vim.env.TESSERA_PLANNOTATOR = sandbox .. '/blocked-native'
assert(system({ 'git', '-C', root, 'init', '-q' }):wait().code == 0)
vim.fn.writefile({ 'first', 'frozen line', 'third' }, root .. '/file')
vim.notify = function() end
local forbid, processes = false, 0
vim.system = function(...)
  assert(not forbid, 'presentation or chrome handoff started a process')
  processes = processes + 1
  return system(...)
end
local function settle() vim.wait(40, function() return false end, 1) end
local function host()
  local value = { attach_panel = chrome.attach }
  chrome.setup(require('layout_ui'))
  registry.setup(value)
  _G.AgentLayout = value
  registry.ready()
  return value
end
local function configure(browser, enabled_notes, turn)
  vim.env.TESSERA_NVIM_REVIEW = browser
  plugin.setup({ notes = enabled_notes, last_turn = turn, pln = wrapper, runtime = binary })
  vim.cmd('edit ' .. vim.fn.fnameescape(root .. '/file'))
  local origin = assert(source.snapshot())
  local done
  runtime.probe(function() done = true end)
  assert(vim.wait(10000, function() return done end, 10), 'capability probe timed out')
  assert(runtime.capabilities.note_send_expected_recipient and runtime.capabilities.note_discard_expected_batch)
  settle()
  return origin
end
local function entries(win)
  local batch = assert(registry.begin(win))
  local result = {}
  for _, item in ipairs(registry.entries('general', batch)) do result[item.id] = item end
  return result, batch
end
local function count(reader)
  local n = 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(reader.tab)) do
    if vim.w[win].tessera_panel_role == 'chrome' then n = n + 1 end
  end
  return n
end
local ok, err = xpcall(function()
  local h = host()
  assert(not registry.owns('review') and #registry.entries('general') == 0, 'absent plugin contributed')
  -- All selected-capability combinations, in both load orders.
  for _, order in ipairs({ 'host-first', 'module-first' }) do
    for _, browser in ipairs({ 'none', 'plannotator' }) do
      for _, note_enabled in ipairs({ false, true }) do
        for _, turn in ipairs({ false, true }) do
          forbid = false
          plugin.teardown()
          _G.AgentLayout = order == 'host-first' and h or nil
          local origin = configure(browser, note_enabled, turn)
          forbid = true
          if order == 'module-first' then h = host() end
          local items, batch = entries(origin.win)
          assert(type(batch.context) == 'userdata' and h.context_valid(batch.context))
          assert(not pcall(vim.deepcopy, batch.context), 'issued context unexpectedly copyable')
          assert((items['review:browser'] ~= nil) == (browser == 'plannotator'))
          assert((items['review:notes'] ~= nil) == note_enabled)
          assert((items['review:note'] ~= nil) == note_enabled)
          assert((items['review:last-turn'] ~= nil) == turn)
          for id, item in pairs(items) do
            if id == 'review:inbox' then assert(item.enabled, 'advertised Inbox contract unavailable')
            else assert(item.enabled, item.unavailable_reason) end
          end
          local saved = runtime.capabilities
          runtime.capabilities = {}
          items = entries(origin.win)
          for _, item in pairs(items) do assert(not item.enabled and item.unavailable_reason) end
          runtime.capabilities = saved
          local handle = registration.handle
          registry.ready()
          assert(registration.handle == handle)
          plugin.teardown()
          assert(not registry.owns('review'))
          forbid = false
        end
      end
    end
  end
  _G.AgentLayout = h
  local origin = configure('none', true, true)
  api.nvim_win_set_cursor(origin.win, { 2, 0 })
  forbid = true
  local items, batch = entries(origin.win)
  local issued = batch.context
  api.nvim_win_set_cursor(origin.win, { 1, 0 })
  assert(items['review:note'].action())
  assert(notes.form and notes.form.context.excerpt == 'frozen line')
  assert(notes.form.origin_snapshot.win == origin.win)
  notes.close()
  assert(not items['review:note'].action(), 'consumed dispatch was reusable')
  assert(not h.context_valid({ version = 1 }), 'fabricated context accepted')
  assert(type(issued) == 'userdata')
  -- Actual chrome handoff preserves the content and never fetches.
  plugin.teardown(); _G.AgentLayout = nil; forbid = false
  origin = configure('none', true, true)
  local reader = panel.open({ id = 'review-notes', label = 'Drafts', origin = origin,
    source = { root = root, revisions = { 'working' } },
    lines = { 'one', 'two', 'three' }, actions = {} })
  api.nvim_win_set_cursor(reader.win, { 2, 0 })
  local win, buf, before = reader.win, reader.buf, processes
  forbid = true
  h = host()
  assert(reader.handle and reader.chrome_owner == 'host', reader.attachment_error)
  assert(reader.win == win and reader.buf == buf and count(reader) == 1)
  assert(api.nvim_get_current_win() == win and api.nvim_win_get_cursor(win)[1] == 2)
  registry.ready(); settle()
  assert(count(reader) == 1 and processes == before)
  api.nvim_set_current_win(origin.win); settle()
  items = entries(origin.win)
  assert(items['review:notes'].action())
  assert(api.nvim_get_current_win() == reader.win and processes == before)
  plugin.teardown()
  assert(not registry.owns('review'))

  -- Optional actual upstream Diffview, in the same disposable Git repository.
  local diffview_path = vim.env.TESSERA_TEST_DIFFVIEW
  if diffview_path then
    forbid = false
    vim.opt.runtimepath:append(diffview_path)
    require('diffview').setup({})
    assert(system({ 'git', '-C', root, 'add', 'file' }):wait().code == 0)
    vim.fn.writefile({ 'first', 'actual Diffview line', 'third' }, root .. '/file')
    configure('none', true, true)
    local lib = require('diffview.lib')
    local view = assert(lib.diffview_open({ '-C=' .. root }))
    view:open()
    assert(vim.wait(10000, function()
      return view.cur_layout and view.cur_layout.a and view.cur_layout.a.file
        and view.cur_layout.a.file.bufnr and api.nvim_buf_is_loaded(view.cur_layout.a.file.bufnr)
        and api.nvim_buf_line_count(view.cur_layout.a.file.bufnr) >= 3
        and view.cur_layout.b and view.cur_layout.b.file and view.cur_layout.b.file.bufnr
    end, 10), 'actual Diffview did not load both sides')
    local left = view.cur_layout.a.file
    local diff_win = vim.fn.bufwinid(left.bufnr)
    assert(diff_win > 0)
    api.nvim_set_current_win(diff_win)
    api.nvim_win_set_cursor(diff_win, { 2, 0 })
    settle()
    forbid = true
    items, batch = entries(diff_win)
    local frozen = assert(source.cached(batch.context))
    assert(frozen.root == root and frozen.diff_context.side == 'old')
    assert(frozen.diff_context.revision.left.source == 'index'
      and frozen.diff_context.revision.right.source == 'working')
    assert(vim.deep_equal(frozen.revisions, { 'working' }))
    api.nvim_win_set_cursor(diff_win, { 1, 0 })
    assert(items['review:note'].action())
    assert(notes.form and notes.form.context.excerpt == 'frozen line'
      and notes.form.context.side == 'old' and notes.form.context.root == root)
    notes.close()
    forbid = false
    view:close()
    plugin.teardown()
    print('PASS: actual upstream Diffview provenance through real host opaque-context dispatch')
  end
end, debug.traceback)
forbid = false
plugin.teardown()
vim.system, vim.notify = system, notify
for key in pairs(env) do vim.env[key] = env[key] end
-- Restore originally absent keys as well.
for _, key in ipairs({ 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME',
  'TESSERA_NVIM_REVIEW', 'TESSERA_PLANNOTATOR' }) do vim.env[key] = env[key] end
vim.fn.delete(sandbox, 'rf')
assert(ok, err)
print('PASS: real host registry/context/chrome, 16 capability/load-order combinations, pinned runtime and frozen dispatch')
