-- Real host, chrome and pointer events. The only runtime is a local double.
local dir = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(debug.getinfo(1,'S').source:sub(2), ':p')))
local host = assert(vim.env.TESSERA_TEST_HOST_NVIM)
local pack = assert(vim.env.TESSERA_TEST_NATIVE_PACK)
assert(vim.env.TESSERA_TEST_UI_CORE and vim.env.TESSERA_TEST_PRESENTATION)
local base = vim.fn.tempname()
vim.fn.mkdir(base, 'p')
base = assert(vim.uv.fs_realpath(base))
assert(vim.system({'git','init','-q',base}):wait().code == 0)
local function run(mode,width)
  local child = vim.fn.jobstart({ vim.v.progpath, '--embed','--headless','-u','NONE','-i','NONE','-n' },
    { rpc=true, cwd=base, env={ HOME=base, NVIM_UI=mode, TESSERA_NVIM_REVIEW='none',
      XDG_CONFIG_HOME=base..'/config', XDG_DATA_HOME=base..'/data', XDG_STATE_HOME=base..'/state',
      XDG_CACHE_HOME=base..'/cache' } })
  local function rpc(method,...) return vim.rpcrequest(child,method,...) end
  local function lua(code,...) return rpc('nvim_exec_lua',code,{...}) end
  local function wait(code)
    assert(vim.wait(4000,function()
      if rpc('nvim_get_mode').blocking then
        rpc('nvim_input','q<CR>')
        error(lua('return vim.fn.execute("messages")'))
      end
      return lua(code)==true
    end,30),code..lua('return vim.fn.execute("messages")..vim.inspect(vim.api.nvim_buf_get_lines(0,0,-1,false))'))
  end
  local function tap(win,row,col)
    local pos=lua('local w,r,c=...;vim.cmd.redraw();local p=vim.api.nvim_win_get_position(w);return {p[1]+r,p[2]+c}',win,row,col)
    assert(pos[1]>0 and pos[2]>0)
    for _,phase in ipairs({'press','release'}) do
      rpc('nvim_input_mouse','left',phase,'',0,pos[1]-1,pos[2]-1)
      vim.wait(60,function() return false end)
    end
  end
  local function button(id)
    tap(unpack(lua([[local p=require('panel_chrome').current()
      for _,c in ipairs(p.targets) do if c.id=='action:'..(...) then return {p.chrome,math.floor((c.top+c.bottom)/2),c.first+1} end end
      error(vim.inspect(p.targets))]],id)))
  end
  local ok,err=xpcall(function()
    rpc('nvim_ui_attach',width,24,{rgb=true})
    lua([[
      local host,plugin,pack,base=...
      vim.notify=function(msg,level) if level==vim.log.levels.ERROR then error(msg) end end
      vim.opt.runtimepath:prepend(host)
      vim.opt.runtimepath:prepend(plugin)
      dofile(host..'/tests/panel_test_init.lua')
      vim.pack.add=function(specs)
        for _,spec in ipairs(specs) do
          local path=pack..'/'..(type(spec)=='table' and spec.src or spec):match('/([^/]+)$')
          vim.opt.runtimepath:append(path)
          for _,entry in ipairs(vim.fn.glob(path..'/plugin/**/*.lua',false,true)) do dofile(entry) end
        end
      end
      local wrapper,binary=base..'/pln',base..'/native'
      for _,path in ipairs({wrapper,binary}) do
        vim.fn.writefile({'#!/bin/sh','exit 90'},path);assert(vim.uv.fs_chmod(path,448))
      end
      local system=vim.system
      sends,reads={},0
      vim.system=function(argv,opts,done)
        if argv[1]~=wrapper then return system(argv,opts,done) end
        assert(opts.cwd==base and opts.env.TESSERA_REVIEW_RUNTIME==binary)
        local data
        if argv[2]=='--help' then data='Usage\nTessera wrapper protocol: 1\n  --capabilities --json\n'
        elseif argv[2]=='--capabilities' then data={product='tessera-review',runtime_executable=binary,
          wrapper_protocol=1,schema_version=1,protocols={agent_message=1,last_turn=1}}
        elseif argv[2]=='turn' then
          reads=reads+1
          data={version=1,worktree=base,assigned={host='fixture',session='A'},
            iterations={{harness='fixture',session='B',status='running'},
              {harness='fixture',session='A',id='latest',status='completed'}},
            last_message=older and {host='fixture',session='A',turn='old',
              body='First paragraph\n\n'..string.rep('Long detail ',14)..'End of reply'}
              or {host='fixture',session='B',body='Foreign reply'}}
        else
          assert(argv[2]=='agent' and argv[3]=='--message')
          local packet=vim.json.decode(opts.stdin)
          assert(packet.worktree==base and packet.to.session=='A' and packet.body=='Test request')
          sends[#sends+1]=packet
          data={version=1,worktree=base,key=packet.key,to=packet.to,status=#sends==1 and 'unconfirmed' or 'accepted'}
        end
        vim.schedule(function() done({code=0,stdout=type(data)=='table' and vim.json.encode(data) or data}) end)
        return {}
      end
      agent=require('tessera_agent')
      local function setup()
        agent.setup({pln=wrapper,runtime=binary,messages=true,activity=function(root,to)
          return {worktree=root,host=to.host,session=waiting and 'A' or 'B',status='waiting',message='Reply?'}
        end})
      end
      if vim.env.NVIM_UI=='mobile' then setup() end
      dofile(host..'/init.lua')
      if vim.env.NVIM_UI=='desktop' then setup() end
      vim.o.mousetime=0
      function content() return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\n') end
    ]],host,dir,pack,base)
    if mode=='mobile' then
      wait([[local s=AgentLayout.state();if not s or not s.start then return false end
        for _,c in ipairs(s.controls) do if c.key=='agent:main' then start={s.toolbar,c.top+1,c.first+1};return true end end]])
      lua('assert(reads==0)')
      tap(unpack(lua([[local s=AgentLayout.state()
        for _,c in ipairs(s.controls) do
          if c.key=='project_refresh' then return {s.toolbar,2,c.first+1} end
        end]])))
      wait([[local s=AgentLayout.state()
        local text=table.concat(s.toolbar_lines)
        return reads==1 and #sends==0 and (text:find('Done',1,true) or text:find('Turn completed',1,true))~=nil
          and not text:find('Waiting') and not text:find('Foreign reply')]])
      tap(unpack(lua('return start')))
    else
      lua([[for _,entry in ipairs(AgentLayout.module_actions('activity',vim.api.nvim_get_current_win())) do
        if entry.id=='agent:main' then assert(entry.action());return end end;error('missing module')]])
    end
    wait([[return content():find('Turn completed',1,true)~=nil]])
    lua([[assert(not content():find('Foreign reply') and not content():find('Reply?'));older=true]])
    tap(lua('return require("panel_chrome").current().win'),1,3)
    wait([[return content():find('Earlier reply',1,true)~=nil and content():find('   First ',1,true)~=nil]])
    lua([[assert(not content():find('◌',1,true) and not content():find('End of reply',1,true)
      and (vim.api.nvim_win_get_width(0)<18 or content():find('First paragraph',1,true)))]])
    local reply=lua([[vim.cmd.redraw()
      local win=vim.api.nvim_get_current_win()
      local pos=vim.api.nvim_win_get_position(win)
      for i,line in ipairs(vim.api.nvim_buf_get_lines(0,0,-1,false)) do
        if line:find('Earlier reply',1,true) then
          local p=vim.fn.screenpos(win,i,1)
          return {win,p.row-pos[1],p.col-pos[2]+2}
        end
      end]])
    tap(unpack(reply))
    wait([[return content():find('First paragraph\n\n',1,true)~=nil and content():find('End of reply',1,true)~=nil]])
    lua('before_back=reads')
    button('back')
    wait([[return content():find('Turn completed',1,true)~=nil and reads==before_back]])
    lua('waiting=true')
    if mode=='desktop' then
      tap(lua('return require("panel_chrome").current().win'),1,3)
    else button('refresh') end
    wait([[return content():find('Waiting for reply',1,true)~=nil and content():find('Reply?',1,true)~=nil]])
    lua([[assert(not content():find('Earlier reply') and not content():find('End of reply'))]])
    if mode=='mobile' then
      button('message')
      wait([[return vim.fn.mode()=='i']])
      if width==35 then
        rpc('nvim_input',string.rep('Check this. ',24))
        wait([[return #vim.api.nvim_get_current_line()==288]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.submit+1}]])))
        wait([[return content():find('Preview · not sent',1,true)~=nil]])
        rpc('nvim_ui_try_resize',68,6)
        wait([[local p=require('panel_chrome').current();return vim.api.nvim_win_get_height(p.chrome)==1
          and vim.api.nvim_win_get_width(p.chrome)==68]])
        button('send')
        wait([[local d=require('mobile_dialog').current;return d and d.confirm and d.pages>1 and #sends==0]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.submit+1}]])))
        wait([[return require('mobile_dialog').current.page==2 and #sends==0]])
        rpc('nvim_ui_try_resize',35,24)
        wait([[local d=require('mobile_dialog').current;return d.width==33 and d.page==1 and #sends==0]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,3}]])))
        wait([[return not require('mobile_dialog').current and #sends==0]])
        button('edit')
        wait([[return vim.fn.mode()=='i' and #vim.api.nvim_get_current_line()==288]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.split+3}]])))
        wait([[return vim.api.nvim_get_current_line()=='' and vim.fn.mode()=='i']])
      end
      rpc('nvim_input','Test request')
      wait([[return vim.api.nvim_get_current_line()=='Test request']])
      tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.submit+1}]])))
      wait([[return content():find('Preview · not sent',1,true)~=nil]])
      if width==35 then
        rpc('nvim_ui_try_resize',20,12)
        wait([[return vim.api.nvim_win_get_width(0)==20]])
        button('send')
        wait([[local d=require('mobile_dialog').current;return d and d.confirm and d.pages>1 and #sends==0]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.submit+1}]])))
        lua([[assert(#sends==0 and require('mobile_dialog').current.page==1)]])
        tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,3}]])))
        wait([[return not require('mobile_dialog').current and #sends==0]])
        rpc('nvim_ui_try_resize',width,24)
        wait([[return vim.api.nvim_win_get_width(0)==35]])
      end
      button('back')
      wait([[return #sends==0 and content():find('Resume draft',1,true)~=nil]])
      button('message')
      wait([[return vim.fn.mode()=='i' and vim.api.nvim_get_current_line()=='Test request']])
      tap(unpack(lua([[local d=require('mobile_dialog').current;return {d.buttons,2,d.submit+1}]])))
      wait([[return content():find('Preview · not sent',1,true)~=nil]])
      button('send')
      wait([[return #sends==1 and content():find('Delivery not confirmed',1,true)~=nil]])
      button('send')
      wait([[return #sends==2 and vim.deep_equal(sends[1],sends[2]) and content():find('Accepted by Inbox',1,true)~=nil]])
    end
    rpc('nvim_ui_try_resize',20,12)
    wait([[local p=require('panel_chrome').current();return vim.o.columns==20 and p and vim.wo[p.win].wrap==true]])
    vim.wait(120,function() return false end)
    wait([[local p=require('panel_chrome').current()
      return vim.api.nvim_win_get_width(p.chrome)==20 and vim.api.nvim_win_get_width(p.win)==20]])
    button('back')
    wait([[return vim.bo.filetype~='tessera-agent' and #vim.api.nvim_list_tabpages()==1]])
    lua('agent.teardown();assert(not require("module_registry").owns("agent"))')
  end,debug.traceback)
  vim.fn.jobstop(child)
  assert(ok,err)
  print('PASS Agent '..mode..' '..width)
end
local ok,err=xpcall(function()
  for _,width in ipairs({35,80,120}) do run('mobile',width) end
  for _,width in ipairs({35,80}) do run('desktop',width) end
end,debug.traceback)
vim.fn.delete(base,'rf')
assert(ok,err)
