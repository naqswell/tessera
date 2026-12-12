-- Run only in isolated XDG directories; uses the real access binary offline.
local root = assert(vim.env.TESSERA_JIRA_TEST_ROOT, "Set TESSERA_JIRA_TEST_ROOT")
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX, "Set isolated sandbox")
local binary = root .. "/access/target/debug/tessera-jira-access"
local with_handoff = vim.env.TESSERA_JIRA_TEST_HANDOFF == "1"
local handoff = root .. "/handoff/target/debug/tessera-jira-handoff"
local with_delivery = vim.env.TESSERA_JIRA_TEST_DELIVERY == "1"
local provider = root .. "/opencode/target/debug/tessera-jira-opencode"
assert(vim.fn.executable(binary) == 1, "Build the access executable first")
if with_handoff then assert(vim.fn.executable(handoff) == 1, "Build the handoff executable first") end
if with_delivery then
  assert(with_handoff, "Delivery composition requires handoff")
  assert(vim.fn.executable(provider) == 1, "Build the OpenCode provider first")
end
local with_host = vim.env.TESSERA_JIRA_TEST_HOST_CONFIG ~= nil
local child_args = { vim.v.progpath, "--embed", "--headless", "-i", "NONE", "-n" }
if with_host then
  -- Reuse the host's offline parser initializer before loading the copied config.
  vim.list_extend(child_args, { "--cmd",
    "lua dofile(vim.fn.stdpath('config') .. '/tests/panel_test_init.lua')" })
else
  vim.list_extend(child_args, { "-u", "NONE" })
end
local channel = vim.fn.jobstart(child_args, { rpc = true, env = { NVIM_UI = "auto" } })
assert(channel > 0, "Could not start isolated embedded Neovim")
local function rpc(method, ...)
  return vim.rpcrequest(channel, method, ...)
end
local function lua(code, args)
  return rpc("nvim_exec_lua", code, args or {})
end
rpc("nvim_ui_attach", 100, 35, { rgb = true })
lua([[
  vim.opt.runtimepath:prepend(...)
  vim.cmd("runtime plugin/tessera_jira.lua")
  vim.opt.mouse = "a"
  vim.opt.mousetime = 0 -- Scripted successive actions are single clicks.
  local select = vim.ui.select
  vim.ui.select = function(items, options, callback)
    _G.composed_choices = {}
    for index, item in ipairs(items) do
      composed_choices[index] = { label = item.label, enabled = item.enabled }
    end
    return select(items, options, callback)
  end
]], { root .. "/nvim" })
local first = sandbox .. "/first"
local second = sandbox .. "/second"
local disabled = first .. "/disabled"
for _, path in ipairs({ first, second, disabled }) do
  vim.fn.mkdir(path, "p")
end
local delivery_fixture
if with_delivery then
  delivery_fixture = dofile(root .. "/tests/delivery_fixture.lua").start(second, sandbox .. "/fixture-assignment")
end

local function locate(text)
  local position = lua([[
    local text = ...
    local label = text:match("^%[(.*)%]$") or text
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(win)
      local chrome = vim.b[buf].tessera_jira_chrome
      if chrome and chrome.buf then
        for _, item in ipairs(vim.b[chrome.buf].tessera_jira_controls or {}) do
          if item.label == label then return {chrome.win, item.row, item.column} end
        end
      end
      local host_buf = vim.b[buf].tessera_panel_chrome
      if host_buf then
        for _, chrome_win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_buf(chrome_win) == host_buf
            and vim.w[chrome_win].tessera_panel_role == "chrome"
            and vim.w[chrome_win].tessera_panel_content_win == win then
            for _, item in ipairs(vim.b[host_buf].tessera_panel_controls or {}) do
              if item.label == label or (label == "Close" and item.id == "nav:close") then
                local row = math.floor((item.top + item.bottom) / 2)
                return {chrome_win, row, vim.fn.virtcol2col(chrome_win, row, item.first + 1)}
              end
            end
          end
        end
      end
    end
    if text:match("^%[.*%]$") then return {} end
    local menu = false
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.w[win].agent_mobile_menu then menu = true end
    end
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local buf = vim.api.nvim_win_get_buf(win)
      if not menu or vim.w[win].agent_mobile_menu then
        for row, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
          local col = line:find(text, 1, true)
          if col then return {win, row, col} end
        end
      end
    end
    return {}
  ]], { text })
  return unpack(position)
