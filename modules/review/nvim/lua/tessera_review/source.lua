-- Source adapters return snapshots, never a mutable host state object.
local M = { roots = {} }
local api = vim.api
local comparison = require('tessera_review.comparison')
local diff_snapshot

function M.setup(adapter) M.adapter = adapter or {}; M.roots = {} end

local function cache_key(snapshot)
  return vim.json.encode({ snapshot.name or api.nvim_buf_get_name(snapshot.buf), snapshot.cwd })
end

function M.live(snapshot) return snapshot ~= nil and comparison.live(snapshot) end

-- Explicit touch invocation only. Resolve the issued file, never the focused buffer.
function M.resolve_file(context, project)
  if context.buftype ~= '' or (context.name == '' and not project) or context.name:match('^%a[%w+.-]*://') then return end
  local dir = context.name == '' and context.cwd or vim.fs.dirname(context.name)
  local result = vim.system({ 'git', '-C', dir, 'rev-parse', '--show-toplevel' },
    { text = true, timeout = 5000 }):wait()
  if result.code ~= 0 then return end
  M.roots[cache_key(context)] = vim.uv.fs_realpath(vim.trim(result.stdout))
end

function M.snapshot(frozen, range)
  -- Context-taking callers already froze domain metadata and native selection.
  -- Never replace that input with whatever is currently focused.
  if frozen then
    if not M.live(frozen) then return nil, 'Comparison lease expired' end
    if frozen.comparison then
      local selected, err = comparison.range(frozen.range)
      if not selected then return nil, err end
      local certified
      certified, err = comparison.certify(frozen, frozen, selected, M.adapter)
      if not certified then return nil, err end
    end
    return vim.deepcopy(frozen)
  end
  local snapshot = {
    tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(),
    buf = api.nvim_get_current_buf(), cwd = vim.fn.getcwd(),
  }
  if vim.w[snapshot.win].tessera_panel_role == 'chrome' then
    local content = vim.w[snapshot.win].tessera_panel_content_win
    if type(content) ~= 'number' or not api.nvim_win_is_valid(content) then
      return nil, 'Chrome has no live explicit content association'
    end
    snapshot.win, snapshot.buf, snapshot.tab = content, api.nvim_win_get_buf(content), api.nvim_win_get_tabpage(content)
    snapshot.cwd = vim.fn.getcwd(api.nvim_win_get_number(content), api.nvim_tabpage_get_number(snapshot.tab))
  end
  snapshot.cursor = api.nvim_win_get_cursor(snapshot.win)
  local selected, range_error = comparison.range(range or { snapshot.cursor[1], snapshot.cursor[1] })
  if not selected then return nil, range_error end
  if M.adapter and M.adapter.snapshot then
    local supplied, err = comparison.call(M.adapter.snapshot, range and vim.deepcopy(selected) or nil)
    if err then return nil, err end
    if supplied then
      supplied, err = comparison.certify(supplied, snapshot, selected, M.adapter)
      if not supplied then return nil, err end
      snapshot = vim.tbl_extend('force', snapshot, supplied)
      snapshot.range = selected
      snapshot.identity = function() return M.live(snapshot) end
      return snapshot
    end
  end
  local from_panel = false
  for reader in pairs(require('tessera_review.panel').readers) do
    if reader:valid() and (reader.buf == snapshot.buf or reader.chrome_buf == snapshot.buf) then
      if not reader.source or not reader.source.root then return nil, 'Panel source is unavailable' end
      snapshot.root = reader.source.root
      snapshot.revisions = vim.deepcopy(reader.source.revisions)
      snapshot.browser_error = 'This reader is not a browser comparison; choose a comparison explicitly'
      from_panel = true
      if reader.chrome_buf == snapshot.buf then snapshot.win, snapshot.buf = reader.win, reader.buf end
      break
    end
  end
  if not from_panel then
    local diff, error = diff_snapshot(snapshot)
    if error then return nil, error end
    if diff then snapshot = vim.tbl_extend('force', snapshot, diff) end
  end
  if not snapshot.root then
    local name = api.nvim_buf_get_name(snapshot.buf)
    if vim.bo[snapshot.buf].buftype ~= '' or name:match('^%a[%w+.-]*://') then
      return nil, 'Unsupported source surface; no worktree or comparison was inferred'
    end
    local directory = vim.bo[snapshot.buf].buftype == '' and name ~= ''
      and vim.fs.dirname(name) or snapshot.cwd
    local ok, result = pcall(function()
      return vim.system({ 'git', '-C', directory, 'rev-parse', '--show-toplevel' },
        { text = true, timeout = 5000 }):wait()
    end)
    if not ok then return nil, 'Cannot resolve source worktree: ' .. tostring(result) end
    if result.code ~= 0 then return nil, 'No Git worktree for this source' end
    snapshot.root = vim.trim(result.stdout)
  end
  snapshot.root = vim.uv.fs_realpath(snapshot.root) or snapshot.root
  M.roots[cache_key(snapshot)] = snapshot.root
  if not snapshot.browser_error then snapshot.revisions = vim.deepcopy(snapshot.revisions or { 'working' }) end
  if snapshot.diff_context then snapshot.diff_context.root = snapshot.root end
  snapshot.cursor = api.nvim_win_get_cursor(snapshot.win)
  snapshot.identity = M.identity()
  return snapshot
