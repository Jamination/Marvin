-- Buffer-local configuration for Marvin (.marv) files
vim.bo.commentstring = "// %s"
vim.bo.shiftwidth = 4
vim.bo.tabstop = 4
vim.bo.softtabstop = 4
vim.bo.expandtab = true

vim.cmd("compiler marvin")

local marvin = require("marvin")

-- Buffer-local user commands
vim.api.nvim_buf_create_user_command(0, "MarvinFmt", function()
  marvin.format(0)
end, { desc = "Format buffer with marvin fmt" })

vim.api.nvim_buf_create_user_command(0, "MarvinCheck", function()
  marvin.check(0)
end, { desc = "Type-check current file with marvin check -W" })

vim.api.nvim_buf_create_user_command(0, "MarvinTest", function()
  marvin.run_cmd("test")
end, { desc = "Run tests in current file with marvin test" })

vim.api.nvim_buf_create_user_command(0, "MarvinRun", function()
  marvin.run_cmd("run")
end, { desc = "Build and run current file with marvin run" })

vim.api.nvim_buf_create_user_command(0, "MarvinSigs", function()
  marvin.run_cmd("sigs", { "--pub" })
end, { desc = "List public declarations with marvin sigs --pub" })

-- If the user hasn't called require("marvin").setup() (or on Neovim < 0.11), start LSP directly
if not marvin._setup_done or not (vim.lsp and vim.lsp.enable) then
  marvin.start_lsp(0)
end
