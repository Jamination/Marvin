# std.sdl3

Native bindings for [SDL3](https://wiki.libsdl.org/SDL3/FrontPage). Use SDL's C
function and constant names directly from Marvin. The module includes windowing,
events, keyboard, mouse, touch, gamepad, audio, surfaces, 2D rendering, SDL_GPU,
OpenGL and Vulkan integration, files, properties, timers and threads.

## Get started

The declarations ship in the compiler. Install the SDL3 **runtime** for programs
that call SDL. Linux uses `libSDL3.so.0`. On Windows put `SDL3.dll` next to your
executable or on PATH. Experimental arm64 macOS uses `libSDL3.0.dylib`.
The bindings were generated from SDL 3.4.22 headers. When targeting an older
SDL3 runtime, check the availability of every function you call. Only reachable
imports are linked. A missing imported symbol can prevent startup.

From the Marvin repository root, try the [interactive renderer](../../examples/sdl3.marv)
or the [GPU buffer example](../../examples/sdl3_gpu.marv).

```sh
./build/marvin run examples/sdl3.marv
./build/marvin run examples/sdl3_gpu.marv
```

The first example draws animated contours. Click or press Space to pause,
and press Escape to close. The second transfers data through a GPU buffer and
checks readback after a fence signals. To test the renderer without a display
on Linux, run

```sh
SDL_VIDEO_DRIVER=dummy SDL_RENDER_DRIVER=software ./build/marvin run examples/sdl3.marv -- --once
```

## A window and an event loop

```marvin
use std.sdl3

fn main() -> i64 {
    SDL_SetMainReady()
    if !SDL_Init(SDL_INIT_VIDEO) { print(sdl_error()); return 1 }
    defer { SDL_Quit() }
    window := SDL_CreateWindow(ptr("Hello from Marvin"), 800, 450, SDL_WINDOW_RESIZABLE)
    if window == nil { print(sdl_error()); return 1 }
    defer { SDL_DestroyWindow(window) }

    event: SDL_Event
    while SDL_WaitEvent(&event) {
        if event.type == SDL_EVENT_QUIT || event.type == SDL_EVENT_WINDOW_CLOSE_REQUESTED {
            return 0
        }
        if event.type == SDL_EVENT_KEY_DOWN && SDL_Event_key(&event).key == SDLK_ESCAPE {
            return 0
        }
    }
    print(sdl_error())
    return 1
}
```

Marvin supplies the program entry point. Call
[`SDL_SetMainReady`](https://wiki.libsdl.org/SDL3/SDL_SetMainReady) before
initializing SDL. Most SDL3 operations return `true` on success. Check the
specific function's return value before reading `sdl_error()`, which borrows
the current thread's error text.

## C types and lifetimes

- Each opaque SDL handle has its own pointer type, such as `*SDL_Window`,
  `*SDL_Renderer`, `*SDL_AudioStream` or `*SDL_GPUDevice`. The empty struct
  declarations supply type names only. Always get the actual objects from
  SDL and release them according to SDL's ownership rules. Public structs
  such as `SDL_Surface` and `SDL_Texture` keep their fields. A Marvin keyword
  in a parameter or field name receives a trailing underscore.
- Pointer typedefs such as C's `SDL_GLContext` and `SDL_MetalView` are
  `*SDL_GLContext` and `*SDL_MetalView` in Marvin. C `void *` buffers and user data use
  `*void`. Byte pointers, C strings and untyped procedure addresses use `*u8`.
- `int` is `i32`, `size_t` is `u64`, and C booleans are `bool`. Enums use
  `i32` except event types, which use `u32` to match the event discriminant.
  Window flags use `u64`, init flags and keycodes use `u32`, and keyboard
  modifiers use `u16`. Use the typed constants when combining flags.
- Use `ptr("literal")` or `cstr(text)` for NUL-terminated UTF-8 input.
  `from_cstr(p)` borrows the bytes. Copy text you need to retain before
  freeing or invalidating its storage. Follow SDL's ownership rules.
  For example, free the result of `SDL_GetClipboardText()` with `SDL_free`
  and leave the result of `SDL_GetWindowTitle()` with SDL.
- [`SDL_Event`](https://wiki.libsdl.org/SDL3/SDL_Event) is an aligned 128-byte
  union. Read `event.type` first. Use `SDL_Event_key(&event)`,
  `SDL_Event_motion(&event)`, `SDL_Event_button(&event)` and the other
  `SDL_Event_FIELD` functions for a view into the same storage. A view
  changes when the next event overwrites that storage. Haptic effects
  follow the same convention. The anonymous gamepad binding unions are
  three `i32` words each, in SDL field order.
- Pass a plain Marvin function for a typed C callback. Keep its userdata
  alive until SDL stops using it. A callback can run on another thread.
  The [runtime test](../../tests/sys/sdl3.marv) shows an event watch.
- `SDL_Vulkan_CreateSurface` uses the same instance and surface types as
  [std.vk](vk.md). SDL_GPU and [std.gpu](gpu.md) manage separate resources.
  A handle created with one API must be released through that API.

## Migrating from 0.8.0

If you let Marvin infer the type of a handle, the same code usually works.
Replace explicit `*u8` annotations on handles, including struct fields and
callback parameters, with the matching SDL pointer type. For example,
`SDL_CreateWindowAndRenderer` writes through two distinct output pointers.

```marvin
window: *SDL_Window
renderer: *SDL_Renderer
if !SDL_CreateWindowAndRenderer(ptr("Hello"), 800, 600, SDL_WINDOW_RESIZABLE, &window, &renderer) {
    print(sdl_error())
    return 1
}
```

The application callbacks use a generic state pointer because the application
chooses its contents. If the renderer is your entire state, store it with
`*state = renderer` in the init callback, where `state` is `**void` and
`argv` remains `**u8`. Cast the `*void` back on entry
to the frame and shutdown callbacks. Check for `nil` during shutdown because
initialization may have failed.

```marvin
fn app_iterate(state: *void) -> i32 {
    renderer := cast[*SDL_Renderer](state)
    SDL_SetRenderDrawColor(renderer, 40, 90, 180, 255)
    SDL_RenderClear(renderer)
    SDL_RenderPresent(renderer)
    return SDL_APP_CONTINUE
}
```

Similarly, `SDL_GetWindows(&count)` returns a `**SDL_Window`. Free the array
with `SDL_free(windows)`. The windows themselves remain alive.

## Scope and regeneration

These are native bindings to the SDL3 core library. SDL_image, SDL_ttf and
SDL_mixer are separate libraries. The generator reads SDL.h, SDL_main.h
and SDL_vulkan.h on Linux. It omits C `va_list` entry points, the
application-provided `SDL_main`, most inline-only C helpers and platform
APIs absent from those headers. Regular variadic imports such as `SDL_Log`
are available.

Native targets including Linux x86-64 support all seven functions passing
or returning `SDL_GUID` by value and `SDL_SetGPUBlendConstants` with an
`SDL_FColor` argument. The [runtime test](../../tests/sys/sdl3.marv) exercises
GUIDs with a virtual gamepad. The [GPU example](../../examples/sdl3_gpu.marv)
sets the blend constants inside a render pass.

```marvin
guid := SDL_StringToGUID(ptr("030000005e0400008e02000014010000"))
text: [33]u8
SDL_GUIDToString(guid, ptr(text), 33)
print(from_cstr(ptr(text)))
```

To find an exact signature or refresh the bindings, use

```sh
./build/marvin sigs --std --pub --filter SDL_CreateWindow examples/sdl3.marv
# Maintainers only, on 64-bit Linux with SDL3 headers, clang and Python clang.cindex
python3 tools/gen_sdl3.py
./build.sh
python3 tools/gen_sdl3.py --check
./tests/run.sh sdl3
```

The check compares generated text with the checked-in file, resolves library
symbols and verifies Marvin sizes and field offsets against libclang. The
static test runs without SDL installed. The system test uses SDL's dummy
drivers to exercise real library calls without a desktop or speakers.
