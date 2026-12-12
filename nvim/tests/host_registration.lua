-- Opt-in actual-host composition. Uses installed dependencies; never installs.
local plugin = assert(vim.env.TESSERA_JIRA_TEST_PLUGIN)
local host = assert(vim.env.TESSERA_JIRA_TEST_HOST, "Set TESSERA_JIRA_TEST_HOST to the host Neovim config directory")
local packages = assert(vim.env.TESSERA_JIRA_TEST_PACK, "Set TESSERA_JIRA_TEST_PACK to an installed site/pack/core/opt directory")
local sandbox = assert(vim.env.TESSERA_JIRA_TEST_SANDBOX)
for _, order in ipairs({ "host-first", "module-first" }) do
  local root = sandbox .. "/" .. order
  vim.fn.mkdir(root .. "/disabled", "p", 448)
  root = assert(vim.uv.fs_realpath(root))
  vim.fn.writefile({ "fixture", "second line" }, root .. "/file")
  vim.fn.writefile({ "disabled fixture" }, root .. "/disabled/file")
  local stderr = {}
  local child = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "-u", "NONE", "-i", "NONE", "-n" },
    { rpc = true, cwd = root, env = { NVIM_UI = "desktop" },
      on_stderr = function(_, data) vim.list_extend(stderr, data) end })
  local pid = vim.fn.jobpid(child)
  local timer = vim.uv.new_timer()
  timer:start(40000, 0, function() vim.uv.kill(pid, 15) end)
  local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
  local function lua(code, ...) return rpc("nvim_exec_lua", code, { ... }) end
  local function settle() vim.wait(120, function() return false end) end
  local stage = "startup"
  local ok, err = pcall(function()
    rpc("nvim_ui_attach", 100, 35, { rgb = true })
    lua([[
      local plugin,host,packages,root,order=...
      api=vim.api;calls={}
      vim.fn.mkdir(vim.fn.stdpath("data"),"p",448)
      fixture_notifications={}
      vim.notify=function(message) fixture_notifications[#fixture_notifications+1]=message end
      vim.o.mousetime=0
      vim.system=function(argv,options,callback)
        if argv[1]=="fixture-jira-access" then
          calls[#calls+1]={argv=argv,options=options,callback=callback}
          return {kill=function() end}
        end
        local result={code=1,stdout="",stderr="offline host fixture"}
        if callback then vim.schedule(function() callback(result) end) end
        return {kill=function() end,wait=function() return result end}
      end
      local function load_host()
        vim.opt.runtimepath:prepend(host)
        dofile(host.."/tests/panel_test_init.lua")
        -- Native packadd loads only explicitly supplied existing local packages.
        -- Do not invoke vim.pack's installation/update path in this fixture.
        vim.opt.packpath:prepend(vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(packages))))
        vim.pack.add=function(specs)
          for _,spec in ipairs(specs) do
            local src=type(spec)=="table" and spec.src or spec
            local name=src:match("/([^/]+)$")
            assert(vim.fn.isdirectory(packages.."/"..name)==1,"Missing installed dependency "..name)
            vim.cmd("packadd "..name)
          end
        end
        dofile(host.."/init.lua")
      end
      local function load_jira()
        vim.opt.runtimepath:prepend(plugin)
        vim.cmd("runtime plugin/tessera_jira.lua")
        jira=require("tessera_jira")
        jira.setup({profiles={fixture={source_id="actual-host-source",command={"fixture-jira-access"}}},
          projects={[root]="fixture",[root.."/disabled"]=false}})
      end
      vim.cmd("edit "..vim.fn.fnameescape(root.."/file"))
      origin={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),tab=api.nvim_get_current_tabpage()}
      if order=="host-first" then load_host();load_jira()
      else
        load_jira()
        vim.cmd("TesseraJira")
        panel={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),tab=api.nvim_get_current_tabpage()}
        api.nvim_win_set_cursor(panel.win,{2,3})
        saved_cursor=api.nvim_win_get_cursor(panel.win)
        saved_lines=api.nvim_buf_get_lines(panel.buf,0,-1,false)
        assert(vim.b[panel.buf].tessera_jira_chrome.owner=="standalone")
        load_host()
      end
      registry=require("module_registry")
      assert(AgentLayout.register_module)
    ]], plugin, host, packages, root, order)
    settle()
    local mode = rpc("nvim_get_mode")
    if mode.blocking then
      error("Unexpected blocking editor mode: " .. vim.inspect(mode))
    end
    stage = "registration and frozen context"
    lua([[
      local snapshot=AgentLayout.module_snapshot()
      local count=0
      for i=1,#snapshot do if snapshot[i].id=="jira" then count=count+1 end end
      assert(count==1)
      local context=assert(AgentLayout.capture_context(origin.win))
      assert(type(context)=="userdata")
      assert(not AgentLayout.context_valid({version=1,win=context.win,buf=context.buf}))
      assert(not pcall(function() context.cursor[1]=99 end))
      jira.open({version=1,win=context.win,buf=context.buf})
    ]])
    if order == "module-first" then
      stage = "late host handoff"
      lua([[
        api.nvim_set_current_win(panel.win);jira.reconcile()
        assert(vim.b[panel.buf].tessera_jira_chrome.owner=="host")
        assert(api.nvim_win_get_buf(panel.win)==panel.buf)
        assert(vim.deep_equal(api.nvim_win_get_cursor(panel.win),saved_cursor))
        assert(vim.deep_equal(api.nvim_buf_get_lines(panel.buf,0,-1,false),saved_lines))
        assert(#calls==1)
      ]])
    else
      stage = "initial registry navigation"
      lua("api.nvim_set_current_win(origin.win)")
      settle()
      lua([[
        local batch,reason=registry.begin(origin.win)
        assert(batch,tostring(reason))
        for _,surface in ipairs({"activity","general","context"}) do
          local entries=registry.entries(surface,batch)
          local count=0;for _,entry in ipairs(entries) do if entry.module=="jira" then count=count+1 end end
          assert(count==1)
        end
        local entries=registry.entries("general",batch)
        assert(entries[1].enabled)
        assert(registry.dispatch(entries[1].token))
        panel={win=api.nvim_get_current_win(),buf=api.nvim_get_current_buf(),tab=api.nvim_get_current_tabpage()}
      ]])
    end
    lua([[
      local call=calls[1]
      assert(#calls==1 and call.options.cwd==...)
      assert(call.options.env.TESSERA_JIRA_SOURCE_ID=="actual-host-source")
      call.callback({code=0,stdout=vim.json.encode({schema_version=1,source_id="actual-host-source",ok=true,
        data={issues={{key="DEMO-1",fields={summary="Frozen actual-host source"}}},start_at=0}})})
    ]], root)
    settle()
    stage = "deduplicated navigation"
    lua([[
      local count=0
      for _,win in ipairs(api.nvim_tabpage_list_wins(panel.tab)) do
        if vim.w[win].tessera_panel_role=="chrome" then count=count+1 end
      end
      assert(count==1)
      api.nvim_set_current_win(origin.win)
      AgentUI.show_activity()
    ]])
    settle()
    lua([[
      local n=0
      for _,item in ipairs(AgentUI.activity_items or {}) do
        if item[2]=="module:jira:main" then n=n+1 end
        assert(item[2]~="jira","Legacy Jira entry was not suppressed")
      end
      local c=AgentLayout.capture_context(origin.win)
      local _,status=require("tessera_jira.config").cached(c)
      assert(n==1,"Missing/duplicate module activity entry: "..n.." "..vim.inspect({
        items=AgentUI.activity_items,source=c and c.name,status=status,
        entries=registry.entries("activity"),notifications=fixture_notifications}))
      local batch=assert(registry.begin(origin.win))
      local entry=registry.entries("general",batch)[1]
      assert(entry.module=="jira" and registry.dispatch(entry.token))
      assert(api.nvim_get_current_win()==panel.win and #calls==1)
      saved_cursor=api.nvim_win_get_cursor(panel.win)
    ]])
    for _, mode in ipairs({ "desktop", "mobile" }) do
      stage = mode .. " Files pointer and return"
      lua("AgentLayout.set_mode(...)", mode)
      rpc("nvim_ui_try_resize", mode == "mobile" and 35 or 100, mode == "mobile" and 24 or 35)
      settle()
      local point = lua([[
        api.nvim_set_current_win(panel.win)
        local record=assert(require("panel_chrome").current())
        vim.cmd("redraw")
        for _,target in ipairs(record.targets) do if target.id=="nav:files" then
          local row=math.floor((target.top+target.bottom)/2)
          local col=vim.fn.virtcol2col(record.chrome,row,target.first+1)
          local pos=vim.fn.screenpos(record.chrome,row,col)
          return {pos.row-1,pos.col-1}
        end end
        error("Missing Files target")
      ]])
      rpc("nvim_input_mouse", "left", "press", "", 0, point[1], point[2])
      rpc("nvim_input_mouse", "left", "release", "", 0, point[1], point[2])
      settle()
      lua([[
        assert(api.nvim_get_current_tabpage()==origin.tab,"Files did not return")
        assert(#calls==1)
        -- Mobile host may rehost its file editor; use its current explicit source.
        local source=api.nvim_get_current_win()
        local batch=assert(registry.begin(source))
        local entries=registry.entries("general",batch)
        local entry
        for _,value in ipairs(entries) do if value.module=="jira" then assert(not entry);entry=value end end
        assert(entry and registry.dispatch(entry.token))
        assert(api.nvim_get_current_win()==panel.win and #calls==1)
        assert(vim.deep_equal(api.nvim_win_get_cursor(panel.win),saved_cursor))
        assert(vim.v.errmsg=="",vim.v.errmsg)
      ]])
    end
    stage = "disabled project and stale context"
    lua([[
      jira.teardown()
      AgentLayout.set_mode("desktop")
    ]])
    rpc("nvim_ui_try_resize", 100, 35)
    settle()
    lua([[
      local root=...
      AgentUI.editor()
      vim.cmd("edit "..vim.fn.fnameescape(root.."/disabled/file"))
      jira.setup({profiles={fixture={source_id="actual-host-source",command={"fixture-jira-access"}}},
        projects={[root]="fixture",[root.."/disabled"]=false}})
      local batch=assert(registry.begin(api.nvim_get_current_win()))
      for _,surface in ipairs({"activity","general","context"}) do
        for _,entry in ipairs(registry.entries(surface,batch)) do assert(entry.module~="jira") end
      end
      vim.cmd("edit "..vim.fn.fnameescape(root.."/file"))
    ]], root)
    settle()
    lua([[
      local source=api.nvim_get_current_win()
      local context=AgentLayout.capture_context(source)
      local batch=assert(registry.begin(source))
      local entry=registry.entries("general",batch)[1]
      assert(entry and entry.module=="jira")
      api.nvim_buf_set_name(api.nvim_get_current_buf(),... .."/changed-before-click")
      assert(not AgentLayout.context_valid(context))
      assert(not registry.dispatch(entry.token))
      jira.open(context)
      assert(#calls==1)
      local replacement_context=AgentLayout.capture_context(source)
      batch=assert(registry.begin(source))
      entry=registry.entries("general",batch)[1]
      assert(entry and entry.module=="jira")
      api.nvim_win_set_buf(source,api.nvim_create_buf(true,false))
      assert(not AgentLayout.context_valid(replacement_context))
      assert(not registry.dispatch(entry.token))
      jira.open(replacement_context)
      assert(#calls==1)
      jira.teardown()
    ]], root)
  end)
  pcall(vim.rpcnotify, child, "nvim_command", "qa!")
  if vim.fn.jobwait({ child }, 1000)[1] == -1 then pcall(vim.fn.jobstop, child) end
  timer:stop();timer:close()
  if not ok then error(order .. " / " .. stage .. ": " .. tostring(err) .. "\n" .. table.concat(stderr, "\n")) end
end
print("PASS: actual host registry/context/panel composition, both load orders, Files/Jira no-refetch and disabled/stale sources")
vim.cmd("qa!")
