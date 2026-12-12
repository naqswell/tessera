-- SPDX-License-Identifier: MIT
-- Opt-in, read-only comparison against the explicitly supplied approved host
-- source. No copied renderer fixture, fallback, setup, host config or discovery.
local function run()
  local filename = assert(arg[1], "supply the approved host presentation.lua path explicitly")
  local file = assert(io.open(filename, "rb"))
  local source = file:read("*a"); file:close()
  local hash = vim.fn.sha256(source)
  assert(hash == "f89ce6ab0f94021332cb2d99285c83dba8d55ce4542283f47dfd12c68f3471cc",
    "host reference changed; review and fingerprint before updating comparison")
  local host = assert(loadstring(source, "@approved-host-presentation"))()
  package.path = "./lua/?.lua;./lua/?/init.lua;" .. package.path
  local kit = require("tessera_nvim_presentation")
  local count = 0
  local function same(actual, expected)
    assert(vim.deep_equal(actual, expected), "expected " .. vim.inspect(expected) .. ", got " .. vim.inspect(actual))
    count = count + 1
  end
  vim.o.ambiwidth = "single"
  local labels = { "Files", "Review", "More", "A界é🙂Z", "👩‍💻X", "👍🏽Y", "🇺🇦Z", "1️⃣Z" }
  for _, label in ipairs(labels) do
    for width = 0, 24 do
      same(kit.fit(label, width), host.fit(label, width))
      same(kit.compact(label, width), host.compact(label, width))
      for _, align in ipairs({ "left", "center" }) do
        for _, icon_on_top in ipairs({ false, true }) do
          same(kit.button(label, width, "⚙", icon_on_top, align),
            host.button(label, width, "⚙", icon_on_top, align))
        end
      end
    end
  end
  local states = {
    {}, { active = true }, { focused = true }, { pressed = true },
    { active = true, focused = true, pressed = true }, { enabled = false, pressed = true },
  }
  for _, visual in ipairs(states) do
    local baseline = {}
    for _, group in ipairs(host.highlights(visual)) do baseline[#baseline + 1] = group:gsub("^TesseraUI", "") end
    same(kit.highlights(visual), baseline)
    for width = 0, 7 do same(kit.compact("Files", width, visual), host.compact("Files", width, visual)) end
    for width = 0, 8 do same(kit.compact("Review", width, visual), host.compact("Review", width, visual)) end
  end
  -- Intentional fixes beyond namespace changes: default blank slots removed;
  -- text is not displaced by markers; busy is not a second label producer.
  same(kit.compact("Files", 10, {}), "[Files]   ")
  same(host.compact("Files", 10, {}), "[   Files]")
  assert(kit.button("Files", 7, nil, nil, nil, { active = true })[2]:find("Files", 1, true))
  same(select(2, kit.compact("Loading items", 30, { busy = true }):gsub("Loading", "")), 1)
  print("PASS " .. count .. " approved-host output comparisons; intentional adaptations asserted")
  print("HOST SHA256 " .. hash)
end
local ok, err = pcall(run)
if ok then vim.cmd("qa!")
else io.stderr:write(tostring(err) .. "\n"); vim.cmd("cquit 1") end
