if vim.g.loaded_tessera_jira then
  return
end
vim.g.loaded_tessera_jira = true
for _, name in ipairs({ "TesseraJira", "Jira" }) do
  if vim.fn.exists(":" .. name) == 0 then
    vim.api.nvim_create_user_command(name, function()
      require("tessera_jira").open()
    end, { desc = "Open the standalone Jira reader", force = false })
  end
end
require("tessera_jira").start()
