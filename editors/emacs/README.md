# Marvin (`marvin-mode`) for Emacs

Full major mode and LSP (`marvin lsp`) integration for Emacs 29+.

## Features

- Syntax highlighting for keywords, primitive/vector/generic types, builtins, raw backtick strings, numeric literals, comments, and `// marvin fmt: off|on` directives
- Indentation that follows `marvin fmt`: re-indenting the compiler and standard library sources (83,000 lines) moves 2 lines
- Automatic **Eglot** (built-in) and **lsp-mode** registration for `marvin lsp`
- `C-c C-f`: format buffer with `marvin fmt` (plus optional `marvin-format-on-save`)
- `C-c C-c` (`marvin-check`), `C-c C-t` (`marvin-test`), `C-c C-r` (`marvin-run`), `C-c C-b` (`marvin-build`) with clickable `compilation-mode` error navigation
- `imenu` navigation for functions, structs, enums, constants, and tests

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

If you use Eglot (`(add-hook 'prog-mode-hook #'eglot-ensure)` or `(add-hook 'marvin-mode-hook #'eglot-ensure)`), `marvin lsp` starts automatically on every `.marv` file.

## Tests

```bash
editors/emacs/test/run.sh
```

It byte-compiles `marvin-mode.el` with warnings as errors, re-indents every line of `src/` and `std/` (laid out by `marvin fmt`) and checks that nothing moves, and starts `marvin lsp` through Eglot (diagnostics, hover) and runs `marvin-fmt-buffer`.
