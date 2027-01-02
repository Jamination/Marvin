# Marvin standard library

Everything here ships inside the compiler: there is nothing to install and no search path.
`marvin sigs file.marv -- std` lists every declaration that a program can see, each with the first
line of its comment (internal helpers that are `priv` do not appear: a program may reuse their
names). Ranges and edge cases are in the pages below.

See [Zero Is Initialised](ZERO_STATE.md) for types you can use immediately and those that require setup.

## Always available (no `use`)

| Part | What it gives | Reference |
|------|---------------|-----------|
| core | printing (`print`, `eprint`), `Vec`, `Map` (insertion-ordered), strings, number formatting and parsing, sorting, `Opt`, wide arithmetic (`addc`, `subb`, `mul_wide`) and byte order (`load_le32`, `store_be16`, ...), file I/O with `io_error()`, `args`, `env_get`, arena memory and regions, `clone`: every signature with its edge cases | [LANGUAGE.md](LANGUAGE.md#standard-library) |
| built-in types | `vec2 vec3 vec4`, `quat`, `mat4` with operators | [std/math.md](std/math.md#the-built-in-types-vec2-vec3-vec4-quat-mat4) |
| math | scalar functions for `f32`/`f64`, vector / quaternion / matrix functions, geometry tests, easing, colour | [std/math.md](std/math.md) |
| rand | seedable generators, ranges, shuffles, noise | [std/rand.md](std/rand.md) |
| time | clocks, sleeping, frame clock, frame budgets, fixed timestep, timers | [std/time.md](std/time.md) |
| mem | sub-arenas, frame allocation, object pools with generational handles, ring buffers (regions themselves are core: [LANGUAGE.md](LANGUAGE.md#regions)) | [std/mem.md](std/mem.md) |

## Modules (`use std.<name>`)

| Module | What it gives | Links against | Reference |
|--------|---------------|---------------|-----------|
| `std.physics_net` | Pose replication, prediction, lag compensation and selective replay | std.physics, std.spatial, std.binary | [std/physics_net.md](std/physics_net.md) |
| `std.physics_jobs` | Synchronous worker pool adapter for contact islands | std.physics, std.jobs | [std/physics_jobs.md](std/physics_jobs.md) |
| `std.physics` | rigid bodies, ragdolls, physical animation, vehicles, dynamic capsules, hulls, compound mass, filters, triggers, events, sleeping, joints and character movement | nothing | [std/physics.md](std/physics.md) |
| `std.spatial` | loose octrees and quadtrees, 2D and 3D hash grids, nearest objects, picking, culling and overlap pairs | std.geometry | [std/spatial.md](std/spatial.md) |
| `std.geometry` | contacts, convex hulls, box manifolds, linear and rotational sweeps, capsules, BVH triangle meshes, spatial queries and frustum culling | nothing | [std/geometry.md](std/geometry.md) |
| `std.gltf` | GLB 2.0 triangles, materials, embedded images and transform tracks | nothing | [std/gltf.md](std/gltf.md) |
| `std.display` | windowed GPU rendering, uploads, resolution changes and presentation | window dependencies and Vulkan 1.3 | [std/display.md](std/display.md) |
| `std.storage` | growable pools with stable addresses and typed structure-of-arrays columns sharing generational handles | nothing | [std/storage.md](std/storage.md) |
| `std.binary` | bounded byte readers and writers with explicit endianness | nothing | [std/binary.md](std/binary.md) |
| `std.text` | byte cursors for custom formats, numbers, quoted strings and source locations | nothing | [std/text.md](std/text.md) |
| `std.asset` | files (also opened piece by piece, created exclusively, locked), directories, per-user data and config directories, paths, cached asset loading, hot-reload polling, config reader, JSON reader and serializer (`json_stringify` / `json_stringify_pretty`) | nothing | [std/asset.md](std/asset.md) |
| `std.jobs` | Persistent worker pools, synchronous ranges and per-lane jobs | std.os | [std/jobs.md](std/jobs.md) |
| `std.os` | for tools and build scripts: run programs (status, captured output, separated stdout/stderr, stdin input, files as standard streams, changed environment) or start them in the background (wait with a time limit, kill, process groups), shared memory, process id, working directory, temp directory, threads; loads `std.asset` for files and directories | nothing | [std/os.md](std/os.md) |
| `std.cli` | command-line flag, option, and positional argument parser with auto-generated `--help` text | nothing | [std/cli.md](std/cli.md) |
| `std.property` | seeded property tests, shrinking and replay of failing inputs | nothing | [std/property.md](std/property.md) |
| `std.crypto` | SHA-256 (one-shot and streaming), HMAC-SHA256 (also with a precomputed key), HKDF-SHA256, PBKDF2-HMAC-SHA256, X25519, ChaCha20, Poly1305, the ChaCha20-Poly1305 AEAD, constant-time equality, `secure_wipe`, Hex and Base64 / Base64URL codecs, OS CSPRNG (`random_bytes`, `random_u64`) | nothing (Windows: `advapi32.dll` for `random_bytes`) | [std/crypto.md](std/crypto.md) |
| `std.lan` | UDP discovery, peer slots, sequence checks and little-endian packets | std.net | [std/lan.md](std/lan.md) |
| `std.net` | TCP and UDP sockets (IPv4 / IPv6), non-blocking use and poll for game loops, blocking calls with time limits, name resolution (Linux: /etc/hosts and its own DNS client), a minimal HTTP/1.1 client (no TLS) | nothing (Windows: `ws2_32.dll`) | [std/net.md](std/net.md) |
| `std.rudp` | reliable UDP for real-time games (in the manner of ENet): connections with a cookie handshake, reliable / unreliable / sequenced channels, fragmentation, congestion control, poll-driven events; a link simulator and an in-memory network for tests | nothing (Windows: `ws2_32.dll`, through `std.net`) | [std/rudp.md](std/rudp.md) |
| `std.image` | images, PNG, BMP and JPEG load / save, inflate / deflate, CRC | nothing | [std/image.md](std/image.md) |
| `std.font` | TrueType fonts, glyph rasterisation, atlases, text layout and drawing | nothing | [std/font.md](std/font.md) |
| `std.input` | per-frame key / mouse / gamepad state, action maps and saved remapping | nothing (Windows: `xinput1_4.dll` or `xinput9_1_0.dll`, loaded when a gamepad is opened) | [std/input.md](std/input.md) |
| `std.window` | windows, events, frame pacing, software and native presentation, native handles for GPU surfaces; on Linux X11, and an experimental Wayland backend used only on request (`WindowDesc.display` `"wayland"`, `MARVIN_WINDOW=wayland`, or no X display and `$WAYLAND_DISPLAY` set) | `libX11.so.6`, `libdl.so.2` (optional `libXrender.so.1` for native scaling, `libXi.so.6` if installed, for mouse-look; Wayland: `libwayland-client.so.0`, `libxkbcommon.so.0`, `libwayland-cursor.so.0` loaded at run time); Windows: `user32.dll`, `gdi32.dll`, `imm32.dll`, `winmm.dll` | [std/window.md](std/window.md) |
| `std.audio` | WAV, Ogg Vorbis (whole files or streamed), software mixer, spatial audio, sound device output | `libasound.so.2`, `libc.so.6` (`audio_devices`); Windows: `ole32.dll` (WASAPI) (device only) | [std/audio.md](std/audio.md) |
| `std.wayland` | Wayland client bindings: libwayland-client, core / xdg-shell / xdg-decoration protocols, xkbcommon, cursor themes | `libdl.so.2`: the generated functions load `libwayland-client.so.0` at run time (`wl_client_lib()`, `wl_client_interface(name)`); linked against it (+ `libxkbcommon.so.0`, `libwayland-cursor.so.0`) only when its `extern` functions are called | [std/wayland.md](std/wayland.md) |
| `std.shader` | Native shaders, mipmaps, shadow comparison, derivatives, storage images, atomics and workgroups | none | [SHADERS.md](SHADERS.md) |
| `std.material` | Generated shader bindings, reusable meshes and live pipeline replacement | Vulkan 1.3 | [std/material.md](std/material.md) |
| `std.rendergraph` | Resource dependency scheduling and compute visibility | Vulkan 1.3 | [std/rendergraph.md](std/rendergraph.md) |
| `std.gpu` | Vulkan 1.3 batches, indirect drawing, instancing, HDR, multiple targets and compute pipelines | libvulkan.so.1 or vulkan-1.dll | [std/gpu.md](std/gpu.md) |
| `std.gfx` | Vulkan presentation and aspect-preserving scaling of RGBA8 framebuffers | window dependencies and `libvulkan.so.1` or `vulkan-1.dll` | [std/gfx.md](std/gfx.md) |
| `std.sdl3` | SDL3 windowing, input, audio, 2D rendering, SDL_GPU and Vulkan interop | `libSDL3.so.0`, `SDL3.dll` | [std/sdl3.md](std/sdl3.md) |
| `std.vk` | Vulkan 1.0-1.3 bindings generated from `vk.xml`, with the surface (X11, xcb, Wayland, Win32), swapchain, debug-utils, layer-settings and memory budget / priority extensions; only C-header glue added (sType constructors, union constructors, version macros, `vk_result_name`) | `libvulkan.so.1`, `vulkan-1.dll` | [std/vk.md](std/vk.md) |
| `std.webgpu` | WebGPU bindings for `--target wasm` (the browser's graphics API), generated from `tools/webgpu.spec` with the names of webgpu.h; descriptors with zero-value defaults, strings as `str`, arrays as slices | the page's WebGPU (`marvin_webgpu.mjs`, written next to the program) | [std/webgpu.md](std/webgpu.md) |
| `std.shaderc` | bindings for shaderc's C API: GLSL / HLSL to SPIR-V at run time, for hot reload | `libshaderc_shared.so.1`, `shaderc_shared.dll` (Vulkan SDK) | [std/shaderc.md](std/shaderc.md) |
| `std.dx12` | Direct3D 12 / DXGI bindings generated from the mingw-w64 headers (Windows only) | `d3d12.dll`, `dxgi.dll`, `d3dcompiler_47.dll`, `user32.dll`, `kernel32.dll` | [std/dx12.md](std/dx12.md) |
| `std.metal` | Metal bindings over the Objective-C runtime (builds for `--target macos`, experimental, never run) | macOS frameworks | [std/metal.md](std/metal.md) |
| `std.libc` | a few C library functions for programs that talk to C: the variadic printf family (`printf`, `fprintf`, `sprintf`, `sscanf`, with `fflush`, `c_stdout()`, `c_stderr()`), `qsort`, `malloc`, `free`, `strlen`, `getenv` | `libc.so.6`; Windows: `msvcrt.dll` | [std/libc.md](std/libc.md) |
| `std.x11`, `std.alsa` | raw C declarations used by the modules above | the named library | source in `std/` |

A program is a static, libc-free executable unless it reaches an `extern` function; then it is a
dynamically linked executable that needs only the libraries of the functions it can reach.
For example a game that uses `std.audio` only to mix into a buffer stays static.

Built with `--target windows` ([DETAILS.md](DETAILS.md#windows)), the core library and
`std.asset`, `std.os`, `std.net`, `std.rudp`, `std.image`, `std.font`, `std.input`, `std.window`,
`std.audio` (its device through WASAPI) and `std.vk` (through
`vulkan-1.dll`) work the same on Windows (the differences are in their pages); `std.libc`
binds `msvcrt.dll` there and `std.shaderc` the `shaderc_shared.dll` of the Vulkan SDK.
`std.wayland`, `std.x11` and `std.alsa`
use Linux interfaces: `use` of one of them is a compile error that names the module and the
target. `std.dx12` is the other way round:
Windows only (a Linux build stops at its Windows DLLs).

For CPU-rendered games, `std.gfx` uploads and scales a framebuffer on the GPU.
For fixed-resolution games, try [native scaling](std/window.md#native-scaling-and-frame-pacing) with `present_native` and fall back to `present` for software scaling. For GPU mesh drawing and offscreen targets, use [std.gpu](std/gpu.md). Games can also build custom pipelines with `std.vk` or `std.dx12`. See `examples/gamekit/dx12_gpu.marv`
and `examples/vk_renderer`.

How to structure a game on top of these: [GAMES.md](GAMES.md).

Language fine print that few programs need (exact overloading and `priv` rules, bounds-check
placement, region limits, C interop, the grammar): [DETAILS.md](DETAILS.md).