end

diff_snapshot = function(snapshot, cached)
  local name = api.nvim_buf_get_name(snapshot.buf)
  local special = name:match('^diffview://') or vim.bo[snapshot.buf].filetype:match('^Diffview')
  local lib = package.loaded['diffview.lib']
  local ok = lib ~= nil
  if not ok and not cached then ok, lib = pcall(require, 'diffview.lib') end
  if not ok then
    if special then return nil, 'Diffview source is unavailable; no comparison was inferred' end
    return
  end
  local view
  if snapshot.tab and type(lib.tabpage_to_view) == 'function' then
    view = lib.tabpage_to_view(snapshot.tab)
  elseif not snapshot.tab or snapshot.tab == api.nvim_get_current_tabpage() then
    view = lib.get_current_view()
  end
  if not view then
    if special then return nil, 'Diffview source is unavailable; no comparison was inferred' end
    return
  end
  local own, symbol
  for _, side in ipairs({ 'a', 'b', 'c', 'd' }) do
    local win = view.cur_layout and view.cur_layout[side]
    if win and win.file and win.file.bufnr == snapshot.buf then own, symbol = win.file, side end
  end
  if not own and not special then return end -- A normal file beside a Diffview.
  if not own and name:match('^diffview://')
    and not vim.bo[snapshot.buf].filetype:match('^Diffview') then
    return nil, 'This scratch buffer is not a current Diffview source'
  end
  local root = view.adapter and view.adapter.ctx and view.adapter.ctx.toplevel
  if type(root) ~= 'string' or root == '' then return nil, 'Diffview source worktree is unavailable' end
  local rev = package.loaded['diffview.vcs.rev']
  if not rev and not cached then rev = require('diffview.vcs.rev') end
  if not rev then return nil, 'Diffview revision metadata is not cached' end
  local types = rev.RevType
  local function revision(rev)
    if not rev then return end
    if rev.type == types.LOCAL then return { source = 'working' } end
    if rev.type == types.STAGE and (not rev.stage or rev.stage == 0) then
      return { source = 'index', stage = 0 }
    end
    if rev.type == types.COMMIT and type(rev.commit) == 'string' and rev.commit ~= '' then
      return { source = 'commit', commit = rev.commit }
    end
  end
  local layout = view.cur_layout or {}
  local a = layout.a and layout.a.file and layout.a.file.rev
  local b = layout.b and layout.b.file and layout.b.file.rev
  local left, right = revision(view.left or a), revision(view.right or b)
  local captured = { root = root }
  if left and right and left.source == 'commit' and right.source == 'commit' then
    captured.revisions = { right.commit, left.commit }
  elseif left and right and left.source == 'index' and right.source == 'working' then
    captured.revisions = { 'working' }
  elseif left and right and left.source == 'commit' and right.source == 'index'
    and (view.left or a).track_head == true then
    captured.revisions = { 'staged' }
  else captured.browser_error = 'This Diffview comparison is unsupported for browser review; choose an exact comparison explicitly' end
  if own and (symbol == 'a' or symbol == 'b') and revision(own.rev) and revision(b) then
    left, right = revision(a), revision(b)
    captured.diff_context = {
      root = root, path = own.path, side = symbol == 'a' and 'old' or 'new',
      revision = { kind = right.source == 'working' and 'working'
        or right.source == 'index' and 'staged' or 'compare',
        label = snapshot.title or 'Compared changes', left = left, right = right },
    }
  else captured.anchor_error = 'Place the cursor on a supported two-way diff side' end
  return captured
