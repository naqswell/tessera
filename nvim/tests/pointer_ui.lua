-- A normal host mapping deliberately switches windows, like attach_panel v1.
-- Input always starts in CONTENT, never by pre-focusing the target chrome.
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local root = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX) .. "/pointer-project"
vim.fn.mkdir(root, "p", 448)
local stderr = {}
local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n" },
  { rpc = true, cwd = root, on_stderr = function(_, data) vim.list_extend(stderr, data) end })
assert(child > 0)
local timer = vim.uv.new_timer()
local pid = vim.fn.jobpid(child)
timer:start(30000, 0, function() vim.uv.kill(pid, 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc("nvim_exec_lua", code, { ... }) end
local function settle() vim.wait(60, function() return false end) end
local ok, err = pcall(function()
  rpc("nvim_ui_attach", 80, 30, { rgb = true })
  lua([[
    local plugin,root=...
    vim.opt.runtimepath:prepend(plugin)
    vim.cmd("runtime plugin/tessera_jira.lua")
    vim.o.mouse="a"; vim.o.mousetime=0
    calls={}; events={}; errors={}
    vim.notify=function(message,level)
      if level==vim.log.levels.ERROR then errors[#errors+1]=message end
    end
    vim.system=function(_,options,callback)
      calls[#calls+1]={options=options,callback=callback}
      return {kill=function() end}
    end
    local api=vim.api
    AgentLayout={attach_panel=function(spec)
      local buf=api.nvim_create_buf(false,true)
      local win=api.nvim_open_win(buf,false,{split="above",win=spec.win,height=3})
      vim.w[win].tessera_panel_role="chrome"
      vim.w[win].tessera_panel_content_win=spec.win
      vim.wo[win].number=false;vim.wo[win].relativenumber=false
      vim.wo[win].signcolumn="no";vim.wo[win].statuscolumn="";vim.wo[win].wrap=false
      local handle={spec=spec,win=win,buf=buf,revision=0}
      fixture=handle
      api.nvim_buf_set_lines(buf,0,-1,false,{"┌───────────┐","│   Files   │","└───────────┘"})
      local function hit(p) return p.winid==win and p.wincol>=1 and p.wincol<=13 and p.line<=3 end
      vim.keymap.set("n","<LeftMouse>",function()
        local p=vim.fn.getmousepos()
        events[#events+1]="press"
        handle.press=hit(p) and {row=p.screenrow,col=p.screencol,revision=handle.revision} or nil
        if handle.press then api.nvim_set_current_win(win) end -- E565 under old forwarding.
      end,{buffer=buf})
      vim.keymap.set("n","<LeftRelease>",function()
        local p,press=vim.fn.getmousepos(),handle.press
        events[#events+1]="release";handle.press=nil
        if press and hit(p) and press.row==p.screenrow and press.col==p.screencol
          and press.revision==handle.revision then
          events[#events+1]="Files"
          api.nvim_set_current_win(spec.origin.win)
        end
      end,{buffer=buf})
      vim.keymap.set("n","<LeftDrag>",function() handle.press=nil end,{buffer=buf})
      function handle:update(value) self.revision=value.revision;self.press=nil end
      function handle:detach()
        if api.nvim_win_is_valid(win) then api.nvim_win_close(win,true) end
        if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf,{force=true}) end
      end
      return handle
    end}
    require("tessera_jira").setup({
      profiles={work={source_id="pointer-source",command={"fake-access"}}},
      projects={[root]="work"},
    })
    vim.cmd("edit "..vim.fn.fnameescape(root.."/file"))
    origin={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf()}
    vim.cmd("Jira")
    panel={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),tab=api.nvim_get_current_tabpage()}
    calls[1].callback({code=0,stdout=vim.json.encode({schema_version=1,source_id="pointer-source",ok=true,
      data={issues={{key="DEMO-1",fields={summary="Saved 日本語 selection"}}},start_at=0}})})
  ]], plugin, root)
  settle()
  for _, width in ipairs({80,35}) do
    rpc("nvim_ui_try_resize", width, 24)
    settle()
    lua([[
      vim.api.nvim_set_current_win(panel.win)
      for row,line in ipairs(vim.api.nvim_buf_get_lines(panel.buf,0,-1,false)) do
        if line:find("Saved 日本語",1,true) then vim.api.nvim_win_set_cursor(panel.win,{row,8});break end
      end
      saved_cursor=vim.api.nvim_win_get_cursor(panel.win)
      events={};vim.v.errmsg=""
      vim.cmd("redraw")
    ]])
    local point = lua([[local p=vim.fn.screenpos(fixture.win,2,5);return {p.row-1,p.col-1}]])
    assert(lua("return vim.api.nvim_get_current_win()==panel.win"))
    -- Queue both events together too: forwarding must precede release.
    lua([[local p=...
      vim.api.nvim_input_mouse("left","press","",0,p[1],p[2])
      vim.api.nvim_input_mouse("left","release","",0,p[1],p[2])
    ]], point)
    settle()
    lua([[
      assert(vim.v.errmsg=="",vim.v.errmsg)
      assert(#errors==0,vim.inspect(errors))
      assert(vim.api.nvim_get_current_win()==origin.win,"Files failed: "..vim.inspect(events))
      assert(vim.deep_equal(events,{"press","release","Files"}),vim.inspect(events))
      vim.cmd("Jira")
      assert(vim.api.nvim_get_current_win()==panel.win)
      assert(vim.deep_equal(vim.api.nvim_win_get_cursor(panel.win),saved_cursor))
      assert(#calls==1,"Returning to Jira refetched")
      assert(calls[1].options.env.TESSERA_JIRA_SOURCE_ID=="pointer-source")
    ]])
  end
  -- Native focus movement is the boundary between expr evaluation and <Cmd>.
  -- Change identities/geometry there, before the forwarded callback can run.
  for _, mutation in ipairs({ "resize", "tab", "close" }) do
    lua([[
      local mutation=...
      vim.api.nvim_set_current_win(panel.win);events={};vim.v.errmsg=""
      vim.api.nvim_create_autocmd("WinEnter",{once=true,callback=function()
        assert(vim.api.nvim_get_current_win()==fixture.win)
        if mutation=="resize" then vim.api.nvim_win_set_height(fixture.win,2)
        elseif mutation=="tab" then
          vim.api.nvim_set_current_win(origin.win)
          vim.api.nvim_set_current_win(panel.win)
        else vim.api.nvim_win_close(fixture.win,true) end
      end})
      vim.cmd("redraw")
    ]], mutation)
    local point = lua([[local p=vim.fn.screenpos(fixture.win,1,5);return {p.row-1,p.col-1}]])
    lua([[local p=...
      vim.api.nvim_input_mouse("left","press","",0,p[1],p[2])
      vim.api.nvim_input_mouse("left","release","",0,p[1],p[2])
    ]], point)
    settle()
    lua([[
      assert(vim.v.errmsg=="",vim.v.errmsg)
      assert(#errors==0,vim.inspect(errors))
      for _,event in ipairs(events) do assert(event~="press" and event~="Files",vim.inspect(events)) end
      assert(#calls==1)
    ]])
  end
end)
pcall(vim.rpcnotify, child, "nvim_command", "qa!")
if vim.fn.jobwait({ child }, 1000)[1] == -1 then pcall(vim.fn.jobstop, child) end
timer:stop(); timer:close()
if not ok then error(tostring(err) .. "\n" .. table.concat(stderr,"\n")) end
print("PASS: real content-focused Files pointer forwarding and retained Jira return")
vim.cmd("qa!")
