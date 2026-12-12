-- Test caller explicitly selects the approved dependency; no runtime fallback.
local path = assert(vim.env.TESSERA_TEST_UI_CORE, 'Set TESSERA_TEST_UI_CORE to the selected API 1 core checkout')
vim.opt.runtimepath:prepend(path)
assert(require('tessera_ui_core').API_VERSION == 1)
