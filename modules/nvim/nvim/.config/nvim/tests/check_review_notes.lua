-- Editor notes: desktop files, Diffview sides, phone patch mapping and Notes UI.
local root = vim.fn.tempname()
vim.fn.mkdir(root .. '/bin', 'p')
local list_file, input_file, send_file, log_file, agent_fail = root .. '/list.json', root .. '/input.json', root .. '/send.json', root .. '/calls.log', root .. '/agent-fail'
vim.fn.writefile({ vim.json.encode({
  version = 1, worktree = root,
  recipient = { host = 'codex', session = '12345678-session' },
  drafts = { { id = 'draft-1', path = 'file.txt', side = 'new', line_start = 2, line_end = 2,
    excerpt = 'NEW', text = 'Rename this', revision = { kind = 'file', label = 'Working tree',
      right = { source = 'working' } }, selected = true, status = 'draft', changed = false } },
  pending = {},
}) }, list_file)
vim.fn.writefile({ '#!/usr/bin/python3', 'import json,os,sys',
  'a=sys.argv[1:];open(os.environ["NOTE_LOG"],"a").write(json.dumps(a)+"\\n")',
  'if a[:2]==["note","list"]:print(open(os.environ["NOTE_LIST"]).read())',
  'elif a[:2]==["note","add"]:open(os.environ["NOTE_INPUT"],"w").write(sys.stdin.read());print(json.dumps({"draft":{"id":"draft-1"}}))',
  'elif a[:2]==["agent","--json"]:sys.exit(1) if os.path.exists(os.environ["NOTE_AGENT_FAIL"]) else print(json.dumps({"agents":[{"host":"codex","session":"12345678-session"}]}))',
  'elif a[:2]==["note","update"]:print(json.dumps({"draft":{}}))',
  'elif a[:2]==["note","send"]:open(os.environ["NOTE_SEND"],"w").write(sys.stdin.read());print(json.dumps({"status":"accepted","count":1}))',
  'elif a[:2]==["note","retry"]:print(json.dumps({"status":"accepted","count":1}))',
  'elif a[:2]==["note","discard"]:print(json.dumps({"status":"discarded","count":1,"warning":"A native request may already exist"}))',
  'else:print(json.dumps({"status":"empty"}))' }, root .. '/bin/pln')
vim.uv.fs_chmod(root .. '/bin/pln', 493)
local function git(...)
  local cmd = { 'git', '-C', root }; vim.list_extend(cmd, { ... })
  local result = vim.system(cmd, { text = true }):wait()
  assert(result.code == 0, result.stderr); return vim.trim(result.stdout)
end
git('init', '-qb', 'main')
vim.fn.writefile({ 'bin/', 'list.json', 'input.json', 'calls.log' }, root .. '/.gitignore')
vim.fn.writefile({ 'BASE', 'second', 'third', 'fourth' }, root .. '/file.txt'); git('add', '.')
git('-c', 'user.name=Check', '-c', 'user.email=test@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'base')
vim.fn.writefile({ 'BASE', 'NEW', 'third', 'fourth' }, root .. '/file.txt')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE' }, {
  rpc = true, cwd = root, env = { NVIM_UI = 'desktop', TESSERA_NVIM_REVIEW = 'none',
    NOTE_LIST = list_file, NOTE_INPUT = input_file, NOTE_SEND = send_file, NOTE_LOG = log_file,
    NOTE_AGENT_FAIL = agent_fail, PATH = root .. '/bin:' .. vim.env.PATH },
})
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(12000, function() local value = lua(code, unpack(args)); return value ~= vim.NIL and value end, 30), code)
end
local function wait_json(path)
  assert(vim.wait(12000, function()
    if vim.fn.filereadable(path) ~= 1 then return false end
    local ok, value = pcall(vim.json.decode, table.concat(vim.fn.readfile(path), '\n'))
    return ok and type(value) == 'table'
  end, 20), 'No complete JSON at ' .. path)
  return vim.json.decode(table.concat(vim.fn.readfile(path), '\n'))
