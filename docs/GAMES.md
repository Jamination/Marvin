# Structuring a game in Marvin

This is the shape the standard library is built to support. The complete example is
[examples/starter](../examples/starter) (`logic.marv`, the game, about 220 lines; `game.marv`, a
front end on the software framebuffer, with its procedural art, blits and effects in `art.marv`,
`blit.marv`, `fx.marv` and `text.marv`: a playable shooter that also runs headless and prints a
checksum, which is how it is tested). [examples/dx12_starter](../examples/dx12_starter) is
the same game drawn with the GPU.

## The frame

```
input ──> update (fixed step, repeated 0..n times) ──> render (reads state only) ──> present
```

```
clock := frame_clock()
steps := fixed_step(120.0)                     // simulation rate, independent of display rate
while !w.should_close() {
    w.poll()                                   // the only place the outside world enters
    for k in 0..steps.advance(clock.tick()) {
        update(&g, &w.input, f32(steps.step))  // every change to the game happens here
    }
    render(&r, &g, steps.alpha())              // your renderer; alpha: how far between two steps we are
}
```

- **Fixed timestep.** `update` always gets the same `dt`; physics and timers behave the same
  at 30 and 240 frames per second, and a run can be replayed from its inputs.
- **Rendering does not mutate.** `render` takes the game and draws it. Interpolate with
  `alpha` instead of simulating in the renderer.
- **One state struct.** Everything the game is lives in a `Game` value passed by pointer:
  no hidden globals, so saving, resetting and running two games side by side are trivial.
- **Seeded randomness.** The game owns an `Rng`; nothing uses a global generator.
- **Input through actions.** Game code asks `keys.action_down(inp, act.fire)`, never
  `key_down(KEY_SPACE)`; bindings are data.
- **Headless first.** `update` and `render` need no window. Drive them with scripted `Event`s
  fed to an `Input` and compare a checksum: that is a regression test for the whole game.
- **`f32` by default, `f64` where precision matters.** A float literal without a type from its
  context is an `f32`, the type of `vec2`..`mat4`, of GPU data and of the math functions game
  code calls (`speed := 4.5`, `sin(angle)`, `lerp(a, b, 0.25)`). Keep `f64` (declared:
  `t: f64 = 0.0`) for absolute time, long-running accumulators, money-like totals and large
  world coordinates; `frame_clock`, `FixedStep` and `Timer` keep their time in `f64` and accept
  an `f32` `dt` or period too. Convert at the boundary: `f32(steps.step)`, `f64(x)`.

## Entities: fat structs and tagged unions

Marvin has no entity-component framework, on purpose. Two plain representations cover games well
and keep every system a simple loop:

**Fat struct**: one struct with every field any kind of entity needs, plus a `kind`.

```
enum Kind { Player, Rock, Shot }
struct Entity { kind: Kind, pos: vec2, vel: vec2, radius: f32, life: f32, hp: i32, color: u32 }

for i in 0..g.ents.used {
    if !g.ents.is_live(i) { continue }
    e := &g.ents.items[i]
    e.pos = e.pos + e.vel * dt                 // shared behaviour: no dispatch at all
    match e.kind {                             // kind-specific behaviour
        Shot => { e.life -= dt }
        _ => {}
    }
}
```

**Tagged union**: an `enum` with data when the kinds share little. `match` must cover every
variant, so adding a kind makes the compiler point at every place that has to handle it.

```
enum Item { Weapon(i32, f32), Potion(i32), Key(str) }

fn describe(it: Item) -> str {
    match it {
        Weapon(damage, range) => fmt("weapon ", damage)
        Potion(heal) => fmt("potion +", heal)
        Key(door) => fmt("key to ", door)
    }
}
```

Mix them freely: a fat `Entity` whose `brain` field is a tagged union of AI states.

A colour such as `color: u32` is RGBA8 with red in the lowest byte: as a literal it reads
`0xAABBGGRR` (`0xFF0000FF` is opaque red, `0xFFFFFFFF` white), what std.math's
`color_u32` uses.

Store entities in a `Pool[Entity]` and keep `Handle`s, never pointers or indices, across
frames: a handle to a removed entity simply stops resolving (`get` returns nil), even when its
slot has been reused.

```
g.target = g.ents.insert(Entity{kind: Rock, pos: p})
...
t := g.ents.get(g.target)
if t != nil { aim_at(t.pos) }
```

