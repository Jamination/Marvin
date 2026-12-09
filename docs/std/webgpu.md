# std.webgpu: WebGPU bindings

`use std.webgpu` gives a program built with `--target wasm` the browser's graphics API, as
`std.vk` gives Vulkan and `std.dx12` Direct3D 12. It is a binding: the objects, descriptors and
call sequences are those of WebGPU, with the names of the C header `webgpu.h`
(`wgpuDeviceCreateBuffer`, `WGPUBufferDescriptor`, `WGPUTextureFormat_RGBA8Unorm`), so the
WebGPU specification and any tutorial apply. Shaders are WGSL text.

**Status: runs in a browser.** `tests/web/webgpu_check.marv` (a compute pass, storage and
uniform buffers, a texture and a sampler, a depth buffer, 4x multisampling with a resolve, an
indexed instanced draw, a copy to a buffer and its mapping, compared pixel by pixel) and
`examples/web/triangle.marv` ran in Chrome 156 on Linux (NVIDIA), both as a program in the page
and, with a thread, as a program in a worker with an OffscreenCanvas. No other browser was
tried. Under Node.js, and in a browser without WebGPU, `wgpuGetDevice()` is nil.

The module is generated: `tools/gen_webgpu.mjs` writes `std/webgpu.marv` and its JavaScript
side `std/web/marvin_webgpu.mjs` from `tools/webgpu.spec` (26 enums, 42 structs, 69 functions).
The compiler writes `marvin_webgpu.mjs` next to a program that uses the module.

## Mapping rules

| WebGPU / webgpu.h | Marvin |
|---|---|
| an object (`GPUDevice`, `WGPUDevice`) | `*WGPUDevice`: a pointer to an empty struct (a handle; nil: none) |
| an enum value (`"rgba8unorm"`, `WGPUTextureFormat_RGBA8Unorm`) | a `u32` constant `WGPUTextureFormat_RGBA8Unorm`; 0: not set |
| flags (`GPUBufferUsage.VERTEX`) | `u64` constants: `WGPUBufferUsage_Vertex \| WGPUBufferUsage_CopyDst` |
| a descriptor (dictionary / struct) | a struct with the same fields, C layout |
| a string, `WGPUStringView` | `str` |
| a sequence, `count` + pointer | a slice: `entries: []WGPUBindGroupEntry` |
| an optional member dictionary | a pointer, nil: absent (`depthStencil: &WGPUDepthStencilState{...}`) |
| a method `device.createBuffer(d)` | `wgpuDeviceCreateBuffer(device, &d) -> *WGPUBuffer` |
| 64-bit offsets and sizes | `u64` (passed to the browser as numbers, not BigInts) |

**The zero value of a field means "not set"**, and the API's default applies: a descriptor is a
struct literal with the fields that matter, and a descriptor that is all defaults can be `nil`
(`wgpuTextureCreateView(texture, nil)`). Where 0 could be a value and the default is another
one, 0 is still "not set": `mipLevelCount`, `sampleCount`, `arrayLayerCount`, `maxAnisotropy`,
`lodMaxClamp`, a size of 0 in a buffer binding or in `SetVertexBuffer` (the rest of the buffer),
`bytesPerRow`, `stencilReadMask` / `stencilWriteMask`, a multisample `mask`. A `writeMask` of 0
is all channels; `WGPUColorWriteMask_None` writes none.

What differs from webgpu.h, because a page is not a C program:

- **The device is there before `main`.** The loader asks for the adapter and a device with
  every feature and the limits of the adapter, and waits for them, before the program starts:
  `wgpuGetDevice()`, then `wgpuDeviceGetQueue(device)`. `wgpuDeviceHasFeature(device,
  "texture-compression-bc")` and `wgpuDeviceGetLimit(device, "maxTextureDimension2D")` tell
  what it can do.
- **The surface is the canvas** of `std.window`: `wgpuGetSurface()`, configured with
  `wgpuSurfaceConfigure` (format: `wgpuGetPreferredCanvasFormat()`), and
  `wgpuSurfaceGetCurrentTexture(surface)` once per frame. A frame is shown when the frame
  function returns: draw from `run_frames` ([std.window](window.md)).
- **Shader modules** take WGSL in `WGPUShaderModuleDescriptor.code`.
- **A bind group entry** names a buffer (with `offset`, `size`), a sampler or a texture view.
- **A pipeline without a `layout`** takes the layout its shaders imply (`"auto"`).
- **Mapping is asked for and then awaited by frames**: `wgpuBufferMapAsync(buffer, mode,
  offset, size)`, then `wgpuBufferGetMapState(buffer) == WGPUBufferMapState_Mapped` in a later
  frame. A mapped range is not memory of the program: `wgpuBufferReadMapped(buffer, offset,
  bytes)` and `wgpuBufferWriteMapped(buffer, offset, bytes)` copy, `wgpuBufferUnmap` ends it.
  `wgpuQueueWriteBuffer` and `wgpuQueueWriteTexture` need no mapping and read the program's
  memory directly.
- **Errors** of the device are written to the page's console, and the last one is kept:
  `wgpuGetLastError(buffer) -> length` (0: none since the last call).
- **Handles.** Every `wgpu...Create...`, `wgpu...Begin...`, `wgpuCommandEncoderFinish` and
  `wgpuSurfaceGetCurrentTexture` hands out a handle, which `wgpuXxxRelease` gives back (the
  object itself lives as long as the browser needs it). A program that makes handles every
  frame releases them every frame. The device, its queue and the surface have one handle
  each. `wgpuBufferDestroy` / `wgpuTextureDestroy` free the memory of the GPU at once.

## Not bound

Render bundles, external textures, error scopes, the asynchronous pipeline creation,
compilation messages of a shader module (errors arrive as device errors), timestamp writes of
a pass, and the adapter itself (the device has its features and limits).

## A frame

```
target := wgpuSurfaceGetCurrentTexture(surface)
view := wgpuTextureCreateView(target, nil)
encoder := wgpuDeviceCreateCommandEncoder(device, nil)
pass := wgpuCommandEncoderBeginRenderPass(encoder, &WGPURenderPassDescriptor{
    colorAttachments: []WGPURenderPassColorAttachment{WGPURenderPassColorAttachment{
        view: view, loadOp: WGPULoadOp_Clear, storeOp: WGPUStoreOp_Store,
    }},
})
wgpuRenderPassEncoderSetPipeline(pass, pipeline)
wgpuRenderPassEncoderSetVertexBuffer(pass, 0, vertices, 0, 0)
wgpuRenderPassEncoderDraw(pass, 3, 1, 0, 0)
wgpuRenderPassEncoderEnd(pass)
commands := wgpuCommandEncoderFinish(encoder)
wgpuQueueSubmit(queue, []*WGPUCommandBuffer{commands})
```

then the releases (`examples/web/triangle.marv` is the whole program).

## Cost of a call

A function of this module is one call from WebAssembly into JavaScript and one call of the
browser's API. Handles are indices of an array; draw calls and `Set...` calls pass numbers
only. A descriptor is read out of the program's memory into a JavaScript object at each call
that takes one: creating objects per frame costs that (and the browser's own work), so create
pipelines, bind groups and views once and keep them.
