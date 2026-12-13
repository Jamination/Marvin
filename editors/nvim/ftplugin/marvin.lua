-- Buffer-local configuration for Marvin (.marv) files
vim.bo.commentstring = "// %s"
vim.bo.shiftwidth = 4
vim.bo.tabstop = 4
vim.bo.softtabstop = 4
vim.bo.expandtab = true

-- `//` comments continue on the next line (o, O, Enter) and wrap with gq; code is not wrapped
vim.bo.comments = "://"
vim.opt_local.formatoptions:remove("t")
vim.opt_local.formatoptions:append("croql")
-- gf on `use "file.marv"`, [i and friends through included files
vim.bo.suffixesadd = ".marv"
vim.bo.include = [[^\s*use\s\+"]]
vim.bo.define = [[^\s*\(priv\s\+\)\?\(inline\s\+\|noinline\s\+\)\?\(fn\|struct\|enum\|const\)\>]]
-- % (matchit) skips the brackets in comments, strings and character literals
vim.b.match_skip = [[s:comment\|string\|char]]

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

vim.api.nvim_buf_create_user_command(0, "MarvinBuild", function()
  marvin.run_cmd("build")
end, { desc = "Build current file with marvin build" })

vim.api.nvim_buf_create_user_command(0, "MarvinOutline", function()
  require("marvin.nav").outline()
end, { desc = "List the declarations of the buffer in the location list" })

-- CTRL-], :tag and gd: `marvin lsp`, then a search for the declaration (marvin.nav.tagfunc)
vim.bo.tagfunc = "v:lua.require'marvin.nav'.tagfunc"

if marvin.config.keymaps then
  local function map(modes, lhs, rhs, desc)
    vim.keymap.set(modes, lhs, rhs, { buffer = 0, silent = true, desc = desc })
  end
  local nav = "<Cmd>lua require('marvin.nav')."
  map({ "n", "x", "o" }, "[[", nav .. "goto_decl(false, false)<CR>", "Marvin: start of the previous declaration")
  map({ "n", "x", "o" }, "]]", nav .. "goto_decl(true, false)<CR>", "Marvin: start of the next declaration")
  map({ "n", "x", "o" }, "[]", nav .. "goto_decl(false, true)<CR>", "Marvin: end of the previous declaration")
  map({ "n", "x", "o" }, "][", nav .. "goto_decl(true, true)<CR>", "Marvin: end of the next declaration")
  map("o", "af", nav .. "select_object(true)<CR>", "Marvin: a declaration with its comment")
  map("o", "if", nav .. "select_object(false)<CR>", "Marvin: the body of a declaration")
  map("x", "af", ":<C-u>lua require('marvin.nav').select_object(true)<CR>", "Marvin: a declaration with its comment")
  map("x", "if", ":<C-u>lua require('marvin.nav').select_object(false)<CR>", "Marvin: the body of a declaration")
  map("n", "gd", "<Cmd>lua require('marvin').definition()<CR>", "Marvin: go to definition")
end

vim.api.nvim_buf_create_user_command(0, "MarvinSigs", function()
  marvin.run_cmd("sigs", { "--pub" })
end, { desc = "List public declarations with marvin sigs --pub" })

-- If the user hasn't called require("marvin").setup() (or on Neovim < 0.11), start LSP directly
if not marvin._setup_done or not (vim.lsp and vim.lsp.enable) then
  marvin.start_lsp(0)
end
