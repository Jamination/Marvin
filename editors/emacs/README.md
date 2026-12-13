# Marvin (`marvin-mode`) for Emacs

Full major mode and LSP (`marvin lsp`) integration for Emacs 29+.

## Features

- Syntax highlighting for keywords, primitive/vector/generic types, builtins, raw backtick strings, numeric literals, comments, and `// marvin fmt: off|on` directives
- Indentation that follows `marvin fmt`: re-indenting the compiler and standard library sources (83,000 lines) moves 2 lines
- Automatic **Eglot** (built-in) and **lsp-mode** registration for `marvin lsp`
- `C-c C-f`: format buffer with `marvin fmt` (plus optional `marvin-format-on-save`)
- `C-c C-c` (`marvin-check`), `C-c C-t` (`marvin-test`), `C-c C-r` (`marvin-run`), `C-c C-b` (`marvin-build`) with clickable `compilation-mode` error navigation
- Movement by declaration: `C-M-a` / `C-M-e` go to the start / end of the top-level declaration around point (`fn`, `struct`, `enum`, `const`, a variable, `test`, with `priv`, `inline` / `noinline` and `extern` in front; a declaration inside a top-level `when` is one too), and `C-M-h` (`mark-defun`), `C-x n d` (`narrow-to-defun`), `which-function-mode` and `C-x 4 a` follow
- Movement by statement: `M-a` / `M-e` go to the start / end of the statement around point (a statement of several lines, a whole `if` ... `else`; from the last statement of a block, out to the statement the block belongs to), and `M-k` kills to the end of it. Inside a comment or a string they move by sentences of text
- Movement by expression (`C-M-f`, `C-M-b`, `C-M-u`, `C-M-d`, `C-M-k`) knows raw strings over several lines, character literals such as `'{'` and `'"'`, comments and `@labels`
- `M-.` (`xref-find-definitions`) and `M-?`: answered by `marvin lsp` when Eglot manages the buffer; without a server, or where it has no answer (a file with a syntax error), by a search for the declaration: a local of the function around point, then the buffer, then the project's other `.marv` files
- `imenu` navigation for functions, structs, enums, constants, variables, and tests

## Setup

Add to `~/.emacs` or `~/.config/emacs/init.el`:

```elisp
(add-to-list 'load-path "/path/to/Marvin/editors/emacs")
(require 'marvin-mode)
;; Optional: point to a specific marvin binary (default: "marvin" on PATH)
;; (setq marvin-marvin-command "/path/to/Marvin/build/marvin")
;; Optional: format on save
;; (setq marvin-format-on-save t)
```

If you use Eglot (`(add-hook 'prog-mode-hook #'eglot-ensure)` or `(add-hook 'marvin-mode-hook #'eglot-ensure)`), `marvin lsp` starts automatically on every `.marv` file. lsp-mode users start it with `M-x lsp` and use lsp-mode's own commands.

## Go to definition

`M-.` on a name goes to its declaration, `M-,` comes back. With `marvin lsp` that covers locals, functions (the overload the call resolves to), methods, types, fields, constants and `use` lines, across the files of the program and into the library:

- A file is analysed as part of the program that includes it: in `src/sim.marv`, names that only `src/main.marv` includes (`use "types.marv"`, `use std.window`) are known. The server looks for that program in the file's directory and the directories above it; a file nothing includes is a program of its own.
- A function of `std` or of the prelude opens the library's source: the file of the Marvin checkout around the compiler (`<checkout>/build/marvin` opens `<checkout>/std/window.marv`), else a copy the server writes to `$XDG_CACHE_HOME/marvin/lib-<stamp>/` (`~/.cache/marvin/...`; one directory per library version, see `marvin --version`). Edits to such a copy change nothing: it is rewritten when it differs.
- To keep the server of your project in charge of a library file you jumped to (instead of a second server for its directory), set `(setq eglot-extend-to-xref t)`.

Builtins of the compiler (`len`, `print`, `fabs`, ...) have no declaration to go to.

## Tests

```bash
editors/emacs/test/run.sh
```

It byte-compiles `marvin-mode.el` with warnings as errors, re-indents every line of `src/` and `std/` (laid out by `marvin fmt`) and checks that nothing moves, and starts `marvin lsp` through Eglot (diagnostics, hover) and runs `marvin-fmt-buffer`.

`test/nav.el` (ERT) then checks the syntax table on every file of `src/`, `std/` and `examples/`, the movement commands above on a source with every kind of declaration and on the 20,000 declarations of `src/` and `std/`, and `M-.` with and without the server (other files of a program, the library, a file with a syntax error).
