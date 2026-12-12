-- SPDX-License-Identifier: MIT
-- Derived from Tessera Neovim presentation.lua, Copyright (c) 2026 naqswell.
-- Changed: explicit native namespace, validated read-only virtual-cell overlap,
-- complete cluster byte bounds, no virtcol2col out-of-range tail fallback.
local text = require("tessera_nvim_presentation._text")
local M = {}

local function positive(value)
  return type(value) == "number" and value > 0 and value <= 2147483647 and value % 1 == 0
end

-- Cells are logical buffer-line virtual columns, not screen x coordinates.
-- There is no implicit current-window fallback. Unsupported/invalid spans empty.
function M.byte_span(win, row1, first_cell1, last_cell1)
  if not positive(win) or not positive(row1) or not positive(first_cell1)
    or not positive(last_cell1) or last_cell1 < first_cell1
  then return 0, 0 end
  local ok, first, last = pcall(function()
    if not vim.api.nvim_win_is_valid(win) then return 0, 0 end
    -- Concealed text has no unambiguous buffer-virtual-column paint mapping.
    if vim.api.nvim_get_option_value("conceallevel", { win = win }) ~= 0 then return 0, 0 end
    local buf = vim.api.nvim_win_get_buf(win)
    if row1 > vim.api.nvim_buf_line_count(buf) then return 0, 0 end
    local line = vim.api.nvim_buf_get_lines(buf, row1 - 1, row1, true)[1]
    if not line or #line == 0 or #line > 65536 or not text.valid_utf8(line) then return 0, 0 end
    local byte, start_byte, end_byte = 0, nil, nil
    for _, cluster in ipairs(text.clusters(line)) do
      local start_cells = vim.fn.virtcol({ row1, byte + 1 }, true, win)
      local end_cells = vim.fn.virtcol({ row1, byte + #cluster }, true, win)
      if type(start_cells) ~= "table" or type(end_cells) ~= "table"
        or start_cells[1] <= 0 or end_cells[2] < start_cells[1]
      then return 0, 0 end
      if end_cells[2] >= first_cell1 and start_cells[1] <= last_cell1 then
        start_byte = start_byte or byte
        end_byte = byte + #cluster
      end
      byte = byte + #cluster
    end
    if not start_byte then return 0, 0 end
    return start_byte, end_byte
  end)
  if not ok then return 0, 0 end
  return first, last
end

return M
