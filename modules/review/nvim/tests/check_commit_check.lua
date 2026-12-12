-- Exercise real scoped Viewed markers in isolated state; no provider or Git writes.
local base = vim.fn.tempname()
vim.env.XDG_STATE_HOME = base
vim.opt.runtimepath:prepend(vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h:h'))
local viewed = require('tessera_review.viewed')
local check = require('tessera_review.commit_check')
local function run()
  viewed.setup()
  local git = { head = string.rep('a', 40), branch = 'task', staged = 1, working = 0,
    conflicts = 0, unsaved = 0, untracked = 0,
    index = { selected = 1, files = { { digest = vim.fn.sha256('staged A') } } } }
  local item = { id = '1', token = 'token', path = 'file', text = 'text', before = 'before',
    decision = 'fixed', location = 'changed' }
  local data = { git = git, notes = { drafts = {}, pending = {} },
    checks = { items = { item } }, turn = { current = vim.NIL } }
  local function state() return check.lines(data, true, function() end) end
  local ready = 'Ready for commit review'
  assert(state() ~= ready)
  viewed.toggle(git.index)
  assert(state() == ready)
  for _, key in ipairs({ 'git', 'notes', 'checks', 'turn' }) do
    local saved = data[key]
    data[key] = nil
    assert(state() == 'Check incomplete')
    data[key] = saved
  end
  for _, key in ipairs({ 'working', 'untracked', 'unsaved', 'conflicts' }) do
    git[key] = 1
    assert(state() ~= ready)
    git[key] = 0
  end
  for _, decision in ipairs({ 'open', 'unchecked', 'recheck' }) do
    item.decision = decision
    assert(state() ~= ready)
  end
  item.decision = 'fixed'
  data.turn.current = { status = 'running' }
  assert(state() ~= ready)
  data.turn.current = vim.NIL
  data.notes.pending = { { id = 'receipt' } }
  assert(state() ~= ready)
  data.notes.pending = {}
  data.notes.drafts = { { status = 'draft', selected = false } }
  assert(state() ~= ready)
  data.notes.drafts = {}
  assert(state() == ready)
  git.index.files[1].digest = vim.fn.sha256('staged B')
  assert(state() ~= ready)
  git.staged, git.index = 0, nil
  assert(state() == 'Working tree clean')
  item.decision = 'recheck'
  assert(state() == 'Needs attention')
  item.decision = 'fixed'
  data.notes.pending = { { id = 'receipt' } }
  assert(state() == 'Needs attention')
end
local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(base, 'rf')
assert(ok, err)
print('PASS Commit check: scoped viewing, missing evidence, active turn, feedback and Git blockers')
