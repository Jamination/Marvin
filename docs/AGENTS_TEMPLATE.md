A game written from scratch in Marvin (https://github.com/Jamination/Marvin), for <Linux and Windows | Windows | Linux>.

## Compiler

- Build: `marvin build src/main.marv -o build/<game>` (`build/<game>.exe` on Windows; add `--gui` for a release)
- Run: `marvin run src/main.marv -o build/<game> -- <args>`
- Tests: `marvin test src/main.marv -o build/<game>.test` (every `test` block), plus `marvin run src/main.marv -o build/<game> -- --headless`
- Check without building: `marvin check src/main.marv` (`--all-targets` if the game has `when` branches)
- Format before committing: `marvin fmt src/` (`marvin fmt --check src/` fails if a file is not formatted)
- Signatures of the library with their first comment line: `marvin sigs src/main.marv -- std`
- Always pass `-o build/...`: without it, run and test write their executables next to the sources.
- After updating the compiler, read the `Breaking` sections of the Marvin `CHANGELOG.md` that are new.

## Finding things in the code

Ask the compiler before you grep: it knows which `add` a call means.
- With the `marvin-lsp` plugin of Claude Code (`/plugin marketplace add Jamination/Marvin`, then
  `/plugin install marvin-lsp@marvin`): use the LSP tool for definitions, references and hover in
  `.marv` files, and read the diagnostics it reports after each edit. `claude plugin list` shows
  whether the plugin is installed: it runs `marvin lsp`, so there is no `marvin-lsp` program to
  look for. Keep this line when you fill in the template, and tell subagents in their briefs to
  use the LSP tool: they know only what the brief says.
- With the Marvin integration for OpenCode (`editors/opencode/plugins/marvin-lsp.ts` and
  `editors/opencode/opencode.json`): use the `marvin_lsp` tool for definitions, references, hover,
  symbols, completions and signature help in `.marv` files, and read the LSP diagnostics reported
  after each edit.
- With the Marvin plugin of Google Antigravity (`agy plugin install <path>/editors/antigravity`):
  a system message that starts with `marvin check` lists the new errors and warnings after an
  edit; find things with the `marvin query` commands below.
- Without either (other agents, Claude Code in the cloud): `marvin query def <file:line:col>`,
  `marvin query refs <file:line:col>`, `marvin query hover <file:line:col>`,
  `marvin query symbols <file.marv>`; all print JSON.
- Errors and warnings as JSON: `marvin check --json -W src/main.marv`; what a code means:
  `marvin explain E0401`. Add `--only src/<file>.marv` for the warnings of the file you work
  on alone, and to `marvin test` for the tests of that file alone (not those of every file
  it includes).

## Read first, in this order

The docs are in the Marvin repository (its path on this machine: <path>):
1. `docs/LANGUAGE.md`: the whole language (about 900 lines). Marvin is not Go, Rust or C; read it
   completely before writing code.
2. `docs/GAMES.md`: how a game is structured (fixed step, entities, regions, rendering,
   platform shell, `when` and `-D`).
3. The section below for the renderer this game uses, and the pages in `docs/std/` for each
   module you use (`window`, `input`, `audio`, `time`, `image`, `font`, ...).

Fine print: `docs/DETAILS.md`. Library overview: `docs/STDLIB.md`.

## Rendering: keep the section that applies, delete the others

**Direct3D 12 (Windows).** `docs/std/dx12.md`. Reference code (to learn from and copy; not a
library): `examples/gamekit/dx12_gpu.marv` (device with WARP fallback, fences, shaders, a sprite
batcher), `examples/dx12_breakout/` (2D), `examples/dx12_crypt/` (3D, mouse-look).
- HLSL source in `shaders/`, built in with `embed("shaders/x.hlsl")` and compiled at start-up
  with `dx_compile` (gamekit, on `D3DCompile`, which returns the compiler's error text).
- Debug layer on during development (`gpu_open(true, ...)` in debug builds, `-D DEBUG`).
- Constant buffer structs: check their size against HLSL's packing (`docs/std/dx12.md`).

**Vulkan (Linux and Windows).** `docs/std/vk.md`. Reference: `examples/vk_renderer/`,
`examples/vk_triangle.marv`.
- Validation layers on during development: `VK_LAYER_KHRONOS_validation` with a debug-utils
  messenger in debug builds (`-D DEBUG`); treat every message as a bug.
- GLSL in `shaders/`, compiled to SPIR-V with `glslc` and built in with `embed("shaders/x.vert.spv")`,
  or at run time with `std.shaderc` (both systems); keep the compile commands in a build script.
- GPU structs: `const X_SIZE = std140_size[X]()` (or `std430_size`): the compiler checks the layout.

## Rules

- **Write your own game code.** The standard library has no renderer, engine or scene
  graph, on purpose: the game owns its drawing. Copying ideas from the examples is fine.
- **Memory bugs:** when something crashes a few frames after the real mistake, run with
  `MARVIN_CHECK_MEMORY=1`: it stops at the use of memory released by `frame_end()` / `release()`.
- **A headless mode** (`--headless`): scripted input, a fixed number of frames, no window, no
  audio device; prints checksums of the game state. Use it to test changes; it is what CI runs.
- **Deterministic simulation:** fixed time step (`std.time`), seeded random numbers (`std.rand`).
- **Platform code** only in `when TARGET_OS == ...` blocks, in as few places as possible; a
  Windows-only game still passes `marvin check --all-targets` (`docs/GAMES.md`, Platform code).
- **Credits:** a game that loads JPEG files states "this software is based in part on the work of
  the Independent JPEG Group" in its documentation (`docs/std/image.md`).

## Layout

```
src/main.marv        entry point; `use` the other files
src/...
shaders/           HLSL or GLSL sources (Vulkan: + compiled .spv)
assets/            PNG, WAV, OGG, TTF
build.(sh|bat)     compiles shaders (Vulkan) and the game
```