end
local function calls()
  if vim.fn.filereadable(log_file) == 0 then return {} end
  local rows = {}
  for _, line in ipairs(vim.fn.readfile(log_file)) do rows[#rows + 1] = vim.json.decode(line) end
  return rows
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 220, 45, { rgb = true })
  lua('AgentUI.open_file(...,true)', root .. '/file.txt')
  wait("return vim.api.nvim_buf_get_name(0):match('file.txt$')~=nil")
  lua('vim.api.nvim_win_set_cursor(0,{2,0})')
  rpc('nvim_exec_lua','TesseraNotes.compose()',{})
  wait('return TesseraNotes.form~=nil')
  wait("return vim.api.nvim_get_current_win()==TesseraNotes.form.text_win and vim.fn.mode()=='i'")
  assert(lua('return vim.api.nvim_get_current_win()') == lua('return TesseraNotes.form.text_win'))
  assert(lua('return vim.fn.mode()') == 'i', 'note form did not focus insert mode')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.line_start') == 2)
  lua('vim.api.nvim_buf_set_lines(TesseraNotes.form.text_buf,0,-1,false,{"Please","rename"})')
  assert(lua('return TesseraNotes.form.ranges.send~=nil'), 'Send button missing from composer')
  lua('TesseraNotes.send_note()')
  local payload = wait_json(input_file)
  assert(payload.path == 'file.txt' and payload.side == 'new', vim.inspect(payload))
  assert(payload.line_start == 2 and payload.line_end == 2, vim.inspect(payload))
  assert(payload.excerpt == 'NEW', vim.inspect(payload))
  assert(payload.text == 'Please\nrename', vim.inspect(payload))
  assert(payload.revision.kind == 'file' and payload.revision.right.source == 'working')
  wait('return require("notes_panel").active()')
  assert(lua('return vim.api.nvim_get_current_win()') == lua('return require("notes_panel").state.win'),
    'send sheet is not focused')
  wait([[local p=require('notes_panel');return p.active() and #p.state.spec.subtitle==2]])
  local spec = lua([[local s=require('notes_panel').state.spec;local body={};for _,r in ipairs(s.body) do body[#body+1]=type(r)=='table' and r.text or r end;local buttons={};for _,b in ipairs(s.buttons) do buttons[#buttons+1]=b.label end;return {title=s.title,subtitle=s.subtitle,body=body,buttons=buttons}]])
  assert(spec.title == 'Drafts · 1', vim.inspect(spec.title))
  assert(spec.subtitle[1]:find('codex', 1, true) and spec.subtitle[1]:find('12345678', 1, true),
    'recipient missing from send sheet')
  assert(spec.subtitle[2]:find('1 of 1 included', 1, true), 'included count missing')
  assert(table.concat(spec.buttons, '\n'):find('Send 1 note', 1, true), 'Send 1 note missing')
  assert(table.concat(spec.body, '\n'):find('Rename', 1, true), 'draft text missing from sheet')
  assert(lua([[local p=require('notes_panel');for _,b in ipairs(p.state.buttons) do if b.label=='Send 1 note' then
    local row=p.state.button_start+1
    local line=vim.api.nvim_buf_get_lines(p.state.buf,row-1,row,false)[1]
    local byte=vim.fn.byteidx(line,b.first+1)+1
    return p.hit(row,byte)
  end end;return false]]), 'Send button byte hit target missed')
  local quick = wait_json(send_file)
  assert(quick.ids[1] == 'draft-1', vim.inspect(quick))
  wait('return TesseraNotes.bar~=nil and TesseraNotes.bar.text:find("Sent 1 note",1,true)~=nil')
  wait('return require("notes_panel").active()==false')

  -- Save never sends, and its bar persists instead of disappearing like a toast.
  lua('TesseraNotes.compose()')
  wait('return TesseraNotes.form~=nil')
  lua('vim.api.nvim_buf_set_lines(TesseraNotes.form.text_buf,0,-1,false,{"Saved only"})')
  lua('TesseraNotes.save()')
  wait('return TesseraNotes.bar~=nil and TesseraNotes.bar.text:find("Draft saved",1,true)~=nil')
  assert(lua('return TesseraNotes.bar.text:find("Send all",1,true)==nil'), 'bar must not promise an action it cannot perform')
  local bar_config = lua('return vim.api.nvim_win_get_config(TesseraNotes.bar_win)')
  assert(not bar_config.focusable and not bar_config.mouse, 'saved bar must not trap focus or clicks')
  vim.wait(2400, function() return false end)
  assert(lua('return TesseraNotes.bar~=nil and TesseraNotes.bar.text:find("Draft saved",1,true)~=nil'),
    'saved bar disappeared like a toast')
  lua('TesseraNotes.clear_bar()')

  local function labels()
    return lua([[local t={};for _,b in ipairs(require('notes_panel').state.buttons) do t[#t+1]=b.label end;return table.concat(t,'|')]])
  end
  local draft = { id = 'draft-1', path = 'file.txt', side = 'new', line_start = 2, line_end = 2,
    excerpt = 'NEW', text = 'Rename this', revision = { kind = 'file', label = 'Working tree',
      right = { source = 'working' } }, selected = true, status = 'draft', changed = false }
  local function write_list(value)
    vim.fn.writefile({ vim.json.encode(value) }, list_file)
  end
  local second = vim.deepcopy(draft)
  second.id, second.path = 'draft-2', 'other.txt'
  vim.fn.delete(input_file)
  vim.fn.delete(send_file)
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' },
    drafts = { draft, second }, pending = {} })
  lua('TesseraNotes.compose()')
  wait('return TesseraNotes.form~=nil')
  lua('vim.api.nvim_buf_set_lines(TesseraNotes.form.text_buf,0,-1,false,{"Only this comment"})')
  lua('TesseraNotes.send_note()')
  wait_json(input_file)
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return p.active() and #p.state.spec.subtitle==2 and p.state.spec.subtitle[2]:find('1 of 2 included',1,true)~=nil]])
  assert(labels():find('Send 1 note', 1, true), 'Send note must send only the current comment')
  lua('require("notes_panel").activate("Send 1 note")')
  local single = wait_json(send_file)
  assert(#single.ids == 1 and single.ids[1] == 'draft-1', vim.inspect(single))
  wait('return require("notes_panel").active()==false')

  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' }, drafts = { draft }, pending = {} })
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2]])
  lua([[require('notes_panel').state.spec.body[1].action()]])
  wait([[local p=require('notes_panel');return p.active() and #p.state.spec.subtitle==2 and p.state.spec.subtitle[2]:find('0 of 1 included',1,true)~=nil]])
  assert(not labels():find('Send'), 'empty selection must not offer Send')
  assert(labels():find('Edit drafts', 1, true), 'empty selection must offer Edit drafts')
  lua([[require('notes_panel').state.spec.body[1].action()]])
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2 and p.state.spec.subtitle[2]:find('1 of 1 included',1,true)~=nil]])
  lua('require("notes_panel").close()')

  write_list({ version = 1, worktree = root, drafts = { draft }, pending = {} })
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2]])
  assert(labels():find('Assign agent…', 1, true), 'unassigned sheet must assign explicitly')
  assert(not labels():find('Send'), 'unassigned sheet must not offer Send')
  lua('require("notes_panel").close()')

  local sending = vim.deepcopy(draft)
  sending.status = 'sending'
  sending.batch = 'batch-1'
  sending.receipt = '/tmp/notes-batch-1.json'
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' },
    drafts = { sending },
    pending = { { batch = 'batch-1', receipt = '/tmp/notes-batch-1.json', count = 1 } } })
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return p.active() and p.state.spec.title:find('Pending delivery',1,true)~=nil]])
  assert(labels():find('Retry', 1, true), 'pending sheet must offer Retry')
  assert(labels():find('Discard', 1, true), 'pending sheet must offer Discard')
  assert(not labels():find('Send'), 'pending sheet must not offer Send')
  lua('require("notes_panel").activate("Discard…")')
  wait([[local p=require('notes_panel');return p.state.spec.title:find('Discard pending batch',1,true)~=nil]])
  assert(labels():find('Keep pending', 1, true), 'discard confirmation must default to keeping the batch')
  lua('require("notes_panel").activate("Keep pending")')
  wait([[local p=require('notes_panel');return p.state.spec.title:find('Pending delivery',1,true)~=nil]])
  lua('require("notes_panel").activate("Discard…")')
  wait([[local p=require('notes_panel');return p.state.spec.title:find('Discard pending batch',1,true)~=nil]])
  lua('require("notes_panel").activate("Discard batch")')
  wait('return TesseraNotes.bar~=nil and TesseraNotes.bar.text:find("unselected",1,true)~=nil')
  wait('return require("notes_panel").active()==false')
  lua('TesseraNotes.clear_bar()')

  -- A failed connectivity probe is disconnected, not silently healthy.
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' }, drafts = { draft }, pending = {} })
  vim.fn.writefile({}, agent_fail)
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==3 and p.state.spec.subtitle[3]:find('disconnected',1,true)~=nil]])
  assert(labels():find('Send anyway', 1, true), 'disconnected sheet must require Send anyway')
  assert(labels():find('Reassign…', 1, true), 'disconnected sheet must offer Reassign')
  lua('require("notes_panel").close()')
  local stranded = vim.deepcopy(draft)
  stranded.selected = false
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' },
    drafts = { stranded }, pending = {} })
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==3 and p.state.spec.subtitle[3]:find('disconnected',1,true)~=nil]])
  assert(labels():find('Edit drafts', 1, true), 'unselected disconnected drafts must stay manageable')
  assert(labels():find('Reassign…', 1, true), 'unselected disconnected drafts must offer Reassign')
  vim.fn.delete(agent_fail)
  lua('require("notes_panel").close()')

  -- Discard leaves drafts unselected, so Drafts must not re-include them.
  local unselected = vim.deepcopy(draft)
  unselected.selected = false
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' },
    drafts = { unselected }, pending = {} })
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2 and p.state.spec.subtitle[2]:find('0 of 1 included',1,true)~=nil]])
  assert(not labels():find('Send'), 'unselected discard must not be one tap from resend')
  lua('require("notes_panel").close()')

  -- Closing the sheet by any other window command must clear panel state.
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  local panel_win = lua('return require("notes_panel").state.win')
  rpc('nvim_win_close', panel_win, true)
  wait('return require("notes_panel").active()==false')

  -- An actions popup closing must not disarm cleanup for the composer.
  lua('TesseraNotes.compose()')
  wait('return TesseraNotes.form~=nil')
  lua('vim.api.nvim_buf_set_lines(TesseraNotes.form.text_buf,0,-1,false,{"Keep me"})')
  lua('TesseraNotes.cancel()')
  wait('return AgentLayout.popup~=nil')
  local form_win = lua('return TesseraNotes.form.text_win')
  rpc('nvim_win_close', form_win, true)
  wait('return TesseraNotes.form==nil')

  -- Editing a draft shows Save changes, never Send note.
  lua('require("notes_panel").close()')
  lua('TesseraNotes.edit_draft(...)', draft, root)
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.ranges.send==nil'), 'edit form must not offer Send note')
  assert(table.concat(lua('return vim.api.nvim_buf_get_lines(TesseraNotes.form.footer_buf,0,-1,false)'), '\n'):find('Save changes', 1, true),
    'edit form must offer Save changes')
  lua('TesseraNotes.close()')

  lua('AgentUI.diff()')
  wait([[local v=require('diffview.lib').get_current_view();return v and v.cur_entry and v.cur_entry.path=='file.txt' and v.cur_layout.b and v.cur_layout.b:is_file_open() and vim.api.nvim_buf_line_count(v.cur_layout.b.file.bufnr)>=4]])
  lua([[local v=require('diffview.lib').get_current_view();vim.api.nvim_set_current_win(v.cur_layout.b.id);vim.api.nvim_win_set_cursor(v.cur_layout.b.id,{2,0});TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.revision.kind') == 'working')
  assert(lua('return TesseraNotes.form.context.revision.left.source') == 'index')
  lua('TesseraNotes.close()')
  wait([[local v=require('diffview.lib').get_current_view();return vim.api.nvim_buf_line_count(v.cur_layout.a.file.bufnr)>=4]])
  lua([[local v=require('diffview.lib').get_current_view();vim.api.nvim_set_current_win(v.cur_layout.a.id);vim.api.nvim_win_set_cursor(v.cur_layout.a.id,{2,0});TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'old')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'second')
  lua('TesseraNotes.close()')

  lua("AgentLayout.set_mode('mobile')")
  wait("return AgentLayout.state().kind=='working' or AgentLayout.state().kind=='editor'")
  lua('AgentUI.diff()')
  wait([[local s=AgentLayout.state();if not s.patch or not vim.api.nvim_buf_is_valid(s.patch) then return false end
    for _,line in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)) do if line:find('^%+NEW',1) then return true end end]])
  lua([[local s=AgentLayout.state();for i,line in ipairs(vim.api.nvim_buf_get_lines(s.patch,0,-1,false)) do
    if line:find('^%+NEW',1) then vim.api.nvim_set_current_buf(s.patch);vim.api.nvim_win_set_cursor(0,{i,0});break end end
    TesseraNotes.compose()]])
  wait('return TesseraNotes.form~=nil')
  assert(lua('return TesseraNotes.form.context.side') == 'new')
  assert(lua('return TesseraNotes.form.context.excerpt') == 'NEW')
  assert(lua('return TesseraNotes.form.context.line_start') == 2)
  assert(lua([[return vim.api.nvim_win_get_width(TesseraNotes.form.text_win)]]) == lua('return vim.o.columns'))
  assert(lua([[return vim.api.nvim_win_get_config(TesseraNotes.form.footer_win).row]]) == 0,
    'phone actions are not pinned to the top')
  assert(lua([[return vim.api.nvim_win_get_config(TesseraNotes.form.text_win).row]])
    > lua([[return vim.api.nvim_win_get_config(TesseraNotes.form.footer_win).row]]),
    'phone text starts above the action strip')
  lua('TesseraNotes.close()')
  rpc('nvim_ui_try_resize', 24, 24)
  wait('return vim.o.columns==24 and vim.o.lines==24')
  lua('TesseraNotes.compose()')
  wait('return TesseraNotes.form~=nil')
  local footer_text = table.concat(lua('return vim.api.nvim_buf_get_lines(TesseraNotes.form.footer_buf,0,-1,false)'), '\n')
  assert(footer_text:find('Send note', 1, true), 'phone Send note label is clipped')
  assert(footer_text:find('Save draft', 1, true), 'phone Save draft label is clipped')
  assert(lua('return TesseraNotes.form.ranges.send.row') == 1, 'phone primary action is not first')
  assert(lua('return TesseraNotes.form.ranges.save.row') > 1, 'phone secondary actions are not stacked')
  lua('TesseraNotes.close()')

  vim.fn.delete(send_file)
  write_list({ version = 1, worktree = root,
    recipient = { host = 'codex', session = '12345678-session' }, drafts = { draft }, pending = {} })
  rpc('nvim_ui_try_resize', 40, 24)
  wait('return vim.o.columns==40 and vim.o.lines==24')
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return p.active() and #p.state.spec.subtitle==2]])
  assert(lua('return require("notes_panel").state.mobile') == true, 'phone sheet is not full width')
  assert(lua('return require("notes_panel").state.width') == lua('return vim.o.columns'))
  for _, line in ipairs(lua('return vim.api.nvim_buf_get_lines(require("notes_panel").state.buf,0,-1,false)')) do
    assert(vim.fn.strdisplaywidth(line) <= lua('return vim.o.columns'), 'sheet line clipped')
  end
  local tablet = lua([[local p=require('notes_panel').state;return {start=p.button_start,height=p.height,count=#p.buttons,width=p.width}]])
  local tablet_rows = tablet.width < 32 and 3 * tablet.count or 3
  assert(tablet.start + tablet_rows - 1 <= tablet.height, 'sheet buttons clipped at 40: '..vim.inspect(tablet))
  rpc('nvim_ui_try_resize', 24, 24)
  wait('return vim.o.columns==24 and vim.o.lines==24')
  lua('require("notes_panel").close()')
  lua('TesseraNotes.list()')
  wait('return require("notes_panel").active()')
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2]])
  local narrow = lua([[local p=require('notes_panel').state;return {start=p.button_start,height=p.height,count=#p.buttons,width=p.width}]])
  assert(narrow.width == 24, 'sheet did not follow the narrow grid')
  assert(narrow.start <= 6, 'phone sheet actions are not pinned above the body')
  assert(narrow.start + 3 * narrow.count - 1 <= narrow.height, 'stacked sheet buttons are clipped at 24: '..vim.inspect(narrow))
  local rendered = table.concat(lua('return vim.api.nvim_buf_get_lines(require("notes_panel").state.buf,0,-1,false)'), '\n')
  assert(rendered:find(':2-2', 1, true) and rendered:find('new side', 1, true),
    'sheet hides the range or side at 40 columns')
  spec = lua([[local s=require('notes_panel').state.spec;local body={};for _,r in ipairs(s.body) do body[#body+1]=type(r)=='table' and r.text or r end;local buttons={};for _,b in ipairs(s.buttons) do buttons[#buttons+1]=b.label end;return {title=s.title,subtitle=s.subtitle,body=body,buttons=buttons}]])
  assert(spec.title == 'Drafts · 1', vim.inspect(spec.title))
  assert(spec.subtitle[1]:find('codex', 1, true), 'recipient missing from Drafts')
  assert(spec.subtitle[2]:find('1 of 1 included', 1, true), 'included count missing from Drafts')
  local body_text = table.concat(spec.body, '\n')
  assert(body_text:find('Rename this', 1, true), 'draft text missing from Drafts')
  local button_labels = table.concat(spec.buttons, '\n')
  assert(button_labels:find('Send 1 note', 1, true), 'Send action missing from Drafts')
  lua('require("notes_panel").activate("Edit drafts")')
  wait([[local p=require('notes_panel');return p.state.spec.title:find('Edit drafts',1,true)~=nil]])
  assert(table.concat(lua([[local t={};for _,r in ipairs(require('notes_panel').state.spec.body) do t[#t+1]=type(r)=='table' and r.text or r end;return t]]), '\n'):find('[Edit]', 1, true),
    'draft management must offer Edit')
  local edit_rendered = table.concat(lua('return vim.api.nvim_buf_get_lines(require("notes_panel").state.buf,0,-1,false)'), '\n')
  assert(edit_rendered:find('[Remove]', 1, true), 'Remove is clipped at 40 columns')
  for _, line in ipairs(lua('return vim.api.nvim_buf_get_lines(require("notes_panel").state.buf,0,-1,false)')) do
    assert(vim.fn.strdisplaywidth(line) <= 40, 'edit sheet line clipped')
  end
  lua('require("notes_panel").activate("Done")')
  wait([[local p=require('notes_panel');return p.state.spec.title:find('Drafts',1,true)~=nil]])
  wait([[local p=require('notes_panel');return #p.state.spec.subtitle==2]])
  lua('require("notes_panel").activate("Send 1 note")')
  local sent = wait_json(send_file)
  assert(sent.ids[1] == 'draft-1', vim.inspect(sent))
  wait('return require("notes_panel").active()==false')
  assert(#calls() > 0)
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobwait({ child }, 3000)
vim.fn.delete(root, 'rf')
assert(ok, err)
print('PASS: note form source/range, save payload, Diffview old/new anchors, phone top actions, Drafts sheet recipient/count and explicit Send')
