# Marvin (Marvin) — Agent Guide

Marvin (`marvin`) is a statically typed language for systems programming and game development with a self-hosted native compiler.

Read [Designing Marvin](docs/PHILOSOPHY.md) when proposing language, compiler or standard library changes.

## Zero Is Initialised (ZII)

Prefer an empty, inactive or ready state for a zeroed struct. Give zero a
meaningful enum value or reserve an empty slot when the game owns the index
scheme. Preserve existing IDs, wire formats and foreign layouts. Keep non-zero
setup in explicit functions and document which operations require them.
Test zero declarations, omitted fields and reuse where relevant. Release owned
resources before clearing their storage. See the [audit](docs/ZERO_STATE.md).

Check the [roadmap](ROADMAP.md) before proposing features and update it when
a listed milestone lands.

## Game development

Prefer Marvin's native standard library for games. Keep platform-specific code in the
standard library and extend it with reusable functionality when practical. Avoid adding
external dependencies by default. Use SDL3 when the user requests it or when native
support would require disproportionate development effort. Respect the project's
existing backend choices.

For stable addresses across growth or packed field arrays, see
[std.storage](docs/std/storage.md). The existing core `Pool[T]` remains useful
for fixed-size collections.

For typed columns use `soa[Record](capacity)`. Measure repeatable workloads with
`marvin bench` and enable `--count-memory` for allocation budgets. For bounded
binary formats use [std.binary](docs/std/binary.md).

For custom game data formats, see [std.text](docs/std/text.md) and the [marker loader](examples/markers/main.marv).

## Fast Agent Workflow

Prefer `marvin`'s machine-readable CLI commands and built-in LSP/semantic queries over guessing or grepping:

| Task | Command |
|---|---|
| Type-check & lint (JSON) | `marvin check --json -W <file.marv>` (add `--deny-warnings` to fail on warnings; `--all-targets` to check Linux + Windows; `--only <file.marv>` for the warnings of one file of the program) |
| List declarations & docs (JSON) | `marvin sigs --json --pub <file.marv>` (add `--std` for stdlib, `--filter <pat>` to narrow) |
| What a diagnostic `code` means | `marvin explain E0401` (all codes: `docs/DIAGNOSTICS.md`; each diagnostic also has `end_line`, `end_col` and, where the message gives advice, `fix`) |
| The whole language surface (JSON) | `marvin capabilities` (keywords, builtin types, modules, limits, defined behaviour, diagnostic codes); the language on one screen: `docs/AGENT_CARD.md` |
| Run unit tests (JSON) | `marvin test --json <file.marv>` (add `--filter <pat>` to run a subset, `--only <file.marv>` for the tests of one file, not those of the files it includes) |
| [Property tests](docs/std/property.md) | `marvin test --seed 42 --cases 500 --shrinks 512 <file.marv>`. Return false from the predicate to shrink. Replay using the reported seed with `--cases 1`. |
| Build / run | `marvin build <file.marv> -o <out>` / `marvin run <file.marv> -- [args]` |
| Format code | `marvin fmt <file.marv | dir/>` (`--check` to verify without modifying; `// marvin fmt: off` .. `// marvin fmt: on` for opt-out ranges) |
| One-shot semantic queries (JSON) | `marvin query hover <file:line:col>`, `marvin query def <file:line:col>`, `marvin query refs <file:line:col>`, `marvin query complete <file:line:col>`, `marvin query symbols <file.marv>` |
| Language Server (LSP 3.17) | `marvin lsp` (stdio JSON-RPC; registered for Claude Code by the `marvin-lsp` plugin in `editors/claude`, for OpenCode in `editors/opencode`, and in `editors/emacs` and `editors/nvim`) |

Use `./build/marvin` when working inside this repository (or `marvin` if the current build is on `PATH`).

## Repository Layout & Key Rules

- `src/` — Self-hosted compiler (`src/main.marv` entry point). **Only `.marv` files** are allowed in `src/`.
- `std/` — Standard library modules (`use std.<name>`). Core modules (`math`, `rand`, `time`, `mem`) are auto-loaded; all `tests/std/*.marv` must compile to **static, libc-free** Linux ELF executables.
- `docs/` — Language reference (`docs/LANGUAGE.md`), details (`docs/DETAILS.md`), and stdlib docs (`docs/STDLIB.md`, `docs/std/*.md`).
- `editors/` — Editor + LSP integrations for Emacs (`editors/emacs/marvin-mode.el`), Neovim (`editors/nvim/`), Claude Code (`editors/claude/`, a plugin listed by `.claude-plugin/marketplace.json`; its `.lsp.json` is a copy of the root one), OpenCode (`editors/opencode/`, an OpenCode v2 `marvin-lsp` plugin plus `opencode.json` for `lsp` and `formatter`), and Google Antigravity (`editors/antigravity/`, a plugin of rules and a `marvin check` hook: Antigravity plugins cannot register a language server).
- `tests/` — Conformance (`tests/run/`), stdlib (`tests/std/`), driver (`tests/driver/`), formatter (`tests/fmt/`), and crash fuzzer (`tests/gen/fuzz_crash.py`).

## Verification Before Finishing Compiler Changes

1. Format touched files: `./build/marvin fmt <files...>`
2. Run the 3-stage deterministic bootstrap: `./build.sh` (verifies stage 2 and stage 3 are byte-identical and builds `build/marvin.exe`)
3. Note: Stage 1 of `./build.sh` compiles `src/` with `bootstrap/marvin`, so `src/` must stay compatible with the seed compiler.
4. A new or reworded diagnostic: give it a kind in `src/diagcode.marv` (and `docs/DIAGNOSTICS.md` for a new code), then `UPDATE=1 bash tests/driver/diag_codes.sh build/marvin /tmp/dc` records the codes of `tests/fail`.
5. Run relevant tests (`./tests/run.sh`, `tests/driver/*.sh`, `./tests/run.sh tree`).
   For the WebAssembly target (`src/wasm/`, `src/prelude_wasm.marv`, `std/*_web.marv`, `std/web/`):
   `./tests/run.sh --target wasm` (needs `node`). What runs only in a browser is in `tests/web/`
   (each file says how); `std/webgpu.marv` and `std/web/marvin_webgpu.mjs` are generated:
   edit `tools/webgpu.spec` / `tools/webgpu_glue.mjs`, then `node tools/gen_webgpu.mjs`.
