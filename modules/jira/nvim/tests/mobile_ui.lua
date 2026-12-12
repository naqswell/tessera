-- Real attached UI/input; all access/handoff/delivery subprocesses are mocked.
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
local root = sandbox .. "/mobile-project"
vim.fn.mkdir(root, "p", 448)
root = vim.uv.fs_realpath(root)
local stderr, exit_code = {}, nil
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n" }, {
  rpc = true, cwd = root, env = { NVIM_UI = "auto" },
  on_stderr = function(_, data) vim.list_extend(stderr, data) end,
  on_exit = function(_, code) exit_code = code end,
})
assert(child > 0)
local pid = vim.fn.jobpid(child)
local stage, timed_out = "startup", false
local timer = vim.uv.new_timer()
timer:start(60000, 0, function() timed_out = true; vim.uv.kill(pid, 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc("nvim_exec_lua", code, { ... }) end
local function wait(code, ...)
  local args = { ... }
  assert(vim.wait(3000, function() return lua(code, unpack(args)) end, 10), "Timed out: " .. code)
end
local function settle() vim.wait(35, function() return false end) end
local function eq(a, b) assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b)) end
local ok, err = pcall(function()
  stage = "API handshake"
  rpc("nvim_get_api_info")
  stage = "UI attach"
  rpc("nvim_ui_attach", 120, 45, { rgb = true })
  stage = "configure child"
  lua([[
    local plugin, root, kit = ...
    vim.opt.runtimepath:prepend(plugin)
    if kit and kit ~= "" then vim.opt.runtimepath:prepend(kit) end
    vim.cmd("runtime plugin/tessera_jira.lua")
    vim.o.mouse = "a"
    -- Each scripted press/release is a single click, not a timed double-click.
    vim.o.mousetime = 0
    _G.calls = {}
    vim.system = function(argv, options, callback)
      local call = {argv=argv, options=options, request=vim.json.decode(options.stdin), callback=callback}
      calls[#calls+1] = call
      return {kill=function() call.killed=true end}
    end
    _G.inputs = {}
    vim.ui.input = function(_, callback) callback(table.remove(inputs,1)) end
    _G.chrome_helper=dofile(plugin.."/tests/chrome_helper.lua")
    require("tessera_jira").setup({
      presentation = kit and kit ~= "" and { enabled = true } or nil,
      profiles={test={source_id="mobile-test",command={"fake-access"},
        handoff={command={"fake-handoff"}}, delivery={command={"fake-provider"}}}},
      projects={[root]="test"},
    })
    vim.cmd("edit "..vim.fn.fnameescape(root.."/file"))
    _G.origin={tab=vim.api.nvim_get_current_tabpage(),win=vim.api.nvim_get_current_win(),
      buf=vim.api.nvim_get_current_buf()}
    vim.cmd("Jira")
    _G.panel = {buf=vim.api.nvim_get_current_buf(),win=vim.api.nvim_get_current_win()}
  ]], plugin, root, vim.env.TESSERA_TEST_PRESENTATION or "")
  local issue = { key = "DEMO-1", fields = {
    summary = "Investigate 日本語 Ελληνικά 🙂 " .. string.rep("UnbrokenTitle", 8),
    description = "Original reference\n\nSecond paragraph", status = { name = "Open" },
  } }
  local page = { issues = { issue }, start_at = 0, total = 1 }
  local function answer(data, error_kind)
    lua([[
      local data, kind = ...
      local response = {schema_version=1,source_id="mobile-test",ok=kind==nil,data=data}
      if kind then response.error={kind=kind,message="Provider "..kind};response.data=nil end
      calls[#calls].callback({code=kind and 1 or 0,stdout=vim.json.encode(response)})
    ]], data, error_kind)
    settle()
  end
  local function count() return lua("return #calls") end
  local function controls() return lua("return vim.b[vim.b[panel.buf].tessera_jira_chrome.buf].tessera_jira_controls") end
  local function has(label)
    return lua([[vim.api.nvim_set_current_win(panel.win); return chrome_helper.has("[".. ... .."]")]], label)
  end
  local function point(label, part)
    return lua([[
      local label, part = ...
      local chrome=vim.b[panel.buf].tessera_jira_chrome
      for _, item in ipairs(vim.b[chrome.buf].tessera_jira_controls) do
        if item.label==label then
          local row,col=item.row,item.column
          if part=="top" then row,col=item.spans[1].row,item.spans[1].first
          elseif part=="bottom" then
            local span=item.spans[#item.spans]; row,col=span.row,span.last-2
          elseif part=="padding" then
            local span=item.spans[2]; row,col=span.row,span.first+3
          end
          vim.api.nvim_set_current_win(chrome.win)
          vim.api.nvim_win_set_cursor(chrome.win,{row,col-1})
          vim.api.nvim_win_call(chrome.win,function()
            vim.fn.winrestview({lnum=row,col=col-1,topline=1})
          end)
          vim.cmd("redraw")
          local p=vim.fn.screenpos(chrome.win,row,col)
          assert(p.row>0 and p.col>0,"Control is not visible")
          return {p.row-1,p.col-1}
        end
      end
      error("Missing control "..label)
    ]], label, part or "center")
  end
  local function click(label, part)
    local visible = false
    for _, item in ipairs(controls()) do if item.label == label then visible = true end end
    if not visible then
      lua([[local label=...
        vim.ui.select=function(items,_,callback)
          for _,item in ipairs(items) do if item.label==label then callback(item);return end end
          error("Missing overflow action "..label)
        end]], label)
    end
    local p = point(visible and label or "Actions", part)
    rpc("nvim_input_mouse", "left", "press", "", 0, p[1], p[2])
    rpc("nvim_input_mouse", "left", "release", "", 0, p[1], p[2])
    settle()
  end
  local function host_mode(mobile, mismatch)
    lua([[
      local mobile,mismatch=...
      _G.host_mobile=mobile
      _G.AgentLayout={native_panel_mobile=function() return host_mobile end}
      vim.api.nvim_exec_autocmds("User",{pattern="TesseraPanelLayoutChanged",
        data={buf=mismatch and -1 or panel.buf,win=panel.win,mode=mobile and "mobile" or "desktop"}})
    ]], mobile, mismatch)
    settle()
  end
  answer(page)
  stage = "wide mobile"
  wait("return vim.b[panel.buf].tessera_jira_layout=='desktop'")
  assert(lua([[return not table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("[Search]",1,true)]]))
  local before = count()
  host_mode(true)
  wait("return vim.b[panel.buf].tessera_jira_layout=='mobile'")
  eq(lua("return vim.api.nvim_win_get_width(panel.win)"), 120)
  assert(lua([[return not table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("[Search]",1,true)]]))
  for _, item in ipairs(controls()) do eq(#item.spans, 3) end
  lua([[
    local summary=...
    for row,line in ipairs(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false)) do
      if line=="  "..summary then vim.api.nvim_win_set_cursor(panel.win,{row,#"  Investigate "});break end
    end
  ]], issue.fields.summary)
  for _, selected in ipairs({ false, true }) do
    host_mode(selected)
    eq(lua([[local p=vim.api.nvim_win_get_cursor(panel.win)
      return vim.api.nvim_buf_get_lines(panel.buf,p[1]-1,p[1],false)[1]
    ]]), "  " .. issue.fields.summary)
    eq(lua("return vim.api.nvim_win_get_cursor(panel.win)[2]"), #"  Investigate ")
  end
  eq(count(), before)
  click("Details", "top")
  wait([[return table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("Panel details",1,true)~=nil]])
  click("Details", "padding")
  wait([[return not table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("Panel details",1,true)]])
  click("Details", "bottom")
  wait([[return table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("Panel details",1,true)~=nil]])
  click("Details")
  click("Next", "top")
  eq(count(), before)
  -- Every tile, including padding/borders, is also a normal Enter target.
  lua([[vim.ui.select=function(items,_,callback)
    for _,item in ipairs(items) do if item.id=="details" then callback(item);return end end
  end]])
  point("Actions", "bottom")
  rpc("nvim_input", "\r")
  wait([[return table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("Panel details",1,true)~=nil]])
  rpc("nvim_input", "<Esc>?")
  wait([[return not table.concat(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false),"\n"):find("Panel details",1,true)]])
  click("Refresh", "top")
  stage = "layout transition"
  wait("return #calls==...", before + 1)
  eq(lua("return calls[#calls].request.operation"), "search")
  answer(page)
  -- Stale mobile rectangles cannot activate desktop controls after a mode change.
  -- The host mode stays mobile here: a mismatched-buffer event must be ignored
  -- regardless of an incidental redraw caused by chrome height changes.
  local p = point("Search", "bottom")
  rpc("nvim_input_mouse", "left", "press", "", 0, p[1], p[2])
  host_mode(true, true)
  eq(lua("return vim.b[panel.buf].tessera_jira_layout"), "mobile")
  lua([[vim.api.nvim_exec_autocmds("User",{pattern="TesseraPanelLayoutChanged",
    data={buf=panel.buf,win=-1,mode="desktop"}})]])
  settle()
  eq(lua("return vim.b[panel.buf].tessera_jira_layout"), "mobile")
  before = count()
  host_mode(false)
  wait("return vim.b[panel.buf].tessera_jira_layout=='desktop'")
  rpc("nvim_input_mouse", "left", "release", "", 0, p[1], p[2])
  settle()
  eq(count(), before)
  for _, item in ipairs(controls()) do eq(#item.spans, 1) end
  -- Standalone auto chooses mobile by the actual 35-column window.
  lua("AgentLayout=nil; vim.env.NVIM_UI='auto'")
  stage = "35-column input"
  rpc("nvim_ui_try_resize", 35, 24)
  wait("return vim.b[panel.buf].tessera_jira_layout=='mobile' and vim.api.nvim_win_get_width(panel.win)==35")
  lua([[
    local chrome=vim.b[panel.buf].tessera_jira_chrome
    assert(vim.api.nvim_win_get_height(panel.win)>=10)
    assert(vim.api.nvim_win_get_height(chrome.win)<=6)
    for _,item in ipairs(vim.b[chrome.buf].tessera_jira_controls) do
      assert(#item.spans==3)
      for _,span in ipairs(item.spans) do
        local line=vim.api.nvim_buf_get_lines(chrome.buf,span.row-1,span.row,false)[1]
        assert(vim.fn.strdisplaywidth(line)<=35,"Tile exceeds the viewport")
      end
    end
  ]])
  click("Refresh", "padding")
  stage = "35-column refresh"
  wait("return #calls==...", before + 1)
  answer(page)
  stage = "fixed chrome and background"
  local fixed_point = point("Actions", "top")
  lua([[vim.api.nvim_set_current_win(panel.win); vim.cmd("normal! G")]])
  eq(point("Actions", "top"), fixed_point)
  -- Wheel input over chrome must leave its own viewport fixed.
  lua([[vim.api.nvim_set_current_win(panel.win); vim.cmd("normal! gg")]])
  rpc("nvim_input_mouse", "wheel", "down", "", 0, fixed_point[1], fixed_point[2])
  settle()
  assert(lua([[local chrome=vim.b[panel.buf].tessera_jira_chrome
    return vim.api.nvim_win_call(chrome.win,function() return vim.fn.winsaveview().topline==1 end)
  ]]))
  eq(point("Actions", "top"), fixed_point)
  -- Deferred overflow choices are invalidated by a revision or a tab round trip.
  lua([[vim.ui.select=function(items,_,callback) pending_menu={items=items,callback=callback} end]])
  click("Actions")
  host_mode(true)
  before = count()
  lua([[for _,item in ipairs(pending_menu.items) do
    if item.id=="refresh" then pending_menu.callback(item) end
  end]])
  settle()
  eq(count(), before)
  click("Actions")
  click("Files", "bottom")
  eq(lua("return vim.api.nvim_get_current_win()"), lua("return origin.win"))
  lua([[vim.cmd("Jira"); for _,item in ipairs(pending_menu.items) do
    if item.id=="refresh" then pending_menu.callback(item) end
  end]])
  settle()
  eq(count(), before)
  click("Refresh")
  click("Files")
  local file_win = lua("return vim.api.nvim_get_current_win()")
  lua([[vim.api.nvim_win_close(vim.b[panel.buf].tessera_jira_chrome.win,true)]])
  answer(page)
  eq(lua("return vim.api.nvim_get_current_win()"), file_win)
  eq(lua("return #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(panel.win))"), 1)
  before = count()
  lua('vim.cmd("Jira")')
  eq(count(), before)
  eq(lua("return vim.api.nvim_get_current_win()"), lua("return panel.win"))
  eq(lua("return #vim.api.nvim_tabpage_list_wins(0)"), 2)
  -- Short screens compact the fixed bands and retain a positive reading area.
  rpc("nvim_ui_try_resize", 35, 14)
  wait([[return vim.api.nvim_win_get_height(vim.b[panel.buf].tessera_jira_chrome.win)<=2]])
  assert(lua("return vim.api.nvim_win_get_height(panel.win)>0"))
  rpc("nvim_ui_try_resize", 35, 24)
  wait([[return vim.api.nvim_win_get_height(vim.b[panel.buf].tessera_jira_chrome.win)==6]])
  -- Real mouse input activates a wrapped Unicode title continuation.
  p = lua([[
    local summary=...
    for row,line in ipairs(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false)) do
      if line=="  "..summary then
        local col=#"  Investigate 日本語 Ελληνικά 🙂 UnbrokenTitle"+1
        vim.api.nvim_win_set_cursor(panel.win,{row,col-1})
        vim.cmd("redraw")
        local pos=vim.fn.screenpos(panel.win,row,col)
        assert(pos.row>0 and pos.col>0)
        return {pos.row-1,pos.col-1}
      end
    end
    error("Missing title")
  ]], issue.fields.summary)
  before = count()
  stage = "35-column wrapped title"
  rpc("nvim_input_mouse", "left", "press", "", 0, p[1], p[2])
  rpc("nvim_input_mouse", "left", "release", "", 0, p[1], p[2])
  wait("return #calls==...", before + 1)
  eq(lua("return calls[#calls].request.key"), "DEMO-1")
  answer({ issue = issue })
  local nested = controls()
  eq(nested[1].id, "back")
  eq(nested[1].label, "←")
  eq(nested[2].id, "more")
  eq(nested[4].id, "close")
  for i = 5, #nested do assert(nested[i].id ~= "back" and nested[i].id ~= "close") end
  stage = "context and draft"
  -- Prepare from chrome must use the selected list card, not a chrome row.
  click("←")
  eq(controls()[2].id, "workspace")
  eq(controls()[4].label, "×")
  local second = { key = "DEMO-2", fields = { summary = "Second selection" } }
  click("Refresh")
  answer({ issues = { issue, second }, start_at = 0, total = 2 })
  lua([[for row,line in ipairs(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false)) do
    if line:find("DEMO-2",1,true) then vim.api.nvim_win_set_cursor(panel.win,{row,0});break end
  end]])
  click("Prepare")
  wait("return calls[#calls].request.operation=='context'")
  eq(lua("return calls[#calls].request.key"), "DEMO-2")
  answer({ issue = second, comments = {},
    coverage = { issue = true, comments = "complete", started_at = 1, finished_at = 2 } })
  lua("inputs={...,'Original instruction'}", root)
  click("Draft", "padding")
  wait("return calls[#calls].request.operation=='draft'")
  local message = "\t  Original instruction\n\nReference 原文\n trailing spaces  \n"
  local draft = { draft_path = sandbox .. "/mobile-draft.json", draft_id = "mobile-draft",
    message = message, destination = root, status = "saved_local" }
  answer(draft)
  stage = "mobile delivery"
  local function exact_preview()
    return lua([[
      local lines=vim.api.nvim_buf_get_lines(panel.buf,0,-1,false)
      for row,line in ipairs(lines) do
        if line:match("^  Exact .+ preview:$") then return table.concat(lines,"\n",row+1) end
      end
      error("Missing exact preview")
    ]])
  end
  eq(exact_preview(), message)
  assert(has("Prepare send"))
  lua([[
    local chrome=vim.b[panel.buf].tessera_jira_chrome
    for _,item in ipairs(vim.b[chrome.buf].tessera_jira_controls) do
      for _,span in ipairs(item.spans) do
        assert(vim.fn.strdisplaywidth(vim.api.nvim_buf_get_lines(chrome.buf,span.row-1,span.row,false)[1])<=35)
      end
    end
  ]])
  click("Prepare send", "bottom")
  wait("return calls[#calls].request.operation=='prepare'")
  eq(lua("return calls[#calls].request.draft_path"), draft.draft_path)
  local submission = { submission_path = sandbox .. "/mobile-submission.json", status = "prepared",
    message = message, destination = root, target = { host = "opencode", session = "ses_mobile" },
    native_message_id = "msg_mobile" }
  answer(submission)
  before = count()
  eq(exact_preview(), message)
  assert(has("Send") and not has("Retry"))
  settle()
  eq(count(), before)
  click("Send", "padding")
  wait("return calls[#calls].request.operation=='send'")
  answer(nil, "unconfirmed")
  assert(has("Retry") and not has("Send"))
  click("Retry", "bottom")
  wait("return calls[#calls].request.operation=='retry'")
  eq(lua("return calls[#calls].request.submission_path"), submission.submission_path)
  submission.status = "accepted"
  answer(submission)
  assert(not has("Send") and not has("Retry") and has("Status"))
  eq(exact_preview(), message)
  before = count()
  host_mode(false)
  wait("return vim.b[panel.buf].tessera_jira_layout=='desktop'")
  eq(exact_preview(), message)
  eq(count(), before)
  rpc("nvim_input", "q")
  stage = "close cycles"
  wait("return not vim.api.nvim_buf_is_valid(panel.buf)")
  -- Real input open/close cycles at 80 columns with explicitly selected Mobile.
  rpc("nvim_ui_try_resize", 80, 40)
  for iteration = 1, 5 do
    stage = "open cycle " .. iteration
    lua([[
      host_mobile=true
      vim.cmd("Jira")
      panel={buf=vim.api.nvim_get_current_buf(),win=vim.api.nvim_get_current_win()}
    ]])
    answer(page)
    wait("return vim.b[panel.buf].tessera_jira_layout=='mobile'")
    eq(lua("return vim.api.nvim_win_get_width(panel.win)"), 80)
    eq(lua("return vim.api.nvim_win_get_config(panel.win).relative"), "")
    click("Details", "bottom")
    stage = "close cycle " .. iteration
    rpc("nvim_input", "q")
    wait("return not vim.api.nvim_buf_is_valid(panel.buf)")
    eq(lua("return #vim.api.nvim_list_tabpages()"), 1)
  end
  stage = "host attachment contract"
  lua([[
    _G.attachments={}
    AgentLayout={attach_panel=function(spec)
      assert(spec.version==1 and spec.id=="jira" and spec.label=="Jira")
      assert(spec.origin.win==origin.win and spec.origin.buf==origin.buf and spec.origin.tab==origin.tab)
      assert(spec.win~=spec.origin.win and vim.api.nvim_win_get_buf(spec.win)==spec.buf)
      assert(vim.w[spec.win].tessera_panel_role=="content")
      local handle={spec=spec,detached=0}
      function handle:update(value) self.update_value=value end
      function handle:detach() self.detached=self.detached+1 end
      attachments[#attachments+1]=handle
      return handle
    end}
    vim.cmd("Jira")
    panel={buf=vim.api.nvim_get_current_buf(),win=vim.api.nvim_get_current_win()}
    assert(vim.b[panel.buf].tessera_jira_chrome.owner=="host")
    assert(#vim.api.nvim_tabpage_list_wins(0)==1,"Fallback must not coexist with host")
    _G.stale_action=attachments[1].update_value.actions[1].run
  ]])
  answer(page)
  before = count()
  lua("stale_action()")
  eq(count(), before)
  lua([[
    local seen={}
    for _,action in ipairs(attachments[1].update_value.actions) do
      assert(type(action.id)=="string" and not seen[action.id])
      seen[action.id]=true
      if action.id=="refresh" then action.run();break end
    end
  ]])
  wait("return #calls==...", before + 1)
  lua([[
    local handle=attachments[1]
    handle.spec.close()
    handle.spec.close()
    assert(handle.detached==1)
    assert(calls[#calls].killed)
  ]])
  answer(page)
  eq(lua("return vim.api.nvim_buf_is_valid(panel.buf)"), false)
  eq(lua("return #vim.api.nvim_list_tabpages()"), 1)
  stage = "original content window closed"
  lua([[
    vim.cmd("Jira")
    panel={buf=vim.api.nvim_get_current_buf(),win=vim.api.nvim_get_current_win()}
    vim.api.nvim_open_win(panel.buf,false,{split="right",win=panel.win})
    vim.api.nvim_win_close(panel.win,true)
  ]])
  wait("return attachments[2].detached==1 and calls[#calls].killed==true")
  answer(page)
  lua("vim.cmd('tabclose')")
  stage = "missing origin and unsupported host"
  lua([[
    AgentLayout={attach_panel=function(spec) assert(spec.version==1);return nil end}
    vim.cmd("Jira")
    panel={buf=vim.api.nvim_get_current_buf(),win=vim.api.nvim_get_current_win()}
    assert(vim.b[panel.buf].tessera_jira_chrome.owner=="standalone")
    vim.api.nvim_win_set_buf(origin.win,vim.api.nvim_create_buf(false,true))
  ]])
  answer(page)
  local current_tab = lua("return vim.api.nvim_get_current_tabpage()")
  click("Files")
  eq(lua("return vim.api.nvim_get_current_tabpage()"), current_tab)
  rpc("nvim_input", "q")
  wait("return not vim.api.nvim_buf_is_valid(panel.buf)")
  before = count()
  lua([[
    AgentLayout={attach_panel=function() error("fixture attachment failure") end}
    local notify=vim.notify
    vim.notify=function(message) assert(message:find("Jira chrome attachment failed",1,true)) end
    vim.cmd("Jira")
    vim.notify=notify
  ]])
  eq(count(), before)
  eq(lua("return #vim.api.nvim_list_tabpages()"), 1)
end)
pcall(vim.rpcnotify, child, "nvim_command", "qa!")
if vim.fn.jobwait({ child }, 1000)[1] == -1 then
  pcall(vim.fn.jobstop, child)
  vim.fn.jobwait({ child }, 1000)
end
timer:stop()
timer:close()
if not ok then
  error(stage .. (timed_out and " (deadline)" or "") .. ": " .. tostring(err)
    .. " exit=" .. tostring(exit_code) .. " stderr=" .. table.concat(stderr, "\n"))
end
print("PASS: attached mobile tiles at 120/80/35 columns, full hit rectangles, real keys, explicit delivery and exact previews")
vim.cmd("qa!")
