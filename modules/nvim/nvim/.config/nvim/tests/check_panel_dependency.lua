-- Availability fixtures only: never mock shared Store semantics.
local root = vim.fn.tempname()
vim.fn.mkdir(root, 'p')
vim.fn.writefile({ 'file survives' }, root .. '/file.txt')
vim.fn.writefile({ 'draft survives', 'receipt survives' }, root .. '/persisted.txt')
for _, mode in ipairs({ 'missing', 'incompatible', 'invalid_surface', 'invalid_store', 'construction_failure' }) do
  print('CHECK dependency ' .. mode)
  local bootstrap = [[
    dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')
    _G.dependency_notices={}
    vim.notify=function(message)dependency_notices[#dependency_notices+1]=message end
    package.preload.tessera_ui_core=function()
      local mode=vim.env.TESSERA_TEST_CORE_CASE
      if mode=='missing' then error('fixture missing core') end
      if mode=='incompatible' then return {API_VERSION=2,PACKAGE_VERSION='fixture',new=function()error('must not construct')end} end
      if mode=='invalid_surface' then return {API_VERSION=1,PACKAGE_VERSION='fixture'} end
      if mode=='invalid_store' then return {API_VERSION=1,PACKAGE_VERSION='fixture',new=function()return {} end} end
      return {API_VERSION=1,PACKAGE_VERSION='fixture',new=function()error('PRIVATE_CONSTRUCTION_FAILURE')end}
    end
  ]]
  local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE', '-n',
    '--cmd', 'lua ' .. bootstrap:gsub('\n', ' ') }, { rpc = true, cwd = root,
      env = { NVIM_UI = 'mobile', TESSERA_TEST_UI_CORE = '', TESSERA_TEST_CORE_CASE = mode } })
  local timer = vim.uv.new_timer()
  timer:start(30000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
  local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
  local function lua(code, ...) return rpc('nvim_exec_lua', code, { ... }) end
  local ok, err = pcall(function()
    rpc('nvim_ui_attach', 80, 24, { rgb = true })
    lua('AgentUI.open_file(...,true)', root .. '/file.txt')
    assert(vim.wait(4000, function() return lua('return AgentLayout.state()~=nil') == true end, 20))
    lua([[
      local api=vim.api
      local focused,filebuf=api.nvim_get_current_win(),api.nvim_get_current_buf()
      local win
      for _,candidate in ipairs(api.nvim_tabpage_list_wins(0))do
        if api.nvim_win_get_config(candidate).relative=='' then win=candidate;break end
      end
      assert(win,'fixture requires a normal attachment window')
      local buf=api.nvim_win_get_buf(win)
      local before={wins=api.nvim_list_wins(),bufs=api.nvim_list_bufs(),role=vim.w[win].tessera_panel_role,
        winbar=vim.wo[win].winbar,maps=api.nvim_buf_get_keymap(buf,'n'),state=AgentLayout.state()}
      local handle=AgentLayout.attach_panel({version=1,id='dependency-fixture',label='Fixture',
        tab=api.nvim_get_current_tabpage(),win=win,buf=buf,close=function()error('unexpected action')end})
      assert(handle==nil)
      local panels=require('panel_chrome')
      assert(panels.current()==nil and #panels.navigation()==0)
      assert(not panels.open('dependency-fixture') and not panels.files() and not panels.close())
      panels.layout()
      assert(api.nvim_get_current_win()==focused and api.nvim_win_get_buf(win)==buf)
      assert(vim.deep_equal(api.nvim_list_wins(),before.wins))
      assert(vim.deep_equal(api.nvim_list_bufs(),before.bufs))
      assert(vim.w[win].tessera_panel_role==before.role and vim.wo[win].winbar==before.winbar)
      assert(vim.deep_equal(api.nvim_buf_get_keymap(buf,'n'),before.maps))
      assert(AgentLayout.state()==before.state)
      assert(#dependency_notices>=1)
      for _,notice in ipairs(dependency_notices)do
        assert(not notice:find('PRIVATE_CONSTRUCTION_FAILURE',1,true))
      end
      api.nvim_buf_set_lines(filebuf,0,-1,false,{'plain file still editable'})
      assert(api.nvim_buf_get_lines(filebuf,0,1,false)[1]=='plain file still editable')
    ]])
  end)
  -- This disposable child deliberately contains an unsaved edit. Stop the
  -- owned process directly; shutdown prompts are outside dependency admission.
  vim.fn.jobstop(child)
  vim.fn.jobwait({ child }, 3000)
  timer:stop();timer:close()
  if not ok then error(mode .. ': ' .. tostring(err)) end
end
assert(vim.deep_equal(vim.fn.readfile(root .. '/persisted.txt'), { 'draft survives', 'receipt survives' }))
assert(vim.deep_equal(vim.fn.readfile(root .. '/file.txt'), { 'file survives' }))
vim.fn.delete(root, 'rf')
print('PASS missing/incompatible/core construction rejection, plain-file UI and persisted-state preservation')
