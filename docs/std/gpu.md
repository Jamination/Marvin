# std.gpu

A Vulkan 1.3 module for drawing triangles into an offscreen colour and depth
target. For displaying CPU-generated frames, see [std.gfx](gfx.md). For the
underlying bindings, see [std.vk](vk.md).

The [triangle example](../../examples/gpu/triangles.marv) checks occlusion,
a translated mesh, invalid ranges and RGBA readback. Its
[shaders](../../examples/gpu/mesh.marv) are Marvin functions. From the
repository root, run the following to rebuild and test them.

```sh
marvin shader examples/gpu/mesh.marv --vertex vertex -o examples/gpu/vertex.spv
marvin shader examples/gpu/mesh.marv --fragment fragment -o examples/gpu/fragment.spv
marvin run examples/gpu/triangles.marv
```

## Mesh drawing

1. `gpu_scene_open(width, height, vertex, fragment, validate)` accepts SPIR-V
   bytes and returns a scene pointer plus a problem string. Check for nil.
   The device must support dynamic rendering, synchronization2, timestamps
   and a graphics/compute queue. The loader must provide debug utilities.
   Validation is enabled on request when the layer is installed.
2. `gpu_mesh(scene, vertices)` uploads a nonempty triangle list once.
   Each `GpuVertex` contains a homogeneous position and a colour, both
   `vec4`. The returned buffer belongs to this scene's device.
3. `gpu_draw(scene, &mesh, ranges, transform, pixels)` clears the target,
   draws each `GpuRange{first, count}` in vertex units, and waits for the
   GPU. Counts must be multiples of three. The vertex shader gets a
   column-major `mat4` push constant. Supply an empty byte slice to skip
   readback, or at least four bytes per pixel for top-to-bottom RGBA8.
   Check the boolean result for invalid ranges and buffer sizes.
4. Destroy each mesh with `buffer_destroy(&scene.gpu, &mesh)` before
   `gpu_scene_close(scene)`. The draw path is synchronous, designed for
   offscreen work and measuring individual scene passes.

## Lower-level resources

The [windowed renderer](../../examples/vk_renderer/renderer.marv) shares
device selection, buffers, image views, barriers, shader modules and pipeline
creation with the mesh API. `buffer_upload` stages static data.
`texture_load` decodes PNG or BMP into an RGBA8 sampled image in shader-read
layout. Use `image_destroy` when done. `gpu_pipeline` takes a pipeline layout,
a colour format, a vertex stride and attributes, and two SPIR-V modules.
The caller supplies descriptor sets and synchronization for custom pipelines.

Use trusted shaders and resources. Device selection can return an error.
Invalid Vulkan calls, resource exhaustion and device loss can panic. The
debug callback counts validation messages in process-wide `debug_stats`.

## Textures, uniforms and compute

The [native shader example](../../examples/shader/runtime.marv) binds a
camera, texture and tint, then compares readback with the same Marvin
fragment function on the CPU. See [the shader guide](../SHADERS.md) for
binding indices, strides, workgroup sizes and reflection.

Pass a sixth argument to `gpu_scene_open` for the ordered Vulkan descriptor
types at set zero. The material uses

```marvin
kinds := []i32{VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER,
    VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER}
```

Create matching buffers and images on `&scene.gpu`. Use
`gpu_scene_bind(scene, []GpuResource{gpu_uniform(&camera), gpu_sampled(&texture), gpu_uniform(&tint)})`
before drawing. A draw with uninitialized bindings returns false. A rejected
bind leaves the previous descriptors intact. The sampler uses nearest filtering
at mip level zero and clamps to the edge. A scene with no descriptors continues
to work with the five-argument overload.

For compute, call `gpu_compute_create(g, spirv, kinds)` once, then
`gpu_dispatch(g, pool, &kernel, resources, x, y, z)` with workgroup counts.
Use `gpu_storage(&buffer)` for storage slices. A scene provides
`&scene.gpu` and `scene.pool`. A standalone device and command pool on the
selected queue family work too. Dispatch waits for completion and makes
shader writes visible to later commands and host reads. Use host-coherent
memory for direct mapped readback or invalidate the mapped range before
reading non-coherent memory. Call `gpu_compute_destroy(g, &kernel)` before
closing the device.

