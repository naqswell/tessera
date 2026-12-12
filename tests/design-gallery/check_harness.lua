-- Harness regression checks only; no host/provider/bootstrap is loaded.
local root = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
local baseline = "layout_ui.lua:862: attempt to perform arithmetic on field 'menu_index' (a nil value)"

local stories = dofile(root .. '/stories.lua')
local old_target = vim.env.TESSERA_GALLERY_TARGET_CONTRACT
vim.env.TESSERA_GALLERY_TARGET_CONTRACT=nil
local old_env, old_loaded, old_lookup = vim.env.TESSERA_GALLERY_REVIEW,
  package.loaded['tessera_review.panel'], vim.api.nvim_get_runtime_file
local old_ui = _G.AgentUI
vim.env.TESSERA_GALLERY_REVIEW = nil
assert(stories.review().status:match('^SKIP:'))
vim.env.TESSERA_GALLERY_TARGET_CONTRACT='1'
assert(not pcall(stories.review),'target mode must fail when its Review input is absent')
vim.env.TESSERA_GALLERY_TARGET_CONTRACT=nil
vim.env.TESSERA_GALLERY_REVIEW = 'fixture'
vim.api.nvim_get_runtime_file = function() return {} end
assert(stories.review().status:match('^SKIP:'))
vim.api.nvim_get_runtime_file = function(pattern)
  return pattern=='lua/tessera_review/panel.lua' and { 'fixture-panel.lua' } or {}
end
package.loaded['tessera_review.panel'] = {}
assert(stories.review().status:match('^SKIP:'))
package.loaded['tessera_review.panel'] = { open = function() error('DEMO unexpected Review failure') end }
local review_ok, review_error = pcall(stories.review)
assert(not review_ok and review_error:find('DEMO unexpected Review failure', 1, true))
_G.AgentUI = {}
assert(stories.files().status:match('^SKIP:'))
vim.env.TESSERA_GALLERY_TARGET_CONTRACT='1'
assert(not pcall(stories.files),'target mode must fail when its Files capability is absent')
vim.env.TESSERA_GALLERY_TARGET_CONTRACT=nil
-- Throw before the fixture can create a file/tab.
local old_write = vim.fn.writefile
_G.AgentUI = { open_file = function() end }
vim.fn.writefile = function() error('DEMO unexpected Files failure') end
local files_ok, files_error = pcall(stories.files)
vim.fn.writefile = old_write
assert(not files_ok and files_error:find('DEMO unexpected Files failure', 1, true))
vim.env.TESSERA_GALLERY_REVIEW = old_env
package.loaded['tessera_review.panel'], vim.api.nvim_get_runtime_file = old_loaded, old_lookup
_G.AgentUI = old_ui
vim.env.TESSERA_GALLERY_TARGET_CONTRACT=old_target

local temporary = vim.fn.tempname()
vim.fn.mkdir(temporary, 'p')
local child = vim.fn.jobstart({ vim.v.progpath, '--embed', '--headless', '-u', 'NONE', '-i', 'NONE' },
  { rpc = true, env = { TESSERA_GALLERY_OUTPUT = temporary } })
local timer = vim.uv.new_timer()
timer:start(10000, 0, function() pcall(vim.fn.jobstop, child) end)
local function lua(code, ...) return vim.rpcrequest(child, 'nvim_exec_lua', code, { ... }) end
local ok, err = xpcall(function()
  vim.rpcrequest(child, 'nvim_ui_attach', 80, 24, { rgb = true })
  lua('_G.GalleryErrors=dofile(...); GalleryErrors.install(); GalleryErrors.phase="matrix"', root .. '/errors.lua')
  lua('vim.schedule(function() error("DEMO scheduled regression") end)')
  assert(vim.wait(2000, function()
    return #lua('return GalleryErrors.events') > 0
  end, 20), 'scheduled error not observed')
  local events = lua('return GalleryErrors.events')
  assert(events[1].classification == 'unexpected-error' and events[1].text:find('DEMO scheduled regression', 1, true))
  lua([[GalleryErrors.record('test', ...)]], baseline)
  assert(lua('return GalleryErrors.events[#GalleryErrors.events].classification') == 'unexpected-error')
  lua([[GalleryErrors.phase='empty-menu'; GalleryErrors.record('test', ...)]], baseline)
  assert(lua('return GalleryErrors.events[#GalleryErrors.events].classification') == 'unexpected-error')
  lua([[GalleryErrors.record('test', 'DEMO unrelated async error')]])
  assert(lua('return GalleryErrors.events[#GalleryErrors.events].classification') == 'unexpected-error')
end, debug.traceback)
timer:stop(); timer:close()
vim.fn.jobstop(child)
vim.fn.jobwait({ child }, 1000)
vim.fn.delete(temporary, 'rf')
assert(ok, err)
print('PASS harness capability skips, unexpected adapter failures and native scheduled-error observation; old menu error also fails')
