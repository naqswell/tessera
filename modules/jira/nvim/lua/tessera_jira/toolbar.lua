local M = {}

function M.mode(win, width)
  local host = rawget(_G, "AgentLayout")
  if type(host) == "table" and type(host.native_panel_mobile) == "function" then
    local ok, mobile = pcall(vim.api.nvim_win_call, win, host.native_panel_mobile)
    if ok and type(mobile) == "boolean" then return mobile and "mobile" or "desktop" end
  end
  local value = vim.env.NVIM_UI
  if value == "mobile" or value == "desktop" then return value end
  return width <= 60 and "mobile" or "desktop"
end

function M.hit(item, row, col)
  for _, span in ipairs(item.spans or {}) do
    if row == span.row and col >= span.first and col <= span.last then return true end
  end
  return false
end

local function shared(controls, width, mode, kit, interaction)
  local lines, marks = {}, {}
  local available = math.max(0, math.min(4096, width - 2))
  if #controls == 0 then return lines, marks end
  local minimum = 1
  for _, item in ipairs(controls) do minimum = math.max(minimum, vim.fn.strdisplaywidth(item.label) + 2) end
  local columns = math.min(#controls, 3, math.max(1, math.floor((available + 1) / (minimum + 1))))
  if controls[1].width then columns = #controls end
  local equal = math.max(0, math.floor((available - (columns - 1)) / columns))
  local height = mode == "mobile" and 3 or 1
  for index, item in ipairs(controls) do
    local cells = item.width or equal
    local column = (index - 1) % columns
    local start = math.floor((index - 1) / columns) * height + 1
    local visual = { enabled = item.enabled ~= false, busy = item.busy == true,
      active = item.id == "panel", focused = interaction.focus == item.id,
      pressed = interaction.press == item.id }
    if item.checked ~= nil then visual.checked = item.checked
    elseif item.hint == "expanded" or item.hint == "collapsed" then visual.checked = item.hint == "expanded" end
    local parts = mode == "mobile" and kit.button(item.label, cells, nil, false, "center", visual)
      or { kit.compact(item.label, cells, visual) }
    item.spans = {}
    for offset, part in ipairs(parts) do
      local row = start + offset - 1
      local prefix = item.width and (lines[row] or "") or (column == 0 and " " or lines[row] .. " ")
      local first_cell = vim.fn.strdisplaywidth(prefix) + 1
      lines[row] = prefix .. part
      local span = { row = row, first = #prefix + 1, last = #lines[row],
        first_cell = first_cell, last_cell = first_cell + cells - 1 }
      item.spans[#item.spans + 1] = span
      marks[#marks + 1] = { row, span.first_cell, span.last_cell, "Border", cells = true }
      for _, role in ipairs(kit.highlights(visual)) do
        marks[#marks + 1] = { row, span.first_cell, span.last_cell, role, cells = true }
      end
      if offset == (height == 3 and 2 or 1) then
        item.row, item.first, item.last = row, span.first, span.last
      end
    end
  end
  return lines, marks
end

function M.draw(controls, width, mode, kit, interaction)
  if kit then return shared(controls, width, mode, kit, interaction or {}) end
  local lines, marks = {}, {}
  local function mark(row, first, last, group)
    marks[#marks + 1] = { row, first, last, group }
  end
  local nav = controls[1] and controls[1].width
  if mode == "desktop" and not nav then
    local row
    for _, item in ipairs(controls) do
      local label = "[" .. item.label .. "]"
      local hint = item.enabled == false and "unavailable" or item.hint
      local displayed = label .. (hint and " " .. hint or "")
      if not row or vim.fn.strdisplaywidth(lines[row] .. " " .. displayed) > width - 2 then
        lines[#lines + 1] = "  " .. displayed
        row, item.first = #lines, 3
      else
        item.first = #lines[row] + 2
        lines[row] = lines[row] .. " " .. displayed
      end
      item.row, item.last = row, item.first + #label - 1
      item.spans = { { row = row, first = item.first, last = item.last } }
      mark(row, item.first - 1, item.last, item.enabled == false and "Disabled" or "Button")
      if hint then mark(row, item.last + 1, #lines[row], "Muted") end
    end
    return lines, marks
  end

  local available, minimum = math.max(1, width - 2), 10
  for _, item in ipairs(controls) do minimum = math.max(minimum, vim.fn.strdisplaywidth(item.label) + 2) end
  local columns = math.min(3, math.max(1, math.floor((available + 1) / (minimum + 1))))
  local tile_width = math.floor((available - (columns - 1)) / columns)
  if nav then columns = #controls end
  local box = { "┌", "┐", "│", "└", "┘", "─" }
  if vim.fn.strdisplaywidth(box[1]) ~= 1 or vim.fn.strdisplaywidth(box[6]) ~= 1 then
    box = { "+", "+", "|", "+", "+", "-" }
  end
  for index, item in ipairs(controls) do
    local inner = math.max(0, (item.width or tile_width) - 2)
    local column = (index - 1) % columns
    local start = math.floor((index - 1) / columns) * 3 + 1
    local badge = item.enabled == false and " off "
      or item.hint == "active" and " active "
      or item.hint == "expanded" and " open "
      or item.hint == "collapsed" and " closed " or ""
    local space = math.max(0, inner - vim.fn.strdisplaywidth(badge))
    local top = string.rep(box[6], math.floor(space / 2)) .. badge
      .. string.rep(box[6], math.ceil(space / 2))
    local label = item.label
    while vim.fn.strdisplaywidth(label) > inner do label = vim.fn.strcharpart(label, 0, vim.fn.strchars(label) - 1) end
    local padding = inner - vim.fn.strdisplaywidth(label)
    local left, right = math.floor(padding / 2), math.ceil(padding / 2)
    local parts = {
      box[1] .. top .. box[2],
      box[3] .. string.rep(" ", left) .. label .. string.rep(" ", right) .. box[3],
      box[4] .. string.rep(box[6], inner) .. box[5],
    }
    if mode == "desktop" then parts = { "[" .. string.rep(" ", left) .. label .. string.rep(" ", right) .. "]" } end
    item.spans = {}
    for offset, part in ipairs(parts) do
      local row = start + offset - 1
      local prefix = nav and (lines[row] or "") or (column == 0 and " " or lines[row] .. " ")
      local first = #prefix + 1
      lines[row] = prefix .. part
      item.spans[#item.spans + 1] = { row = row, first = first, last = #lines[row] }
      mark(row, first - 1, #lines[row], item.enabled == false and "Disabled" or "MobileBorder")
      if offset == 2 or mode == "desktop" then
        item.row, item.first = row, first + (mode == "desktop" and 1 or #box[3]) + left
        item.last = item.first + #label - 1
        mark(row, item.first - 1, item.last, item.enabled == false and "Disabled" or "MobileButton")
      end
    end
  end
  return lines, marks
end

return M
