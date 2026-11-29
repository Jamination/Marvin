# Marvin (`marvin lsp`) for Claude Code

A Claude Code plugin that registers `marvin lsp` for `.marv` files. With it enabled, an agent gets
the diagnostics of a file after each edit, and the `LSP` tool (definition, references, hover,
symbols) answers for Marvin sources.

`marvin` must be on `PATH`.

## Install

```
/plugin marketplace add Jamination/Marvin
/plugin install marvin-lsp@marvin
```

Or, from a checkout, for one session: `claude --plugin-dir /path/to/Marvin/editors/claude`.

## Enable it for a project

Commit this as `.claude/settings.json` in a Marvin project, and everyone who opens the project in
Claude Code gets the plugin once they trust the folder (a `claude -p` run in a folder that was
never trusted ignores the marketplace, without a message):

```json
{
  "extraKnownMarketplaces": {
    "marvin": { "source": { "source": "github", "repo": "Jamination/Marvin" } }
  },
  "enabledPlugins": { "marvin-lsp@marvin": true }
}
```

## Without the plugin

Other agents, and Claude Code sessions in the cloud (which start no language servers), ask the same
questions with `marvin query hover|def|refs|complete <file:line:col>`, `marvin query symbols <file>`
and `marvin check --json -W <file>`. Put those in the project's `AGENTS.md`.

## Check

```bash
claude plugin validate editors/claude
claude plugin validate .
```
