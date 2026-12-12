-- Actual Review reader + real host/native input. Only the external runtime
-- response is a fixture. Select an existing plugin/core explicitly.
local plugin = assert(vim.env.TESSERA_TEST_REVIEW_PLUGIN, 'Select TESSERA_TEST_REVIEW_PLUGIN (nvim directory)')
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
root = assert(vim.uv.fs_realpath(root))
vim.fn.writefile({ 'source line', 'second line' }, root .. '/source.txt')
assert(vim.system({ 'git', 'init', '-q', root }):wait().code == 0)
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n' },
  { rpc = true, cwd = root, env = { NVIM_UI = 'mobile', TESSERA_NVIM_REVIEW = 'none' } })
local timer = vim.uv.new_timer()
timer:start(45000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20), code)
end
local function click(win, line, col)
  local p = lua([[local win,line,col=...;vim.cmd.redraw()
    local p=vim.fn.screenpos(win,line,vim.fn.virtcol2col(win,line,col))
    assert(p.row>0 and p.col>0);return {p.row-1,p.col-1}]],win,line,col)
  rpc('nvim_input_mouse','left','press','',0,p[1],p[2])
  rpc('nvim_input_mouse','left','release','',0,p[1],p[2])
end
local function control_id(id)
  local at = lua([[local id=...;local r=require('panel_chrome').current()
    for _,t in ipairs(r.targets)do if t.id==id then
      return {r.chrome,math.floor((t.top+t.bottom)/2),t.first+1}
    end end;error('control unavailable: '..id)]],id)
  click(unpack(at))
