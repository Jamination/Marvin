# std.rendergraph

A render graph schedules Vulkan work from resource dependencies. Give each
pass a unique name, describe the resources it reads and writes, and record
the graph into an idle [GPU batch](gpu.md#asynchronous-command-batches).
The graph borrows the resources. It does not submit or wait on your behalf.

## Run the example

```sh
bash examples/shader/build.sh
./build/marvin run examples/shader/driven.marv
```

The [host program](../../examples/shader/driven.marv) registers consumers
before producers. The [Marvin shaders](../../examples/shader/visibility.marv)
implement the following pipeline.

| Order | Pass | Output |
| --- | --- | --- |
| 1 | Render opaque occluders from the camera | D32 depth |
| 2 | Reduce each 8 × 8 block to its farthest sample | RGBA32F tile depths |
| 3 | Test world-space bounding boxes against the frustum and tiles | Indirect instance counts |
| 4 | Draw surviving commands | HDR colour and a separate normal attachment |
| 5 | Apply lighting and map brightness to display range | RGBA8 image |
| 6 | Copy the final image | Host-visible buffer |

## Building and replaying a graph

`gpu_graph_add(&graph, pass)` copies the pass, including descriptor handles,
write indices, transform and vertex ranges. It invalidates the cached order.
A `GpuPass` needs a unique `name` and a `kind`.

| Pass kind | Fields |
| --- | --- |
| `ComputePass` | `kernel`, `groups` as three nonzero counts, `resources` in binding order and `writes` as zero-based indices of storage bindings modified by this pass |
| `DepthPass` | `shadow`, `mesh`, `ranges`, `transform`. The pass writes the depth view. Use `gpu_depth_texture(&depth)` in a consumer to sample raw depth |
| `DrawPass` | `scene`, `mesh`, `transform`, `resources`, optional `destination`. Set either `ranges` and optional `instances` (defaults to one), or `indirect`, byte `offset` and record `count` |
| `ReadbackPass` | `image` in GENERAL layout and a `destination` transfer buffer large enough for `gpu_image_bytes(image)` |

For example, the following registers a readback before the compute pass
that produces its input. The kernel here takes one writable image.

```marvin
graph := GpuGraph{}
gpu_graph_add(&graph, GpuPass{name: "read", kind: ReadbackPass,
    image: &out_image, destination: &staging})
gpu_graph_add(&graph, GpuPass{name: "paint", kind: ComputePass,
    kernel: &kernel, groups: [3]u32{4, 2, 1},
    resources: []GpuResource{gpu_storage_image(&out_image)}, writes: []i64{0}})
problem := gpu_graph_record(&graph, batch)
assert problem == "", problem
assert (gpu_batch_submit(batch))
assert (gpu_batch_wait(batch, GPU_FOREVER))
```

- `gpu_graph_compile(&graph)` returns an empty string on success. Inspect
  `graph.order` for indices into `graph.passes`. Compilation is optional.
  `gpu_graph_record` compiles automatically when needed, begins an idle
  batch and records passes in topological order. The pass recorders insert
  conservative memory barriers and image layout transitions on one queue.
- A graph can have many readers but only one writer per resource. A resource
  without a writer is an external input and must already be initialized.
  For an in-place compute update, list the descriptor once in `writes`.
  Its initial contents are external. Use two images for successive versions
  of a texture. Reading the same attachment that a draw writes is rejected.
- Dependencies use whole buffer handles and image-view handles. Distinct
  views of the same memory and suballocation aliases are not detected.
  Compute writes must be declared by the caller. The graph cannot infer
  them from SPIR-V. Cycles and competing producers fail before recording.
  A failed recording cancels the partially filled batch.
- Reuse a compiled graph while resource handles stay fixed. Update buffer
  contents only when the previous GPU use has finished. Rebuild the graph
  when changing bindings, ranges or transforms. Keep all referenced objects
  alive through the final fence. The graph does not allocate transient
  images or schedule work across multiple queues.

## Compute visibility

`gpu_graph_cull` adds reduction and culling passes for the example kernels.
Compile `reduce_depth` with `--workgroup 8,8,1` and `cull` with
`--workgroup 64,1,1`. Supply the following inputs.

- A camera depth pass containing real opaque occluders. Use the same camera
  matrix, viewport orientation and depth convention as the main draw.
  The test assumes Vulkan clip depth from 0 to W, LESS comparisons and
  a clear depth of 1. Reversed depth needs a different reduction and test.
- A floating-point storage image with width and height equal to the depth
  dimensions divided by eight, each rounded up. The extent uniform is a
  `vec4` with the original depth width and height in X and Y. The camera
  uniform is a column-major `mat4`.
- A storage buffer with two `vec4` entries per candidate. Their XYZ fields
  are the minimum and maximum world-space corners. Supply bounds that
  enclose the full geometry, including any animation.
- A buffer with both storage and indirect usage. Initialize one packed
  `VkDrawIndirectCommand` per candidate. The kernel replaces `instanceCount`
  with zero or one. The remaining fields stay intact. Use this helper for
  single-instance candidates. For groups of instances supply a custom
  kernel that writes the required counts.

The kernel rejects a box if all eight corners lie outside one clip plane.
It keeps near-plane intersections and tests every tile overlapped by the
remaining projected rectangle. A box is hidden only if its nearest depth is
behind the farthest sample of every covered tile, with a depth tolerance of
0.0001. Holes in the occluder therefore favour drawing extra geometry.
The prepass and tile scan have a cost. Measure them with representative
geometry before enabling culling in a game.

## GPU timings

Pass `true` as the third argument to `gpu_graph_record` to enable timestamp
queries for one recording. The two-argument form leaves profiling disabled.

```marvin
err := gpu_graph_record(&graph, batch, true)
assert err == "", err
assert (gpu_batch_submit(batch))
// Do other CPU work here, or poll this batch in a later frame.
assert (gpu_batch_wait(batch, GPU_FOREVER))
for sample in gpu_graph_timings(batch) { print(sample.name, sample.ms) }
```

Each batch owns a reusable query pool. Read results after its fence signals
and before recording again. A pending, cancelled or unprofiled batch returns
an empty slice. Keep pass names and batch allocations alive through readback.
Results follow execution order. The first interval starts at the top of the
pipeline. Each subsequent interval measures time between pass completions
at the bottom of the pipeline. Values include synchronization and can reflect
overlap. Their sum measures the graph's GPU interval, excluding host recording,
shader compilation and window presentation. Marvin uses the selected queue's
valid timestamp bits and the device's nanoseconds per tick.