For a growable pool where live objects must keep their addresses, use
`stable_pool[T](page_size)`. For tight loops that read a few fields from many
objects, `soa_new(cap)` puts those fields in separate typed arrays. Both are
optional [std.storage](std/storage.md) containers. Reserve capacity before
the frame loop and use `try_insert` to keep a fixed allocation budget.

Short-lived things that nothing refers to by handle (shots, particles, floating texts) can live
in a plain `Vec`. Remove the dead ones once per step with `retain`, not with `remove` inside a
loop over the indices (that skips the element after each removed one and moves the rest every
time):

```
g.shots.retain(fn(s: Shot) -> bool { s.life > 0.0 })     // one pass, the order is kept
g.sparks.retain(g.arena, fn(r: f32, p: Spark) -> bool { length(p.pos) < r })   // with a context
```

When the order does not matter, `v.swap_remove(i)` removes one element in constant time (the
last element takes its place: look at index `i` again).

## Memory

There is no `free` and no garbage collector, so there is nothing to leak or double-free:
memory is an arena that is released in bulk at the points where a game naturally forgets
things.

| Lifetime | How |
|----------|-----|
| the whole program (window, assets, pools) | allocate at start-up, never release |
| a level | `m := mark()` before loading, `release(m)` when leaving; or a `Region` entered while loading and `reset` when leaving |
| a frame (scratch strings, lists built for one frame) | `frame_begin()` ... `frame_end()` around the frame |
| objects that come and go (entities, particles, sounds) | a `Pool[T]`: slots are reused, the pool itself never grows past its capacity unless asked to |

Do not allocate per entity or per frame outside these patterns; `mem_used()` at the end of
each frame should be constant once a level is running.

**Jobs on threads.** Create a [std.jobs](std/jobs.md) pool once and use
`parallel_for` to share independent ranges between persistent workers. A
`parallel_lanes` pass can initialize or process per-lane data once on each
thread. Preallocate results on the owner, give workers disjoint writes and
merge in a deterministic order. Scratch allocations are reclaimed after each
pass. Close the pool before releasing its arena.

**Local multiplayer.** [std.lan](std/lan.md) provides request and reply
helpers for finding a game on the LAN, peer slots with expiry and packet
encoding. Keep manual IP entry for networks that block broadcast.

## Systems are functions

A system is a function over the state, called from `update` in a fixed order:

```
fn update(g: *Game, inp: *Input, dt: f32) {
    control_player(g, inp, dt)
    spawn(g, dt)
    move_all(g, dt)
    collide(g)
    reap(g)
}
```

Overloading keeps names short and uniform across types (`update(p: *Player)`,
`update(e: *Emitter)`, `length(v)`, `draw(s: Sprite)`), and `x.f()` is only another spelling of
`f(x)`, so there is no method/free-function split to design around.

## Data layout

- `vec2`/`vec3`/`vec4`/`quat`/`mat4` are values in SSE registers; arithmetic on them compiles
  to packed instructions. Write `p = p + v * dt`, not per-component code.
- Structs have C layout, vectors are plain `f32`s in memory: a `[]Vertex` is ready to upload
  (`as_bytes(vertices)`), and a struct matches the same struct in a shader or a C header.
- Hot loops over one or two fields of many entities are the case for splitting those fields
  into their own arrays (`pos: []vec3`, `vel: []vec3`); start with the fat struct and split only
  what a profile points at.

## Finding nearby objects

Keep a [spatial index](std/spatial.md) next to the objects it tracks.
A top-down game can use an XY quadtree, a terrain game can split XZ, and
a space game can use an octree. Try a hash grid when most objects are
about the same size.

After movement, call `index.update(id, box)` for each changed object.
Use a stable slot ID and remove it before recycling the slot. If a packed
array uses swap removal, update the moved object's ID too. Gather hits into
a reusable buffer. The return value counts every match, so handle overflow
before treating a result as a complete list. Sort IDs before applying
order-dependent gameplay effects if replay must survive index rebuilds.

## Rendering

For a low-resolution CPU renderer, [std.gfx](std/gfx.md) uploads the native
framebuffer and scales it on the GPU. See the [resizable demo](../examples/gfx/framebuffer.marv).
Use `std.window` for window events, `std.input` for controls and `std.font` for text.
For offscreen mesh drawing and depth-tested targets, see [std.gpu](std/gpu.md).
A custom windowed renderer can own the swapchain and pipelines directly.

