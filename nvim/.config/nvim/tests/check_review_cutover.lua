-- Full default host load graph, with an explicitly selected actual plugin/core.
local plugin = assert(vim.env.TESSERA_TEST_REVIEW_PLUGIN, 'Select the Review nvim directory')
assert(vim.env.TESSERA_TEST_UI_CORE, 'Select UI Core explicitly')
for _, order in ipairs({ 'absent', 'host-first', 'plugin-first' }) do
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, 'p')
  root = assert(vim.uv.fs_realpath(root))
  vim.fn.writefile({ 'original source' }, root .. '/file')
  vim.fn.writefile({ '#!/bin/sh', 'exit 97' }, root .. '/pln')
  assert(vim.uv.fs_chmod(root .. '/pln', 493))
  assert(vim.system({ 'git', 'init', '-q', root }):wait().code == 0)
  local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', 'NONE', '-i', 'NONE', '-n' },
    { rpc = true, cwd = root, env = { PATH = root .. ':' .. vim.env.PATH, TESSERA_NVIM_REVIEW = 'plannotator' } })
  local timer = vim.uv.new_timer()
  timer:start(40000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
  local function lua(code, ...) return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... }) end
  local ok, err = pcall(function()
    vim.rpcrequest(child, 'nvim_ui_attach', 100, 35, { rgb = true })
    lua([[
      local plugin,root,order=...
      local host=vim.fn.stdpath('config')
      vim.opt.runtimepath:prepend(host)
      dofile(host..'/tests/panel_test_init.lua')
      _G.legacy={'browser_review','review_notes','notes_panel','last_turn','review_welcome'}
      for _,name in ipairs(legacy)do package.preload[name]=function()error('legacy import: '..name)end end
      vim.pack.add=function(specs)
        for _,spec in ipairs(specs)do
          vim.cmd('packadd '..assert((type(spec)=='table' and spec.src or spec):match('/([^/]+)$')))
        end
      end
      _G.calls={}
      vim.system=function(argv,opts,callback)
        calls[#calls+1]=argv
        assert(not tostring(argv[1]):find('pln',1,true),'unexpected runtime probe')
        local result={code=1,stdout='',stderr='offline cutover fixture'}
        if callback then vim.schedule(function()callback(result)end)end
        return {wait=function()return result end,kill=function()end}
      end
      vim.notify=function()end
      _G.user_calls=0
      for _,name in ipairs({'Jira','ReviewScope','Changes'})do
        vim.api.nvim_create_user_command(name,function()user_calls=user_calls+1 end,{desc='user sentinel'})
      end
      if order~='absent'then
        vim.opt.runtimepath:prepend(plugin)
        vim.api.nvim_create_user_command('Review',function()user_calls=user_calls+1 end,{desc='user sentinel'})
      end
      _G.configure=function()
        require('tessera_review').setup({notes=true,last_turn=true,pln=root..'/pln',runtime=root..'/pln'})
      end
      if order=='plugin-first'then configure()end
      dofile(host..'/init.lua')
      if order=='host-first'then configure()end
      AgentUI.open_file(root..'/file',true)
      _G.source_win=vim.api.nvim_get_current_win()
    ]], plugin, root, order)
    vim.wait(100, function() return false end)
    lua([[
      local order=...
      local registry=require('module_registry')
      local function clean()
        for _,name in ipairs(legacy)do assert(not package.loaded[name],name)end
        for _,argv in ipairs(calls)do assert(not tostring(argv[1]):find('pln',1,true))end
      end
      clean()
      assert(vim.fn.executable('pln')==1)
      assert(AgentUI.jira==nil and AgentUI.browser_review==nil)
      for _,name in ipairs({'Jira','ReviewScope','Changes'})do
        assert(vim.api.nvim_get_commands({})[name].definition=='user sentinel',name)
        vim.cmd(name)
      end
      assert(user_calls==3)
      if order=='absent'then
        assert(#registry.snapshot()==0)
        for _,name in ipairs({'Review','ReviewUncommitted','ReviewInbox','ReviewNotes','LastTurn','BrowserReviewResult'})do
          assert(vim.api.nvim_get_commands({})[name]==nil,name)
        end
      else
        assert(registry.owns('review'))
        assert(vim.api.nvim_get_commands({}).Review.definition=='user sentinel')
        assert(vim.api.nvim_get_commands({}).ReviewUncommitted.definition=='Tessera Review: ReviewUncommitted')
        local handle=require('tessera_review.registration').handle
        registry.ready()
        assert(handle==require('tessera_review.registration').handle)
      end
      -- Command/filetype presence is not module discovery.
      vim.bo.filetype='tessera_jira'
      for _,mode in ipairs({'desktop','mobile'})do
        AgentLayout.set_mode(mode)
        AgentUI.build_menu()
        AgentUI.tabline();AgentUI.winbar();AgentUI.render()
        local batch=assert(registry.begin(vim.api.nvim_get_current_win()))
        local seen={}
        for _,entry in ipairs(registry.entries('general',batch))do
          assert(not seen[entry.id],entry.id);seen[entry.id]=true
          if order=='absent'then error('absent plugin contribution')end
          assert(not entry.enabled,'unprobed runtime enabled')
        end
      end
      vim.api.nvim_exec_autocmds('CursorHold',{})
      vim.api.nvim_exec_autocmds('FocusGained',{})
      clean()
      if order~='absent'then
        require('tessera_review').teardown()
        assert(not registry.owns('review'))
        assert(vim.api.nvim_get_commands({}).Review.definition=='user sentinel')
      end
      clean()
    ]], order)
    assert(vim.fn.readfile(root .. '/file')[1] == 'original source')
  end)
  vim.fn.jobstop(child)
  vim.fn.jobwait({ child }, 3000)
  timer:stop(); timer:close()
  vim.fn.delete(root, 'rf')
  assert(ok, order .. ': ' .. tostring(err))
end
print('PASS full-host optional absence, both load orders, user commands, no legacy imports/probes and cached registry')
