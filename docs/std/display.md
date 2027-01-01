# std.display

Use `std.display` for native Vulkan 1.3 rendering into a [window](window.md). See the [complete example](../../templates/game3d.marv) and [project commands](../PROJECTS.md). The existing [std.gfx](gfx.md) API still accepts CPU pixel buffers.

1. Open a window. Pass it, a fixed render width and height, compiled vertex and fragment SPIR-V, the descriptor kinds and a validation flag to `display_open`. It returns a display pointer and an error string. Check for nil. An empty descriptor list works with the starter shaders.
2. Use `display_mesh(d, vertices)` to upload a triangle list of GpuVertex records and `display_texture(d, encoded, mipmaps)` for image bytes. Both return a handle and an error string. Pass the image to `gpu_sampled` or use `gpu_mipmapped` for the mipmap binding. Retain the display and its allocation arena until shutdown. Allocate owned resources outside temporary frame scopes.
3. Poll events, then call `display_draw(d, &mesh, ranges, transform, resources)`. An empty string means success, including a skipped frame during minimization. One call clears colour and depth, draws the given mesh ranges with a shared transform and bindings, then presents. The matrix is a vertex push constant. Use `perspective_vk` for the Vulkan Y convention.
4. Call `display_close(d)` before closing the window. It waits for GPU work and destroys all uploaded meshes, textures, command pools, presentation resources and the scene. Handles returned by the two upload helpers are borrowed. Do not destroy them separately. Caller-created buffers and descriptor resources must remain valid until the GPU finishes using them.

The presenter uses two reusable command batches and a GPU blit from an RGBA8 attachment. There is no CPU image upload or readback each frame. The window can resize independently. The blit preserves aspect ratio and clears unused space to black. Call `display_resolution(d, width, height)` to change internal resolution intentionally. This waits for idle and replaces the colour and depth attachments. The pipeline, uploaded meshes and textures survive. Do not resize every frame.

The display shares [std.gpu](gpu.md)'s device requirements. A graphics queue must support presentation and the surface must accept transfer destinations. Use `marvin debug` to request validation. Inspect `debug_stats.errors` and `debug_stats.warnings` after shutdown. Invalid draw ranges or resource lists cancel recording and can be corrected next frame. Close and reopen after a presentation failure. Low-level device loss or allocation failure can still trigger a Vulkan assertion.

## Multiple objects and level changes

For separate transforms with shared resources, call `display_draw(d, objects, resources)` with a nonempty slice of `GpuObject{&mesh, ranges, transform}` records. All objects share one clear and depth buffer. The lower-level `gpu_record_objects` also supports offscreen batches. The display does not retain your draw list.

At a level boundary `display_unload(d, &mesh)` or `display_unload(d, &texture)` waits for the device, frees a display-owned upload and clears the passed handle. Discard all copies and descriptors referencing it. Avoid unloading on a hot frame. If validation is active, the display names the pipeline, initial attachments and uploaded resources in Vulkan diagnostics.
