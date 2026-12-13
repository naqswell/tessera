-- Editor-only reading progress, keyed by the host's scoped file digest.
-- A marker contains no path, source text, recipient or delivery state.
local M = { ns = vim.api.nvim_create_namespace('TesseraReviewViewed') }
local seen, directory = {}, nil
local function digest(key)
  return type(key) == 'string' and #key == 64 and key:match('^%x+$')
end
function M.setup()
  seen = {}
  directory = vim.fs.joinpath(vim.fn.stdpath('state'), 'tessera-review', 'viewed')
  if vim.uv.fs_stat(directory) then
    for name, kind in vim.fs.dir(directory) do
      if kind == 'file' and digest(name) then seen[name] = true end
    end
  end
end
function M.count(index)
  local n = 0
  for _, file in ipairs(index.files) do if seen[file.digest] then n = n + 1 end end
  return n
end
function M.paint(buf, index)
  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  if not index or index.selected then return end
  for _, file in ipairs(index.files) do
    if file.row and seen[file.digest] then
      local aligned = vim.g.tessera_task_navigation == true
      vim.api.nvim_buf_set_extmark(buf, M.ns, file.row - 1, 0, {
        virt_text = { { aligned and '✓' or '✓ ', 'TesseraUIActive' } }, virt_text_pos = aligned and 'eol' or 'inline' })
    end
  end
end
function M.label(index)
  return seen[index.files[index.selected].digest] and '✓ Viewed' or 'Mark viewed'
end
function M.toggle(index)
  local key = index.files[index.selected].digest
  if not directory or not digest(key) then return end
  local file = vim.fs.joinpath(directory, key)
  local ok = pcall(function()
    if seen[key] then
      local removed, _, reason = vim.uv.fs_unlink(file)
      assert(removed or reason == 'ENOENT')
    else
      vim.fn.mkdir(directory, 'p', 448)
      local fd, _, reason = vim.uv.fs_open(file, 'wx', 384)
      if fd then vim.uv.fs_close(fd) else assert(reason == 'EEXIST') end
    end
  end)
  if not ok then vim.notify('Could not save reading progress', vim.log.levels.WARN); return end
  seen[key] = not seen[key] or nil
  require('tessera_review.registration').changed()
  local host = require('tessera_review.host').api()
  if host and host.touch_feedback then host.touch_feedback(('%d/%d viewed'):format(M.count(index), #index.files)) end
end
function M.next(index)
  for offset = 1, #index.files do
    local i = ((index.selected or 0) + offset - 1) % #index.files + 1
    if not seen[index.files[i].digest] then
      if i ~= index.selected then index.open(i); return end
      break
    end
  end
  local host = require('tessera_review.host').api()
  if host and host.touch_feedback then
    host.touch_feedback(M.count(index) == #index.files and 'All files viewed' or 'Only this file remains')
  end
end
return M