- **Native shaders** compile [Marvin functions](SHADERS.md) to SPIR-V for vertex, fragment and compute stages. [std.gpu](std/gpu.md) supports offscreen drawing and compute dispatch.
- **Vulkan**: [std/vk.md](std/vk.md) has the workflow: shaders compiled to SPIR-V with `glslc`
  ahead of time and built into the executable with `embed("shader.vert.spv")` (or at run time
  with `std.shaderc`, for hot reload), a surface from the window's native handles, validation
  layers through the debug-utils messenger. Vsync is the present mode: FIFO by default, MAILBOX
  for low latency where offered. The same bindings build for Linux and Windows; only the
  surface extension and its create-info differ (`when TARGET_OS == Windows`).
- **Direct3D 12** (Windows): [std/dx12.md](std/dx12.md): HLSL compiled at run time with
  `D3DCompile` (`dx_compile` of `examples/gamekit/dx12_gpu.marv`), a swap chain on `win32_hwnd(w)`;
  `examples/dx12_crypt` is a 3D game on it (meshes, depth, normal-mapped materials, per-pixel
  lights with shadows, MSAA, an HDR post-process chain, mouse-look).
- **The examples are reference code, not a library**: read them, copy what helps, change it.
  `examples/vk_triangle.marv` and `examples/dx12_triangle.marv` are complete minimal programs;
  `examples/vk_renderer/` uses most of what an engine needs from Vulkan (1.3 features, textures,
  depth, compute, frames in flight, swapchain recreation, validation);
  `examples/gamekit/dx12_gpu.marv` (device with WARP fallback, fences, shader compilation, a
  sprite batcher) and `screen.marv` (frames in flight, a virtual resolution letterboxed into the
  window, resizing) are the smallest sprite renderer; the DX12 games take the device, shader
  and read-back code from `dx12_gpu.marv` and each have their own `render.marv` (an HDR target,
  premultiplied sprites, bloom, a tone curve).
- `present` of std.window shows a CPU pixel buffer in the window (`blit_fit` scales one into
  it): the way to display pixels computed on the CPU, for tools, debugging views and simple
  programs such as `examples/starter/game.marv`.

## Platform shell

- `std.window` + `std.input`: window, events, native handles for GPU surfaces
  (`x11_display(w)` / `x11_window(w)`, `win32_hwnd(w)`), gamepads; the same API on Linux (X11;
  on a Wayland session through XWayland) and Windows (Win32, XInput):
  `examples/starter/game.marv` runs unchanged on both. `std.wayland` binds the Wayland client API
  for a program that wants to talk to the compositor itself.
- In the loop: skip rendering while `w.minimized`, rebuild the swapchain on `EventResize`;
  gamepads plugged in later appear through `gamepad_changed` (see [std/window.md](std/window.md),
  [std/input.md](std/input.md)).
