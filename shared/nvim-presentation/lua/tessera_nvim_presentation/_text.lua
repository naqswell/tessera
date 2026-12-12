-- SPDX-License-Identifier: MIT
-- Adapted from Tessera Neovim presentation.lua, Copyright (c) 2026 naqswell.
-- Changed: bounded validation, raw/native cluster reuse, narrow-width fallback.
-- Exact working-source provenance and changes are recorded in UPSTREAM.md.
local M = {}

function M.runtime()
  if type(vim) ~= "table" or type(vim.fn) ~= "table"
    or type(vim.fn.has) ~= "function" or vim.fn.has("nvim-0.10") ~= 1
  then error("tessera-nvim-presentation requires Neovim 0.10 or newer", 0) end
  for _, name in ipairs({ "strchars", "strcharpart", "char2nr", "strdisplaywidth" }) do
    if type(vim.fn[name]) ~= "function" then
      error("tessera-nvim-presentation missing native text function: " .. name, 0)
    end
  end
end

function M.width(cells)
  if type(cells) ~= "number" or cells ~= cells or cells < 0
    or cells > 4096 or cells % 1 ~= 0
  then error("invalid_width_cells: expected integer 0..4096", 0) end
end

-- Validate UTF-8 before asking native display functions to group characters.
-- This is byte validation, not a replacement Unicode segmentation engine.
local function utf8(text)
  local i = 1
  while i <= #text do
    local b = text:byte(i)
    local count
    if b < 0x80 then count = 1
    elseif b >= 0xc2 and b <= 0xdf then count = 2
    elseif b >= 0xe0 and b <= 0xef then count = 3
    elseif b >= 0xf0 and b <= 0xf4 then count = 4
    else return false end
    if i + count - 1 > #text then return false end
    for j = i + 1, i + count - 1 do
      local c = text:byte(j)
      if c < 0x80 or c > 0xbf then return false end
    end
    local second = text:byte(i + 1)
    if (b == 0xe0 and second < 0xa0) or (b == 0xed and second >= 0xa0)
      or (b == 0xf0 and second < 0x90) or (b == 0xf4 and second >= 0x90)
    then return false end
    i = i + count
  end
  return true
end
M.valid_utf8 = utf8

function M.label(text, limit, name)
  if type(text) ~= "string" or #text > limit or not utf8(text) then
    error("invalid_" .. name .. ": expected bounded UTF-8 string", 0)
  end
  text = text:gsub("[%z\1-\31\127]", " ")
  -- A leading composing mark/modifier must not consume a padding/border cell.
  -- Give it a visible text anchor rather than letting it attach to the frame.
  if vim.fn.strdisplaywidth(" " .. text) < 1 + vim.fn.strdisplaywidth(text) then
    text = "◌" .. text
  end
  return text
end

-- Native composing-character groups plus joined emoji/modifiers/flag pairs.
-- Preserve complete groups when clipping and when returning native byte spans.
function M.clusters(text)
  local result, joined, regional = {}, false, false
  for i = 0, vim.fn.strchars(text, true) - 1 do
    local part = vim.fn.strcharpart(text, i, 1, true)
    local code = vim.fn.char2nr(part)
    local flag = code >= 0x1f1e6 and code <= 0x1f1ff
    if #result > 0 and (joined or code == 0x200d or code == 0xfe0f or code == 0xfe0e
      or (code >= 0x1f3fb and code <= 0x1f3ff) or (flag and regional)) then
      result[#result] = result[#result] .. part
    else result[#result + 1] = part end
    joined, regional = code == 0x200d, flag and not regional
  end
  return result
end

function M.fit(text, cells)
  if cells == 0 then return "" end
  if vim.fn.strdisplaywidth(text) <= cells then return text end
  local suffix = vim.fn.strdisplaywidth("…") <= cells and "…" or "."
  local out = ""
  for _, part in ipairs(M.clusters(text)) do
    if vim.fn.strdisplaywidth(out .. part .. suffix) > cells then break end
    out = out .. part
  end
  return out .. suffix
end

function M.pad(text, cells)
  return text .. string.rep(" ", cells - vim.fn.strdisplaywidth(text))
end

return M
