-- A read-only projection of one Git result. Never run Git when paging.
local api = vim.api
local source = require('comparison_source')
local M = {}
local ns = api.nvim_create_namespace('AgentChanges')

local function parse(lines)
  local files, file, old, new, edit = {}
  for row, text in ipairs(lines) do
    if text:match('^diff %-%-git ') then
      if file then file.last = row - 1 end
      file = { first = row, last = #lines, plus = 0, minus = 0, changes = {}, edits = {},
        name = text:match('^diff %-%-git a/(.-) b/%1$') or text:sub(12) }
      files[#files + 1] = file
    elseif text:match('^diff ') then
      return {} -- combined merge output is not an ordinary unified diff
    elseif file then
      if text:match('^@@ ') then
        file.hunk, file.in_change = true, false
        local a, b = text:match('^@@ %-(%d+),?%d* %+(%d+),?%d* @@')
        old, new = tonumber(a), tonumber(b)
      elseif not file.hunk then
        file.name = text:match('^%+%+%+ b/([^\t]+)') or text:match('^%-%-%- a/([^\t]+)')
          or text:match('^rename to (.+)') or text:match('^copy to (.+)') or file.name
        if text:match('^Binary files ') then file.binary = true end
      elseif text:match('^[+-]') then
        local key = text:sub(1, 1) == '+' and 'plus' or 'minus'
        file[key] = file[key] + 1
        if not file.in_change then
          file.changes[#file.changes + 1] = row - file.first + 1
          edit = { old = old, new = new, plus = 0, minus = 0 }
          file.edits[#file.edits + 1] = edit
        end
        edit[key] = edit[key] + 1
        if not edit.sample or (key == 'plus' and edit.plus == 1) then edit.sample = row end
        if old and new then
          if key == 'plus' then new = new + 1 else old = old + 1 end
        end
        file.in_change = true
      elseif text:sub(1, 1) == ' ' then
        file.in_change = false
        if old and new then old, new = old + 1, new + 1 end
      end
    end
  end
  return files
end

function M.active(state)
  local page = state and state.changes
  if page and state.token == page.token and state.kind == page.kind and api.nvim_win_is_valid(state.win)
    and api.nvim_win_get_buf(state.win) == state.patch and api.nvim_buf_get_changedtick(state.patch) == page.tick then
    return page
  end
end

local function filter_entry()
  for _, entry in ipairs(require('module_registry').entries('inline')) do
    if entry.filter_label then return entry end
  end
end

local function summary(page)
  local lines, display, plus, minus = { '' }, {}, 0, 0
  local digits = #tostring(#page.files)
  local file_label = ' %' .. digits .. 'd  %s'
  page.visible, page.positions = {}, {}
  for i, file in ipairs(page.files) do
    if page.filter == nil or page.filter == file.marked then
      page.visible[#page.visible + 1] = i
      page.positions[i] = #page.visible
      plus, minus = plus + file.plus, minus + file.minus
      lines[#lines + 1] = file_label:format(#page.visible, vim.fn.strtrans(file.name))
      lines[#lines + 1] = string.rep(' ', digits + 3)
        .. (file.binary and 'Binary' or ('+%d  −%d'):format(file.plus, file.minus))
      for row = file.first, file.last do display[row] = #lines end
    end
  end
  local label = page.filter == nil and 'All' or page.filter and 'With' or 'Without'
  if page.filter ~= nil then label = label .. ' ' .. page.filter_label end
  local prefix = (page.filter_label and label .. ' ▾  ' or '')
  local total = vim.g.tessera_task_navigation == true and '' or ('   +%d  −%d'):format(plus, minus)
  lines[1] = (' %s%d %s%s'):format(prefix, #page.visible, #page.visible == 1 and 'file' or 'files', total)
  if #page.visible == 0 then lines[2] = ' No matches. Tap the filter above.' end
  return lines, { summary = display }
end

local function highlight(buf, lines)
  for row = 1, #lines, 2 do
    local line = lines[row]
    local a, b = line:find('%+%d+')
    if row == 1 then
      api.nvim_buf_set_extmark(buf, ns, 0, 0, { end_col = #line, hl_group = 'Title' })
    elseif a then
      api.nvim_buf_set_extmark(buf, ns, row - 1, a - 1, { end_col = b, hl_group = 'Added' })
      api.nvim_buf_set_extmark(buf, ns, row - 1, b, { end_col = #line, hl_group = 'Removed' })
    end
  end
end

local function show(state, page, index)
  local win, buf = state.win, state.patch
  local file = page.files[index]
  local lines, projection, view
  if file then
    lines = vim.list_slice(page.lines, file.first, file.last)
    projection = { offset = file.first - 1 }
    local first = file.changes[1] or 1
    view = file.view or { lnum = first, col = 0, topline = math.max(1, first - 3) }
  else
    lines, projection = summary(page)
    view = page.view or { lnum = 2, col = 0, topline = 1 }
    if page.positions[page.index] then view.lnum = page.positions[page.index] * 2 end
    view.lnum = math.min(#lines, view.lnum)
    view.topline = math.min(view.topline, view.lnum)
  end
  local ticket = source.begin(win, buf)
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  if not page.write(lines) or not source.current(ticket) then return end
  page.tick, page.index = api.nvim_buf_get_changedtick(buf), index
  state.changes = page
  if not file then highlight(buf, lines) end
  api.nvim_win_call(win, function() vim.fn.winrestview(view) end)
  if not M.active(state) then return end
  if page.metadata then source.publish(ticket, page.metadata, page.raw, projection)
  else source.unsupported(ticket, 'Comparison metadata is unavailable') end
  if api.nvim_get_current_win() == win then require('module_registry').begin(win) end
  require('layout_ui').decorate(state)
end

local function describe(raw, metadata)
  local lines = vim.split(raw, '\n', { plain = true })
  local files = parse(lines)
  if metadata then
    local scope = vim.json.encode({ metadata.root, metadata.kind, metadata.left.commit or '',
      metadata.right.commit or '' })
    for _, file in ipairs(files) do
      local last = file.last
      if lines[last] == '' then last = last - 1 end
      file.digest = vim.fn.sha256(scope .. '\n' .. table.concat(lines, '\n', file.first, last))
    end
  end
  return files, lines
end

-- Read-only host capability. Compare branch, HEAD and full index object IDs
-- around the patch read; never mix staged progress with working progress.
local function read_summary(root, done, current, status_only)
  if vim.uv.fs_realpath(root) ~= root then done(); return end
  local function git(args, next_step)
    if current and not current() then return end
    local argv = { 'git', '-C', root, '--no-optional-locks', '-c', 'core.quotepath=false' }
    vim.list_extend(argv, args)
    local ok = pcall(vim.system, argv, { text = false, timeout = 10000,
      env = { GIT_NO_LAZY_FETCH = '1' } }, vim.schedule_wrap(function(r)
      if current and not current() then return end
      if r.code ~= 0 or not r.stdout or #r.stdout > 500000 or vim.uv.fs_realpath(root) ~= root then
        done(); return
      end
      next_step(r.stdout)
    end))
    if not ok then done() end
  end
  local status = { 'status', '--porcelain=v2', '-z', '--branch', status_only and '--ahead-behind' or '--no-ahead-behind',
    '--untracked-files=all', '--ignore-submodules=none' }
  git({ 'rev-parse', '--show-toplevel' }, function(path)
    if path ~= root .. '\n' then done(); return end
    git(status, function(before)
      local info = { staged = 0, working = 0, conflicts = 0, untracked = 0, unsaved = 0 }
      local skip = false
      for line in before:gmatch('([^%z]+)%z') do
        local kind = line:sub(1, 1)
        if skip then skip = false
        elseif kind == '#' then
          info.head = line:match('^# branch%.oid (.+)$') or info.head
          info.branch = line:match('^# branch%.head (.+)$') or info.branch
          if status_only then
            info.upstream = line:match('^# branch%.upstream (.+)$') or info.upstream
            local ahead, behind = line:match('^# branch%.ab %+(%d+) %-(%d+)$')
            if ahead then info.ahead, info.behind = tonumber(ahead), tonumber(behind) end
          end
        elseif kind == '?' then info.untracked = info.untracked + 1
        elseif kind == 'u' then info.conflicts = info.conflicts + 1
        elseif kind == '1' or kind == '2' then
          if line:sub(3, 3) ~= '.' then info.staged = info.staged + 1 end
          if line:sub(4, 4) ~= '.' then info.working = info.working + 1 end
          skip = kind == '2'
        else done(); return end
      end
      if skip or before:sub(-1) ~= '\0' or not info.head or not info.branch then done(); return end
      if status_only then done(info); return end
      local function finish()
        git(status, function(after)
          if before ~= after then done(); return end
          for _, buf in ipairs(api.nvim_list_bufs()) do
            if vim.bo[buf].modified and vim.bo[buf].buftype == '' then
              local name = api.nvim_buf_get_name(buf)
              if vim.startswith(name, root .. '/') then info.unsaved = info.unsaved + 1 end
            end
          end
          done(info)
        end)
      end
      if info.staged == 0 or info.conflicts > 0 or info.head == '(initial)' then finish(); return end
      if not info.head:match('^%x+$') then done(); return end
      git({ 'diff', '--no-ext-diff', '--no-textconv', '--no-color', '--cached', info.head }, function(raw)
        local files = describe(raw, { root = root, kind = 'staged', left = { commit = info.head }, right = {} })
        if #files == info.staged then info.index = { files = files } end
        finish()
      end)
    end)
  end)
end

function M.commit_summary(root, done, current)
  read_summary(root, done, current, false)
end

function M.project_summary(root, done, current)
  read_summary(root, done, current, true)
end

function M.branch_status(info)
  if info.head == '(initial)' then return 'No commits', 'New' end
  if info.branch == '(detached)' then return 'Detached HEAD', 'HEAD' end
  if not info.upstream then return 'No upstream', '—' end
  if not info.ahead then return 'Tracking status unavailable', '?' end
  if info.ahead == 0 and info.behind == 0 then return 'In sync locally', '↑0 ↓0' end
  local counts = {}
  if info.ahead > 0 then counts[#counts+1] = '↑' .. info.ahead end
  if info.behind > 0 then counts[#counts+1] = '↓' .. info.behind end
  return ('%d ahead · %d behind'):format(info.ahead, info.behind), table.concat(counts, ' ')
end

function M.working_summary(root, done)
  local real = vim.uv.fs_realpath(root)
  if not real or real ~= root then done(); return end
  vim.system({ 'git', '-C', root, '-c', 'core.quotepath=false', 'diff', '--no-ext-diff',
    '--no-textconv', '--no-color' }, { text = false, timeout = 10000 }, vim.schedule_wrap(function(result)
    if result.code ~= 0 or not result.stdout or #result.stdout > 500000 then done(); return end
    local files = describe(result.stdout, { root = root, kind = 'working', left = {}, right = {} })
    if #files == 0 and result.stdout ~= '' then done(); return end
    local index = { files = {}, plus = 0, minus = 0 }
    for i, file in ipairs(files) do
      index.files[i] = { name = file.name, digest = file.digest }
      index.plus, index.minus = index.plus + file.plus, index.minus + file.minus
    end
    done(index)
  end))
end

function M.open(state, raw, metadata, write)
  local files, lines = describe(raw, metadata)
  if #files == 1 and metadata then state.single_change = files[1] end
  if #files == 1 and #files[1].changes > 1 then
    state.change_rows = files[1].changes
    if metadata then files[1].lines = lines end
  end
  if #files < 2 then return false end
  local page = { token = state.token, kind = state.kind, files = files, lines = lines,
    raw = raw, metadata = metadata, write = write }
  local entry = filter_entry()
  if entry then page.filter_label = entry.filter_label end
  local index
  for i, file in ipairs(files) do
    if file.name == state.review.selected then index = i; file.view = state.review.mobile_view end
  end
  if index then summary(page) end
  show(state, page, index)
  return true
end

-- Immutable file identities for optional module decorations. The navigation
-- closure is bound to this exact projection, never to a later render.
function M.index(state, win, buf)
  if not state or state.win ~= win or state.patch ~= buf or not api.nvim_win_is_valid(win)
    or api.nvim_win_get_buf(win) ~= buf then return end
  local page = M.active(state)
  local single = state.single_change
  if not page and not single then return end
  local tick = api.nvim_buf_get_changedtick(buf)
  if single and single.tick ~= tick then return end
  local files, plus, minus = {}, 0, 0
  for i, file in ipairs(page and page.files or { single }) do
    if not file.digest then return end
    local pos = page and not page.index and page.positions[i]
    files[i] = { digest = file.digest, name = file.name, row = pos and pos * 2 or nil }
    plus, minus = plus + file.plus, minus + file.minus
  end
  return { files = files, plus = plus, minus = minus, selected = single and 1 or page.index, open = function(index)
    if not page or M.active(state) ~= page or page.tick ~= tick or not page.files[index]
      or api.nvim_get_current_win() ~= win then return false end
    if not page.positions[index] then page.filter = nil; summary(page) end
    M.select(state, index)
    return true
  end }
end

function M.select(state, index)
  local page = M.active(state)
  if not page or (index and not page.files[index]) then return end
  local from = page.files[page.index] or page
  if page.index and page.filter ~= nil then
    local entry = filter_entry()
    if entry then
      from.marked = #api.nvim_buf_get_extmarks(state.patch, entry.inline_ns, 0, -1, { limit = 1 }) > 0
    else page.filter, page.filter_label = nil, nil end
  end
  from.view = api.nvim_win_call(state.win, vim.fn.winsaveview)
  state.review.selected = index and page.files[index].name or nil
  show(state, page, index)
end

local function filter(state, page)
  local entry, tick = filter_entry(), page.tick
  if not entry then
    page.filter, page.filter_label = nil, nil
    show(state, page)
    return
  end
  local marked = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(state.patch, entry.inline_ns, 0, -1, {})) do
    marked[math.floor((mark[2] + 1) / 2)] = true
  end
  for n, i in ipairs(page.visible) do page.files[i].marked = marked[n] or false end
  local function choice(label, value)
    return { label = label, action = function()
      if M.active(state) ~= page or page.tick ~= tick or page.index then return end
      local current = filter_entry()
      if not current or current.inline_ns ~= entry.inline_ns then return end
      page.filter, page.view = value, nil
      show(state, page)
    end }
  end
  require('layout_ui').actions({ choice('All files'), choice('With ' .. entry.filter_label, true),
    choice('Without ' .. entry.filter_label, false) }, 'Show files')
end

function M.back(state)
  local page = M.active(state)
  if page and page.index then M.select(state); return true end
end

function M.target(pos)
  local state = require('layout_ui').state()
  local page = M.active(state)
  if page and not page.index and pos.winid == state.win
    and ((pos.line == 1 and page.filter_label) or page.visible[math.floor(pos.line / 2)]) then return page end
end

function M.pointer(phase)
  local old, pos = M.press, vim.fn.getmousepos()
  M.press = nil
  if phase == 'cancel' then return end
  local page = M.target(pos)
  if not page then return end
  if phase == 'press' then
    M.press = { page = page, tick = page.tick, pos = pos, width = vim.o.columns, height = vim.o.lines }
  elseif old and old.page == page and old.tick == page.tick and old.pos.line == pos.line
    and old.width == vim.o.columns and old.height == vim.o.lines
    and old.pos.screenrow == pos.screenrow and old.pos.screencol == pos.screencol then
    local state = require('layout_ui').state()
    if pos.line == 1 then filter(state, page)
    else M.select(state, page.visible[math.floor(pos.line / 2)]) end
  end
end

local function focus_change(win, row)
  api.nvim_win_call(win, function()
    vim.fn.winrestview({ lnum = row, col = 0, topline = math.max(1, row - 3) })
  end)
end

-- Bind the picker to the displayed patch, including the single-file case.
function M.map(state)
  if not state.patch or not state.token or not api.nvim_win_is_valid(state.win)
    or api.nvim_win_get_buf(state.win) ~= state.patch then return end
  local page = M.active(state)
  local file = page and page.files[page.index] or state.single_change
  if not file or #file.edits < 2 or not api.nvim_buf_is_valid(state.patch) then return end
  local win, buf, token = state.win, state.patch, state.token
  local tick = api.nvim_buf_get_changedtick(buf)
  if not page and file.tick ~= tick then return end
  local lines = page and page.lines or file.lines
  local function valid()
    return state.token == token and state.patch == buf and api.nvim_get_current_win() == win
      and api.nvim_win_get_buf(win) == buf and api.nvim_buf_get_changedtick(buf) == tick
      and (page and M.active(state) == page and page.files[page.index] == file
        or not page and state.single_change == file)
  end
  local function location(edit)
    if not edit.new then return '?' end
    return edit.plus == 0 and ('Old L' .. edit.old) or ('L' .. edit.new)
  end
  local function choose(first, last, parent, viewport)
    if not valid() then return end
    viewport = viewport or {}
    local items = {}
    local stride = math.ceil((last-first+1) / 8)
    local cursor = api.nvim_win_get_cursor(win)[1]
    for i = first, last, stride do
      local edit, stop = file.edits[i], math.min(last, i+stride-1)
      local item = { first = i, last = stop }
      if stop > i then
        item.label = ('Edits %d–%d'):format(i, stop)
        item.detail = location(edit) .. ' → ' .. location(file.edits[stop])
      else
        item.label = ('%d · %s  +%d −%d'):format(i, location(edit), edit.plus, edit.minus)
        item.detail = vim.trim(vim.fn.strcharpart(lines[edit.sample]:sub(2), 0, 100))
        if item.detail == '' then item.detail = 'Blank line' end
      end
      items[#items+1] = item
      if not viewport.top and file.changes[i] <= cursor then viewport.index = #items end
    end
    require('layout_ui').touch_select(items, {
      prompt = ('%d edits · %s'):format(#file.edits, vim.fs.basename(file.name)),
      format_item = function(item) return item.label end,
      describe_item = function(item) return item.detail end,
      return_label = 'Back', viewport = viewport,
    }, function(item)
      if not valid() then return end
      if not item then
        if parent then parent() end
      elseif item.first == item.last then focus_change(win, file.changes[item.first])
      else choose(item.first, item.last, function() choose(first, last, parent, viewport) end) end
    end)
  end
  return #file.edits, function() choose(1, #file.edits) end, tick
end

function M.controls(state, add, width)
  local page = M.active(state)
  local index = page and page.index
  local changes = index and page.files[index].changes or state.change_rows
  if not changes then return end
  local function jump(direction)
    if M.active(state) ~= page or (page and page.index ~= index) or (not page and changes ~= state.change_rows) then return end
    local current = api.nvim_win_get_cursor(state.win)[1]
    for n = 1, #changes do
      local row = changes[direction == 1 and n or #changes + 1 - n]
      if (row - current) * direction > 0 then
        focus_change(state.win, row)
        require('layout_ui').touch_feedback(('Edit %d/%d'):format(direction == 1 and n or #changes+1-n, #changes))
        return
      end
    end
    require('layout_ui').touch_feedback(direction == 1 and 'Last change in file' or 'First change in file')
  end
  local function step(delta)
    if M.active(state) ~= page or page.index ~= index then return end
    local next_index = page.visible[page.positions[index] + delta]
    if next_index then M.select(state, next_index)
    else require('layout_ui').touch_feedback(delta == 1 and 'Last file' or 'First file') end
  end
  if #changes > 0 then
    local named = vim.g.tessera_task_navigation == true and width >= 46
    add('prev_change', width >= 60 and '↑ Change' or named and '↑ Edit' or '↑', function() jump(-1) end)
    add('next_change', width >= 60 and '↓ Change' or named and '↓ Edit' or '↓', function() jump(1) end)
  end
  if not page then return end
  add('prev_file', width >= 30 and '‹ File' or '‹', function() step(-1) end)
  if vim.g.tessera_task_navigation == true and page.positions[index] == #page.visible then
    add('file_list', 'List', function()
      if M.active(state) == page and page.index == index then M.select(state) end
    end)
  else
    add('next_file', width >= 30 and 'File ›' or '›', function() step(1) end)
  end
  return true
end

return M
