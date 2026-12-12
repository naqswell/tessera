local M = {}
function M.choose(label, invoke)
  label = ({ Back = "← Back", Close = "× Close" })[label] or label
  local content = vim.api.nvim_get_current_win()
  local info = assert(vim.b.tessera_jira_chrome)
  local select = vim.ui.select
  local found
  vim.ui.select = function(items, _, callback)
    for _, item in ipairs(items) do
      if item.label == label then found = true; if invoke then callback(item) end; return end
    end
  end
  vim.api.nvim_set_current_win(info.win)
  for _, item in ipairs(vim.b[info.buf].tessera_jira_controls) do
    if item.id == "actions" then
      vim.api.nvim_win_set_cursor(info.win, { item.row, item.column - 1 })
      vim.fn.maparg("<CR>", "n", false, true).callback()
      break
    end
  end
  vim.ui.select = select
  if vim.api.nvim_win_is_valid(content) then vim.api.nvim_set_current_win(content) end
  return found
end
function M.control(label) assert(M.choose(label, true), "Missing action " .. label) end
function M.has(value)
  local label = value:match("^%[([^%]]+)%]$")
  if label then return M.choose(label, false) == true end
end
return M
