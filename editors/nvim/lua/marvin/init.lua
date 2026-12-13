-- Marvin (Marvin) Neovim plugin: native LSP (`marvin lsp`), formatting (`marvin fmt`), and CLI commands.
local M = {}

M.config = {
  marvin = "marvin",
  lsp = true,
  format_on_save = false,
  on_attach = nil,
  -- buffer-local mappings: [[ ]] [] ][ (declarations), af / if (text objects), gd (definition)
  keymaps = true,
  root_markers = { ".lsp.json", "build.sh", ".git" },
}

M._setup_done = false

function M.marvin_cmd()
  return M.config.marvin or vim.g.marvin_marvin_command or "marvin"
end

-- Format current buffer in-place using `marvin fmt -` (preserving cursor & view)
function M.format(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local input = table.concat(lines, "\n") .. "\n"
  local res = vim.system({ M.marvin_cmd(), "fmt", "-" }, { stdin = input, text = true }):wait()
  if res.code ~= 0 then
    local err = vim.trim(res.stderr or "")
    if err ~= "" then
      vim.notify("marvin fmt: " .. err, vim.log.levels.WARN)
    end
    return false
  end
  local out = res.stdout or ""
  if out == input then
    return true
  end
  local new_lines = vim.split(out:gsub("\n$", ""), "\n", { plain = true })
  local view = vim.fn.winsaveview()
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, new_lines)
  vim.fn.winrestview(view)
  return true
end

-- Run `marvin check -W` on current file and populate quickfix list
function M.check(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local file = vim.api.nvim_buf_get_name(bufnr)
  if file == "" then
    vim.notify("marvin check: buffer has no file name", vim.log.levels.WARN)
    return
  end
  vim.cmd("silent update")
  local res = vim.system({ M.marvin_cmd(), "check", "-W", "--json", file }, { text = true }):wait()
  local ok, diags = pcall(vim.json.decode, res.stdout or "[]")
  if not ok or type(diags) ~= "table" then
    vim.notify("marvin check: " .. vim.trim(res.stderr or res.stdout or "failed"), vim.log.levels.ERROR)
    return
  end
  local qf = {}
  for _, d in ipairs(diags) do
    qf[#qf + 1] = {
      filename = d.file or file,
      lnum = math.max(d.line or 1, 1),
      col = math.max(d.col or 1, 1),
      text = d.message or "",
      type = d.severity == "warning" and "W" or "E",
    }
  end
  vim.fn.setqflist({}, "r", { title = "marvin check", items = qf })
  if #qf > 0 then
    vim.cmd("copen")
  else
    vim.cmd("cclose")
    vim.notify("marvin check: clean (0 issues)", vim.log.levels.INFO)
  end
end

-- Run `marvin <subcmd> <current-file>` and display output
function M.run_cmd(subcmd, extra)
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    vim.notify("marvin " .. subcmd .. ": buffer has no file name", vim.log.levels.WARN)
    return
  end
  vim.cmd("silent update")
  local argv = { M.marvin_cmd(), subcmd }
  for _, a in ipairs(extra or {}) do
    argv[#argv + 1] = a
  end
  argv[#argv + 1] = file
  local res = vim.system(argv, { text = true }):wait()
  local out = vim.trim((res.stdout or "") .. "\n" .. (res.stderr or ""))
  local lvl = res.code == 0 and vim.log.levels.INFO or vim.log.levels.ERROR
  vim.notify(out ~= "" and out or ("marvin " .. subcmd .. ": exit " .. res.code), lvl)
end

-- The name of the declaration around the cursor ("" between declarations), for a statusline:
-- %{v:lua.require'marvin'.current_decl()}
function M.current_decl()
  return require("marvin.nav").current_decl()
end

-- Go to the definition of the name under the cursor: `marvin lsp` when it is attached, else
-- (and where it has no answer) a search for the declaration; see marvin.nav.tagfunc
function M.definition()
  local word = vim.fn.expand("<cword>")
  if word == "" then
    return
  end
  -- (CTRL-], which asks 'tagfunc')
  if not pcall(vim.cmd, "normal! \29") then
    vim.notify("marvin: no definition found for " .. word, vim.log.levels.WARN)
  end
end

-- Start or attach `marvin lsp` for the given buffer
function M.start_lsp(bufnr)
  if not M.config.lsp then
    return
  end
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local marvin = M.marvin_cmd()
  if vim.fn.executable(marvin) ~= 1 then
    return
  end
  local root_dir = vim.fs.root(bufnr, M.config.root_markers) or vim.fn.getcwd()
  vim.lsp.start({
    name = "marvin",
    cmd = { marvin, "lsp" },
    root_dir = root_dir,
    -- after setup() the LspAttach autocmd calls on_attach
    on_attach = not M._setup_done and M.config.on_attach or nil,
  }, { bufnr = bufnr })
end

function M.setup(opts)
  M.config = vim.tbl_deep_extend("force", M.config, opts or {})
  vim.g.marvin_marvin_command = M.config.marvin
  M._setup_done = true

  -- Register with Neovim 0.11+ native vim.lsp.config when available
  if M.config.lsp and vim.lsp and vim.lsp.config and vim.lsp.enable then
    vim.lsp.config("marvin", {
      cmd = { M.marvin_cmd(), "lsp" },
      filetypes = { "marvin" },
      root_markers = M.config.root_markers,
    })
    vim.lsp.enable("marvin")
  end

  local group = vim.api.nvim_create_augroup("Marvin", { clear = true })
  if M.config.format_on_save then
    vim.api.nvim_create_autocmd("BufWritePre", {
      group = group,
      pattern = "*.marv",
      callback = function(ev)
        M.format(ev.buf)
      end,
    })
  end

  if M.config.on_attach then
    vim.api.nvim_create_autocmd("LspAttach", {
      group = group,
      callback = function(ev)
        local client = vim.lsp.get_client_by_id(ev.data.client_id)
        if client and client.name == "marvin" then
          M.config.on_attach(client, ev.buf)
        end
      end,
    })
  end
end

return M
