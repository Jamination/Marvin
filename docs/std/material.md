# std.material

![Afterglow. An eclipse above pine-covered ridges reflected in a lake.](../../examples/afterglow/preview.png)

A material pairs a scene's graphics pipeline with a set of named shader
resources. A mesh holds reusable triangle geometry. The [Afterglow example](../../examples/afterglow/main.marv)
uses both to render a mountain range and a compute shader to reflect it in
a lake. It requires Vulkan 1.3. From the repository root, run

```sh
./build/marvin run examples/afterglow/main.marv
./build/marvin run examples/afterglow/main.marv -- --live
```

The first command writes `build/afterglow.png`. The second opens a window.
Edit [sky.marv](../../examples/afterglow/sky.marv) and save while it runs.
Try changing the corona colour or the wave speed. The terminal shows
compiler diagnostics and [GPU timings](rendergraph.md#gpu-timings).
Press Escape to exit. Run `bash examples/afterglow/build.sh` to bake your
edits into the generated files and rebuild the program for distribution.

## Generate a host interface

```sh
./build/marvin shader examples/afterglow/sky.marv --vertex vertex --fragment fragment \
    --bindings Ridge -o build/ridge > build/ridge.marv
```

Include the generated module with `use "ridge.marv"` from a file beside it.
The compiler emits three declarations from the same records as `--reflect`.

- `Ridge_layout()` returns a `GpuLayout` with descriptor kinds, canonical
  reflection JSON and binding base. Pass its `kinds` to `gpu_scene_open`,
  `gpu_scene_open_targets` or, for a compute module, `gpu_compute_create`.
- `RidgeBindings` has a `bind_NAME` field for each shader resource. Supply
  pointers to buffers, images or shadow maps. Names stay stable when you
  reorder parameters. The generator selects the matching resource conversion.
- `Ridge_resources(bindings)` orders the descriptors. Missing resources,
  undersized uniforms and incompatible usage yield invalid handles. Check
  the error from `gpu_material` or the result of recording a dispatch.

Bindings must be dense starting at zero. Compatible graphics parameters at
the same slot share the vertex name. Use `--binding-base N` to start fragment
resources after N vertex bindings. A second use of a name at a separate
fragment slot gets the prefix `fragment_`. Buffer element packing and resource
ownership remain the caller's responsibility.

## Draw a mesh

```marvin
resources := Ridge_resources(RidgeBindings{bind_palette: &palette})
mat, problem := gpu_material(scene, Ridge_layout(), resources)
assert problem == "", problem
mesh, issue := gpu_mesh_create(scene, vertices, indices)
assert issue == "", issue
defer { gpu_mesh_destroy(&mesh) }
gpu_graph_add(&graph, gpu_material_pass("terrain", &mat, &mesh, projection))
```

Use `[]u32{}` for a triangle list. Indices are bounds checked and expanded
once during upload. The mesh reports its vertex count and object-space
`low` and `high` bounds. The pass uses the entire mesh by default. Set
`ranges`, `instances` or `destination` on the returned pass before adding it.
The graph copies descriptor values and borrows the mesh buffer. Keep the
mesh, scene and referenced resources alive through completion, destroy the
mesh once, then close the scene. Materials on a scene share its pipeline.
Rebuild the pass to change its resource handles.

## Reload graphics and compute

```marvin
watch := GpuWatch{compiler: "build/marvin", path: "examples/afterglow/sky.marv",
    vertex: "vertex", fragment: "fragment"}
// Inside the frame loop, before recording
changed, message := gpu_reload(&watch, &mat)
if message != "" { print(message) }
```

For compute set `compute` and optionally `workgroup` (for example `"8,8,1"`)
and call `gpu_reload_compute(&watch, g, &kernel, Lake_layout())`. Use one
watch per pipeline and the generated layout that matches its initial binary.
The first poll compiles immediately. Later polls check the root source file's
modification time. Set `watch.checked = false` to force a retry after changing
an included file or restoring the compiler. An unchanged file returns
`(false, "")`. Compilation, interface and pipeline creation failures return
`(false, message)` and leave the previous pipeline installed. A changed
interface requires regenerating the bindings and rebuilding the host.

Poll on the rendering thread between recordings, with no unsubmitted
commands referencing the old pipeline. Compilation runs synchronously in a
child process. After building the candidate, a successful swap waits for
submitted device work to finish before destroying the old pipeline. This can
pause a frame. Graphics and compute swap independently. Use a scratch arena
for each poll and consume the diagnostic before releasing it. The embedded
binaries work without a compiler installed when watching is disabled.
