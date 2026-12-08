# Marvin (`marvin lsp`) for OpenCode

OpenCode integration for `.marv` files:

- **`plugins/marvin-lsp.ts`** — an OpenCode v2 plugin that runs `marvin lsp` over stdio:
  - Reports live LSP diagnostics after every `edit`, `write`, or `patch` on a `.marv` file.
  - Exposes the `marvin_lsp` tool (`diagnostics`, `hover`, `definition`, `references`,
    `symbols`, `completion`, `signature`, `format`; 1-based line and character numbers).
- **`opencode.json`** — registers `marvin lsp` under `lsp` (for OpenCode v1 and OpenCode's
  native LSP configuration) and `marvin fmt` under `formatter` (auto-formats `.marv` files on
  edit/write).

`marvin` must be on `PATH` (`MARVIN=/path/to/marvin` overrides the binary used by the plugin).

## Install globally

Copy or symlink the plugin into `~/.config/opencode/plugins/`:

```bash
mkdir -p ~/.config/opencode/plugins
ln -sf /path/to/Marvin/editors/opencode/plugins/marvin-lsp.ts ~/.config/opencode/plugins/marvin-lsp.ts
```

Then merge the `lsp` and `formatter` blocks from `editors/opencode/opencode.json` into
`~/.config/opencode/opencode.json`:

```json
{
  "lsp": {
    "marvin": {
      "command": ["marvin", "lsp"],
      "extensions": [".marv"]
    }
  },
  "formatter": {
    "marvin": {
      "command": ["marvin", "fmt", "$FILE"],
      "extensions": [".marv"]
    }
  }
}
```

## Enable for a single project

Copy `editors/opencode/opencode.json` to the project root (or merge `lsp` and `formatter` into
an existing `opencode.json`), and copy `editors/opencode/plugins/marvin-lsp.ts` to
`.opencode/plugins/marvin-lsp.ts`.

## Check

```bash
bash editors/opencode/test/run.sh
```
