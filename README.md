<p align="center">
  <img src="docs/logo/marvin-icon-blue.svg" width="160" alt="Marvin logo: a round blue robot head with a ring around it">
</p>

# Marvin

Marvin is a small, statically typed language for systems programming and game development.
Its self-hosted compiler turns small programs into native executables in milliseconds.
It also compiles [vertex, fragment and compute shaders](docs/SHADERS.md) to SPIR-V.
The whole toolchain fits in one executable, with no LLVM, assembler, linker or libc dependency.

- **Fast to compile.** The compiler builds its own 69,000 lines in about 0.2 s unoptimised
  and 3 s optimised. Hello world builds in under 30 ms.
- **Fast to run.** On a par with `clang -O2` with bounds and division checks on: a geometric
  mean of 1.02 on ten classic benchmarks and 1.01 on 70 more, and 1.05 against Rust on the
  ten ([Performance](#performance)).
- **Simple memory.** Arenas and regions, reclaimed in bulk, with deep `clone` to move data
  out. No `free`, no garbage collector, no borrow checker ([the trade-offs](docs/MEMORY.md)).
- **Self-contained and reproducible.** The compiler is written in Marvin and reproduces itself
  byte for byte: the same source gives the same executable, on Linux and on Windows. It
  builds static Linux and Windows x86-64 binaries, and cross-compiles between the two.
- **Mistakes fail loudly.** `match` must be exhaustive, there are no implicit numeric conversions or
  hidden captures, and run-time errors stop with a stack trace. What C leaves undefined is
  [defined](docs/SEMANTICS.md).
- **Small enough to hold in your head.** The [language reference](docs/LANGUAGE.md) is
  about 900 lines. Every diagnostic has a [stable code](docs/DIAGNOSTICS.md) you can
  look up with `marvin explain` directly from your terminal.

Each claim has a command that checks it:

| Claim | Check it with |
|---|---|
| Compiles its own source in a fraction of a second | `bash bench/compile.sh` |
| On a par with `clang -O2`; how it compares with gcc, C++ and Rust | `bash bench/run.sh -r 7`, `bash bench/wide/run.sh` |
| Reproduces itself byte for byte | `./build.sh` (fails unless stages 2 and 3 are identical) |
| No libc, no linker: a static executable | `marvin build hello.marv && file hello` |
| Everything it accepts, as one JSON object | `marvin capabilities` |
| Every diagnostic has a code and a fix | `marvin check --json -W file.marv`, `marvin explain E0301` |
| Use of released memory is found when a test runs it | `MARVIN_CHECK_MEMORY=1 ./program` |

```
enum Shape { Circle(f64), Rect(f64, f64) }

fn area(s: Shape) -> f64 {
    match s {
        Circle(r) => 3.14159 * r * r
        Rect(w, h) => w * h
    }
}

fn main() {
    shapes := []Shape{Circle(1.0), Rect(2.0, 3.0), Circle(0.5)}
    sort_by(shapes, fn(a: Shape, b: Shape) -> bool { area(a) > area(b) })
    for s in shapes {
        print(s, area(s))
    }
}
```

## Getting started

Download the compiler from the [latest release](https://github.com/Jamination/Marvin/releases/latest).
It is one executable with the standard library inside it; there is nothing else to install.

```
curl -L -o marvin https://github.com/Jamination/Marvin/releases/download/v0.8.0/marvin-0.8.0-linux-x86_64
chmod +x marvin
echo 'fn main() { print("hello") }' > hello.marv
./marvin run hello.marv
```

On Windows, download `marvin-0.8.0-windows-x86_64.exe`, rename it to `marvin.exe` and run
`marvin.exe run hello.marv`. `SHA256SUMS` in the release lists the checksums of both.

Releases up to 0.6.0 were published under the project's earlier name: the language was called
AL, the compiler `alc` and source files ended in `.al`.

### Building from source

Linux or Windows on x86-64 is the only requirement; the repository carries a seed compiler for
each. The compiler runs on both and builds for both (`--target linux|windows`), and, experimentally,
for arm64 Linux (`--target linux-arm64`, with C libraries through the Arm calling convention;
so far verified only under the project's own emulator, C calls against C compiled by clang,
never on arm64 hardware or with a real C library: see [docs/ARM64_TEST.md](docs/ARM64_TEST.md)),
for WebAssembly (`--target wasm`: a module and its JavaScript loader, run by Node.js or a
browser, with threads, WebGPU through std.webgpu, a canvas as the window, Web Audio and
WebSocket connections: see "In a browser" in [docs/GAMES.md](docs/GAMES.md)),
and for macOS on Apple silicon (`--target macos`: Mach-O executables that have never run on a
Mac, checked structurally only: see [docs/MACOS_TEST.md](docs/MACOS_TEST.md)).

```
./build.sh                          # Linux: the compiler compiles itself -> build/marvin (and build/marvin.exe)
./build/marvin run examples/hello.marv
```

```
build.bat                           :: Windows: the same -> build\marvin.exe (and build\marvin)
build\marvin.exe run examples\hello.marv
```

The tests run on both systems: `tests/run.sh` (Linux) and `tests\run.bat` (Windows) start the
same runner, a Marvin program (`tests/run.marv`) that runs the tests in parallel and ends with
`conformance: N passed, M failed, K skipped`. On Windows the programs run directly; the few
tests that need a C compiler (MinGW-w64) are skipped with that reason when it is not installed.
`verify.bat` is the whole check there (build, tests, one line `VERIFY: PASS` or `VERIFY: FAIL`);
`./verify.sh` on Linux adds the comparisons with clang and the benchmarks. Run one of them
on the tree as it will be committed before every commit. More:
[BOOTSTRAP.md](docs/BOOTSTRAP.md#testing).

```
tests/run.sh                        # Linux: all tests;  tests/run.sh match: those named *match*
tests/run.sh --target windows       # Linux: the programs built for Windows, run under Wine
tests\run.bat                       :: Windows: all tests that apply to Windows
tests\run.bat -j 4 shaderc          :: Windows: those named *shaderc*, on 4 threads
verify.bat                          :: Windows: build.bat, the tests, VERIFY: PASS
```

| Command | |
|---|---|
| `marvin build file.marv` | compile to an executable (`-o path`, `-O0`, `--unchecked`, `-g` for debuggers and profilers: DWARF; on Windows also a `.pdb`) |
| `marvin shader file.marv` | compile [native shaders](docs/SHADERS.md) to SPIR-V, inspect reflection or generate Marvin bindings with `--bindings NAME` |
| `marvin run file.marv` | build and run |
| `marvin test file.marv` | run the file's `test` blocks (`--filter <pat>`, `--json`) |
| `marvin test file.marv --cases 1000 --seed 42` | run [property checks](docs/std/property.md) with reproducible inputs and automatic shrinking |
| `marvin check file.marv` | type-check only (`--json` for machine-readable diagnostics; `-W` / `--deny-warnings` for lints) |
| `marvin sigs file.marv` | list declarations with the first line of their comments (`--std`, `--pub`, `--filter <pat>`, `--json`) |
| `marvin fmt file.marv dir/` | rewrite in the canonical layout (`--check`: list files that would change; `--stdout`, `-`, `--json`; `// marvin fmt: off` .. `on`) |
| `marvin lsp` | Language Server Protocol (LSP) server over stdio (diagnostics, hover, definition, references, completion, signature help, symbols, formatting) |
| `marvin query <kind> <file[:l:c]>` | one-shot JSON semantic queries (`hover`, `def`, `refs`, `complete`, `symbols`) for editors and scripts |
| `marvin --version` / `--help` | the compiler's version and default target (`--json`) / command-line usage |

Editors, scripts and AI agents can use the same JSON diagnostics and semantic queries.
Marvin's compact syntax also helps agents read and navigate unfamiliar code.

### Start a game from a source build

```sh
marvin new Orbit --template game3d
cd Orbit
marvin debug
marvin package --all-targets --zip
```

The [project guide](docs/PROJECTS.md) covers the software 2D and Vulkan 3D starters,
shader builds, debugging and distribution. Projects are optional. A single Marvin
source file still builds on its own.

## Versions

Releases are tagged `vX.Y.Z` (the first is `v0.1.0`); [CHANGELOG.md](CHANGELOG.md) lists what
each one changes. A project pins the compiler it is written for:

```
git clone https://github.com/Jamination/Marvin && cd Marvin
git checkout v0.8.0 && ./build.sh
cp build/marvin build/marvin.exe ~/game/tools/       # or install on the PATH, below
```

On a machine shared by several projects, install each release beside the others and let
`marvin` point at the default: `cp build/marvin ~/.local/bin/marvin-0.8.0 && ln -sfn marvin-0.8.0
~/.local/bin/marvin`. A project that must not change with a new release can call the versioned
name (`marvin-0.8.0`); the [AGENTS.md template](docs/AGENTS_TEMPLATE.md) calls plain `marvin`.

The standard library ships inside the compiler, so one executable is the whole toolchain;
`marvin --version` names it. While the version is 0.x, a new minor version (0.2) may break
programs: the language, the run-time library and `std` can all change, and every such change
is listed under **Breaking** in the changelog with what to write instead. A patch version
(0.1.1) only fixes bugs and never breaks a program. To update, read the Breaking entries
between the two versions, then rebuild and run the project's tests with the new compiler.

## Documentation

- [Roadmap](ROADMAP.md) tracks current work, completed milestones and design decisions.
- [Designing Marvin](docs/PHILOSOPHY.md) explains the game-first design and trade-offs.
- [Language reference](docs/LANGUAGE.md): everything needed to write programs, about 900 lines
- [The memory model and its trade-offs](docs/MEMORY.md): what arenas buy and cost, what is checked
- [Defined behaviour](docs/SEMANTICS.md): overflow, division, shifts, evaluation order, conversions
- [Diagnostics](docs/DIAGNOSTICS.md): the JSON form and every code
- [Marvin in one screen](docs/AGENT_CARD.md): a quick reference for syntax and common idioms
- [Details](docs/DETAILS.md): fine print, read on demand (name resolution, grammar, C interop)
- [Standard library](docs/STDLIB.md): strings, collections, files, sockets, math, images, fonts, windows,
  input, audio, and bindings for [SDL3](docs/std/sdl3.md), Vulkan, Wayland, D3D12 and Metal
- [Structuring a game](docs/GAMES.md)
- [Profiling native programs](docs/PROFILING.md)
- [Writing vertex, fragment and compute shaders in Marvin](docs/SHADERS.md)
- [Generated bindings, materials, meshes and shader hot reload](docs/std/material.md)
- [GPU-driven rendering, visibility and render graphs](docs/std/rendergraph.md)
- [Testing on Windows](docs/WINDOWS_TEST.md): checks to run on a real Windows machine
- [Testing on arm64](docs/ARM64_TEST.md): checks to run on real arm64 Linux (or QEMU) for the experimental arm64 target
- [Testing on macOS](docs/MACOS_TEST.md): checks to run on Apple silicon for the experimental macOS target
- [AGENTS.md template](docs/AGENTS_TEMPLATE.md): project instructions for coding assistants
- [How the compiler is built and organised](docs/BOOTSTRAP.md)

## Examples

- [Sparks](examples/storage.marv) uses [stable pools and packed columns](docs/std/storage.md) to update particles in an ordinary loop.
- [Cave markers](examples/markers/main.marv) reads a [custom level file](examples/markers/mine.level) using [`std.text`](docs/std/text.md), with line and column diagnostics.
- [Afterglow](examples/afterglow/main.marv) renders a mountain lake during an eclipse. [Run it live](docs/std/material.md) to edit the shaders and see GPU timings.
- `examples/hello.marv`, `wordfreq.marv`, `math_demo.marv`, `image_demo.marv`: small programs
- [SDL3 renderer](examples/sdl3.marv) and [SDL_GPU buffer round trip](examples/sdl3_gpu.marv) use the native SDL3 bindings.
- `examples/starter/`: a small space shooter rendered in software (procedural parallax nebula, pre-lit tumbling asteroids, explosions and particles, HUD text from a system font), the game structure of docs/GAMES.md (Linux and Windows)
- `examples/dx12_starter/`: the same game on Direct3D 12 used directly: procedural art, distance-field text from a system font, particle explosions, an HDR renderer with additive glow, bloom and a tone curve, WASAPI sound and music, keyboard and gamepad (Windows)
- `examples/dx12_breakout/`: neon breakout on its own Direct3D 12 renderer (procedural glass-brick sprite sheet, distance-field text, shader background, bloom, shatter effects), with title screen, pause menu, volumes and fullscreen (Windows)
- `examples/gamekit/`: parts the Direct3D 12 examples share (GPU set-up and a sprite batcher in `dx12_gpu.marv`, screen, font, synthesizer, options); example code to copy, not a library
- `examples/dx12_crypt/`: a first-person 3D dungeon crawler on Direct3D 12: procedural stone, flagstone and wood materials with normal maps, per-pixel torch and lantern lighting with maze shadows and ambient occlusion, HDR bloom and tone mapping, mouse-look, gamepad, a scripted test mode and `--still` screenshots (Windows)
- `examples/font_demo.marv`: a TrueType font: wrapped text drawn into an image and a glyph atlas
- `examples/dx12_triangle.marv`, `vk_triangle.marv`, `vk_renderer/`: a triangle with Direct3D 12 (Windows) / Vulkan (Linux), and a fuller Vulkan 1.3 renderer with compute, textures, depth and swapchain recreation
- `examples/wayland_window.marv`, `win32_input.marv`, `audio_tone.marv`: a Wayland window, input events, a melody on the sound device

## Performance

For CPU-heavy game loops, try `marvin build game.marv --cpu native --report-vectorization`.
Use the default `generic` target for portable builds. See the [CPU targeting guide](docs/CPU.md)
and [game benchmarks](bench/game/README.md). Run `python3 bench/game/check.py` to
[check for regressions](bench/game/README.md#regression-checks). Games can track
[frame budgets and percentiles](docs/std/time.md#frame-budgets) with `std.time`.

The same algorithms and sizes in Marvin, C, C++ and Rust; all must print identical output. Marvin runs
with bounds and division checks enabled, Rust with its bounds checks. Each column is Marvin's time
divided by the other compiler's, so above 1 means Marvin is slower. Measured with Marvin 0.7.0 on Linux
x86-64 (Ryzen 5 3600: 6 cores, 12 threads, nothing pinned), best of 7 runs
(`bash bench/run.sh -r 7`).

| Benchmark | Marvin / clang -O2 | Marvin / gcc -O2 | Marvin / g++ -O2 | Marvin / rustc -O |
|---|---|---|---|---|
| nbody | 1.11 | 1.08 | 1.09 | 1.46 |
| spectralnorm | 1.01 | 1.51 | 1.50 | 1.00 |
| fannkuch | 1.12 | 1.18 | 1.18 | 1.38 |
| mandelbrot | 1.02 | 1.04 | 1.05 | 1.01 |
| binarytrees | 0.94 | 1.22 | 1.62 | 0.85 |
| sha256 | 0.99 | 0.97 | 0.97 | 0.97 |
| matmul | 0.96 | 0.97 | 0.96 | 0.93 |
| quicksort | 1.03 | 1.04 | 1.03 | 0.99 |
| sieve | 1.02 | 1.04 | 1.02 | 1.03 |
| hashmap | 1.05 | 1.02 | 1.04 | 1.05 |
| **geometric mean** | **1.02** | **1.10** | **1.13** | **1.05** |

clang 23.1.5, gcc 16.2.1 and rustc 1.99.0. A difference within 5 % is noise on this machine:
against clang, six of the ten are ties, three are slower and one is faster. The ports are plain ones (safe Rust,
`std::vector` in C++); in binarytrees the Rust port indexes a `Vec` where C and Marvin use pointers.
`rustc -O` is optimisation level 3, the level Rust programs are normally built at, against
level 2 for the C and C++ compilers. It matters most in nbody, where rustc at level 3 unrolls
the ten body pairs and computes their square roots and divisions two at a time (about 240 ms); at
level 2 it takes 403 ms, against 350 ms for Marvin and 312 ms for clang. `clang -O3` does not
gain on these two programs (320 ms on nbody, 185 ms on fannkuch, where rustc takes 168 ms at
level 2 and 148 ms at level 3).

Building these ten programs takes `marvin` 0.38 s in total, clang 0.73 s, gcc 0.70 s, rustc 0.96 s
and g++ 2.6 s. They are small files, so this is mostly start-up cost; the compiler's own
source is the larger measure, below.

The scripts print the machine, refuse to record a run if other programs were using more than
half a core, and append each quiet run to `bench/history.tsv`, where the next run is compared
with it (`bench/lib.sh`).

`bench/wide` holds 70 more pairs in six areas that the ten above do not cover
(`bash bench/wide/run.sh`; best of 5; same machine; the full results are in
`bench/wide/linux.txt`. `baseline.txt` and `final.txt` are earlier runs on Windows: the
compiler before the work these benchmarks drove, and after it):

| Area | Pairs | Marvin / clang | Marvin / clang without its vectorizers |
|---|---|---|---|
| loops clang vectorizes | 13 | 0.95 | 0.58 |
| integer and bit manipulation | 10 | 1.04 | 1.04 |
| strings and text | 13 | 1.11 | 1.11 |
| calls and control flow | 11 | 1.08 | 1.06 |
| memory and data structures | 12 | 0.93 | 1.00 |
| floating point | 11 | 0.95 | 0.92 |
| **geometric mean** | **70** | **1.01** | **0.92** |

Of the 70, 9 are faster than clang by more than 5 %, 28 are within 5 % (a tie on this
machine) and 33 are slower; 18 are more than 15 % slower.
The slowest are a ring buffer of vectors (1.33), particles as an array of structs (1.31,
clang divides two adjacent fields at once), a word-frequency count (1.30), string building
(1.30) and a division and remainder loop (1.29); a byte sum that only Marvin vectorizes is at
0.16 and lifts the first
row (the mean of the other 69 is 1.04). The loop vectorizer is x86-64 only (SSE2).

The compiler compiles its own 69,000 lines in about 0.2 s without optimisation (about 340,000 lines/s) and 3.0 s with optimisation (same machine, 6 cores and 12 threads, best of 7: `bash bench/compile.sh`), compiling functions in parallel worker threads on Linux and Windows (`MARVIN_JOBS=n` sets the number).

## Repository

| Path | Contents |
|---|---|
| `src/` | the compiler: front end, SSA optimizer (`opt/`), x86-64 back end (`x86/`), experimental arm64 back end (`arm64/`), ELF linker, and the run-time library (`prelude.marv`) |
| `std/` | standard library modules (`use std.<name>`) |
| `bootstrap/marvin`, `bootstrap/marvin.exe` | seed compilers that `build.sh` (Linux) and `build.bat` (Windows) start from |
| `examples/`, `bench/` | sample programs; the benchmarks in Marvin and C (`bench/wide`: 70 more pairs, with their harness) |
| `tests/` | conformance suite (`tests/run.sh`, `tests\run.bat`; the runner is `tests/run.marv`) and fuzzers (`tests/gen/`) |
| `verify.sh`, `verify.bat` | everything: self-compilation to a fixed point, tests, benchmarks (Linux); build and tests (Windows) |
| `CHANGELOG.md` | changes per release; [Versions](#versions) |

## License

Licensed under the [Apache License, Version 2.0](LICENSE).

## Acknowledgements

This software is based in part on the work of the Independent JPEG Group: the JPEG code of
`std.image` (`std/image_jpeg.marv`) follows the algorithms of libjpeg. A program built with it
that uses JPEG carries the same sentence in its documentation ([std/image.md](docs/std/image.md)).
