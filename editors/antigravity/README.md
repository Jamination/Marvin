# Marvin for Google Antigravity

An Antigravity plugin for agents that write Marvin. Antigravity plugins cannot register a
language server, so this one gives the agent the same two things through the compiler:

- **Diagnostics after each edit.** Before each model call, a hook (`hooks/diagnostics.py`) runs
  `marvin check --json -W` on the entry file of the workspace (`src/main.marv`, else
  `main.marv`) when a `.marv` file has changed, and tells the agent the errors and warnings
  that are new. The first call of a conversation only records what is there. A workspace
  without one of those entry files gets nothing.
- **Rules** (`rules/AGENTS.md`) to find definitions, references and types with `marvin query`
  before grepping.

`marvin` and `python3` must be on `PATH` (`MARVIN=/path/to/marvin` names another compiler).

## Install

```bash
agy plugin install /path/to/Marvin/editors/antigravity
```

It is copied to `~/.gemini/config/plugins/marvin`, which the Antigravity CLI (`agy`) and the
desktop app share; install again after updating this directory. `agy plugin list` shows it,
`agy plugin disable marvin` turns it off.

## Check

```bash
agy plugin validate editors/antigravity --strict
```