end

local function wait_text(text)
  if not vim.wait(10000, function() return locate(text) ~= nil end, 20) then
    local lines = lua("return vim.api.nvim_buf_get_lines(0, 0, 15, false)")
    error("Expected rendered text: " .. text .. "\nCurrent view:\n" .. table.concat(lines, "\n"))
  end
end

local function activate(text)
  local win, row, col = locate(text)
  assert(win, "Missing interactive text: " .. text)
  rpc("nvim_set_current_win", win)
  if with_host and text:match("^%[.*%]$") then
    local reached = false
    for _ = 1, 20 do
      rpc("nvim_input", "<Right>")
      local cursor = rpc("nvim_win_get_cursor", win)
      if cursor[1] == row and cursor[2] == col - 1 then reached = true; break end
    end
    assert(reached, "Keyboard traversal could not reach " .. text)
  else
    rpc("nvim_win_set_cursor", win, { row, col - 1 })
  end
  rpc("nvim_input", "<CR>")
end

local function host_choices()
  -- Inspect all picker items, including off-screen actions, without dispatching.
  return lua([[
    local choices = {}
    for _, picker in ipairs(Snacks.picker.get()) do
      if picker.opts.title == "Actions" then
        local seen = {}
        for _, item in ipairs(picker:items()) do
          if not seen[item.menu_index] then
            choices[#choices + 1] = item.text
            seen[item.menu_index] = true
          end
        end
      end
    end
    return choices
  ]])
end

local function click(text)
  local win, row, col = locate(text)
  if not win then
    assert(text ~= "[Actions]", "Missing mouse target: Actions")
    assert(text:match("^%[.*%]$"), "Missing rendered mouse target: " .. text)
    -- Opening overflow is an explicit pointer action, never part of locate/wait.
    click("[Actions]")
    if with_host then
      local label = text:match("^%[(.*)%]$") or text
      assert(vim.wait(3000, function() return #host_choices() > 0 end, 20),
        "Host Actions click did not open the menu")
      local index
      for i, choice in ipairs(host_choices()) do if choice == label then index = i end end
      assert(index, "Missing enabled host overflow action: " .. label)
      rpc("nvim_input", string.rep("<Down>", index - 1))
      rpc("nvim_command", "redraw")
      -- Reveal the item through native navigation, then press/release its text.
      click(label)
      return
    end
    assert(vim.wait(3000, function() return lua("return composed_choices ~= nil") end, 20),
      "Actions click did not open the selection menu")
    local choices = lua("return composed_choices")
    local label = text:match("^%[(.*)%]$") or text
    label = ({ Close = "× Close", Back = "← Back" })[label] or label
    local index
    for i, item in ipairs(choices) do
      if item.label == label and item.enabled ~= false then index = i end
    end
    assert(index, "Missing enabled overflow action: " .. label)
    rpc("nvim_input", tostring(index) .. "<CR>")
    lua("composed_choices = nil")
    return
  end
  if not with_host or not text:match("^%[.*%]$") then
    rpc("nvim_set_current_win", win)
    rpc("nvim_win_set_cursor", win, { row, col - 1 })
    rpc("nvim_command", "normal! zz")
  end
  rpc("nvim_command", "redraw")
  local position = rpc("nvim_call_function", "screenpos", { win, row, col })
  assert(position.row > 0 and position.col > 0, "Mouse target is outside the screen")
  rpc("nvim_input_mouse", "left", "press", "", 0, position.row - 1, position.col - 1)
  rpc("nvim_input_mouse", "left", "release", "", 0, position.row - 1, position.col - 1)
end

local function assert_no_actions(labels, message)
  -- Bracketed lookup reads direct control metadata only, including disabled
  -- controls. Overflow absence alone cannot exclude a stray primary action.
  for _, label in ipairs(labels) do assert(not locate("[" .. label .. "]"), message) end
  lua("composed_choices = nil")
  click("[Actions]")
  if with_host then
    assert(vim.wait(3000, function() return #host_choices() > 0 end, 20),
      "Host Actions click did not open the menu")
    for _, choice in ipairs(host_choices()) do
      for _, label in ipairs(labels) do
        assert(choice ~= label and choice ~= label .. " · unavailable", message)
      end
    end
    rpc("nvim_input", "<Esc>")
    assert(vim.wait(3000, function()
      return lua([[
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.w[win].agent_mobile_menu then return false end
        end
        return true
      ]])
    end, 20), "Host action menu did not close")
    return
  end
  assert(vim.wait(3000, function() return lua("return composed_choices ~= nil") end, 20),
    "Actions click did not open the selection menu")
  local choices = lua("return composed_choices")
  rpc("nvim_input", "<Esc>")
  lua("composed_choices = nil")
  for _, item in ipairs(choices) do
    for _, label in ipairs(labels) do assert(item.label ~= label, message) end
  end
end

local function snapshots()
  return vim.fn.glob(vim.fn.stdpath("state") .. "/tessera/jira/contexts/**/*.json", false, true)
end

local function assert_preview(kind, message)
  local bytes = lua([[
    local kind = ...
    local lines = vim.api.nvim_buf_get_lines(composed_panel.buf, 0, -1, false)
    for row, line in ipairs(lines) do
      if line == "  Exact " .. kind .. " preview:" then
        return table.concat(vim.list_slice(lines, row + 1), "\n")
      end
    end
    error("Missing exact preview heading")
  ]], { kind })
  assert(bytes == message, "Rendered " .. kind .. " preview changed message bytes")
end

local function configure()
  local config = {
    profiles = {
      first = {
        source_id = "first",
        command = { binary },
        env = { TESSERA_JIRA_FIXTURE_DIR = root .. "/fixtures/demo" },
        jql = "project = DEMO ORDER BY key ASC",
      },
      second = {
        source_id = "second",
        command = { binary },
        env = { TESSERA_JIRA_FIXTURE_DIR = root .. "/fixtures/second" },
        jql = "project = DEMO ORDER BY key ASC",
      },
    },
    projects = { [first] = "first", [second] = "second", [disabled] = false },
  }
  if with_handoff then
    config.profiles.first.project_handoff = true
    config.profiles.first.handoff = { command = { handoff }, env = {} }
  end
  if with_delivery then
    config.profiles.first.delivery = {
      command = { provider },
      env = {
        TESSERA_JIRA_OPENCODE_URL = delivery_fixture.url,
        TESSERA_JIRA_OPENCODE_PASSWORD = "fixture",
        TESSERA_JIRA_ASSIGNMENT_COMMAND = sandbox .. "/fixture-assignment",
      },
    }
  end
  lua('require("tessera_jira").setup(...)', { config })
end

local function change_directory(path)
  rpc("nvim_set_current_dir", path)
end

local function open()
  rpc("nvim_command", "Jira")
end

local function run()
  configure()
  change_directory(disabled)
  local tab_count = #rpc("nvim_list_tabpages")
  open()
  assert(#rpc("nvim_list_tabpages") == tab_count, "Disabled project opened a Jira tab")

  change_directory(first)
  open()
  wait_text("Read a complete issue context")
  lua([[
    assert(vim.b.tessera_panel == true, "Reader did not opt into native panel hosting")
    _G.composed_panel = { win = vim.api.nvim_get_current_win(), buf = vim.api.nvim_get_current_buf() }
  ]])
  assert(lua("return vim.b[composed_panel.buf].tessera_jira_chrome.owner") ==
    (with_host and "host" or "standalone"), "Unexpected chrome owner or silent host fallback")
  if with_host then
    assert(lua("return vim.g.tessera_test_parser_bootstrap_skipped == true"),
      "Offline host parser initializer did not run")
  end
  click("Read a complete issue context")
  wait_text("Description:")
  click("[Prepare]")
  assert(vim.wait(10000, function() return #snapshots() == 1 end, 20), "First snapshot not saved: " ..
    lua("return vim.fn.execute('messages')..vim.inspect(vim.api.nvim_buf_get_lines(0,0,10,false))"))
  local saved = snapshots()[1]
  local original = table.concat(vim.fn.readfile(saved), "\n")
  local decoded = vim.json.decode(original)
  assert(original:find('"first"', 1, true), "Missing first source identity")
  assert(original:find("20003", 1, true), "Snapshot omitted the last paginated comment")
  assert(decoded, "Snapshot is not JSON")
  assert(decoded.raw_response:find("9007199254740993", 1, true), "Raw numeric field lost precision")

  local draft_path, draft_bytes
  if with_handoff then
    wait_text("Saved locally")
    local instruction = "Inspect parsing paths.\nReport risks without changing files."
    lua([[
      local destination, instruction = ...
      local answers = {destination, instruction}
      local index = 0
      vim.ui.input = function(_, callback)
        index = index + 1
        callback(answers[index])
      end
    ]], { second, instruction })
    click("[Draft]")
    wait_text("compatible delivery adapter required")
    local drafts = vim.fn.glob(assert(vim.env.XDG_STATE_HOME) .. "/tessera/jira/handoff-drafts/*.json", false, true)
    assert(#drafts == 1, "Expected one local handoff draft")
    draft_path = drafts[1]
    draft_bytes = table.concat(vim.fn.readfile(draft_path), "\n")
    local draft = vim.json.decode(draft_bytes)
    assert(draft.source_id == "first", "Draft source changed")
    assert(draft.origin_project == vim.uv.fs_realpath(first), "Draft origin changed")
    assert(draft.destination == vim.uv.fs_realpath(second), "Proposed destination not retained")
    assert(draft.instruction == instruction, "Instruction text changed")
    assert(draft.raw_response == decoded.raw_response, "Draft raw reference changed")
    assert(draft.message:find("9007199254740993", 1, true), "Draft preview rounded a raw field")
    assert_preview("draft", draft.message)
    assert(locate("Inspect parsing paths."), "Draft preview omitted instruction")
    assert_no_actions({ "Send", "Retry" }, "Unsupported delivery controls exposed")
    if with_delivery then
      click("[Prepare send]")
      wait_text("[Send]")
      assert(#delivery_fixture.posts == 0, "Preparing a submission sent a message")
      assert(locate("ses_composed_fixture"), "Preview omitted the exact recipient")
      assert(locate("Inspect parsing paths."), "Submission preview omitted the instruction")
      assert_preview("submission", draft.message)
      click("[Send]")
      wait_text("[Retry]")
      assert(#delivery_fixture.posts == 1, "First attempt was automatically retried")
      assert(delivery_fixture.posts[1].text == draft.message, "Submitted message differs from draft preview")
      click("[Retry]")
      wait_text("Accepted by OpenCode")
      assert(#delivery_fixture.posts == 2, "Explicit retry did not make exactly one attempt")
      assert(vim.deep_equal(delivery_fixture.posts[1], delivery_fixture.posts[2]),
        "Retry changed the saved request or native identity")
      assert_preview("submission", draft.message)
      -- Status invokes the real provider's local `show` operation, not HTTP.
      -- Capture both renders so a fast subprocess cannot hide the busy phase,
      -- and old accepted text in the preview cannot satisfy completion.
      lua([[
        _G.composed_status = { started = false, completed = false }
        assert(vim.api.nvim_buf_attach(composed_panel.buf, false, {
          on_lines = function(_, buf)
            local status = vim.api.nvim_buf_get_lines(buf, 3, 4, false)[1]
            composed_status.last = status
            if status == "  Loading show..." then
              composed_status.started = true
            elseif composed_status.started and status == "  Accepted by OpenCode — not completed" then
              composed_status.completed = true
              return true -- Detach this read-only observer after completion.
            end
          end,
        }), "Could not observe Status rendering")
      ]])
      click("[Status]")
      assert(vim.wait(10000, function()
        return lua("return composed_status.started and composed_status.completed")
      end, 20), "Status did not complete its Loading show → accepted transition: " ..
        vim.inspect(lua("return composed_status")))
      assert(#delivery_fixture.posts == 2, "Status reposted an accepted submission")
      assert_no_actions({ "Send", "Retry" }, "Accepted submission still offers sending")
      assert(#delivery_fixture.errors == 0, table.concat(delivery_fixture.errors, "\n"))
    end
  end

  -- A changed cwd must not silently reroute an already open panel.
  change_directory(second)
  rpc("nvim_ui_try_resize", 35, 24)
  assert(vim.wait(3000, function()
    return lua([[
      return vim.api.nvim_win_get_buf(composed_panel.win) == composed_panel.buf
        and vim.api.nvim_win_get_width(composed_panel.win) == 35
        and vim.api.nvim_win_get_height(composed_panel.win) >= 10
        and #vim.api.nvim_tabpage_list_wins(0) == 2
    ]])
  end, 20), "Mobile chrome replaced or obscured the Jira panel")
  lua([[
    local content = composed_panel
    local chrome
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      assert(vim.api.nvim_win_get_config(win).relative == "", "Panel uses an overlay")
      if vim.w[win].tessera_panel_role == "chrome" then
        assert(vim.w[win].tessera_panel_content_win == content.win, "Chrome targets another content window")
        chrome = win
      end
    end
    assert(chrome, "Missing fixed chrome")
    vim.cmd("redraw")
    local before = vim.api.nvim_win_get_position(chrome)
    local screen = vim.fn.screenpos(chrome, 1, 1)
    assert(screen.row > 0 and screen.col > 0, "Fixed chrome is not visible")
    local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(chrome), 0, -1, false)
    vim.api.nvim_set_current_win(content.win)
    vim.cmd("normal! Gzt")
    vim.cmd("redraw")
    assert(vim.deep_equal(before, vim.api.nvim_win_get_position(chrome)), "Scrolling moved fixed chrome")
    assert(vim.deep_equal(screen, vim.fn.screenpos(chrome, 1, 1)), "Scrolling moved chrome screen coordinates")
    assert(vim.deep_equal(lines, vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(chrome), 0, -1, false)),
      "Scrolling changed fixed controls")
    assert(vim.fn.line("w0") > 1, "Content did not scroll")
  ]])
  click("[Refresh]")
  assert(vim.wait(10000, function()
    return locate("Description:") ~= nil and locate("Saved locally") == nil
  end, 20), "Explicit refresh did not return to issue reading\n" ..
    table.concat(lua("return vim.api.nvim_buf_get_lines(composed_panel.buf, 0, 30, false)"), "\n"))
  assert(locate("Read a complete issue context"), "Open panel switched Jira source after cwd change")
  assert(not locate("Same key in a different Jira source"), "Second source leaked into first panel")
  assert(table.concat(vim.fn.readfile(saved), "\n") == original, "Refresh rewrote frozen context")
  if draft_path then
    assert(table.concat(vim.fn.readfile(draft_path), "\n") == draft_bytes, "Refresh rewrote the draft")
  end

  -- Reopening another project must resolve its own profile, even with the same key.
  click("[Close]")
  assert(vim.wait(3000, function() return #rpc("nvim_list_tabpages") == tab_count end, 20),
    "Panel did not close")
  change_directory(second)
  open()
  wait_text("Same key in a different Jira source")
  assert_no_actions({ "Draft" }, "Draft capability leaked into another profile")
  assert_no_actions({ "Prepare send", "Send", "Retry" }, "Delivery leaked into another profile")
  activate("Same key in a different Jira source")
  wait_text("Description:")
  activate("[Prepare]")
  assert(vim.wait(10000, function() return #snapshots() == 2 end, 20), "Second snapshot not saved")
  assert(table.concat(vim.fn.readfile(saved), "\n") == original, "Earlier snapshot changed")
  local found = false
  for _, path in ipairs(snapshots()) do
    if path ~= saved then
      local text = table.concat(vim.fn.readfile(path), "\n")
      assert(text:find('"second"', 1, true), "Missing second source identity")
      assert(text:find("90001", 1, true), "Snapshot captured another source")
      found = true
    end
  end
  assert(found, "Sources collided in snapshot storage")
  click("[Close]")
  assert(vim.wait(3000, function() return #rpc("nvim_list_tabpages") == tab_count end, 20),
    "Second panel did not close")
  if with_delivery then
    delivery_fixture.close()
    delivery_fixture = dofile(root .. "/tests/delivery_fixture.lua").start(first, sandbox .. "/fixture-assignment")
    configure()
    change_directory(first)
    open()
    wait_text("Read a complete issue context")
    click("Read a complete issue context")
    wait_text("[To agent]")
    lua([[
      composed_panel = {win=vim.api.nvim_get_current_win(),buf=vim.api.nvim_get_current_buf()}
      vim.ui.input=function(opts,done)
        assert(opts.prompt:find("DEMO-1",1,true))
        done("Inspect the parser")
      end
    ]])
    click("[To agent]")
    if with_host then
      assert(vim.wait(3000,function() return lua("return vim.fn.mode()=='i'") end))
      rpc("nvim_input","Inspect the parser")
      assert(vim.wait(3000,function() return lua("return vim.api.nvim_get_current_line()=='Inspect the parser'") end))
      local pos = lua([[
        local d = require("mobile_dialog").current
        local p = vim.api.nvim_win_get_position(d.buttons)
        return { p[1]+1, p[2]+d.submit }
      ]])
      for _, phase in ipairs({"press","release"}) do
        rpc("nvim_input_mouse","left",phase,"",0,pos[1],pos[2])
      end
    end
    wait_text("[Prepare send]")
    assert(locate("Inspect the parser") and locate("Comments (3)") and locate("Description:"))
    click("[Prepare send]")
    wait_text("[Send]")
    assert(locate("ses_composed_fixture") and locate("Comments (3)") and #delivery_fixture.posts == 0)
    click("[Send]")
    wait_text("[Retry]")
    local post = assert(delivery_fixture.posts[1])
    assert(post.text:find("20003",1,true) and post.text:find("Inspect the parser",1,true))
    assert_preview("submission",post.text)
    click("[Retry]")
    wait_text("Accepted by OpenCode")
    assert(#delivery_fixture.posts == 2 and vim.deep_equal(post,delivery_fixture.posts[2]))
    assert(#delivery_fixture.errors == 0)
    print("PASS: 35-column project handoff, full context and exact assigned recipient")
  end
  print("PASS: attached-grid mouse, narrow controls, project profiles, complete context and immutable snapshots")
  print("PASS: " .. (with_host and "host" or "standalone") ..
    " fixed chrome, original content identity, 35x24 reading capacity and scroll-stable coordinates")
  if with_handoff then print("PASS: optional local draft, separate destination, exact raw context and no send during drafting") end
  if with_delivery then print("PASS: explicit fixture submission, lost acknowledgment, same-request retry and accepted-no-resend") end
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.jobstop(channel)
vim.fn.jobwait({ channel }, 5000)
if delivery_fixture then delivery_fixture.close() end
if not ok then
  io.stderr:write(err .. "\n")
  vim.cmd("cquit 1")
else
  vim.cmd("qa!")
end
