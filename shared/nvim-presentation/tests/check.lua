-- SPDX-License-Identifier: MIT
-- Package regression fixtures. No host config, provider, Store or Snacks load.
local api = vim.api
local total = 0
local function same(actual, expected)
  assert(vim.deep_equal(actual, expected), "expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual))
end
local function test(name, run)
  run()
  total = total + 1
  print("ok " .. total .. " - " .. name)
end
local function rejected(pattern, callback)
  local ok, err = pcall(callback)
  assert(not ok and tostring(err):find(pattern, 1, true), tostring(err))
end

local function run()
  package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
  local before_hl = api.nvim_get_hl(0, {})
  local before_autocmds = api.nvim_get_autocmds({})
  local before_buffers, before_windows = api.nvim_list_bufs(), api.nvim_list_wins()
  local before_options = { vim.o.termguicolors, vim.o.background, vim.o.ambiwidth }
  local kit = require("tessera_nvim_presentation")
  test("require has no native setup, resources or option side effects", function()
    same(api.nvim_get_hl(0, {}), before_hl)
    same(api.nvim_get_autocmds({}), before_autocmds)
    same(api.nvim_list_bufs(), before_buffers); same(api.nvim_list_wins(), before_windows)
    same({ vim.o.termguicolors, vim.o.background, vim.o.ambiwidth }, before_options)
    same(kit.api_version, 1)
    assert(kit.tokens == nil and kit.byte_span == nil)
  end)

  test("setup idempotent, consumer order independent, theme defaults and overrides", function()
    local original_options = { vim.o.termguicolors, vim.o.background }
    for _, order in ipairs({ { "host", "standalone" }, { "standalone", "host" } }) do
      local local_maps = {
        host = { Action = "HostAction" }, standalone = { Action = "StandaloneAction" },
      }
      for _, consumer in ipairs(order) do
        kit.setup()
        same(kit.highlights({}), { "Action" })
        same(local_maps[consumer].Action, consumer == "host" and "HostAction" or "StandaloneAction")
        same(api.nvim_get_hl(0, { name = "TesseraUIAction", link = true }).link, "Normal")
      end
    end
    same(#api.nvim_get_autocmds({ group = "TesseraNvimPresentation" }), 1)
    api.nvim_set_hl(0, "TesseraUIAction", { fg = 0x123456, bold = true })
    for _, background in ipairs({ "light", "dark" }) do
      vim.o.background = background
      api.nvim_exec_autocmds("ColorScheme", { pattern = "test-fixture" })
      kit.setup()
      same(api.nvim_get_hl(0, { name = "TesseraUIAction", link = false }).fg, 0x123456)
    end
    package.loaded.tessera_nvim_presentation = nil
    kit = require("tessera_nvim_presentation")
    kit.setup()
    same(#api.nvim_get_autocmds({ group = "TesseraNvimPresentation" }), 1)
    same(api.nvim_get_hl(0, { name = "TesseraUIAction", link = false }).fg, 0x123456)
    same(api.nvim_get_hl(0, { name = "TesseraUIFocus", link = true }).link, "Underlined")
    same(api.nvim_get_hl(0, { name = "TesseraUIActive", link = true }).link, "Visual")
    same(api.nvim_get_hl(0, { name = "TesseraUIPressed", link = true }).link, "IncSearch")
    vim.o.background = original_options[2]
    same(vim.o.termguicolors, original_options[1])
    rejected("setup accepts no arguments", function() kit.setup({ roles = {} }) end)
    rejected("setup accepts no arguments", function() kit.setup(nil) end)
  end)

  test("ordered semantic roles, disabled/busy precedence and no mutable role map", function()
    same(kit.highlights(), { "Action" })
    same(kit.highlights({ active = true, checked = true, focused = true, pressed = true }),
      { "Action", "Active", "Checked", "Focus", "Pressed" })
    same(kit.highlights({ enabled = false, focused = true, pressed = true }), { "Disabled", "Focus" })
    same(kit.highlights({ busy = true, focused = true, pressed = true }), { "Disabled", "Busy", "Focus" })
    local result = kit.highlights({ active = true }); result[1] = "ForeignRole"
    same(kit.highlights({ active = true }), { "Action", "Active" })
  end)

  test("bounded plain input validation", function()
    for _, width in ipairs({ -1, 0.5, math.huge, 0 / 0, 4097, "3" }) do
      rejected("invalid_width_cells", function() kit.fit("x", width) end)
      rejected("invalid_width_cells", function() kit.button("x", width) end)
      rejected("invalid_width_cells", function() kit.compact("x", width) end)
    end
    for _, value in ipairs({ {}, string.char(0xc0, 0x80), string.char(0xed, 0xa0, 0x80), string.rep("x", 4097) }) do
      rejected("invalid_text", function() kit.fit(value, 5) end)
    end
    rejected("invalid_icon", function() kit.button("x", 5, string.rep("x", 129)) end)
    rejected("invalid_icon_on_top", function() kit.button("x", 5, nil, 1) end)
    rejected("invalid_alignment", function() kit.button("x", 5, nil, nil, "right") end)
    for _, value in ipairs({ { focused = 1 }, { callback = function() end }, { handle = {} }, setmetatable({}, {}) }) do
      rejected("invalid_visual", function() kit.highlights(value) end)
      rejected("invalid_visual", function() kit.compact("x", 5, value) end)
    end
  end)

  local samples = {
    { "Files", { "", "F", "Fi", "Fil", "File", "Files" } },
    { "A界é🙂Z", { "", "A", "A界", "A界é", "A界é🙂", "A界é🙂Z" } },
    { "👩‍💻X", { "", "👩‍💻", "👩‍💻X" } },
    { "👍🏽Y", { "", "👍🏽", "👍🏽Y" } },
    { "🇺🇦Z", { "", "🇺🇦", "🇺🇦Z" } },
    { "1️⃣Z", { "", "1️⃣", "1️⃣Z" } },
  }
  test("all narrow widths fit complete combining/CJK/emoji clusters in both ambiwidth modes", function()
    local original = vim.o.ambiwidth
    for _, mode in ipairs({ "single", "double" }) do
      vim.o.ambiwidth = mode
      for _, sample in ipairs(samples) do
        for width = 0, 32 do
          local value = kit.fit(sample[1], width)
          assert(vim.fn.strdisplaywidth(value) <= width)
          if width == 0 then same(value, "")
          elseif value ~= sample[1] then
            local suffix = vim.fn.strdisplaywidth("…") <= width and "…" or "."
            same(value:sub(-#suffix), suffix)
            local prefix = value:sub(1, #value - #suffix)
            assert(vim.tbl_contains(sample[2], prefix), "split cluster: " .. value)
          end
          for _, visual in ipairs({ {}, { active = true, focused = true, pressed = true, checked = true }, { busy = true } }) do
            local rows = kit.button(sample[1], width, "⚙", false, "left", visual)
            same(#rows, 3)
            for _, row in ipairs(rows) do same(vim.fn.strdisplaywidth(row), width) end
            same(vim.fn.strdisplaywidth(kit.compact(sample[1], width, visual)), width)
          end
        end
      end
    end
    vim.o.ambiwidth = original
    same(kit.fit("A\tB\nC\rD\0E", 20), "A B C D E")
    same(#kit.fit(string.rep("a", 4096), 4096), 4096)
    for _, row in ipairs(kit.button("界", 4096)) do same(vim.fn.strdisplaywidth(row), 4096) end
    same(vim.fn.strdisplaywidth(kit.compact("界", 4096)), 4096)
  end)

  test("text-first narrow navigation, no blank markers or double Loading", function()
    for _, visual in ipairs({ {}, { active = true }, { focused = true }, { busy = true }, { enabled = false }, { checked = true } }) do
      same(kit.compact("Files", 5, visual), "Files")
      same(kit.compact("Files", 6, visual), "Files ")
      same(kit.compact("Files", 7, visual), "[Files]")
      same(kit.compact("Jira", 6, visual), "[Jira]")
      same(kit.compact("More", 6, visual), "[More]")
    end
    local fixture = kit.compact("Files", 7, {}) .. " " .. kit.compact("Jira", 6, { active = true })
      .. kit.compact("More", 6, {})
    same(fixture, "[Files] [Jira][More]")
    same(vim.fn.strdisplaywidth(fixture), 20)
    local review = kit.compact("Files", 5) .. " " .. kit.compact("Review", 8, { active = true })
      .. kit.compact("More", 6)
    same(review, "Files [Review][More]")
    same(vim.fn.strdisplaywidth(review), 20)
    local busy = kit.compact("Loading items", 30, { busy = true })
    same(select(2, busy:gsub("Loading", "")), 1)
    assert(kit.compact("Files", 10, { active = true }):find("*Files", 1, true))
    assert(kit.compact("Files", 10, { focused = true }):find(">Files", 1, true))
  end)

  test("leading composing marks cannot steal frame/padding cells", function()
    local original = vim.o.ambiwidth
    for _, mode in ipairs({ "single", "double" }) do
      vim.o.ambiwidth = mode
      for _, label in ipairs({ "́A", "️A", "🏽A", "́" }) do
        assert(kit.fit(label, 20):sub(1, #"◌") == "◌")
        for width = 0, 20 do
          assert(vim.fn.strdisplaywidth(kit.fit(label, width)) <= width)
          same(vim.fn.strdisplaywidth(kit.compact(label, width, { focused = true })), width)
          for _, align in ipairs({ "left", "center" }) do
            for _, row in ipairs(kit.button(label, width, "́", false, align, { active = true })) do
              same(vim.fn.strdisplaywidth(row), width)
            end
          end
        end
      end
    end
    vim.o.ambiwidth = original
  end)

  test("icons never on borders and never replace text", function()
    for _, top in ipairs({ false, true }) do
      for width = 0, 24 do
        local rows = kit.button("Files", width, "⚙", top, "center", { active = true })
        assert(not rows[1]:find("⚙", 1, true) and not rows[3]:find("⚙", 1, true))
        if width >= 7 then assert(rows[2]:find("Files", 1, true)) end
        same(rows, kit.button("Files", width, "⚙", false, "center", { active = true }))
      end
    end
    assert(kit.button("Files", 14, "⚙", false)[2]:find("⚙", 1, true))
    assert(not kit.button("Files", 7, "⚙", false)[2]:find("⚙", 1, true))
  end)

  local buf = api.nvim_create_buf(false, true)
  local lines = { "A界é🙂Z", "\t界Z", "", "👩‍💻X", "👍🏽Y", "🇺🇦Z", "1️⃣Z" }
  api.nvim_buf_set_lines(buf, 0, -1, true, lines)
  local win = api.nvim_open_win(buf, false, { relative = "editor", row = 1, col = 1, width = 40, height = 8, style = "minimal" })
  api.nvim_set_option_value("conceallevel", 0, { win = win })
  api.nvim_set_option_value("tabstop", 4, { buf = buf })
  local function span(row, first, last) return { kit.native.byte_span(win, row, first, last) } end
  test("native spans select complete related bytes, never out-of-range tail characters", function()
    same(span(1, 1, 1), { 0, 1 })
    same(span(1, 2, 2), { 1, 4 }); same(span(1, 3, 3), { 1, 4 })
    same(span(1, 4, 4), { 4, 7 }); same(span(1, 5, 6), { 7, 11 })
    same(span(1, 7, 7), { 11, 12 })
    same(span(1, 8, 999), { 0, 0 }); same(span(1, 6, 999), { 7, 12 })
    same(span(2, 1, 4), { 0, 1 }); same(span(2, 5, 6), { 1, 4 }); same(span(2, 7, 7), { 4, 5 })
    same(span(3, 1, 1), { 0, 0 })
    for row = 4, 7 do
      local cluster = lines[row]:sub(1, -2)
      local cells = vim.fn.virtcol({ row, #cluster }, true, win)[2]
      for cell = 1, cells do same(span(row, cell, cell), { 0, #cluster }) end
      same(span(row, cells + 1, cells + 1), { #cluster, #cluster + 1 })
    end
  end)

  test("native malformed/oversized lines fail empty", function()
    api.nvim_buf_set_lines(buf, 0, -1, true, { string.rep("x", 65537), string.char(0xff) })
    same(span(1, 1, 1), { 0, 0 })
    same(span(2, 1, 1), { 0, 0 })
    api.nvim_buf_set_lines(buf, 0, -1, true, lines)
  end)

  test("native invalid inputs empty, target-window reads do not mutate identity or resources", function()
    local cursor, current, tick = api.nvim_win_get_cursor(win), api.nvim_get_current_win(), api.nvim_buf_get_changedtick(buf)
    local before_marks = api.nvim_buf_get_extmarks(buf, -1, 0, -1, {})
    for _, args in ipairs({
      { 0, 1, 1, 1 }, { -1, 1, 1, 1 }, { 999999, 1, 1, 1 },
      { win, 0, 1, 1 }, { win, 99, 1, 1 }, { win, 1, 0, 1 },
      { win, 1, 3, 2 }, { win, 1, 1.5, 2 }, { win, 1, 1, math.huge },
    }) do same({ kit.native.byte_span(unpack(args)) }, { 0, 0 }) end
    api.nvim_set_option_value("conceallevel", 2, { win = win })
    same(span(1, 1, 1), { 0, 0 })
    api.nvim_set_option_value("conceallevel", 0, { win = win })
    same(api.nvim_win_get_cursor(win), cursor); same(api.nvim_get_current_win(), current)
    same(api.nvim_buf_get_changedtick(buf), tick); same(api.nvim_buf_get_lines(buf, 0, -1, true), lines)
    same(api.nvim_buf_get_extmarks(buf, -1, 0, -1, {}), before_marks)
    local ns = api.nvim_create_namespace("presentation-test-only")
    for row = 1, #lines do
      for cell = 1, 16 do
        local first, last = kit.native.byte_span(win, row, cell, cell)
        if last > first then
          api.nvim_buf_set_extmark(buf, ns, row - 1, first, { end_col = last, hl_group = "TesseraUIFocus" })
        end
      end
    end
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end)
  api.nvim_win_close(win, true)
  same({ kit.native.byte_span(win, 1, 1, 1) }, { 0, 0 })
  api.nvim_buf_delete(buf, { force = true })
  print("PASS " .. total .. " package checks (Neovim " .. tostring(vim.version()) .. ")")
end

local ok, err = pcall(run)
if ok then vim.cmd("qa!")
else io.stderr:write(tostring(err) .. "\n"); vim.cmd("cquit 1") end
