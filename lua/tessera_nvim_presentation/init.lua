-- SPDX-License-Identifier: MIT
-- Extracted from Tessera Neovim presentation.lua, Copyright (c) 2026 naqswell.
-- Changed: API 1 package; standard default links, semantic role outputs,
-- label-first fitting, no border icons or blank marker reservations.
-- See UPSTREAM.md for exact source fingerprints and the independent-review gap.
local text = require("tessera_nvim_presentation._text")
local M = { api_version = 1, native = require("tessera_nvim_presentation.native") }

local links = {
  Surface = "Normal", SurfaceFloat = "NormalFloat", Text = "Normal",
  Muted = "Comment", Heading = "Title", Border = "FloatBorder",
  Action = "Normal", Active = "Visual", Disabled = "Comment",
  Focus = "Underlined", Pressed = "IncSearch", Checked = "Special",
  Busy = "DiagnosticInfo", Info = "DiagnosticInfo", Warning = "DiagnosticWarn",
  Error = "DiagnosticError", Success = "DiagnosticOk",
  DiffAdd = "DiffAdd", DiffDelete = "DiffDelete", DiffChange = "DiffChange",
}
local function tokens()
  for name, link in pairs(links) do
    vim.api.nvim_set_hl(0, "TesseraUI" .. name, { default = true, link = link })
  end
end

function M.setup(...)
  if select("#", ...) ~= 0 then error("setup accepts no arguments", 0) end
  text.runtime()
  if type(vim.api) ~= "table" then
    error("tessera-nvim-presentation missing native API table", 0)
  end
  for _, name in ipairs({ "nvim_set_hl", "nvim_create_augroup", "nvim_create_autocmd" }) do
    if type(vim.api[name]) ~= "function" then
      error("tessera-nvim-presentation missing native API: " .. name, 0)
    end
  end
  tokens()
  local group = vim.api.nvim_create_augroup("TesseraNvimPresentation", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = tokens })
end

local visual_keys = {
  active = true, focused = true, pressed = true, enabled = true, busy = true, checked = true,
}
local function visual(value)
  if value == nil then return {} end
  if type(value) ~= "table" or getmetatable(value) ~= nil then error("invalid_visual", 0) end
  for key, item in pairs(value) do
    if not visual_keys[key] or type(item) ~= "boolean" then error("invalid_visual", 0) end
  end
  return value
end

function M.highlights(value)
  local v = visual(value)
  local roles = { (v.enabled == false or v.busy) and "Disabled" or "Action" }
  if v.active then roles[#roles + 1] = "Active" end
  if v.checked then roles[#roles + 1] = "Checked" end
  if v.busy then roles[#roles + 1] = "Busy" end
  if v.focused then roles[#roles + 1] = "Focus" end
  if v.pressed and v.enabled ~= false and not v.busy then roles[#roles + 1] = "Pressed" end
  return roles
end

function M.fit(label, width_cells)
  text.runtime()
  text.width(width_cells)
  return text.fit(text.label(label, 4096, "text"), width_cells)
end

-- Label first: no blank state slots and no automatic "Loading" text prefix.
-- Optional markers and icons consume only space left by the complete label.
local function decorate(label, cells, v, icon)
  local markers = (v.focused and ">" or "") .. (v.active and "*" or "")
    .. (v.busy and "~" or v.enabled == false and "!" or v.pressed and "v" or "")
    .. (v.checked == nil and "" or v.checked and "[x]" or "[ ]")
  local value = label
  if vim.fn.strdisplaywidth(markers .. value) <= cells then value = markers .. value end
  if icon and #icon > 0 and vim.fn.strdisplaywidth(icon .. " " .. value) <= cells then
    value = icon .. " " .. value
  end
  return text.fit(value, cells)
end

local function borders()
  for _, glyph in ipairs({ "┌", "─", "┐", "│", "└", "┘" }) do
    if vim.fn.strdisplaywidth(glyph) ~= 1 then return { "+", "-", "+", "|", "+", "+" } end
  end
  return { "┌", "─", "┐", "│", "└", "┘" }
end

function M.button(label, width_cells, icon, icon_on_top, align, value)
  text.runtime()
  text.width(width_cells)
  label = text.label(label, 4096, "text")
  if icon ~= nil then icon = text.label(icon, 128, "icon") end
  if icon_on_top ~= nil and type(icon_on_top) ~= "boolean" then error("invalid_icon_on_top", 0) end
  if align ~= nil and align ~= "left" and align ~= "center" then error("invalid_alignment", 0) end
  local v = visual(value)
  -- Legacy icon_on_top remains accepted, as in the corrected host renderer.
  -- Both values render optional icons inline only, never on a border.
  if width_cells < 3 then
    local middle = text.pad(decorate(label, width_cells, v, nil), width_cells)
    return { string.rep(" ", width_cells), middle, string.rep(" ", width_cells) }
  end
  local inner, b = width_cells - 2, borders()
  local middle = decorate(label, inner, v, icon)
  local padding = inner - vim.fn.strdisplaywidth(middle)
  local left = align == "left" and math.min(1, padding) or math.floor(padding / 2)
  return {
    b[1] .. string.rep(b[2], inner) .. b[3],
    b[4] .. string.rep(" ", left) .. middle .. string.rep(" ", padding - left) .. b[4],
    b[5] .. string.rep(b[2], inner) .. b[6],
  }
end

function M.compact(label, width_cells, value)
  text.runtime()
  text.width(width_cells)
  label = text.label(label, 4096, "text")
  local v = visual(value)
  -- Corrected host semantics: drop framing before sacrificing label text.
  local line
  if vim.fn.strdisplaywidth(label) + 2 <= width_cells then
    line = "[" .. decorate(label, width_cells - 2, v) .. "]"
  else
    line = text.fit(label, width_cells)
  end
  return text.pad(line, width_cells)
end

return M
