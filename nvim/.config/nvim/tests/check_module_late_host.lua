local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-i', 'NONE',
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/panel_test_init.lua')",
  '--cmd', "lua dofile(vim.fn.stdpath('config')..'/tests/module_registry_fixture.lua')" },
  { rpc = true, env = { NVIM_UI = 'mobile' } })
local timer = vim.uv.new_timer()
timer:start(30000, 0, function() vim.uv.kill(vim.fn.jobpid(child), 15) end)
local function rpc(method, ...) return vim.rpcrequest(child, method, ...) end
local function lua(code) return rpc('nvim_exec_lua', code, {}) end
local function wait(code)
  assert(vim.wait(4000, function() return lua(code) == true end, 20),
    code .. '\n' .. lua([[return vim.inspect({fixture=RegistryFixture,current=vim.api.nvim_get_current_win(),
      messages=vim.fn.execute('messages')})]]))
end
local ok, err = pcall(function()
  rpc('nvim_ui_attach', 35, 24, { rgb = true })
  wait('return RegistryFixture and RegistryFixture.registration~=nil')
  lua('vim.api.nvim_set_current_win(RegistryFixture.win);RegistryFixture.reconcile()')
  wait('return RegistryFixture and RegistryFixture.chrome_owner=="host"')
  lua([[
    local f=RegistryFixture
    assert(f.fetches==0 and f.operations==0)
    local function check()
      local count=0
      for _,w in ipairs(vim.api.nvim_tabpage_list_wins(f.tab))do
        if vim.w[w].tessera_panel_role=='chrome'then count=count+1 end
      end
      assert(count==1,'nonexclusive chrome ownership')
      assert(vim.api.nvim_win_get_buf(f.win)==f.buf)
      assert(vim.deep_equal(vim.api.nvim_win_get_cursor(f.win),{2,3}))
    end
    check()
    local original=f.attachment
    f.reconcile();assert(f.attachment==original)
    -- Return to standalone as an explicit fixture lifecycle operation.
    original:detach();f.chrome_owner='standalone';f.chrome=nil
    local b=vim.api.nvim_create_buf(false,true)
    f.chrome=vim.api.nvim_open_win(b,false,{split='above',win=f.win,height=3})
    require('source_context').set_panel_role(f.chrome,'chrome',f.win)
    vim.bo[b].bufhidden='wipe'
    f.failure='attach';f.pending_input={};f.reconcile()
    assert(f.chrome_owner=='standalone' and f.pending_input==nil and f.rolled_back==1);check()
    f.failure='update';f.reconcile()
    assert(f.chrome_owner=='standalone' and f.rolled_back==2);check()
    -- Focused standalone chrome defers destructive ownership transfer.
    f.failure=nil
    vim.api.nvim_set_current_win(f.chrome)
    f.reconcile();assert(f.deferred and f.chrome_owner=='standalone')
    vim.api.nvim_set_current_win(f.win)
    f.reconcile();assert(f.chrome_owner=='host');check()
    local origin=f.source.origin
    vim.api.nvim_set_current_win(origin.win)
    local focus=vim.api.nvim_get_current_win()
    f.reconcile()
    assert(vim.api.nvim_get_current_win()==focus and f.fetches==0 and f.operations==0)
    assert(f.registration:update(f.presentation()))
    assert(vim.fn.exists(':Jira')==0,'fixture unexpectedly depends on Jira')
  ]])
end)
pcall(rpc, 'nvim_command', 'qa!')
vim.fn.jobstop(child);timer:stop();timer:close()
if not ok then error(err) end
print('PASS late-host third-module handoff, exclusive chrome, failure rollback and focus/source preservation')
