-- Reuse the selected host's isolated producer fixture through the actual Review
-- consumer. Only the test-facing adapter return is wrapped; producer records,
-- raw Git proofs, mapping, leases and Review validation remain real.
local dir = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p:h')
dofile(dir .. '/select_core.lua')
vim.opt.runtimepath:prepend(vim.fs.dirname(dir))
local host = assert(vim.env.TESSERA_TEST_HOST_NVIM)
package.path = host .. '/lua/?.lua;' .. package.path
local producer = require('comparison_source')
local source = require('tessera_review.source')
local plugin = require('tessera_review')
local original, cwd = producer.adapter, vim.fn.getcwd()
plugin.setup({ source = original() })
producer.adapter = function()
  return { patch_version = 1,
    snapshot = function(range) return source.snapshot(nil, range) end,
    cached_snapshot = source.cached, anchor = source.anchor, patch = source.patch }
end
vim.cmd.lcd(host)
local ok, err = xpcall(function() dofile(host .. '/tests/check_comparison_transport.lua') end, debug.traceback)
producer.adapter = original
plugin.teardown()
vim.cmd.lcd(cwd)
assert(ok, err)
print('PASS: actual producer/consumer transport composition including rename, explicit merge parent, false shallow roots and replacement-object isolation')
