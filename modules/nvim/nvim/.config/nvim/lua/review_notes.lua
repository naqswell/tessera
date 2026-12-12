-- Editor notes: local drafts with immutable source context and explicit send.
local M = { state = { count = 0, pending = 0, at = 0 } }
local api = vim.api

local function ui() return require('layout_ui') end
local function panel() return require('notes_panel') end
local function feedback(text) require('agent_ui').feedback(text) end

local function json_decode(text)
  local ok, value = pcall(vim.json.decode, text or '')
  return ok and type(value) == 'table' and value or nil
end

local function nilable(value) return value ~= vim.NIL and value or nil end

local function normalize(data)
  data.recipient = nilable(data.recipient)
  if data.drafts == vim.NIL then data.drafts = {} end
  if data.pending == vim.NIL then data.pending = {} end
  for _, draft in ipairs(data.drafts or {}) do
    for _, key in ipairs({ 'batch', 'receipt', 'sent_at' }) do
      if draft[key] == vim.NIL then draft[key] = nil end
    end
    if draft.selected == vim.NIL then draft.selected = false end
    if draft.changed == vim.NIL then draft.changed = false end
    if draft.unavailable == vim.NIL then draft.unavailable = false end
  end
  return data
end

local function run(args, root, input, callback)
  local ok, error = pcall(vim.system, args, {
    cwd = root, text = true, stdin = input, timeout = 20000,
  }, vim.schedule_wrap(function(result)
    callback(result.code, json_decode(result.stdout), result.stdout or '', result.stderr or '')
  end))
  if not ok then callback(1, nil, '', tostring(error)) end
end

function M.available()
  return vim.fn.executable('pln') == 1
end

function M.worktree()
  local last_turn = require('last_turn')
  if last_turn.is_current() and last_turn.worktree() then return last_turn.worktree() end
  local ok, diffview = pcall(require, 'diffview.lib')
  if ok then
    local current = diffview.get_current_view()
    if current and current.adapter and current.adapter.ctx then return current.adapter.ctx.toplevel end
  end
  local state = ui().active() and ui().state()
  if state and state.review and state.review.root then return state.review.root end
  return require('agent_ui').project_root()
end

function M.label()
  local count = M.state.count or 0
  if count > 9 then return 'Drafts' end
  return ('Drafts %d'):format(count)
end

function M.invalidate()
  M.state.at = 0
  M.force = true
  M.dirty = true
  vim.schedule(function() M.refresh() end)
end

function M.refresh(done)
  if M.form or panel().active() then
    if done then done(M.state) end
    return
  end
  if not M.available() or M.state.pending then
    if done then done(M.state) end
    return
  end
  local force = M.force or M.dirty
  M.force, M.dirty = nil, nil
  if vim.uv.now() - (M.state.at or 0) < 4000 and not force then
    if done then done(M.state) end
    return
  end
  local root = M.worktree()
  M.state.pending = true
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value)
    M.state.pending = false
    M.state.at = vim.uv.now()
    M.force = nil
    if code == 0 and value then
      value = normalize(value)
      M.state.count = #(value.drafts or {})
      M.state.pending_batches = #(value.pending or {})
      M.state.recipient = value.recipient
      M.state.changed = 0
      for _, draft in ipairs(value.drafts or {}) do
        if draft.unavailable or draft.changed then M.state.changed = M.state.changed + 1 end
      end
    end
    M.redraw()
    if M.dirty then vim.schedule(function() M.refresh() end) end
    if done then done(M.state) end
  end)
end

function M.redraw()
  pcall(vim.cmd, 'redrawtabline')
  pcall(vim.cmd, 'redrawstatus')
end

local function visual_lines(selection)
  if not selection then return nil end
  local mode = vim.fn.mode()
  if mode == 'v' or mode == 'V' or mode == '\22' then
    local start = vim.fn.getpos('v')[2]
    local finish = api.nvim_win_get_cursor(0)[1]
    if start > finish then start, finish = finish, start end
    return start, finish
  end
  local first, last = vim.fn.line("'<"), vim.fn.line("'>")
  if first > 0 and last >= first then return first, last end
  return nil
end

local function rev_side(rev, types)
  if not rev then return nil end
  if rev.type == types.LOCAL then return { source = 'working' } end
  if rev.type == types.STAGE then
    if rev.stage and rev.stage ~= 0 then return nil end
    return { source = 'index', stage = 0 }
  end
  if rev.type == types.COMMIT and rev.commit then return { source = 'commit', commit = rev.commit } end
  return nil
end

local function short(commit) return (commit or ''):sub(1, 8) end

local function diff_context()
  local ok, diffview = pcall(require, 'diffview.lib')
  if not ok then return nil end
  local current = diffview.get_current_view()
  if not current or current.nulled or not current.cur_entry or not current.cur_layout then return nil end
  local buf = api.nvim_get_current_buf()
  local side
  for _, symbol in ipairs({ 'a', 'b', 'c', 'd' }) do
    local window = current.cur_layout[symbol]
    if window and window.file and window.file.bufnr == buf then side = symbol; break end
  end
  if not side then
    return nil, 'Place the cursor on a changed file, not the Changes list'
  end
  local file = current.cur_layout[side].file
  local types = require('diffview.vcs.rev').RevType
  local left = rev_side(current.cur_entry.layout.a and current.cur_entry.layout.a.file.rev, types)
  local right = rev_side(current.cur_entry.layout.b and current.cur_entry.layout.b.file.rev, types)
  local own = rev_side(file.rev, types)
  if not own then return nil, 'This diff side has no reviewable Git revision' end
  if not right then return nil, 'The reviewed side of this diff is unavailable' end
  local title = require('agent_ui').review
    and require('agent_ui').review.tab == api.nvim_get_current_tabpage()
    and require('agent_ui').review.title or nil
  local kind
  if right.source == 'working' then kind = 'working'
  elseif right.source == 'index' then kind = 'staged'
  elseif not current.left then kind = 'history'
  else kind = 'compare' end
  local label = title or (left and left.commit and right.commit
    and (short(left.commit) .. '..' .. short(right.commit))
    or (kind == 'staged' and 'Staged changes'
      or (right.commit and ('Commit ' .. short(right.commit)) or 'Working changes')))
  return {
    root = current.adapter.ctx.toplevel,
    path = file.path,
    side = side == 'a' and 'old' or 'new',
    revision = { kind = kind, label = label, left = left, right = right },
  }
end

local function patch_line(text)
  return (text:gsub('\r$', ''))
end

local function strip_prefix(path)
  if not path then return nil end
  path = path:gsub('\t.*$', '')
  if path:sub(1, 2) == 'a/' or path:sub(1, 2) == 'b/' then return path:sub(3) end
  return path
end

local function resolve_commit(root, ref)
  if not ref or ref == '' then return nil end
  local lines = vim.fn.systemlist({ 'git', '-C', root, 'rev-parse', '--verify', ref .. '^{commit}' })
  if vim.v.shell_error ~= 0 or #lines == 0 then return nil end
  return lines[1]