end
local function refresh()
  control_id('nav:actions')
  wait('return AgentLayout.popup~=nil')
  local at = lua([[local p=AgentLayout.popup
    for index,e in ipairs(p.entries)do if e.label=='Refresh status'then
      local row=(index-1)*p.card_height+math.floor(p.card_height/2)+1
      p.picker.list:view(row,row);p.picker.list:update();vim.cmd.redraw()
      return {p.win,p.picker.list:idx2row(row),4}
    end end;error('Refresh status unavailable')]])
  click(unpack(at))
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach',35,24,{rgb=true})
  lua([[
    local plugin,root=...
    local host=vim.fn.stdpath('config')
    vim.opt.runtimepath:prepend(host)
    dofile(host..'/tests/panel_test_init.lua')
    vim.pack.add=function(specs)
      for _,spec in ipairs(specs)do
        local src=type(spec)=='table' and spec.src or spec
        vim.cmd('packadd '..assert(src:match('/([^/]+)$')))
      end
    end
    vim.v.errmsg=''
    _G.initial_fileexplorer=vim.fn.exists('#FileExplorer')
    local wrapper,native=root..'/fixture-pln',root..'/fixture-runtime'
    for _,path in ipairs({wrapper,native})do
      vim.fn.writefile({'#!/bin/sh','exit 97'},path);assert(vim.uv.fs_chmod(path,493))
    end
    local patch={'diff --git a/source.txt b/source.txt','--- a/source.txt','+++ b/source.txt','@@ -1,60 +1,60 @@'}
    for i=1,60 do patch[#patch+1]='+saved patch line '..i end
    vim.fn.writefile(patch,root..'/saved.patch')
    _G.iteration={id='fixture-turn',status='completed',boundary='prompt-stop',
      patch=root..'/saved.patch',patch_exists=true,files={{path='source.txt'}}}
    _G.requests,_G.runtime_error=0,false
    _G.notifications={}
    vim.notify=function(message,level)
      notifications[#notifications+1]={message=message,level=level}
    end
    local system=vim.system
    vim.system=function(argv,opts,callback)
      if argv[1]=='git' and argv[2]=='-C' and argv[3]==root and argv[4]=='rev-parse'
        and argv[5]=='--show-toplevel' then return system(argv,opts,callback) end
      if argv[1]~=wrapper then
        local result={code=1,stdout='',stderr='offline fixture'}
        if callback then vim.schedule(function()callback(result)end)end
        return {wait=function()return result end,kill=function()end}
      end
      local result={code=0,stdout='{}',stderr=''}
      if argv[2]=='--help'then result.stdout='Tessera wrapper protocol: 1\n --capabilities --json\n'
      elseif argv[2]=='--capabilities'then result.stdout=vim.json.encode({
        schema_version=1,product='tessera-review',wrapper_protocol=1,runtime_executable=native,
        protocols={last_turn=1,assignment=1}})
      elseif argv[2]=='turn' and argv[3]=='current'then
        requests=requests+1
        if runtime_error then result.code=1;result.stderr='fixture status unavailable'
        else result.stdout=vim.json.encode({version=1,worktree=root,current=vim.NIL,
          latest=iteration,iterations={iteration}}) end
      else error('unexpected runtime operation') end
      if callback then vim.schedule(function()callback(result)end)end
      return {wait=function()return result end,kill=function()end}
    end
    dofile(host..'/init.lua')
    -- Attribute the E216 boundary without clearing error state after setup.
    require('neo-tree').ensure_config()
    assert(vim.v.errmsg=='',vim.v.errmsg)
    AgentLayout.set_mode('mobile')
    AgentUI.open_file(root..'/source.txt',true)
    vim.o.mousetime=0
    _G.origin={tab=vim.api.nvim_get_current_tabpage(),win=vim.api.nvim_get_current_win(),
      buf=vim.api.nvim_get_current_buf(),root=root,revisions={'working'}}
    vim.opt.runtimepath:prepend(plugin)
    require('tessera_review').setup({notes=false,last_turn=true,pln=wrapper,runtime=native})
    require('tessera_review.runtime').probe(function()_G.probed=true end)
  ]], plugin, root)
  wait('return probed==true')
  lua([[
    _G.turn=require('tessera_review.last_turn')
    turn.open_iteration(iteration,origin)
    if turn.timer then vim.fn.timer_stop(turn.timer);turn.timer=nil end
    _G.reader=assert(turn.reader)
    assert(vim.api.nvim_get_current_win()==reader.win,'fixture must begin in actual content focus')
  ]])
  wait('return turn.reader and turn.reader.handle~=nil')
  for _, width in ipairs({35,80,120}) do
    rpc('nvim_ui_try_resize',width,24)
    wait('return vim.api.nvim_win_get_width(reader.win)==vim.o.columns')
    local before = lua('return requests')
    refresh()
    wait('return requests=='..(before+1)..' and not turn.polling')
    wait([[return vim.fn.getwininfo(reader.win)[1].winbar==0 and vim.wo[reader.win].winbar=='']])
    lua([[
      local r=require('panel_chrome').current()
      assert(vim.fn.getwininfo(r.chrome)[1].winbar==0)
      assert(vim.fn.getwininfo(reader.win)[1].height>=15)
      assert(vim.api.nvim_get_current_win()==reader.win)
      assert(vim.api.nvim_buf_get_lines(reader.buf,0,1,false)[1]=='diff --git a/source.txt b/source.txt')
    ]])
  end
  -- The failure path writes only a status winbar (no reader:set repaint).
  lua('runtime_error=true')
  local before=lua('return requests')
  refresh()
  wait('return requests=='..(before+1)..' and not turn.polling')
  wait("return vim.wo[reader.win].winbar=='' and vim.fn.getwininfo(reader.win)[1].winbar==0")
  lua([[
    assert(vim.api.nvim_get_current_win()==reader.win)
    assert(vim.v.errmsg=='',vim.v.errmsg)
    reader:close()
  ]])
  wait('return turn.reader==nil')
  lua([[assert(vim.v.errmsg=='',vim.v.errmsg)
    assert(not vim.fn.execute('messages'):find('E216',1,true))
    require('tessera_review').teardown()]])
end)
if not ok then pcall(function()print(lua([[return vim.inspect({messages=vim.fn.execute('messages'),
  errmsg=vim.v.errmsg,requests=requests,notices=notifications,
  model=reader and reader:model(),revision=reader and reader.revision,
  host=require('panel_chrome').current() and require('panel_chrome').current().store:getState(),
  header=reader and vim.api.nvim_win_is_valid(reader.win) and vim.wo[reader.win].winbar})]]))end)end
vim.fn.jobstop(child);vim.fn.jobwait({child},3000);timer:stop();timer:close();vim.fn.delete(root,'rf')
if not ok then error(err) end
print('PASS actual Review Refresh/status-failure zero-winbar at 35/80/120, content-focused native actions and FileExplorer setup')
