-- Last Turn view: running refresh, frozen result, New changes, history, phone width.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/bin', 'p')
local state_file, patch_one, patch_two, note_input = root .. '/state.json', root .. '/one.patch', root .. '/two.patch', root .. '/note.json'
vim.fn.writefile({ 'diff --git a/a.txt b/a.txt', '--- a/a.txt', '+++ b/a.txt', '@@ -1 +1 @@', '+one' }, patch_one)
vim.fn.writefile({ 'diff --git a/a.txt b/a.txt', '--- a/a.txt', '+++ b/a.txt', '@@ -1 +1 @@', '+two' }, patch_two)
local function turn(id, status, patch, start)
  return { id = id, harness = 'codex', session = '12345678-session', status = status,
    started_at = start, stopped_at = status == 'completed' and (start + 5) or vim.NIL,
    ended_at = status == 'completed' and (start + 5) or vim.NIL, patch = patch,
    patch_exists = true, files = { { status = 'M', path = 'a.txt', additions = 1, deletions = 1 } },
    boundary = 'unverified', error = vim.NIL, turn_id = vim.NIL }
end
local function state(current, latest, iterations)
  vim.fn.writefile({ vim.json.encode({ version = 1, worktree = root,
    assigned = { host = 'codex', session = '12345678-session' },
    current = current or vim.NIL, latest = latest or vim.NIL, iterations = iterations, count = #iterations }) }, state_file)
end
local first = turn('iteration-one', 'running', patch_one, 100)
state(first, first, { first })
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,os,sys', 'a=sys.argv[1:]',
  'if a[:2]==["turn","current"]:print(open(os.environ["TURN_STATE"]).read())',
  'elif a[:2]==["turn","list"]:print(open(os.environ["TURN_STATE"]).read())',
  'elif a[:2]==["note","list"]:print(json.dumps({"drafts":[],"pending":[],"recipient":None}))',
  'elif a[:2]==["note","add"]:open(os.environ["NOTE_INPUT"],"w").write(sys.stdin.read());print(json.dumps({"draft":{"id":"x"}}))',
  'elif a[:3]==["turn","reference"]:print(json.dumps({}))',
  'else:print(json.dumps({}))' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'none',
    TURN_STATE = state_file, NOTE_INPUT = note_input, TESSERA_LAST_TURN_POLL_MS = '500', PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(8000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua('TesseraLastTurn.open_latest()')
  wait('return TesseraLastTurn.open_info()~=nil')
  assert(lua('return TesseraLastTurn.open_info().id') == 'iteration-one')
  assert(lua('return TesseraLastTurn.open_info().status') == 'running')
  assert(lua([[local info=TesseraLastTurn.open_info();local lines=vim.api.nvim_buf_get_lines(info.buf,0,-1,false)
    return table.concat(lines,'\n'):find('+one',1,true)~=nil]]))
  assert(lua([[return AgentUI.tabline():find('Last Turn',1,true)~=nil]]))
  assert(lua([[local label=TesseraLastTurn.label();return label:find('Last Turn',1,true)~=nil and label:find('↻',1,true)~=nil]]), 'running badge replaced the Last Turn name')

  -- A running iteration refreshes automatically from the saved patch.
  lua('vim.api.nvim_win_set_cursor(TesseraLastTurn.open_info().win,{6,0})')
  local second = turn('iteration-one', 'running', patch_two, 100)
  state(second, second, { second })
  wait([[local info=TesseraLastTurn.open_info();local lines=vim.api.nvim_buf_get_lines(info.buf,0,-1,false)
    return table.concat(lines,'\n'):find('+two',1,true)~=nil]])
  assert(lua('return vim.api.nvim_win_get_cursor(TesseraLastTurn.open_info().win)[1]') == 6)

  -- Completion freezes the same view; a following iteration is New changes.
  local done = turn('iteration-one', 'completed', patch_two, 100)
  state(nil, done, { done })
  wait('return TesseraLastTurn.open_info().status=="completed"')
  local next_turn = turn('iteration-two', 'running', patch_one, 200)
  state(next_turn, next_turn, { next_turn, done })
  wait('return TesseraLastTurn.new_changes==true')
  assert(lua('return TesseraLastTurn.open_info().id') == 'iteration-one')
  assert(lua([[local lines=vim.api.nvim_buf_get_lines(TesseraLastTurn.open_info().buf,0,-1,false)
    return table.concat(lines,'\n'):find('+two',1,true)~=nil]]))
  lua('TesseraLastTurn.open_new()')
  wait('return TesseraLastTurn.open_info().id=="iteration-two"')
  assert(lua([[local lines=vim.api.nvim_buf_get_lines(TesseraLastTurn.open_info().buf,0,-1,false)
    return table.concat(lines,'\n'):find('+one',1,true)~=nil]]))
  assert(lua('return TesseraLastTurn.new_changes==false'))

  lua('TesseraLastTurn.history()')
  wait('return AgentLayout.popup~=nil')
  assert(lua([[for _,e in ipairs(AgentLayout.popup.entries) do if e.label:find('iteratio',1,true) then return true end end;return false]]))
  lua('AgentLayout.dismiss(false)')
  lua('TesseraLastTurn.close()')
  wait('return TesseraLastTurn.open_info()==nil')

  -- The same saved iteration works in the full-width phone Changes view.
  lua("AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.state()~=nil")
  local phone = turn('iteration-three', 'running', patch_two, 300)
  state(phone, phone, { phone, done })
  lua('TesseraLastTurn.refresh(nil,true)')
  wait('return TesseraLastTurn.state.latest and TesseraLastTurn.state.latest.id=="iteration-three"')
  lua('TesseraLastTurn.open_iteration(TesseraLastTurn.state.latest)')
  wait('return TesseraLastTurn.open_info()~=nil and TesseraLastTurn.open_info().mobile==true')
  assert(lua("return AgentLayout.state().kind") == 'lastturn')
  assert(lua([[for _,c in ipairs(AgentLayout.state().controls) do if c.key=='change_mode' then return c.label=='Scope' end end;return false]]), 'Last Turn lacks Scope')
  assert(lua([[local s=AgentLayout.state();local lines=vim.api.nvim_buf_get_lines(s.patch,0,-1,false)
    return table.concat(lines,'\n'):find('+two',1,true)~=nil]]))
  assert(lua('return vim.api.nvim_win_get_width(AgentLayout.state().win)') == lua('return vim.o.columns'))
  lua('AgentLayout.files()')
  wait("return AgentLayout.state().kind=='files'")
  vim.wait(1200, function() return false end)
  assert(lua("return AgentLayout.state().kind") == 'files', 'Last Turn timer replaced the Files view')
  lua('TesseraLastTurn.open_iteration(TesseraLastTurn.state.latest)')
  wait("return AgentLayout.state().kind=='lastturn'")
  lua("AgentLayout.set_mode('desktop')")
  wait('return TesseraLastTurn.open_info()~=nil and TesseraLastTurn.open_info().mobile==false')
  lua("AgentLayout.set_mode('mobile')")
  wait('return TesseraLastTurn.open_info()~=nil and TesseraLastTurn.open_info().mobile==true')
  lua('TesseraLastTurn.close()')
  wait("return AgentLayout.state().kind=='editor'")

  local function diagnostic_state(assigned, ignored)
    vim.fn.writefile({ vim.json.encode({ version = 1, worktree = root,
      assigned = assigned or vim.NIL, current = vim.NIL, latest = vim.NIL,
      iterations = {}, count = 0, last_ignored = ignored or vim.NIL }) }, state_file)
  end
  diagnostic_state(vim.NIL, { event = 'prompt', session = 'ses_missing',
    assigned = vim.NIL, reason = 'not-assigned', at = 1 })
  lua('TesseraLastTurn.open_latest()')
  wait('return require("review_welcome").state~=nil')
  local diagnostic = lua([[return table.concat(vim.api.nvim_buf_get_lines(
    require('review_welcome').state.body_buf,0,-1,false), '\n')]])
  assert(diagnostic:find('No agent is assigned', 1, true), diagnostic)
  assert(diagnostic:find('ses_miss', 1, true), diagnostic)
  lua('require("review_welcome").close()')
  wait('return require("review_welcome").state==nil')

  diagnostic_state({ host = 'codex', session = '12345678-session' },
    { event = 'idle', session = 'ses_other', assigned = { host = 'codex', session = '12345678-session' },
      reason = 'session-mismatch', at = 2 })
  lua('TesseraLastTurn.open_latest()')
  wait('return require("review_welcome").state~=nil')
  diagnostic = lua([[return table.concat(vim.api.nvim_buf_get_lines(
    require('review_welcome').state.body_buf,0,-1,false), '\n')]])
  assert(diagnostic:find('Assigned codex 12345678', 1, true), diagnostic)
  assert(diagnostic:find('session-mismatch', 1, true), diagnostic)
  lua('require("review_welcome").close()')
  wait('return require("review_welcome").state==nil')
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: Last Turn running auto-refresh, cursor retention, frozen completion, New changes, file jump, history, full-width phone view and layout switching')