end

-- Compare presentation identity without a subprocess. Buffer/worktree/comparison
-- switches invalidate a delayed picker even if they occur in the same tab.
function M.diff_matches(origin)
  local current = diff_snapshot(origin, true)
  return current ~= nil and not current.browser_error
    and (vim.uv.fs_realpath(current.root) or current.root) == origin.root
    and vim.deep_equal(current.revisions, origin.revisions)
end

function M.identity()
  local buf = api.nvim_get_current_buf()
  local diff, error = diff_snapshot({ buf = buf })
  return vim.json.encode({
    tab = api.nvim_get_current_tabpage(), win = api.nvim_get_current_win(), buf = buf,
    name = api.nvim_buf_get_name(buf), cwd = vim.fn.getcwd(),
    root = diff and diff.root,
    revisions = diff and diff.revisions,
    unsupported = error or diff and diff.browser_error,
  })
end
function M.matches(identity)
  if type(identity) == 'function' then
    local ok, valid = pcall(identity)
    return ok and valid == true
  end
  return identity == M.identity()
end

-- Called only after the host validates the original issued context object.
-- No Git/project lookup, process, lazy plugin import or current-source capture.
function M.cached(context)
  local snapshot = {
    tab = context.tab, win = context.win, buf = context.buf, cwd = context.cwd,
    name = context.name, filetype = context.filetype, buftype = context.buftype,
    changedtick = context.changedtick, cursor = { context.cursor[1], context.cursor[2] },
  }
  if context.selection then
    local selection = context.selection
    snapshot.selection = { kind = selection.kind, exclusive = selection.exclusive,
      anchor = { selection.anchor[1], selection.anchor[2] },
      cursor = { selection.cursor[1], selection.cursor[2] } }
    snapshot.range = { math.min(selection.anchor[1], selection.cursor[1]),
      math.max(selection.anchor[1], selection.cursor[1]) }
  else snapshot.range = { context.cursor[1], context.cursor[1] } end
  if M.adapter and M.adapter.cached_snapshot then
    local value, error = comparison.call(M.adapter.cached_snapshot, context)
    if error then return nil, error end
    if value then
      value, error = comparison.certify(value, snapshot, snapshot.range, M.adapter)
      if not value then return nil, error end
      snapshot = vim.tbl_extend('force', snapshot, value)
      snapshot.identity = function() return M.live(snapshot) end
      return snapshot
    end
  end
  local retained
  for reader in pairs(require('tessera_review.panel').readers) do
    if reader:valid() and reader.win == snapshot.win and reader.buf == snapshot.buf then
      retained = reader.source
      if not retained or not retained.root then return nil, 'Reader source binding is unavailable' end
      snapshot.root, snapshot.revisions = retained.root, vim.deepcopy(retained.revisions)
      snapshot.browser_error = 'This reader is not a browser comparison; choose a comparison explicitly'
      if reader.saved_turn then
        if reader.patch_tick ~= api.nvim_buf_get_changedtick(reader.buf) then snapshot.anchor_error = 'Saved patch changed' end
      elseif reader.kind ~= 'review-last-turn' then snapshot.anchor_error = 'Choose a code source to add a note'
      else
        local info = require('tessera_review.last_turn').patch_info()
        if not info or type(info.patch) ~= 'string' then snapshot.anchor_error = 'No saved Last Turn patch is available' end
      end
      break
    end
  end
  if not retained then
    local diff, error = diff_snapshot(snapshot, true)
    if error then return nil, error end
    if diff then snapshot = vim.tbl_extend('force', snapshot, diff) end
  end
  if not snapshot.root then
    if snapshot.buftype ~= '' or snapshot.name:match('^%a[%w+.-]*://') then
      return nil, 'Unsupported source surface'
    end
    snapshot.root = M.roots[cache_key(snapshot)]
    if not snapshot.root then return nil, 'Worktree not cached; run :ReviewCapabilities from this source', 'cold_file' end
  end
  if not snapshot.browser_error then snapshot.revisions = vim.deepcopy(snapshot.revisions or { 'working' }) end
  if snapshot.diff_context then snapshot.diff_context.root = snapshot.root end
  if not retained and not snapshot.diff_context then
    if snapshot.name == '' then snapshot.anchor_error = 'Open a saved file to add a note'
    elseif vim.bo[snapshot.buf].modified then snapshot.anchor_error = 'Save the file before adding a note' end
  end
  return snapshot