end

local function mobile_context(selection, range)
  local state = ui().active() and ui().state()
  if not state or not state.patch or api.nvim_get_current_buf() ~= state.patch then return nil end
  local kind = state.kind
  if kind ~= 'working' and kind ~= 'staged' and kind ~= 'compare' then
    if kind == 'history' then
      return nil, 'Open a single commit in Changes to add a note on this phone diff'
    end
    return nil
  end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local lines = api.nvim_buf_get_lines(state.patch, 0, -1, false)
  if last > #lines then last = #lines end
  local old_path, new_path, old_line, new_line, section
  local mapped = {}
  for row, line in ipairs(lines) do
    if line:match('^diff %-%-git ') then
      old_path, new_path, section = nil, nil, nil
    elseif line:match('^%-%-%- ') and line ~= '--- /dev/null' then
      old_path = strip_prefix(line:sub(5))
    elseif line:match('^%+%+%+ ') and line ~= '+++ /dev/null' then
      new_path = strip_prefix(line:sub(5))
    elseif line:match('^@@ ') then
      local old_start, new_start = line:match('^@@ %-(%d+)[^+]*%+(%d+)')
      if old_start then
        old_line, new_line = tonumber(old_start), tonumber(new_start)
        section = true
      end
    elseif section then
      local prefix = line:sub(1, 1)
      if prefix == '-' then
        old_line = old_line + 1
      elseif prefix == '+' then
        new_line = new_line + 1
      elseif prefix == ' ' or line == '' then
        old_line, new_line = old_line + 1, new_line + 1
      end
    end
    if row >= first and row <= last and section then
      local prefix = line:sub(1, 1)
      local entry
      if prefix == '-' then
        entry = { side = 'old', old_line = old_line - 1, text = patch_line(line:sub(2)), old_path = old_path }
      elseif prefix == '+' then
        entry = { side = 'new', new_line = new_line - 1, text = patch_line(line:sub(2)), new_path = new_path }
      elseif prefix == ' ' or line == '' then
        entry = { side = 'both', old_line = old_line - 1, new_line = new_line - 1,
          text = patch_line(line:sub(2)), old_path = old_path, new_path = new_path }
      end
      if entry then mapped[#mapped + 1] = entry end
    end
  end
  if #mapped == 0 then return nil, 'Place the cursor on changed code, not a diff header' end
  local has_old, has_new = false, false
  for _, entry in ipairs(mapped) do
    if entry.side == 'old' then has_old = true elseif entry.side == 'new' then has_new = true end
  end
  if has_old and has_new then return nil, 'Select lines on one side of the diff' end
  local side = has_old and 'old' or 'new'
  local start, finish, excerpt = math.huge, 0, {}
  for index, entry in ipairs(mapped) do
    local number = side == 'old' and (entry.old_line or entry.new_line) or (entry.new_line or entry.old_line)
    if not number or number < 1 then return nil, 'Cannot map that diff line to a file line' end
    if entry.side ~= 'both' and entry.side ~= side then
      return nil, 'Select a range that refers to one review side'
    end
    local entry_path = side == 'old' and entry.old_path or entry.new_path
    if index > 1 and entry_path ~= (side == 'old' and mapped[1].old_path or mapped[1].new_path) then
      return nil, 'Select lines from one file'
    end
    start, finish = math.min(start, number), math.max(finish, number)
    excerpt[index] = entry.text
  end
  local path = side == 'old' and mapped[1].old_path or mapped[1].new_path
  if not path or path == '/dev/null' then return nil, 'That diff side has no file path' end
  local contiguous = finish - start + 1
  if contiguous ~= #mapped then
    return nil, 'Select one contiguous range inside a single hunk'
  end
  local root = state.review and state.review.root or require('agent_ui').project_root()
  local left, right
  if kind == 'working' then
    left, right = { source = 'index', stage = 0 }, { source = 'working' }
  elseif kind == 'staged' then
    local head = resolve_commit(root, 'HEAD')
    left = head and { source = 'commit', commit = head } or nil
    right = { source = 'index', stage = 0 }
  else
    local revision = state.review and state.review.revision or ''
    local base, target = revision:match('^(.-)%.%.(.+)$')
    if not base then return nil, 'Cannot resolve the current comparison' end
    local left_commit, right_commit = resolve_commit(root, base), resolve_commit(root, target)
    if not left_commit or not right_commit then return nil, 'Cannot resolve the current comparison commits' end
    left, right = { source = 'commit', commit = left_commit }, { source = 'commit', commit = right_commit }
  end
  local label = state.compare_title or state.review and state.review.title
    or (kind == 'working' and 'Working changes' or kind == 'staged' and 'Staged changes' or 'Compared changes')
  return {
    root = root,
    path = path,
    side = side,
    revision = { kind = kind, label = label, left = left, right = right },
    line_start = start,
    line_end = finish,
    excerpt = table.concat(excerpt, '\n'),
    anchor_ready = true,
  }
end

local function file_context()
  local buf = api.nvim_get_current_buf()
  local name = api.nvim_buf_get_name(buf)
  if vim.bo[buf].buftype ~= '' or name == '' or name:match('^%a[%w+.-]*://') then
    return nil, 'Open a file before adding a review note'
  end
  if vim.bo[buf].modified then
    return nil, 'Save the file before adding a review note'
  end
  local root = require('agent_ui').project_root()
  local path = vim.fs.relpath(root, name)
  if not path then return nil, 'The file is outside this worktree' end
  return {
    root = root,
    path = path,
    side = 'new',
    revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } },
  }
end

