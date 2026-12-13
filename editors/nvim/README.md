# Marvin (`marvin`) for Neovim

Native Neovim (0.10+) support for Marvin (`.marv`) with built-in `marvin lsp` integration.

## Features

- Filetype detection (`*.marv` → `marvin`)
- Full syntax highlighting (keywords, primitive/vector/generic types, builtins, raw backtick strings, numeric literals, comments, `// marvin fmt: off|on`)
- Indentation that follows `marvin fmt`: re-indenting the compiler and standard library sources (83,000 lines) moves 2 lines
- Native LSP integration (`marvin lsp` via `vim.lsp.config`/`vim.lsp.enable` on Neovim 0.11+, `vim.lsp.start` fallback on 0.10)
- Movement by declaration: `[[` / `]]` go to the start of the previous / next top-level declaration (`fn`, `struct`, `enum`, `const`, a variable, `test`, with `priv`, `inline` / `noinline` and `extern` in front; a declaration inside a top-level `when` is one too), `[]` / `][` to the end of one; all four take a count and work as motions (`d]]`, `v][`)
- Text objects: `af` is the declaration around the cursor with the comment lines above it, `if` its body (`daf`, `yif`, `vaf`)
- `%` (matchit) skips the brackets in comments, strings and character literals; `//` comments continue on the next line and wrap with `gq`; `gf` opens the file of a `use "file.marv"`
- Go to definition: `gd` and `CTRL-]` (the buffer's `tagfunc`) ask `marvin lsp`; without a server, or where it has no answer (a file with a syntax error), the declaration is searched for by name: a local of the function around the cursor, then the buffer, then the project's other `.marv` files. `CTRL-T` comes back
- `:MarvinOutline`: the declarations of the buffer in the location list; `require("marvin").current_decl()` is the name of the one around the cursor, for a statusline: `%{v:lua.require'marvin'.current_decl()}`
- Commands: `:MarvinFmt`, `:MarvinCheck` (populates quickfix via `marvin check -W --json`), `:MarvinTest`, `:MarvinRun`, `:MarvinBuild`, `:MarvinSigs`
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

`keymaps = false` leaves out the buffer-local mappings (`[[`, `]]`, `[]`, `][`, `af`, `if`, `gd`); the functions are in `require("marvin.nav")` (`goto_decl`, `select_object`) and `require("marvin").definition`. A `gd` that `on_attach` maps to `vim.lsp.buf.definition` replaces the plugin's: it then has no search behind it when the server has no answer (`CTRL-]` still does).

## Go to definition

With `marvin lsp` this covers locals, functions (the overload the call resolves to), methods, types, fields, constants and `use` lines, across the files of the program and into the library:

- A file is analysed as part of the program that includes it: in `src/sim.marv`, names that only `src/main.marv` includes are known. A file nothing includes is a program of its own.
- A function of `std` or of the prelude opens the library's source: the file of the Marvin checkout around the compiler (`<checkout>/build/marvin` opens `<checkout>/std/window.marv`), else a copy the server writes to `$XDG_CACHE_HOME/marvin/lib-<stamp>/` (`~/.cache/marvin/...`). Edits to such a copy change nothing.

Builtins of the compiler (`len`, `print`, `fabs`, ...) have no declaration to go to.

## Tests

```bash
editors/nvim/test/run.sh
```

It checks the syntax groups, re-indents every line of `src/` and `std/` (laid out by `marvin fmt`) and checks that nothing moves, and drives `marvin lsp` (diagnostics, hover, definition), `:MarvinFmt` and `:MarvinCheck` in a headless Neovim (0.11+). Then the motions, text objects, `%`, `:MarvinOutline` and `current_decl` on a source with every kind of declaration, the declarations of `src/` and `std/` against the server's document symbols, and `gd` with and without the server (other files of a program, the library, a file with a syntax error).
