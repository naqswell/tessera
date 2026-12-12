-- Reader-local history. Only a saved single-turn patch can issue anchors.
local api = vim.api
local panel = require('tessera_review.panel')
local runtime = require('tessera_review.runtime')
local M = {}
local function text(s) return vim.fn.strtrans(tostring(s)) end
local function stamp(turn)
  return os.date('%d %b %H:%M', math.floor(turn.started_at / 1000))
end
local function stats(files)
  local plus, minus, unknown = 0, 0, 0
  for _, file in ipairs(files) do
    if type(file.additions) == 'number' and type(file.deletions) == 'number' then
      plus, minus = plus + file.additions, minus + file.deletions
    else unknown = unknown + 1 end
  end
  local counts = unknown == #files and unknown > 0 and 'No line stats' or ('+%d −%d'):format(plus, minus)
  if unknown > 0 and unknown < #files then counts = counts .. ' · partial' end
  return ('%d %s  %s'):format(#files, #files == 1 and 'file' or 'files', counts)
end
local function back(run) return { id = 'back', label = 'Back', primary = true, run = run } end
local function valid_files(files)
  return type(files) == 'table' and vim.islist(files) and vim.iter(files):all(function(f)
    return type(f) == 'table' and type(f.path) == 'string' and f.path ~= ''
  end)
end
local function card(lines, actions, id, label, detail, run)
  local n = #lines + 1
  lines[n], lines[n+1] = ' › ' .. label, '   ' .. detail
  actions[#actions+1] = { id = id, label = vim.fn.strcharpart(label, 0, 80),
    first_row = n, last_row = n+1, run = run, priority = -1 }
end
local function pages(actions, page, count, render)
  if page * 6 < count then
    actions[#actions+1] = { id = 'more', label = 'Next page', priority = 8, run = function() render(page+1) end }
  end
  if page > 1 then
    actions[#actions+1] = { id = 'prev', label = 'Prev page', priority = 8, run = function() render(page-1) end }
  end
end

local function patch_reader(origin, title, lines, turn, navigation, reader)
  local actions = { back(function() reader:close() end) }
  local hunks = {}
  for row, line in ipairs(lines) do
    if line:match('^@@ ') then hunks[#hunks+1] = row end
  end
  if navigation then
    for _, step in ipairs(navigation) do
      actions[#actions+1] = { id = step.id, label = step.label, priority = 12,
        run = function() step.go(reader) end }
    end
  end
  if #hunks > 1 then
    for _, delta in ipairs({ 1, -1 }) do
      actions[#actions+1] = { id = delta == 1 and 'next' or 'prev', label = delta == 1 and 'Next ↓' or 'Prev ↑',
        priority = 8, run = function()
          local cursor = api.nvim_win_get_cursor(reader.win)[1]
          for n = 1, #hunks do
            local row = hunks[delta == 1 and n or #hunks+1-n]
            if (row - cursor) * delta > 0 then api.nvim_win_set_cursor(reader.win, { row, 0 }); return end
          end
          api.nvim_win_set_cursor(reader.win, { hunks[delta == 1 and 1 or #hunks], 0 })
        end }
    end
  end
  local notes = require('tessera_review.review_notes')
  if turn and notes.enabled and #hunks > 0 then
    actions[#actions+1] = { id = 'note', label = 'Comment', priority = 12, run = function() notes.compose() end }
  end
  if reader then
    reader:set(lines, actions, false)
    return
  end
  reader = panel.open({ id = 'review-history-patch', label = title, filetype = 'diff',
    origin = origin, source = origin, lines = lines, actions = actions })
  if reader then
    vim.wo[reader.win].wrap = true
    reader.saved_turn, reader.patch_tick = turn, api.nvim_buf_get_changedtick(reader.buf)
  end
end

function M.open(origin, initial)
  local root = origin.root
  local reader, request, data, history, refresh
  local numbers = {}
  local function title(turn)
    return '#' .. numbers[turn] .. ' · ' .. stamp(turn) .. ' · ' .. text(turn.harness or 'Agent')
  end
  local function child()
    return { root = root, tab = reader.tab, win = reader.win, buf = reader.buf }
  end
  local function close() reader:close() end
  local function paint(lines, actions, view)
    request = nil
    reader:set(lines, actions, false)
    if reader:valid() then
      api.nvim_win_call(reader.win, function() vim.fn.winrestview(view or { lnum = 1, col = 0, topline = 1 }) end)
    end
  end
  local function fetch(args, done)
    local ticket, valid = {}, reader:guard(nil, true)
    request = ticket
    runtime.call('turn_compare', args, root, nil, function(rc, result)
      if request ~= ticket or not valid() then return end
      if rc == 0 and result and result.version == 1 and result.worktree == root then done(result)
      else done(nil) end
    end)
  end
  local function failure(message, go)
    paint({ message, '', 'Refresh history to see available turns.' },
      { back(go), { id = 'refresh', label = 'Refresh', run = refresh } })
  end
  local function compare(a, b, go)
    local older, newer = a.snapshot, b.snapshot
    local range = ('#%d → #%d · All edits between turns'):format(numbers[a], numbers[b])
    paint({ range, 'Comparing saved snapshots…' }, { back(go) })
    fetch({ 'turn', 'compare', older, newer }, function(result)
      if not result or result.older ~= older or result.newer ~= newer then
        failure('Saved comparison unavailable.', go); return
      end
      if result.too_large == true then
        paint({ 'Comparison exceeds 4 MiB.', 'Open individual turns instead.' }, { back(go) }); return
      end
      local files = result.files
      if not valid_files(files) then failure('Invalid comparison.', go); return end
      local show, views = nil, {}
      local function open_file(i, detail)
        if not reader:valid() or api.nvim_get_current_buf() ~= (detail or reader).buf then return end
        local file = files[i]
        local raw = type(file.patch) == 'string' and file.patch or 'This patch is not UTF-8 text.'
        -- Comparison is read-only. Keep metadata for mode-only, binary and rename changes.
        local first = raw:find('\n@@ ', 1, true)
        local lines = vim.split(first and raw:sub(first+1) or raw, '\n', { plain = true })
        table.insert(lines, 1, ('%d/%d · '):format(i,#files) .. text(file.path))
        local nav = {}
        for _, delta in ipairs({ 1, -1 }) do
          if files[i+delta] then
            nav[#nav+1] = { id = delta == 1 and 'next-file' or 'prev-file',
              label = delta == 1 and 'File ›' or '‹ File', go = function(current)
                views[i] = api.nvim_win_call(current.win, vim.fn.winsaveview)
                if math.ceil(i/6) ~= math.ceil((i+delta)/6) then show(math.ceil((i+delta)/6)) end
                open_file(i+delta, current)
              end }
          end
        end
        patch_reader(child(), ('#%d → #%d'):format(numbers[a], numbers[b]), lines, nil, nav, detail)
        if detail then
          local active = detail:guard(nil, true)
          vim.schedule(function()
            if active() and api.nvim_buf_get_lines(detail.buf,0,1,false)[1] == lines[1] then
              api.nvim_win_call(detail.win, function() vim.fn.winrestview(views[i] or { lnum = 1, col = 0, topline = 1 }) end)
            end
          end)
        end
      end
      show = function(page)
        local lines, actions = { range, stamp(a) .. ' → ' .. stamp(b) }, { back(go) }
        lines[3] = #files == 0 and 'No differences between snapshots.' or stats(files)
        pages(actions, page, #files, show)
        for i = (page-1)*6+1, math.min(#files, page*6) do
          local file = files[i]
          local label = text(file.path)
          if type(file.old_path) == 'string' then label = text(file.old_path) .. ' → ' .. label end
          local detail = stats({ file }):gsub('^1 file  ', '')
          card(lines, actions, 'file-' .. i, label, detail, function() open_file(i) end)
        end
        paint(lines, actions)
      end
      show(1)
    end)
  end
  history = function(page, view)
    local turns, ready = data.iterations, {}
    for _, turn in ipairs(turns) do
      if type(turn.snapshot) == 'string' and turn.status == 'completed' then ready[#ready+1] = turn end
    end
    local actions = { back(close), { id = 'refresh', label = 'Refresh', run = refresh } }
    local lines = { 'Newest first · local time' }
    local function restore()
      local saved = api.nvim_win_call(reader.win, vim.fn.winsaveview)
      return function() history(page, saved) end
    end
    if #ready >= 2 then
      lines[1] = 'Compare completed turns · newest ↑'
      actions[#actions+1] = { id = 'latest', label = 'Last 2', priority = 30,
        run = function() compare(ready[2], ready[1], restore()) end }
      actions[#actions+1] = { id = 'pick', label = 'Pick pair', priority = 25, run = function()
        local go = restore()
        local function pick(start, target)
          local limit = target and #ready or #ready-1
          local choices = { back(target and function() pick(1) end or go) }
          local rows = { target and ('To: ' .. title(ready[target])) or 'Choose the newer turn',
            target and 'Choose an earlier turn' or 'Completed turns only' }
          local count = target and limit-target or limit
          pages(choices, start, count, function(n) pick(n,target) end)
          for k = (start-1)*6+1, math.min(count,start*6) do
            local i = k + (target or 0)
            local turn = ready[i]
            card(rows, choices, 'pick-' .. i, title(turn), stats(turn.files), function()
              if target then compare(turn,ready[target],go) else pick(1,i) end
            end)
          end
          paint(rows,choices)
        end
        pick(1)
      end }
    else
      lines[2] = #turns == 0 and 'No captured turns yet.' or 'Compare needs two completed turns.'
    end
    pages(actions,page,#turns,history)
    for i = (page-1)*6+1, math.min(#turns,page*6) do
      local turn = turns[i]
      local label = title(turn)
      local detail = turn.status == 'completed' and stats(turn.files) or text(turn.status)
      card(lines, actions, 'turn-' .. i, label, detail, function()
        local go = restore()
        if turn.patch_exists ~= true or type(turn.patch) ~= 'string' then
          paint({ label, text(turn.status), type(turn.error) == 'string' and text(turn.error)
            or 'No saved patch for this turn.' }, { back(go), { id = 'refresh', label = 'Refresh', run = refresh } })
          return
        end
        local ok, patch = pcall(vim.fn.readfile, turn.patch)
        if not ok then failure('Saved patch unavailable.', go); return end
        if #patch == 0 then paint({ label, 'No changes during this turn.' }, { back(go) }); return end
        patch_reader(child(), '#' .. numbers[turn] .. ' · ' .. stamp(turn), patch, turn)
      end)
    end
    paint(lines,actions,view)
  end
  local function receive(result)
    if not result or type(result.iterations) ~= 'table' or not vim.islist(result.iterations)
      or not vim.iter(result.iterations):all(function(t)
        return type(t) == 'table' and type(t.id) == 'string' and type(t.started_at) == 'number'
          and t.started_at >= 0 and t.started_at < 253402300800000 and valid_files(t.files)
      end) then failure('History unavailable.',close); return end
    data = result
    numbers = {}
    for i, turn in ipairs(data.iterations) do numbers[turn] = #data.iterations+1-i end
    if origin.update_hub then origin.update_hub('turn', result) end
    history(1)
  end
  refresh = function()
    paint({ 'Reading turn history…' }, { back(close), { id = 'refresh', label = 'Refresh', run = refresh } })
    fetch({ 'turn', 'current', '--json' }, receive)
  end
  reader = panel.open({ id = 'review-history', label = 'Turn history', origin = origin, source = origin })
  if not reader then return end
  if initial and initial.version == 1 and initial.worktree == root then receive(initial) else refresh() end
end
return M
