# std.gfx

Use this module to display a CPU-rendered RGBA8 framebuffer through Vulkan
on Linux (X11 or Wayland) or Windows (Win32). Only the source image crosses
from CPU to GPU. A nearest-neighbour blit handles scaling and channel order.
The result uses the same centered aspect rectangle as
[std.window](window.md), with black borders. The GPU and software paths may
choose different texels at fractional scales.

[Run the example](../../examples/gfx/framebuffer.marv) with
`marvin run examples/gfx/framebuffer.marv`. Resize the window, press F11 for
fullscreen or Escape to exit.

```marvin
use std.gfx

fn show(w: *Window, pixels: []u8) {
    gpu := gfx_open(w, 480, 270)
    defer { gfx_close(gpu) }
    while !w.closing {
        w.poll()
        if w.closing { break }
        // Draw into pixels here.
        if gpu != nil && !gfx_present(gpu, pixels) {
            gfx_close(gpu)
            gpu = nil
        }
        if gpu == nil { w.present(pixels, 480, 270) }
    }
}
```

## Lifetime and failures

- `gfx_open(w: *Window, width: i64, height: i64) -> *GfxPresenter` takes the
  **source** dimensions. Call once per window, outside per-frame arena marks.
  Keep the arena alive through close. Read `gpu.device_name` for the selected
  adapter. A nil result means initialization failed or no suitable hardware
  supports presentation. The Vulkan loader itself is a link dependency
  (`libvulkan.so.1` or `vulkan-1.dll`). For machines without it, omit the
  module and call `w.present` directly.
- `gfx_present(gpu: *GfxPresenter, pixels: []u8) -> bool` accepts tightly
  packed RGBA bytes in top-to-bottom order. The surface is opaque. Reuse the
  buffer as soon as the function returns. A true result also covers skipped
  frames while minimized, waiting for a surface or recovering from resize.
  A false result means the buffer is short, the window is closed or a Vulkan
  operation failed. Close before switching to software.
- `gfx_close(gpu: *GfxPresenter)` waits for submitted work and frees the GPU
  resources. It accepts nil or a previously closed presenter. Call it before
  closing the window. Reopen to change the source resolution.

Use one presenter on the window thread. It has two mapped upload buffers,
two device-local source images and a completion semaphore per swapchain image.
Window size changes recreate the swapchain. Normal frames reuse the allocations.
The swapchain supports up to 16 images, an opaque composite mode and an RGBA
or BGRA UNORM surface. The display mode preference is mailbox, then immediate
(which can tear), then FIFO. Pace your game separately. Submission timings
include CPU waits and exclude scanout and any GPU work still queued.

For mesh rendering, shader resources or control over the swapchain use
[std.vk](vk.md) directly. The framebuffer presenter leaves scene rendering
and game logic on the CPU.
