-- Opt-in reuse of the parent-owned offline composition harness; never build or
-- install its binaries here. The runner supplies isolated XDG directories.
local root = assert(vim.env.TESSERA_JIRA_TEST_ROOT, "Set TESSERA_JIRA_TEST_ROOT to the selected Jira checkout")
assert(vim.uv.fs_realpath(root .. "/nvim") == vim.uv.fs_realpath(vim.env.TESSERA_JIRA_TEST_PLUGIN),
  "The parent harness must compose this plugin checkout")
dofile(root .. "/tests/check_composed.lua")
