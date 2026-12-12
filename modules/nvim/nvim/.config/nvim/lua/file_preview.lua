local M = {}
local api = vim.api

function M.pin(buf)
  if M.buf == buf then M.buf = nil; vim.schedule(function() vim.cmd.redrawtabline() end) end
end

function M.current()
  if M.buf and (not api.nvim_buf_is_valid(M.buf) or not vim.bo[M.buf].buflisted or vim.bo[M.buf].modified) then M.buf = nil end
  return M.buf
end

function M.open(path, pinned)
  local old = M.buf
  local buf = vim.fn.bufadd(path)
  local already_open = vim.bo[buf].buflisted and buf ~= old
  -- A preview in another checkout may be its only entry in Switch task.
  if old and old ~= buf and api.nvim_buf_is_valid(old) then
    local function worktree(id)
      local root = vim.fs.root(api.nvim_buf_get_name(id), '.git')
      return root and vim.uv.fs_realpath(root)
    end
    local previous = worktree(old)
    if previous and previous ~= worktree(buf) then
      M.pin(old)
      old = nil
    end
  end
  if old and api.nvim_buf_is_valid(old) and vim.bo[old].modified then M.pin(old) end
  api.nvim_cmd({ cmd = 'edit', args = { path } }, {})
  if old and old ~= buf and api.nvim_buf_is_valid(old) and not vim.bo[old].modified then
    vim.bo[old].buflisted = false
  end
  vim.bo[buf].buflisted = true
  M.buf = not pinned and not already_open and buf or nil
  vim.cmd.redrawtabline()
  return buf
end

function M.setup()
  local group = api.nvim_create_augroup('FilePreview', { clear = true })
  api.nvim_create_autocmd({ 'BufModifiedSet', 'TextChanged', 'TextChangedI', 'BufWritePost' }, { group = group, callback = function(args)
    if vim.bo[args.buf].modified then M.pin(args.buf) end
  end })
end

return M
