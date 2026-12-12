-- Offline panel regressions use real host/plugins/windows, but do not exercise
-- parser installation. A core-only XDG sandbox has no parser assets; the normal
-- media setup then logs a download message long enough to enter hit-enter at
-- 40 columns before the first RPC, and would subsequently access the network.
-- Parser/media installation is covered separately by check_install/check_media.
-- Tests explicitly select an existing core; never install or infer a sibling.
if vim.env.TESSERA_TEST_UI_CORE and vim.env.TESSERA_TEST_UI_CORE ~= '' then
  vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_UI_CORE)
end
if vim.env.TESSERA_TEST_PRESENTATION and vim.env.TESSERA_TEST_PRESENTATION ~= '' then
  vim.opt.runtimepath:prepend(vim.env.TESSERA_TEST_PRESENTATION)
  vim.g.tessera_host_options = { presentation = { enabled = true } }
end
package.preload['nvim-treesitter.install'] = function()
  return {
    install = function(languages)
      assert(vim.deep_equal(languages, { 'markdown', 'markdown_inline' }),
        'unexpected parser installation in offline panel test')
      vim.g.tessera_test_parser_bootstrap_skipped = true
    end,
  }
end