end

function M.binding(snapshot)
  return vim.json.encode({ root = snapshot.root, revisions = snapshot.revisions,
    diff_context = snapshot.diff_context, browser_error = snapshot.browser_error,
    anchor_error = snapshot.anchor_error, comparison = snapshot.comparison })
end

function M.anchor(snapshot, range)
  if snapshot.comparison then
    local selected, err = comparison.range(range or snapshot.range)
    if not selected then return nil, err end
    local certified
    certified, err = comparison.certify(snapshot, snapshot, selected, M.adapter)
    if not certified then return nil, err end
    return comparison.anchor(snapshot, selected, M.adapter and M.adapter.anchor)
  end
  if M.adapter and M.adapter.anchor then
    local context, err = comparison.call(M.adapter.anchor, vim.deepcopy(snapshot), vim.deepcopy(range))
    if context or err then return context and vim.deepcopy(context), err end
  end
  local turn = require('tessera_review.last_turn')
  local context, err = turn.anchor(snapshot, range)
  if context or err then return context, err end
  if snapshot.anchor_error then return nil, snapshot.anchor_error end
  context = vim.deepcopy(snapshot.diff_context)
  if not context then
    local name = api.nvim_buf_get_name(snapshot.buf)
    if vim.bo[snapshot.buf].buftype ~= '' or name == '' then return nil, 'Open a file or saved diff first' end
    if vim.bo[snapshot.buf].modified then return nil, 'Save the file before adding a note' end
    local path = vim.fs.relpath(snapshot.root, name)
    if not path or path:match('^%.%.') then return nil, 'File is outside the source worktree' end
    context = { root = snapshot.root, path = path, side = 'new',
      revision = { kind = 'file', label = 'Working tree', right = { source = 'working' } } }
  end
  local first, last = snapshot.cursor[1], snapshot.cursor[1]
  if range then first, last = math.min(unpack(range)), math.max(unpack(range)) end
  local count = api.nvim_buf_line_count(snapshot.buf)
  first, last = math.max(1, math.min(first, count)), math.max(1, math.min(last, count))
  context.line_start, context.line_end = first, last
  context.excerpt = table.concat(api.nvim_buf_get_lines(snapshot.buf, first - 1, last, false), '\n')
  return vim.deepcopy(context)
end

function M.patch(snapshot)
  local frozen, err = M.snapshot(snapshot)
  if not frozen then return nil, err end
  return comparison.patch(frozen, M.adapter)
end
return M
