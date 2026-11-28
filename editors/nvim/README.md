# Marvin (`marvin`) for Neovim

Native Neovim (0.10+) support for Marvin (`.marv`) with built-in `marvin lsp` integration.

## Features

- Filetype detection (`*.marv` → `marvin`)
- Full syntax highlighting (keywords, primitive/vector/generic types, builtins, raw backtick strings, numeric literals, comments, `// marvin fmt: off|on`)
- Indentation that follows `marvin fmt`: re-indenting the compiler and standard library sources (83,000 lines) moves 2 lines
- Native LSP integration (`marvin lsp` via `vim.lsp.config`/`vim.lsp.enable` on Neovim 0.11+, `vim.lsp.start` fallback on 0.10)
- Commands: `:MarvinFmt`, `:MarvinCheck` (populates quickfix via `marvin check -W --json`), `:MarvinTest`, `:MarvinRun`, `:MarvinSigs`
- Compiler plugin (`:compiler marvin` / `:make`)

## Setup

Add `editors/nvim` to your `runtimepath` (or load via your plugin manager) and call `require("marvin").setup(...)`:

```lua
vim.opt.rtp:prepend("/path/to/Marvin/editors/nvim")
require("marvin").setup({
  marvin = "marvin",          -- or "/path/to/Marvin/build/marvin"
  lsp = true,
  format_on_save = false,
})
```

`on_attach = function(client, bufnr) ... end` in the same table runs when `marvin lsp` attaches to a buffer (key mappings, `vim.lsp.completion.enable`); `format_on_save = true` runs `marvin fmt` before each write.

## Tests

```bash
editors/nvim/test/run.sh
```

It checks the syntax groups, re-indents every line of `src/` and `std/` (laid out by `marvin fmt`) and checks that nothing moves, and drives `marvin lsp` (diagnostics, hover, definition), `:MarvinFmt` and `:MarvinCheck` in a headless Neovim (0.11+).
