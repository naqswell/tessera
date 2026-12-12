-- A snapshot belongs to one Files visit. The tree only reads cached labels.
local M = {}
local api = vim.api
local function valid(path)
  return type(path) == 'string' and path ~= '' and not path:find('%c')
    and path:sub(1, 1) ~= '/' and vim.fs.normalize(path, { expand_env = false }) == path
    and path ~= '..' and path ~= '.' and not path:match('^%.%./')
end

function M.load(state, directory, redraw)
  local root = vim.fs.root(directory, '.git')
  state.badges = nil
  if not root then return end
  root = vim.uv.fs_realpath(root)
  if not root then return end
  local visit = { root = root, sources = {} }
  state.badges = visit
  require('module_registry').file_badges(root, function(id, rows, live)
    if state.badges ~= visit or state.kind ~= 'files' then return end
    local files = {}
    for path, labels in pairs(rows) do
      if valid(path) and type(labels) == 'table' then
        for symbol, item in pairs(labels) do
          if type(symbol) == 'string' and not symbol:find('%c') and vim.fn.strdisplaywidth(symbol) == 1
            and type(item) == 'table' and type(item.label) == 'string' and not item.label:find('%c')
            and type(item.count) == 'number' and item.count > 0 and item.count % 1 == 0 then
            local file = vim.fs.joinpath(root, path)
            local p = file
            while p and (p == root or vim.startswith(p, root .. '/')) do
              local row = files[p] or { path = p, counts = {}, file = p == file }
              local mark = row.counts[symbol] or { count = 0, label = item.label }
              mark.count = mark.count + item.count
              row.counts[symbol], files[p] = mark, row
              if p == root then break end
              p = vim.fs.dirname(p)
            end
          end
        end
      end
    end
    for _, row in pairs(files) do
      local compact, details = {}, {}
      for _, symbol in ipairs(vim.fn.sort(vim.tbl_keys(row.counts))) do
        local mark = row.counts[symbol]
        compact[#compact+1] = symbol .. (mark.count > 99 and '99+' or mark.count)
        details[#details+1] = symbol .. mark.count .. ' ' .. mark.label
      end
      row.badge, row.detail = table.concat(compact, ' '), table.concat(details, ' · ')
    end
    visit.sources[id] = { files = files, live = live }
    redraw()
  end)
end

function M.get(state, path)
  for _, source in pairs(state.badges and state.badges.sources or {}) do
    if source.live() and source.files[path] then return source.files[path] end
  end
end

function M.choose(state, layout, open)
  local visit, win = state.badges, state.win
  local buf = api.nvim_win_get_buf(win)
  local items = {}
  for _, source in pairs(visit.sources) do
    if source.live() then
      for _, row in pairs(source.files) do
        if row.file then items[#items+1] = row end
      end
    end
  end
  table.sort(items, function(a,b) return a.path < b.path end)
  layout.touch_select(items, { prompt = 'Needs attention', return_label = 'Back',
    format_item = function(row) return row.path:sub(#visit.root + 2) end,
    describe_item = function(row) return row.detail end }, function(row)
    if not row or layout.state() ~= state or state.kind ~= 'files' or state.badges ~= visit
      or not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf
      or not M.get(state, row.path) then return end
    local stat = vim.uv.fs_stat(row.path)
    if not stat or stat.type ~= 'file' or vim.uv.fs_realpath(row.path) ~= row.path then
      layout.touch_feedback('File unavailable'); return
    end
    open(row.path, true)
  end)
end
return M