- Mouse-look: `set_cursor_locked(w, true)`, then `mouse_delta(&w.input)` is each frame the raw
  motion of the mouse in device counts: no pointer acceleration, the same numbers on Linux
  (XInput 2 raw motion) and Windows (raw input). Multiply it by the player's sensitivity
  setting, not by the frame time. Unlock for menus; while the window is not focused the
  pointer is free by itself ([std/window.md](std/window.md#mouse-look)).
- Where mouse-look goes: `mouse_delta` is the motion of the whole frame, and a frame runs 0..n
  fixed steps. Apply it once per frame where edges are read (`yaw -= d.x * sens` before the
  `for` over the steps), not in `update`, which would drop it in a frame of 0 steps and apply
  it n times in a frame of n. A stick's look is a rate: `yaw -= stick.x * turn_speed * dt`
  inside `update`, like movement (both in `examples/dx12_crypt/logic.marv`).
- Keys are for playing, `EventText` for typing: call `set_text_input(w, true)` only while the
  player types a name or a chat line (it lets the IME in on Windows).
- `std.vk`, `std.dx12`: see [Rendering](#rendering).
- `std.audio`: mix in the game loop with `audio_pump(dev, &mixer)` once per frame (ALSA on
  Linux, WASAPI on Windows); the mixer is pure code and can be tested without a device. Sounds
  are WAV or Ogg Vorbis (`ogg_load`); music is streamed: `ogg_open_file` + `play_stream`
  decode as it plays ([std/audio.md](std/audio.md)).
- `std.image`, `std.asset`: loading (PNG, BMP, JPEG); keep file access in a load phase, not in
  `update`. Saves and settings go in `data_dir(app)` / `config_dir(app)` (per user, per system).
- `std.font`: TrueType fonts, glyph atlases, layout ([std/font.md](std/font.md)).
- `std.net`: TCP and UDP (non-blocking with `poll` for a game loop), names, HTTP GET / POST
  ([std/net.md](std/net.md)).

A program that never opens a window or a device (a test run, a server, a tool) uses none of
the system libraries and is a static executable.

## Platform code and build flags

Code that differs per system goes in `when` branches, and a demo or debug build is a constant
set on the command line; neither costs anything in the other build:

```
const DEMO = false                      // marvin build -D DEMO game.marv: the demo build
const DEBUG_DRAW = false

when TARGET_OS == Windows {                // (std.os: run; saves go in std.asset's data_dir)
    fn open_url(url: str) { run([]str{"cmd", "/c", "start", "", url}) }
} else {
    fn open_url(url: str) { run([]str{"xdg-open", url}) }
}

fn update(g: *Game, inp: *Input, dt: f32) {
    if DEMO && g.level > 3 {            // decided at compile time: the full game has no trace of it
        g.screen = BuyScreen
        return
    }
    ...
}
```

Only the taken branch of a `when` is type-checked, so `marvin check --all-targets game.marv`
checks the game for Linux and Windows at once.

**A game for one system** (Direct3D 12 on Windows, std.wayland on Linux) still passes
`marvin check --all-targets` (and the Marvin repository's all-targets check of `examples/`): only a
`when` includes its front end, and the other targets get stubs of what the portable code calls,
so logic and the headless run stay checked everywhere ([examples/dx12_crypt/game.marv](../examples/dx12_crypt/game.marv)):

```
when TARGET_OS == Windows {
    use "front.marv"                          // window, GPU, sound device
} else {
    fn run_window(o: Options) { panic("the window needs Windows (Direct3D 12): use --headless") }
}
```

In the Marvin repository, a program that is nothing but platform code (`examples/dx12_triangle.marv`)
is listed in `tests/one_target` with the reason instead. Targets are added over time
(`enum Os { Linux, Windows, MacOS }`, `enum Arch { X86_64, Arm64 }`): end a `when` chain in an
`else` that holds the stubs or the portable code, not in `else when TARGET_OS == Linux { ... }`
(a new target would take no branch and miss the declarations), and give a `match` on
`TARGET_OS` or `TARGET_ARCH` a `_` arm.

## Windows

**Building and shipping.** `marvin build --target windows --gui game.marv -o game.exe` makes one
executable that needs only DLLs every Windows 10/11 has (kernel32, user32, gdi32, imm32, ole32,
d3d12, dxgi, d3dcompiler_47; xinput1_4 is loaded only if a gamepad is opened). `--gui` gives it no
console window when started from Explorer; started from a terminal it still prints there, and a
panic also shows a message box ([DETAILS.md](DETAILS.md#windows)). Build assets into the
executable with `embed("file.png")` + `image_decode`: the working directory of a program started
from Explorer or a shortcut is not its own folder. Build on Windows, or from Linux (test under
Wine, then on Windows). For debugging and profiling, `-g` writes a `.pdb` next to the
executable (Visual Studio, WinDbg, profilers; DWARF for gdb and perf on Linux:
[DETAILS.md](DETAILS.md#debug-information)).

For a release, give the executable its icon and its description:

```
marvin build --target windows --gui game.marv -o game.exe --icon game.ico \
    --version-info "FileDescription=Star Miner" --version-info "ProductName=Star Miner" \
    --version-info "CompanyName=Example Games" --version-info FileVersion=1.0.2 \
    --version-info "LegalCopyright=(c) 2026 Example Games"
```

`--icon` takes an `.ico` file; put 16, 32, 48 and 256 pixel images into it (Explorer, the
taskbar and the title bar each pick a size; [examples/starter/game.ico](../examples/starter/game.ico)
is one, made by `tests/pe/mkico.py`). The window of std.window shows it without further code.
`FileDescription` is the name Windows shows for the program (Task Manager, "Open with");
`FileVersion` is numbers only (`1.0.2`). Every executable is relocatable (ASLR) and carries a
manifest: no elevation prompt, per-monitor DPI awareness (pixels are physical pixels), long
paths, UTF-8 for the `A` functions of Windows. `marvin` does not sign executables: an unsigned
one gets the SmartScreen warning the first time it is started.

**Which modules work where.** Pure Marvin, the same results everywhere: the core library, std.input
(events, `ActionMap`), the std.audio mixer and its WAV / Ogg decoders, std.image, std.font,
std.time's `FixedStep` / `Timer`.
Both systems with a per-OS layer: std.window, gamepads (XInput on Windows), std.audio devices
(WASAPI), std.net, std.vk (the Vulkan loader of each system; the surface differs: see [std/vk.md](std/vk.md#windows-swapchains-and-vsync)),
std.shaderc (`libshaderc_shared.so.1`, or `shaderc_shared.dll` of the Vulkan SDK on Windows).
Windows only: std.dx12. Linux only: std.x11, std.wayland, std.alsa. The arm64 targets are
experimental: `--target linux-arm64` has run only under an emulator ([ARM64_TEST.md](ARM64_TEST.md)),
`--target macos` never ([MACOS_TEST.md](MACOS_TEST.md)).

**Structure of a Direct3D 12 game** (examples/dx12_starter, examples/dx12_breakout, examples/dx12_crypt):

```
logic.marv     state, rules, menus, the fixed step; events for sounds     (portable)
sound.marv     sounds generated at start-up, events -> mixer voices          (portable)
headless.marv  scripted input, N frames, checksums of state and mix          (portable)
game.marv      window, GPU, sound device, the frame; `--headless` runs headless.marv (Windows)
render.marv    the Direct3D 12 renderer; with it the art, the effects and the frame's layout
             (art.marv / sheet.marv / materials.marv, fx.marv, scene.marv / draw.marv, hud.marv): they only read the game   (Windows)
```

The frame: `w.poll()`; `if !inp.focused { pause }`; menu and command edges read once
(`handle_input`); `for k in 0..steps.advance(clock.tick()) { update(...) }`; play the events on
the mixer; `audio_pump(dev, mixer)`; draw and `Present` (vsync paces the loop).
[examples/gamekit](../examples/gamekit) has shared parts, as example code:
`dx12_gpu.marv` (device, fences, shaders, a sprite batcher), `screen.marv` (a swap chain on the
std.window window, two frames in flight, a fixed virtual resolution letterboxed into any window
size or fullscreen, resizing while the window is dragged), `font.marv` (a 5 x 7 bitmap font to bake
into an atlas), `synth.marv` (tones, noise, sweeps and music rendered through a mixer),
`options.marv`. A lost sound device (`dev.lost`) is shown and recovers by itself; a removed
GPU ends the game with a panic that names the reason. The headless run is the regression test:
`tests/std/dx12_*_sim` prints the same checksums on Linux as `tests/sys/dx12_*` on Windows.

## In a browser

`marvin build --target wasm game.marv -o web/game.wasm` writes the module, its loader
`game.mjs`, the JavaScript sides of the bundled modules it uses and a page `game.html`
(only if there is none: edit it freely). `node tools/serve.mjs web` serves the directory;
any web server does, and a program with threads needs the two headers that file names.
What a game changes to run there, besides using std.webgpu for its graphics
([std/webgpu.md](std/webgpu.md)):

- **The main loop is `run_frames(frame, state)`** (std.window): the browser calls the frame
  function once per frame of the display, and a frame is shown when it returns. Nothing in a
  frame may wait: no sleeping to pace the loop (the display paces it), no blocking read from
  the network. The same program still runs on Linux and Windows.
- **Start-up work shows a blank page while it runs**; long work belongs in a thread
  (`thread_spawn` works: a program with threads runs in a worker, its canvas with it) or
  spread over frames. The code of a frame function is compiled to its fast form by the
  browser after a few calls; one long call (code that `main` runs once) stays in the slow
  form, 2 to 3 times slower.
- **Sound starts with the first key or button press** (a browser plays nothing before), and
  the pointer lock and fullscreen are granted the same way.
- **The network is WebSocket**: `tcp_connect_start`, `tcp_connect_check`, a non-blocking
  `recv`; no UDP (so no std.rudp). A server written with std.net takes such clients with
  `ws_handshake` / `ws_decode` / `ws_encode` on the port of its TCP clients
  ([std/net.md](std/net.md)).
- **Files** given with `run({ files })` are read like files; saves and settings written to
  `data_dir(app)` stay in the browser. Assets built in with `embed` need nothing.
- **A nil dereference does not stop the program** there (it reads or writes the bottom of
  the stack): test on Linux or Windows too.
- **Memory**: at most 4 GiB, and less on phones; `MARVIN_CHECK_MEMORY` does not exist there.

`examples/web/canvas.marv` (a software framebuffer and input) and `examples/web/triangle.marv`
(std.webgpu) are complete programs; `tests/web/` has checks that run in a page.
