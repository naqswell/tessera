-- SPDX-License-Identifier: Apache-2.0
-- Run only with an explicitly selected isolated, headless Neovim.
local ok, err = pcall(function()
  dofile("tests/run.lua")
end)
if not ok then
  io.stderr:write(tostring(err) .. "\n")
  vim.cmd("cquit 1")
else
  vim.cmd("qa!")
end