local function last_turn_context(selection, range)
  local last_turn = require('last_turn')
  if not last_turn.is_current() then return nil end
  local info = last_turn.patch_info()
  if not info or not info.patch then
    return nil, 'Open a saved Last Turn patch before adding a note'
  end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local lines = api.nvim_buf_get_lines(0, 0, -1, false)
  first, last = math.max(1, math.min(first, #lines)), math.max(1, math.min(last, #lines))
  if first <= 2 then
    return nil, 'Select patch lines below the Last Turn header'
  end
  local old_path, new_path
  for row = 1, first do
    local line = lines[row]
    local old_name, new_name = line:match('^diff %-%-git a/(.*) b/(.*)$')
    if old_name then old_path, new_path = old_name, new_name end
    local left = line:match('^%-%-%- a/(.*)$')
    local right = line:match('^%+%+%+ b/(.*)$')
    if left then old_path = left end
    if right then new_path = right end
  end
  local has_old, has_new = false, false
  for row = first, last do
    local line = lines[row]
    if line:match('^diff ') or line:match('^index ') or line:match('^@@ ') or line:match('^%-%-%- ')
      or line:match('^%+%+%+ ') or line:match('^new file ') or line:match('^deleted file ') then
      return nil, 'Select changed or context lines, not patch headers'
    end
    local prefix = line:sub(1, 1)
    if prefix == '+' then has_new = true
    elseif prefix == '-' then has_old = true
    elseif prefix ~= ' ' and line ~= '' then
      return nil, 'Select changed or context lines inside one patch hunk'
    end
  end
  if has_old and has_new then return nil, 'Select lines on one side of the Last Turn patch' end
  local side = has_old and 'old' or 'new'
  local path = side == 'old' and (old_path or new_path) or (new_path or old_path)
  if not path then return nil, 'Cannot identify the file for this patch section' end
  local patch_side = { source = 'patch', patch = info.patch }
  return {
    root = last_turn.worktree(),
    path = path,
    side = side,
    revision = {
      kind = 'last-turn',
      label = info.label,
      left = patch_side,
      right = patch_side,
      iteration = info.id,
    },
    line_start = first,
    line_end = last,
    excerpt = table.concat(vim.list_slice(lines, first, last), '\n'),
    anchor_ready = true,
    patch = true,
  }
end

function M.context(selection, range)
  local agent = require('agent_ui')
  if agent.inline_picker and not agent.inline_picker.closed then
    return nil, 'Open Changes and select the file to comment on this diff'
  end
  local context, error = last_turn_context(selection, range)
  if context then return context end
  if error then return nil, error end
  context, error = diff_context()
  if context == nil and error then
    local buf = api.nvim_get_current_buf()
    local name = api.nvim_buf_get_name(buf)
    if vim.bo[buf].filetype ~= 'DiffviewFiles' and vim.bo[buf].filetype ~= 'DiffviewFileHistory'
      and not name:match('^diffview://') then
      error = nil -- A plain file in a tab that also has a Diffview view.
    end
    if error then return nil, error end
  end
  if not context then context, error = mobile_context(selection, range) end
  if context == nil and error then return nil, error end
  if not context then context, error = file_context() end
  if not context then return nil, error end
  if context.anchor_ready then return context end
  local first, last
  if range and range[1] and range[2] then
    first, last = math.min(range[1], range[2]), math.max(range[1], range[2])
  else
    first, last = visual_lines(selection)
  end
  if not first then first = api.nvim_win_get_cursor(0)[1]; last = first end
  local count = api.nvim_buf_line_count(0)
  first, last = math.max(1, math.min(first, count)), math.max(1, math.min(last, count))
  local lines = api.nvim_buf_get_lines(0, first - 1, last, false)
  context.line_start, context.line_end = first, last
  context.excerpt = table.concat(lines, '\n')
  return context
end

function M.close()
  local state = M.form
  M.form = nil
  if not state then return end
  if state.autocmd then pcall(api.nvim_del_autocmd, state.autocmd) end
  for _, win in ipairs({ state.text_win, state.preview_win, state.footer_win }) do
    if win and api.nvim_win_is_valid(win) then pcall(api.nvim_win_close, win, true) end
  end
  for _, buf in ipairs({ state.text_buf, state.preview_buf, state.footer_buf }) do
    if buf and api.nvim_buf_is_valid(buf) then pcall(api.nvim_buf_delete, buf, { force = true }) end
  end
  if state.origin and api.nvim_win_is_valid(state.origin) then
    pcall(api.nvim_set_current_win, state.origin)
  end
  if M.bar then M.draw_bar() end
end

local open_form

local function focus_text()
  local state = M.form
  if state and api.nvim_win_is_valid(state.text_win) then
    api.nvim_set_current_win(state.text_win)
    vim.cmd.startinsert()
  end
end

local save_form

function M.cancel()
  local state = M.form
  if not state or not api.nvim_buf_is_valid(state.text_buf) then return end
  local text = table.concat(api.nvim_buf_get_lines(state.text_buf, 0, -1, false), '\n')
  if text:match('^%s*$') then M.close(); return end
  ui().actions({
    { label = 'Keep editing', icon = '✎', action = function() end },
    { label = 'Save draft', icon = '▤', action = function() save_form(false) end },
    { label = 'Discard note', icon = '×', action = function() M.close() end },
  }, 'Discard this note?', nil, nil, nil, function() vim.schedule(focus_text) end)
end

local function form_payload(state, text)
  return {
    path = state.context.path,
    side = state.context.side,
    line_start = state.context.line_start,
    line_end = state.context.line_end,
    excerpt = state.context.excerpt,
    text = text,
    revision = state.context.revision,
  }
end

local function fail_save(state, message)
  state.saving = false
  if M.form == state and state.text_win and api.nvim_win_is_valid(state.text_win) then
    vim.wo[state.text_win].winbar = ' Comment · ' .. state.context.revision.label
      .. ' · save failed · text kept'
  end
  feedback(message)
end

local function finish_save(state, code, value, stderr)
  if M.form == state then state.saving = false end
  if code ~= 0 then
    fail_save(state, 'Note was not saved: ' .. vim.trim(stderr))
    return
  end
  local editing = state.edit
  if M.form == state then M.close() end
  M.invalidate()
  if editing then
    feedback('Draft updated · not sent')
    M.list()
    return
  end
  local id = value and value.draft and value.draft.id
  M.after_save(state.context.root, id, state.send_after)
end

save_form = function(send_after)
  local state = M.form
  if not state or not api.nvim_buf_is_valid(state.text_buf) or state.saving then return end
  local lines = api.nvim_buf_get_lines(state.text_buf, 0, -1, false)
  local text = table.concat(lines, '\n')
  if text:match('^%s*$') then
    feedback('Write a note first')
    vim.schedule(function()
      if M.form == state and api.nvim_win_is_valid(state.text_win) then
        api.nvim_set_current_win(state.text_win)
        vim.cmd.startinsert()
      end
    end)
    return
  end
  local root = state.context.root
  state.saving = true
  state.send_after = send_after == true and not state.edit
  if state.text_win and api.nvim_win_is_valid(state.text_win) then
    vim.wo[state.text_win].winbar = ' Comment · ' .. state.context.revision.label
      .. (send_after and ' · saving before send' or ' · saving draft')
  end
  local function write()
    if state.edit then
      run({ 'pln', 'note', 'update' }, root,
        vim.json.encode({ id = state.edit, text = text }),
        function(code, value, _, stderr) finish_save(state, code, value, stderr) end)
    else
      run({ 'pln', 'note', 'add' }, root, vim.json.encode(form_payload(state, text)),
        function(code, value, _, stderr) finish_save(state, code, value, stderr) end)
    end
  end
  if not state.edit and state.context.revision.kind == 'last-turn'
    and state.context.revision.iteration then
    run({ 'pln', 'turn', 'reference', state.context.revision.iteration }, root, nil,
      function(code, _, _, stderr)
        if code ~= 0 then
          fail_save(state, 'Cannot retain this Last Turn revision: ' .. vim.trim(stderr))
          return
        end
        write()
      end)
  else
    write()
  end
end

local function form_buttons(width, editing)
  local lines, ranges = {}, {}
  local function append(label, count, icon)
    local card = ui().button_lines(label, count, icon)
    local start = #lines + 1
    for row = 1, 3 do lines[start + row - 1] = card[row] end
    return start
  end
  if width < 40 then
    if editing then
      local save = append('Save changes', width, ui().icon('Save'))
      local cancel = append('Cancel', width, ui().icon('Close'))
      return lines, { save = { row = save, first = 1, last = width },
        cancel = { row = cancel, first = 1, last = width } }
    end
    local send = append('Send note', width, ui().icon('Send notes'))
    local cancel_width = math.max(8, math.floor(width * 0.42))
    local save_width = width - cancel_width
    local left = ui().button_lines('Cancel', cancel_width, ui().icon('Close'))
    local right = ui().button_lines('Save draft', save_width, ui().icon('Save'))
    local start = #lines + 1
    for row = 1, 3 do lines[start + row - 1] = left[row] .. right[row] end
    return lines, {
      send = { row = send, first = 1, last = width },
      cancel = { row = start, first = 1, last = cancel_width },
      save = { row = start, first = cancel_width + 1, last = width },
    }
  end
  if editing then
    local cancel = math.max(10, math.floor(width * 0.38))
    local save = math.max(10, width - cancel)
    local left = ui().button_lines('Cancel', cancel, ui().icon('Close'))
    local right = ui().button_lines('Save changes', save, ui().icon('Save'))
    for row = 1, 3 do lines[row] = left[row] .. right[row] end
    return lines, { cancel = { row = 1, first = 1, last = cancel },
      save = { row = 1, first = cancel + 1, last = width } }
  end
  local cancel = math.max(8, math.floor(width * 0.22))
  local save = math.max(8, math.floor(width * 0.30))
  local send = math.max(8, width - cancel - save)
  if cancel + save + send > width then
    send = math.max(1, width - cancel - save)
  end
  local left = ui().button_lines('Cancel', cancel, ui().icon('Close'))
  local middle = ui().button_lines('Save draft', save, ui().icon('Save'))
  local right = ui().button_lines('Send note', send, ui().icon('Send notes'))
  for row = 1, 3 do lines[row] = left[row] .. middle[row] .. right[row] end
  return lines, {
    cancel = { row = 1, first = 1, last = cancel },
    save = { row = 1, first = cancel + 1, last = cancel + save },
    send = { row = 1, first = cancel + save + 1, last = cancel + save + send },
  }
end

local function layout_form(state)
  if not (state.text_win and api.nvim_win_is_valid(state.text_win)
    and state.preview_win and api.nvim_win_is_valid(state.preview_win)
    and state.footer_win and api.nvim_win_is_valid(state.footer_win)) then return end
  local mobile = ui().active()
  local width = mobile and vim.o.columns or math.min(84, math.max(30, vim.o.columns - 8))
  local height = mobile and (vim.o.lines - vim.o.cmdheight) or math.min(22, vim.o.lines - 6)
  local preview = math.max(3, math.min(math.max(1, #state.context.excerpt_lines), math.floor(height / 4)))
  local top = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local preview_lines = state.context.excerpt_lines or {}
  if #preview_lines > preview then
    local kept = { unpack(preview_lines, 1, math.max(0, preview - 1)) }
    kept[preview] = string.rep(' ', #tostring(state.context.line_end) + 3) .. '…'
    preview_lines = kept
  end
  vim.bo[state.preview_buf].modifiable = true
  api.nvim_buf_set_lines(state.preview_buf, 0, -1, false, preview_lines)
  vim.bo[state.preview_buf].modifiable = false
  local buttons, ranges = form_buttons(width, state.edit ~= nil)
  local footer_height = #buttons
  local text_height = math.max(4, height - preview - footer_height)
  local footer_row, preview_row, text_row
  if mobile then
    footer_row = top
    preview_row = top + footer_height
    text_row = preview_row + preview
  else
    preview_row = top
    text_row = top + preview
    footer_row = text_row + text_height
  end
  api.nvim_win_set_config(state.preview_win, { relative = 'editor', row = preview_row, col = col,
    width = width, height = preview, border = 'none', style = 'minimal', focusable = false, zindex = 100 })
  api.nvim_win_set_config(state.text_win, { relative = 'editor', row = text_row, col = col,
    width = width, height = text_height, border = 'none', style = 'minimal', zindex = 100 })
  api.nvim_win_set_config(state.footer_win, { relative = 'editor', row = footer_row, col = col,
    width = width, height = footer_height, border = 'none', style = 'minimal', zindex = 100 })
  vim.bo[state.footer_buf].modifiable = true
  api.nvim_buf_set_lines(state.footer_buf, 0, -1, false, buttons)
  vim.bo[state.footer_buf].modifiable = false
  state.ranges = ranges
  state.mobile = mobile
end

local function footer_click()
  local state = M.form
  if not state or not api.nvim_win_is_valid(state.footer_win) then return end
  local pos = vim.fn.getmousepos()
  if pos.winid ~= state.footer_win then return end
  local column = pos.wincol
  local row = pos.winrow
  local ranges = state.ranges or {}
  local function inside(range)
    if not range then return false end
    local first = range.row or 1
    return row >= first and row <= first + 2 and column >= range.first and column <= range.last
  end
  if inside(ranges.cancel) then M.cancel()
  elseif inside(ranges.save) then save_form(false)
  elseif inside(ranges.send) then save_form(true) end
end

open_form = function(context, initial, edit)
  M.close()
  M.hide_bar()
  local origin = api.nvim_get_current_win()
  if ui().active() then
    local current = ui().state()
    if current and current.win and api.nvim_win_is_valid(current.win) then origin = current.win end
  end
  local raw = vim.split(context.excerpt, '\n', { plain = true })
  local excerpt_lines = {}
  local width = #tostring(context.line_end)
  for index, line in ipairs(raw) do
    if index > 6 then break end
    excerpt_lines[#excerpt_lines + 1] = ('%' .. width .. 'd │ %s'):format(context.line_start + index - 1, line)
  end
  if #raw > 6 then excerpt_lines[#excerpt_lines + 1] = string.rep(' ', width + 3) .. '…' end
  context.excerpt_lines = excerpt_lines
  local mobile = ui().active()
  local width = mobile and vim.o.columns or math.min(84, math.max(30, vim.o.columns - 8))
  local height = mobile and (vim.o.lines - vim.o.cmdheight) or math.min(22, vim.o.lines - 6)
  local preview_height = math.max(3, math.min(math.max(1, #excerpt_lines), math.floor(height / 4)))
  local top = mobile and 0 or math.max(1, math.floor((vim.o.lines - height) / 2) - 1)
  local col = mobile and 0 or math.floor((vim.o.columns - width) / 2)
  local text_height = math.max(4, height - preview_height - 3)
  local preview_row = mobile and (top + 3) or top
  local text_row = preview_row + preview_height
  local footer_row = mobile and top or (text_row + text_height)
  local preview_buf = api.nvim_create_buf(false, true)
  vim.bo[preview_buf].bufhidden = 'wipe'
  vim.bo[preview_buf].modifiable = true
  api.nvim_buf_set_lines(preview_buf, 0, -1, false, excerpt_lines)
  vim.bo[preview_buf].modifiable = false
  local preview_win = api.nvim_open_win(preview_buf, false, {
    relative = 'editor', row = preview_row, col = col, width = width, height = preview_height,
    border = 'none', style = 'minimal', focusable = false, zindex = 100,
  })
  local side = context.side == 'old' and 'old side' or (context.side == 'new' and 'new side' or 'file')
  local path_label = width < 60 and vim.fn.fnamemodify(context.path, ':t') or context.path
  local location = context.patch
    and ('%s · patch %d-%d'):format(path_label, context.line_start, context.line_end)
    or ('%s:%d-%d'):format(path_label, context.line_start, context.line_end)
  vim.wo[preview_win].winbar = (' %s · %s · %s '):format(edit and 'Edit note' or 'New note', location, side)
  vim.wo[preview_win].wrap = true
  vim.wo[preview_win].linebreak = true
  vim.wo[preview_win].number = false
  vim.wo[preview_win].signcolumn = 'no'
  vim.wo[preview_win].winhighlight = 'Normal:NormalFloat,WinBar:Title,WinBarNC:Title'

  local text_buf = api.nvim_create_buf(false, true)
  vim.bo[text_buf].bufhidden = 'wipe'
  vim.bo[text_buf].filetype = 'text'
  if initial and initial ~= '' then
    api.nvim_buf_set_lines(text_buf, 0, -1, false, vim.split(initial, '\n', { plain = true }))
  end
  local text_win = api.nvim_open_win(text_buf, false, {
    relative = 'editor', row = text_row, col = col, width = width,
    height = text_height, border = 'none', style = 'minimal', zindex = 100,
  })
  vim.wo[text_win].winbar = ' Comment · ' .. context.revision.label
    .. (edit and ' · editing draft' or ' · not saved')
    .. (mobile and ' ' or ' · Ctrl-S Save ')
  vim.wo[text_win].wrap = true
  vim.wo[text_win].linebreak = true
  vim.wo[text_win].number = false
  vim.wo[text_win].relativenumber = false
  vim.wo[text_win].signcolumn = 'no'
  vim.wo[text_win].foldcolumn = '0'
  vim.wo[text_win].winhighlight = 'Normal:NormalFloat,WinBar:Title,WinBarNC:Title'

  local footer_buf = api.nvim_create_buf(false, true)
  vim.bo[footer_buf].bufhidden = 'wipe'
  local footer_win = api.nvim_open_win(footer_buf, false, {
    relative = 'editor', row = footer_row, col = col,
    width = width, height = 3, border = 'none', style = 'minimal', zindex = 100,
  })
  vim.w[footer_win].agent_note_footer = true
  M.form = { context = context, preview_buf = preview_buf, preview_win = preview_win,
    text_buf = text_buf, text_win = text_win, footer_buf = footer_buf, footer_win = footer_win,
    origin = origin, edit = edit and edit.id }
  layout_form(M.form)
  for _, key in ipairs({ '<C-s>', '<D-s>' }) do
    vim.keymap.set({ 'n', 'i' }, key, function() save_form(false) end,
      { buffer = text_buf, desc = 'Save review note' })
  end
  vim.keymap.set('n', '<C-Enter>', function() save_form(true) end, { buffer = text_buf })
  vim.keymap.set('n', '<Esc>', M.cancel, { buffer = text_buf, desc = 'Cancel review note' })
  vim.keymap.set('n', '<LeftMouse>', '<Cmd>startinsert<CR>', { buffer = text_buf, desc = 'Write review note' })
  vim.keymap.set({ 'n', 'i' }, '<LeftMouse>', footer_click, { buffer = footer_buf, expr = false })
  vim.keymap.set('i', '<LeftMouse>', function()
    local pos = vim.fn.getmousepos()
    if pos.winid == footer_win then
      vim.cmd.stopinsert()
      footer_click()
      return ''
    end
    return '<LeftMouse>'
  end, { buffer = text_buf, expr = true })
  M.form.autocmd = vim.api.nvim_create_autocmd('WinClosed', {
    callback = function(args)
      local win = tonumber(args.match)
      local state = M.form
      if state and (win == state.text_win or win == state.footer_win) then
        vim.schedule(function() if M.form == state then M.close() end end)
      end
    end,
  })
  vim.schedule(function()
    if M.form and api.nvim_win_is_valid(M.form.text_win) then
      api.nvim_set_current_win(M.form.text_win)
      vim.cmd.startinsert()
    end
  end)
end

function M.compose(selection, initial, range)
  if not M.available() then feedback('Install Tessera Review to add editor notes'); return end
  if selection == nil then selection = false end
  local context, error = M.context(selection, range)
  if not context then
    feedback(error or 'No reviewable code at the cursor')
    return
  end
  -- Open floats outside an RPC request; embedded editors otherwise cannot
  -- acknowledge the request while a focusable float is being created.
  vim.schedule(function() open_form(context, initial) end)
end

function M.relayout()
  if M.form then layout_form(M.form) end
  if panel().active() then
    local state = panel().state
    if state and state.builder then panel().open(state.builder) end
  end
  M.draw_bar()
end

-- Exposed for checks; the editor UI binds these to Save and Send.
function M.save() save_form(false) end
function M.send_note() save_form(true) end

local function first_line(text)
  local line = (text or ''):match('[^\n]+') or ''
  return vim.trim(line)
end

local function side_name(side)
  return side == 'old' and 'old side' or (side == 'new' and 'new side' or 'file')
end

local function revision_name(draft)
  local revision = draft.revision or {}
  return revision.label or revision.kind or ''
end

local function status_word(draft)
  if draft.unavailable then return 'Code unavailable' end
  if draft.changed then return 'Code changed' end
  return 'Code unchanged'
end

local function status_hl(draft)
  return (draft.changed or draft.unavailable) and 'TesseraChanged' or 'Comment'
end

local function target_label(recipient)
  if not recipient then return nil end
  return recipient.host .. ' · ' .. (recipient.session or ''):sub(1, 8)
end

local function all_included(data)
  local included = {}
  for _, draft in ipairs(data.drafts or {}) do
    if draft.status == 'draft' and draft.selected then included[draft.id] = true end
  end
  return included
end

local function persist_selection(root, draft, selected, done)
  run({ 'pln', 'note', 'update' }, root,
    vim.json.encode({ id = draft.id, selected = selected == true }),
    function(code, _, _, stderr)
      if code ~= 0 then
        if panel().active() then
          feedback('Cannot update inclusion: ' .. vim.trim(stderr))
          if done then done(false) end
        end
        return
      end
      if done then done(true) end
    end)
end

local function count_included(data, included)
  local count = 0
  for _, draft in ipairs(data.drafts or {}) do
    if included[draft.id] and draft.status == 'draft' then count = count + 1 end
  end
  return count
end

local function update_state(data)
  M.state.count = #(data.drafts or {})
  M.state.pending_batches = #(data.pending or {})
  M.state.recipient = data.recipient
  M.state.changed = 0
  for _, draft in ipairs(data.drafts or {}) do
    if draft.changed or draft.unavailable then M.state.changed = M.state.changed + 1 end
  end
  M.state.at = vim.uv.now()
  M.redraw()
end

local function fit(text, width)
  if vim.fn.strdisplaywidth(text) > width then
    local out = text
    while vim.fn.strdisplaywidth(out) > width - 1 and vim.fn.strchars(out) > 0 do
      out = vim.fn.strcharpart(out, 0, vim.fn.strchars(out) - 1)
    end
    text = out .. '…'
  end
  return text
end

function M.hide_bar()
  if M.bar_win and api.nvim_win_is_valid(M.bar_win) then pcall(api.nvim_win_close, M.bar_win, true) end
  if M.bar_buf and api.nvim_buf_is_valid(M.bar_buf) then pcall(api.nvim_buf_delete, M.bar_buf, { force = true }) end
  M.bar_win, M.bar_buf = nil, nil
end

function M.draw_bar()
  M.hide_bar()
  local state = M.bar
  if not state or M.form or panel().active() then return end
  local mobile = ui().active()
  if mobile then
    M.hide_bar()
    require('agent_ui').notice(state.text)
    return
  end
  local width = math.max(10, vim.o.columns)
  local height = 1
  local row = math.max(0, vim.o.lines - vim.o.cmdheight - height - 1)
  local text = state.text
  if mobile then text = text .. (' · Drafts %d'):format(M.state.count or 0) end
  local lines = { fit((' %s'):format(text), width) }
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  local win = api.nvim_open_win(buf, false, {
    relative = 'editor', row = row, col = 0, width = width, height = height,
    border = 'none', style = 'minimal', focusable = false, zindex = 95, mouse = false,
  })
  vim.wo[win].wrap = false
  vim.wo[win].number = false
  vim.wo[win].signcolumn = 'no'
  vim.wo[win].winhighlight = 'Normal:NormalFloat,WinBar:Title'
  M.bar_win, M.bar_buf = win, buf
end

function M.set_bar(text)
  M.bar = { text = text }
  M.draw_bar()
end

function M.clear_bar()
  M.bar = nil
  if ui().active() then require('agent_ui').clear_notice() end
  M.draw_bar()
end

function M.after_save(root, id, send_after)
  root = root or M.worktree()
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, data, _, stderr)
    if code ~= 0 or not data then
      feedback('Draft saved')
      M.invalidate()
      return
    end
    data = normalize(data)
    data.worktree = data.worktree or root
    update_state(data)
    if #(data.pending or {}) > 0 then
      M.open_pending(data, root)
      return
    end
    if send_after and id then
      M.open_sheet(data, root, { [id] = true })
      return
    end
    local count = #(data.drafts or {})
    if send_after and not id then
      feedback('Draft saved, but the new draft could not be identified; open Drafts to send it')
    end
    M.set_bar(('✓ Draft saved · Drafts %d'):format(count))
  end)
end

local function check_connected(root, recipient, callback)
  run({ 'pln', 'agent', '--json' }, root, nil, function(code, value)
    if code ~= 0 or not value then callback(false); return end
    local agents = value.agents ~= vim.NIL and value.agents or {}
    local connected = false
    for _, agent in ipairs(agents) do
      if agent.host == recipient.host and agent.session == recipient.session then
        connected = true
      end
    end
    callback(connected)
  end)
end

local function send_sheet(data, root, included, context)
  return function()
    local drafts = data.drafts or {}
    local total = #drafts
    local count = count_included(data, included)
    local changed = 0
    for _, draft in ipairs(drafts) do
      if included[draft.id] and (draft.changed or draft.unavailable) then changed = changed + 1 end
    end
    local subtitle = {}
    if data.recipient then
      subtitle[#subtitle + 1] = 'To ' .. target_label(data.recipient)
    else
      subtitle[#subtitle + 1] = 'No agent assigned · drafts stay local'
    end
    subtitle[#subtitle + 1] = ('%d of %d included'):format(count, total)
      .. (changed > 0 and (' · %d code changed'):format(changed) or '')
    if context.connected == nil and data.recipient then
      subtitle[#subtitle + 1] = 'Checking the assigned session…'
    elseif context.connected == false and data.recipient then
      subtitle[#subtitle + 1] = 'Agent disconnected · Send anyway stays explicit'
    end
    local body = {}
    if total == 0 then
      body[#body + 1] = { text = 'No drafts for this worktree.', hl = 'Comment' }
      body[#body + 1] = 'Select code, then choose Add note.'
    else
      for _, draft in ipairs(drafts) do
        local mark = included[draft.id] and '[x]' or '[ ]'
        local pending = draft.status ~= 'draft'
        local toggle = function()
          if pending then
            feedback('This note is in the pending batch; retry or discard it first')
            return
          end
          local next_value = not included[draft.id]
          included[draft.id] = next_value
          panel().update()
          persist_selection(root, draft, next_value, function(ok)
            if not ok and included[draft.id] == next_value then
              included[draft.id] = not next_value
              panel().update()
            end
          end)
        end
        body[#body + 1] = { text = ('%s %s'):format(mark, draft.path), action = toggle }
        body[#body + 1] = { text = ('    :%d-%d · %s · %s'):format(draft.line_start,
          draft.line_end, side_name(draft.side), revision_name(draft)), hl = 'Comment' }
        body[#body + 1] = { text = ('    "%s"'):format(first_line(draft.text)), hl = 'Comment' }
        body[#body + 1] = { text = '    ' .. status_word(draft), hl = status_hl(draft), action = toggle }
        body[#body + 1] = { text = '' }
      end
    end
    local buttons = {
      { label = 'Close', icon = '×', action = function()
        if context.sending then return end
        panel().close()
      end },
    }
    if total > 0 and (context.connected ~= false or count == 0) then
      buttons[#buttons + 1] = { label = 'Edit drafts', icon = '✎', action = function()
        M.open_edit(data, root, included)
      end }
    end
    if not data.recipient then
      buttons[#buttons + 1] = { label = 'Assign agent…', icon = '✎', primary = true,
        action = function() M.assign(root, data, included) end }
    elseif count == 0 then
      if context.connected == false and total > 0 then
        buttons[#buttons + 1] = { label = 'Reassign…', icon = '✎', primary = true,
          action = function() M.assign(root, data, included) end }
      elseif total > 0 then
        buttons[#buttons].primary = true
      else
        buttons[#buttons + 1] = { label = 'Add note', icon = '✎', primary = true,
          action = function() panel().close(); M.compose() end }
      end
    elseif context.connected == nil then
      buttons[#buttons + 1] = { label = 'Checking…', icon = '…', primary = true,
        action = function() end }
    else
      if context.connected == false then
        buttons[#buttons + 1] = { label = 'Reassign…', icon = '✎', action = function()
          M.assign(root, data, included)
        end }
      end
      local label = count == 1 and 'Send 1 note' or ('Send %d notes'):format(count)
      if context.connected == false then label = 'Send anyway' end
      if context.sending then label = 'Sending…' end
      buttons[#buttons + 1] = { label = label, icon = '↗', primary = true,
        action = function()
          if context.sending then return end
          M.deliver(data, root, included, context)
        end }
    end
    return { title = ('Drafts · %d'):format(total), subtitle = subtitle, body = body, buttons = buttons }
  end
end

function M.open_sheet(data, root, included)
  if not data then return end
  M.hide_bar()
  data = normalize(data)
  data.worktree = data.worktree or root
  if #(data.pending or {}) > 0 then M.open_pending(data, root); return end
  update_state(data)
  included = included or all_included(data)
  local context = { connected = nil }
  local builder = send_sheet(data, root, included, context)
  panel().open(builder, { on_close = function() M.draw_bar() end })
  if data.recipient then
    check_connected(root, data.recipient, function(connected)
      context.connected = connected
      local state = panel().state
      if panel().active() and state and state.builder == builder then panel().update(builder) end
    end)
  end
end

function M.assign(root, data, included)
  panel().close()
  require('browser_review').choose_agent(root, feedback, function(ok)
    if not ok then M.open_sheet(data, root, included); return end
    M.reload_sheet(root, included)
  end, true)
end

function M.reload_sheet(root, included)
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot inspect notes: ' .. vim.trim(stderr)); return end
    value = normalize(value)
    value.worktree = value.worktree or root
    if #(value.pending or {}) > 0 then M.open_pending(value, root); return end
    M.open_sheet(value, root, included)
  end)
end

local function edit_sheet(data, root, included)
  return function()
    local drafts = data.drafts or {}
    local total = #drafts
    local count = count_included(data, included)
    local body = {}
    if total == 0 then
      body[#body + 1] = { text = 'No drafts for this worktree.', hl = 'Comment' }
    end
    for _, draft in ipairs(drafts) do
      local pending = draft.status ~= 'draft'
      local toggle = function()
        if pending then
          feedback('This note is in the pending batch; retry or discard it first')
          return
        end
        local next_value = not included[draft.id]
        included[draft.id] = next_value
        panel().update()
        persist_selection(root, draft, next_value, function(ok)
          if not ok and included[draft.id] == next_value then
            included[draft.id] = not next_value
            panel().update()
          end
        end)
      end
      body[#body + 1] = { text = ('%s %s'):format(
        included[draft.id] and '[x]' or '[ ]', draft.path), action = toggle }
      body[#body + 1] = { text = ('    :%d-%d · %s · %s'):format(draft.line_start,
        draft.line_end, side_name(draft.side), revision_name(draft)), hl = 'Comment' }
      body[#body + 1] = { text = ('    "%s"'):format(first_line(draft.text)), hl = 'Comment' }
      body[#body + 1] = { text = '    ' .. status_word(draft), hl = status_hl(draft) }
      if not pending then
        local actions = { text = '  [Edit]  [Remove]', hits = {} }
        local edit_at = actions.text:find('Edit', 1, true)
        local remove_at = actions.text:find('Remove', 1, true)
        actions.hits[#actions.hits + 1] = { first = edit_at - 1, last = edit_at + 3,
          action = function() M.edit_draft(draft, root) end }
        actions.hits[#actions.hits + 1] = { first = remove_at - 1, last = remove_at + 5,
          action = function() M.confirm_remove(data, root, draft, included) end }
        body[#body + 1] = actions
      end
      body[#body + 1] = { text = '' }
    end
    return {
      title = ('Edit drafts · %d of %d included'):format(count, total),
      subtitle = { data.recipient and ('To ' .. target_label(data.recipient))
        or 'No agent assigned · drafts stay local' },
      body = body,
      buttons = {
        { label = 'Close', icon = '×', action = function() M.open_sheet(data, root, included) end },
        { label = 'Done', icon = '✓', primary = true, action = function()
          M.open_sheet(data, root, included)
        end },
      },
    }
  end
end

function M.open_edit(data, root, included)
  M.hide_bar()
  panel().open(edit_sheet(data, root, included), { on_close = function() M.draw_bar() end })
end

function M.edit_draft(draft, root)
  panel().close()
  local revision = draft.revision or {}
  local context = {
    path = draft.path, side = draft.side,
    line_start = draft.line_start, line_end = draft.line_end,
    excerpt = draft.excerpt, revision = revision, root = root or M.worktree(),
  }
  vim.schedule(function() open_form(context, draft.text, { id = draft.id }) end)
end

function M.confirm_remove(data, root, draft, included)
  M.hide_bar()
  local warning = draft.changed and 'Code changed; the original excerpt is kept.' or ''
  panel().open(function()
    return {
      title = 'Remove draft?',
      subtitle = { ('%s:%d-%d'):format(draft.path, draft.line_start, draft.line_end) },
      body = {
        { text = ('"%s"'):format(first_line(draft.text)), hl = 'Comment' },
        { text = warning ~= '' and warning or 'This only removes the local draft; nothing is sent.' },
      },
      buttons = {
        { label = 'Keep draft', icon = '‹', action = function() M.open_edit(data, root, included) end },
        { label = 'Remove draft', icon = '×', primary = true, action = function()
          run({ 'pln', 'note', 'delete', draft.id }, root, nil, function(code, _, _, stderr)
            if code ~= 0 then feedback('Cannot remove draft: ' .. vim.trim(stderr)); return end
            feedback('Draft removed')
            included[draft.id] = nil
            M.reload_sheet(root, included)
          end)
        end },
      },
    }
  end, { on_close = function() M.draw_bar() end })
end

function M.deliver(data, root, included, context)
  context = context or {}
  if context.sending then return end
  context.sending = true
  if panel().active() then panel().update() end
  local ids = {}
  for _, draft in ipairs(data.drafts or {}) do
    if included[draft.id] and draft.status == 'draft' then ids[#ids + 1] = draft.id end
  end
  if #ids == 0 then feedback('Select at least one note first'); return end
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then
      context.sending = false
      feedback('Cannot inspect notes: ' .. vim.trim(stderr))
      if panel().active() then panel().update() end
      return
    end
    value = normalize(value)
    if #(value.pending or {}) > 0 then M.open_pending(value, root); return end
    local target = value.recipient
    if not target then
      feedback('No agent is assigned; nothing was sent')
      M.open_sheet(value, root, included)
      return
    end
    if data.recipient and (target.host ~= data.recipient.host
      or target.session ~= data.recipient.session) then
      feedback('Recipient changed · review again')
      M.open_sheet(value, root, included)
      return
    end
    local alive = {}
    for _, draft in ipairs(value.drafts or {}) do alive[draft.id] = draft end
    for _, id in ipairs(ids) do
      if not alive[id] or alive[id].status ~= 'draft' then
        feedback('Drafts changed · review again')
        M.open_sheet(value, root, included)
        return
      end
    end
    panel().close()
    run({ 'pln', 'note', 'send' }, root, vim.json.encode({ ids = ids }), function(rc, result, _, send_stderr)
      if rc ~= 0 then
        feedback('Send failed: ' .. vim.trim(send_stderr))
        M.reload_sheet(root, included)
        return
      end
      if result and result.status == 'accepted' and not result.pending then
        M.clear_bar()
        M.set_bar(('✓ Sent %d %s · %s'):format(#ids, #ids == 1 and 'note' or 'notes',
          target_label(target)))
        M.invalidate()
      elseif result and (result.status == 'unconfirmed' or result.pending) then
        feedback('Delivery not confirmed · Retry reuses the same message')
        M.invalidate()
        M.reload_sheet(root, included)
      else
        feedback((result and (result.message or result.status)) or 'Nothing was sent')
        M.reload_sheet(root, included)
      end
    end)
  end)
end

function M.open_pending(data, root)
  M.hide_bar()
  data = normalize(data)
  local row = (data.pending or {})[1]
  if not row then M.open_sheet(data, root, nil); return end
  local sending = {}
  for _, draft in ipairs(data.drafts or {}) do
    if draft.status == 'sending' then sending[#sending + 1] = draft end
  end
  local receipt = row.receipt or ''
  receipt = receipt:match('([^/]+)$') or receipt
  local retrying = false
  M.set_bar('! Delivery not confirmed')
  panel().open(function()
    local body = {
      { text = 'The native request may already exist. Retry reuses the same message.', hl = 'Comment' },
      { text = '' },
    }
    for _, draft in ipairs(sending) do
      body[#body + 1] = { text = ('%s:%d-%d · "%s"'):format(draft.path,
        draft.line_start, draft.line_end, first_line(draft.text)) }
    end
    return {
      title = ('Pending delivery · %d %s'):format(row.count or #sending,
        (row.count or #sending) == 1 and 'note' or 'notes'),
      subtitle = {
        (data.recipient and ('To ' .. target_label(data.recipient)) or 'No agent assigned'),
        'Receipt ' .. receipt,
      },
      body = body,
      buttons = {
        { label = 'Close', icon = '×', action = function()
          if retrying then return end
          panel().close()
        end },
        { label = 'Discard…', icon = '×', action = function()
          if retrying then return end
          M.confirm_discard(data, root)
        end },
        { label = retrying and 'Retrying…' or 'Retry', icon = '↻', primary = true, action = function()
          if retrying then return end
          retrying = true
          panel().update()
          run({ 'pln', 'note', 'retry' }, root, '{}', function(code, value, _, stderr)
            if code ~= 0 then
              retrying = false
              if panel().active() then panel().update() end
              feedback('Retry failed: ' .. vim.trim(stderr))
              return
            end
            if value and value.status == 'accepted' and not value.pending then
              panel().close()
              M.clear_bar()
              M.set_bar(('✓ Sent %d %s · %s'):format(value.count or 0,
                (value.count or 0) == 1 and 'note' or 'notes',
                value.recipient and target_label(value.recipient) or 'the assigned agent'))
              M.invalidate()
            else
              retrying = false
              feedback('Still not confirmed · the same message was reused')
              M.reload_sheet(root, nil)
            end
          end)
        end },
      },
    }
  end, { on_close = function() M.draw_bar() end })
end

function M.confirm_discard(data, root)
  M.hide_bar()
  local discarding = false
  panel().open(function()
    return {
      title = 'Discard pending batch?',
      subtitle = { 'Notes return to Drafts, unselected.' },
      body = {
        { text = 'A native request may already exist; sending again can duplicate it.', hl = 'TesseraChanged' },
      },
      buttons = {
        { label = 'Keep pending', icon = '‹', action = function()
          if discarding then return end
          M.open_pending(data, root)
        end },
        { label = discarding and 'Discarding…' or 'Discard batch', icon = '×', primary = true, action = function()
          if discarding then return end
          discarding = true
          panel().update()
          run({ 'pln', 'note', 'discard' }, root, '{}', function(code, value, _, stderr)
            if code ~= 0 then
              discarding = false
              if panel().active() then panel().update() end
              feedback('Discard failed: ' .. vim.trim(stderr))
              return
            end
            panel().close()
            M.invalidate()
            local count = value and value.count or 0
            M.set_bar(('Drafts restored · %d unselected'):format(count))
            feedback(value and value.warning or 'Pending batch discarded')
          end)
        end },
      },
    }
  end, { on_close = function() M.draw_bar() end })
end

function M.send_selected()
  if not M.available() then feedback('Install Tessera Review to send editor notes'); return end
  local root = M.worktree()
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot inspect notes: ' .. vim.trim(stderr)); return end
    value = normalize(value)
    value.worktree = value.worktree or root
    if #(value.pending or {}) > 0 then M.open_pending(value, root); return end
    local included = {}
    local count = 0
    for _, draft in ipairs(value.drafts or {}) do
      if draft.selected and draft.status == 'draft' then included[draft.id] = true; count = count + 1 end
    end
    if count == 0 then feedback('No selected unsent editor notes'); return end
    M.open_sheet(value, root, included)
  end)
end

function M.list()
  if not M.available() then feedback('Install Tessera Review to use editor notes'); return end
  if panel().active() then panel().close() end
  local root = M.worktree()
  run({ 'pln', 'note', 'list', '--json' }, root, nil, function(code, value, _, stderr)
    if code ~= 0 or not value then feedback('Cannot list notes: ' .. vim.trim(stderr)); return end
    value = normalize(value)
    value.worktree = value.worktree or root
    if #(value.pending or {}) > 0 then M.open_pending(value, root); return end
    M.open_sheet(value, root, nil)
  end)
end

function M.setup()
  _G.TesseraNotes = M
  vim.api.nvim_create_user_command('ReviewNote', function(args)
    M.compose(false, nil, args.range > 0 and { args.line1, args.line2 } or nil)
  end, { range = true })
  vim.api.nvim_create_user_command('ReviewNotes', M.list, {})
  vim.api.nvim_create_user_command('ReviewSend', M.send_selected, {})
  vim.keymap.set({ 'n', 'x' }, '<leader>nc', function() M.compose(vim.fn.mode() == 'v' or vim.fn.mode() == 'V' or vim.fn.mode() == '\22') end,
    { desc = 'Add review note' })
  vim.keymap.set('n', '<leader>nn', M.list, { desc = 'Review notes' })
  vim.keymap.set('n', '<leader>nS', M.send_selected, { desc = 'Send selected review notes' })
  vim.api.nvim_create_autocmd('VimResized', { callback = function() M.relayout() end })
end

return M