Bindings borrow resources. Keep them alive through the last draw or dispatch
and release them yourself. The helpers check descriptor count, kind, nonzero
handles and device buffer range limits. The caller must supply correct usage
flags, image layouts, element sizes, ranges within the allocation and a
compatible shader interface. Use [command batches](#asynchronous-command-batches) to queue several passes.

## Shadow passes

The [runtime example](../../examples/shader/runtime.marv) demonstrates a
moving occluder in `check_shadows` and a four-tap shadow edge in `check_filtered`.
Use [native shader comparison sampling](../SHADERS.md#shadow-maps) with
the following sequence.

1. Open the receiving scene with `GPU_SHADOW_SAMPLER` at the shadow map's
   binding. This host tag selects a nearest, clamp-to-edge, less-than-or-equal
   comparison sampler. The Vulkan descriptor type is a combined image sampler.
2. Call `map, err := gpu_shadow_create(scene, width, height, vertex)` and
   check `err`. The device must support D32 float depth comparison. The
   shadow map has its own resolution. Its vertex-only pipeline uses the
   scene's mesh format, a 64-byte light transform push constant and **no
   descriptors**. See `light_vertex` in [shadows.marv](../../examples/shader/shadows.marv).
3. Call `gpu_shadow_draw(&map, &mesh, ranges, light)` with the occluders.
   Each successful call clears depth to 1, draws the selected ranges,
   stores depth and transitions the map for sampling. Include all casters
   in the same call. It can run before the scene descriptors are bound.
4. Bind `gpu_shadow(&map)` using `gpu_scene_bind` alongside any uniforms or
   other resources. A map cannot be bound before its first successful draw.
   Draw receivers with `gpu_draw`. Use the same light transform for projection.
   Updating the existing map on later frames requires no descriptor update.
5. Call `gpu_shadow_destroy(&map)` after the last use and before closing
   the scene. The map borrows the scene device and pipeline layout.

All three operations (shadow draw, scene draw and compute dispatch) wait for
completion. The batch API below also supports shadow passes.

## Images and mipmaps

`texture_load_mips(g, pool, encoded)` decodes PNG or BMP bytes and builds
a complete RGBA8 UNORM chain with linear Vulkan blits. Each dimension halves,
rounding down and clamping to one. `image.levels` includes the original.
A 7 × 1 image therefore has three levels. Check the returned error string
for decode, device extent or filtering support failures. Use
`GPU_MIP_SAMPLER` in the descriptor list and `gpu_mipmapped(&image)` to bind
a trilinear clamp-to-edge sampler to a `ShaderMipTexture`. Use `texture_load`
and `gpu_sampled` for the original single-level path. The filtering is in
UNORM space. Convert colour data to linear light before upload when required.

`gpu_storage_image_create(g, pool, width, height)` returns a single-level
RGBA8 UNORM image and a problem string. It starts in GENERAL layout with
undefined texels. Declare a `VK_DESCRIPTOR_TYPE_STORAGE_IMAGE` binding and
pass `gpu_storage_image(&image)` to a compute dispatch. A later draw can
sample that image with `gpu_sampled(&image)` at a combined image sampler
binding. The image stays in GENERAL layout between passes. Release both
kinds of image with `image_destroy` after all uses finish.

## Asynchronous command batches

The [batch example](../../examples/shader/batches.marv) records a sequence
of compute passes with readbacks, then submits two independent graphics
batches before waiting. A batch owns a command pool, command buffer, fence
and reusable descriptor sets. Create it once for each frame in flight.

```marvin
batch := gpu_batch_create(&scene.gpu)
defer { gpu_batch_destroy(batch) }
assert (gpu_batch_begin(batch))
assert (gpu_record_dispatch(batch, &kernel, resources, groups_x, groups_y, 1))
assert (gpu_record_readback(batch, &image, &destination))
assert (gpu_batch_submit(batch))
// The CPU can do other work before it needs the result.
if !gpu_batch_poll(batch) {
    assert (gpu_batch_wait(batch, GPU_FOREVER))
}
```

| Recording operation | Effect |
| --- | --- |
| `gpu_record_dispatch(batch, &kernel, resources, x, y, z)` | Bind a snapshot of the resource handles and dispatch workgroup counts |
| `gpu_record_draw(batch, scene, &mesh, ranges, transform, resources, dst)` | Draw with explicit descriptors. Pass `nil` for no readback or a transfer destination buffer pointer for RGBA8 |
| `gpu_record_shadow(batch, &map, &mesh, ranges, light)` | Record a depth pass and return the shadow resource for later draws in the batch. Check for a nonzero handle |
| `gpu_record_readback(batch, &image, &dst)` | Copy a storage image into a transfer destination and return it to GENERAL layout |

Each draw clears its targets. The recorded draw takes its own resources
independently of `gpu_scene_bind`. A recorded shadow pass does not mark
the map ready for synchronous binding. Use its returned resource within
the batch. Recording snapshots descriptor handles and push constants.
Keep the underlying device, pipelines, scenes, images, buffers and memory
alive and unchanged until completion. Use separate destinations and
host-updated buffers for frames that overlap. Keep batch allocations,
including descriptor slots allocated during recording, outside temporary
arena regions that are released between frames.

- Call `gpu_batch_begin` on an idle batch. A failed recording operation
  leaves earlier commands intact. `gpu_batch_cancel` discards an unsubmitted
  recording. `gpu_batch_submit` queues it and returns without waiting.
- `gpu_batch_poll` checks completion without blocking. `gpu_batch_wait`
  accepts nanoseconds or `GPU_FOREVER`. A timeout leaves the batch pending.
  After a successful poll or wait, begin a new recording. Beginning or
  cancelling a pending batch returns false. Destruction waits for pending
  work and discards unsubmitted commands.
- Allocate a readback buffer with `VK_BUFFER_USAGE_TRANSFER_DST_BIT` and at
  least `width * height * 4` bytes. Use mapped host-coherent memory for
  direct access after the fence. Invalidate non-coherent memory before
  host reads.
- Passes use conservative dependencies on the same graphics/compute queue.
  The CPU can overlap GPU work. There is no background recording thread
  or separate compute queue. Serialize host submissions to a shared queue
  and never record concurrently into the same batch.

## Indirect and instanced drawing

`gpu_record_instances` accepts the same arguments as `gpu_record_draw`
with an additional `u32` instance count after the ranges. Each range is
drawn with that count. Use `instance_index()` and `vertex_index()` in the
vertex shader to access per-instance data or procedural geometry.

`gpu_record_indirect(batch, scene, &mesh, &commands, offset, count, transform, resources, dst)`
reads packed `VkDrawIndirectCommand` records directly from a buffer created
with `VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT`. Include storage usage when
generating commands in compute. Each record is four consecutive `u32`
values in the order vertex count, instance count, first vertex, first
instance. The byte offset must be four-byte aligned. The API checks usage
and the entire command byte range. The producer must keep all vertex
fetches within the mesh and use zero for first instance unless
`scene.gpu.indirect_first_instance` is true.

The device enables multi-draw and nonzero indirect first instances when
available. Multi-draw calls are split at the device limit. On devices without
multi-draw the recorder issues one indirect call per record. See
[std.rendergraph](rendergraph.md) for GPU-generated visibility.

## HDR and multiple colour targets

`gpu_scene_open_targets` extends the six-argument scene constructor with
an ordered `[]i32` of one to four attachment formats. Match the fragment
tuple order and count. Choose `VK_FORMAT_R8G8B8A8_UNORM` or
`VK_FORMAT_R32G32B32A32_SFLOAT` independently for each location.
The latter stores negative values and values above one at full precision.
HDR data needs tone mapping before display.

The scene owns `scene.targets`. `scene.colour` aliases the first target.
The normal draw readback copies target zero in its native format. After
drawing, all targets from this constructor are in GENERAL layout and
can be sampled or accessed as storage images. Use `gpu_record_readback`
to copy another attachment. Allocate `gpu_image_bytes(&target)` bytes,
four per pixel for RGBA8 or sixteen for RGBA32F. The original
`gpu_scene_open` keeps its single transfer-only colour output.

For standalone floating-point storage, use `gpu_float_image_create` and
`gpu_storage_image(&image)`. Request the `GPU_FLOAT_IMAGE` descriptor tag
for a `ShaderFloatImage`. RGBA8 uses `VK_DESCRIPTOR_TYPE_STORAGE_IMAGE`.
The host tags catch format mismatches before descriptor updates. Both map
to Vulkan storage images.
