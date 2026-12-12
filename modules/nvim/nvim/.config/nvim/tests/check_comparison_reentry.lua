-- Real renderer reentry, derived from the independent BufEnter observation.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p'); root = assert(vim.uv.fs_realpath(root))
local function git(...)
  local args = { 'git', '-C', root }; vim.list_extend(args, { ... })
  local result = vim.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.trim(result.stdout)
end
git('init', '-qb', 'main')
local function commit(text)
  vim.fn.writefile({ text }, root .. '/file'); git('add', 'file')
  git('-c', 'user.name=Fixture', '-c', 'user.email=fixture@example.invalid',
    '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture')
  return git('rev-parse', 'HEAD')
end
local a, b = commit('old'), commit('new')
local index = vim.fn.readblob(root .. '/.git/index')
vim.fn.writefile({ 'working' }, root .. '/file')
for _, boundary in ipairs({ 'FileType', 'BufEnter', 'compare-wait', 'staged-wait' }) do
  local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
    '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')" },
    { rpc = true, cwd = root, env = { NVIM_UI = 'mobile', TESSERA_NVIM_REVIEW = 'none' } })
  local timer = vim.uv.new_timer()
  timer:start(30000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
  local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
  local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
  local ok, err = pcall(function()
    rpc('nvim_ui_attach', 80, 30, { rgb = true })
    lua([[
      local root,a,b,boundary=...
      AgentUI.open_file(root..'/file',true)
      fired=false;launches={};publications={}
      local producer=require('comparison_source')
      local publish=producer.publish
      producer.publish=function(ticket,metadata,...)
        publications[#publications+1]=metadata.title
        return publish(ticket,metadata,...)
      end
      local function newer()
        if fired then return end
        fired=true
        AgentLayout.git('working',nil,root,'Newer request')
      end
      local system=vim.system
      vim.system=function(argv,opts,callback)
        if argv[1]=='git' and argv[2]=='-C' and argv[3]==root then
          launches[#launches+1]=vim.deepcopy(argv)
        end
        local process=system(argv,opts,callback)
        if boundary:find('wait',1,true) and not fired and argv[4]=='rev-parse' then
          -- The actual endpoint process completes, then a synchronous waiter
          -- admits newer work before the older renderer resumes.
          return {wait=function(_, ...)
            local result=process:wait(...)
            newer()
            return result
          end}
        end
        return process
      end
      if boundary=='BufEnter' or boundary=='FileType'then
        vim.api.nvim_create_autocmd(boundary,{callback=function(event)
          local state=AgentLayout.state()
          if state and event.buf==state.patch then newer()end
        end})
      end
      if boundary=='staged-wait'then AgentLayout.git('staged',nil,root,'Older request')
      else AgentLayout.git('compare',a..'..'..b,root,'Older request')end
    ]], root, a, b, boundary)
    assert(vim.wait(8000, function()
      return lua([[local s=AgentLayout.state()
        local value=require('comparison_source').adapter().snapshot()
        return fired and s.kind=='working' and s.compare_title=='Newer request'
          and value~=nil and value.validate()==true]]) == true
    end, 20), boundary .. ': newer renderer did not win')
    lua([[
      local s=AgentLayout.state()
      assert(s.review.mode=='working' and s.review.title=='Newer request')
      assert(vim.api.nvim_win_get_buf(s.win)==s.patch)
      local text=table.concat(vim.api.nvim_buf_get_lines(s.patch,0,-1,false),'\n')
      assert(text:find('-new\n+working',1,true),text)
      assert(not text:find('-old',1,true),text)
      local diffs=0
      for _,argv in ipairs(launches)do
        if vim.tbl_contains(argv,'diff')then
          diffs=diffs+1
          assert(not vim.tbl_contains(argv,'--cached'),'older staged process launched')
          assert(argv[#argv]=='--no-color','older comparison process launched')
        end
      end
      assert(diffs==1,'expected only newer patch process: '..vim.inspect(launches))
      assert(#publications==1 and publications[1]=='Newer request','old publication attempted')
      local v=assert(require('comparison_source').adapter().snapshot())
      assert(v.comparison.kind=='working' and v.validate()==true)
    ]])
    assert(git('rev-parse', 'HEAD') == b)
    assert(vim.deep_equal(index, vim.fn.readblob(root .. '/.git/index')))
    assert(vim.fn.readfile(root .. '/file')[1] == 'working')
  end)
  if not ok then pcall(function() print(lua([[return vim.inspect({fired=fired,launches=launches,
    publications=publications,kind=AgentLayout.state().kind,title=AgentLayout.state().compare_title,
    messages=vim.fn.execute('messages')})]])) end) end
  vim.fn.jobstop(child); vim.fn.jobwait({ child }, 3000)
  timer:stop(); timer:close()
  assert(ok, boundary .. ': ' .. tostring(err))
end
vim.fn.delete(root, 'rf')
print('PASS actual FileType/BufEnter and endpoint-wait reentry: newer Working wins, no old patch launch/publication, Git unchanged')
